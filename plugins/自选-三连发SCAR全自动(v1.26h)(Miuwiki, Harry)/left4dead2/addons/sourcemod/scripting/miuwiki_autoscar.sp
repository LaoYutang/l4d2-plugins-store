#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>
#include <sdktools>
#include <dhooks>
#include <left4dhooks>
#include <miuwiki_autoscar>
#tryinclude <weaponhandling>

#define PLUGIN_VERSION "1.26h-2026/08/21"

public Plugin myinfo =
{
	name		= "[L4D2] Full Auto Scar",
	author		= "Miuwiki, Harry",
	description = "Full auto fire mode for Scar",
	version		= PLUGIN_VERSION,
	url			= "http://www.miuwiki.site"
};

bool bLate;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	EngineVersion test = GetEngineVersion();

	if (test != Engine_Left4Dead2)
	{
		strcopy(error, err_max, "Plugin only supports Left 4 Dead 2.");
		return APLRes_SilentFailure;
	}

	RegPluginLibrary("miuwiki_autoscar");

	CreateNative("miuwiki_IsClientHoldAutoScar", Native_IsClientHoldAutoScar);
	CreateNative("miuwiki_GetAutoScarSwitchTime", Native_GetAutoScarSwitchTime);
	CreateNative("miuwiki_GetAutoScarReloadTime", Native_GetAutoScarReloadTime);
	CreateNative("miuwiki_GetAutoPrimaryAttackTime", Native_GetAutoScarPrimaryAttackTime);
	CreateNative("miuwiki_GetAutoSecondaryAttackTime", Native_GetAutoScarSecondaryAttackTime);

	bLate = late;
	return APLRes_Success;
}

#define GAMEDATA			  "miuwiki_autoscar"

#define SCAR_SHOOT			  "weapons/rifle_desert/gunfire/rifle_fire_1.wav"
#define SCAR_SHOOT_INCENDIARY "weapons/rifle_desert/gunfire/rifle_fire_1_incendiary.wav"
#define SCAR_SHOOT_EMPTY	  "weapons/clipempty_rifle.wav"

#define SCAR_SWITCH_SEQUENCE  4

#define DEFAULT_ATTACK2_TIME  0.4
#define NOT_IN_RELOAD		  0.0

int
	g_Offset_BrustAttackTime,
	g_iMaxScarClip;

float
	g_fScarReloadTime;

Handle
	g_SDKCall_SeondaryAttack,
	g_SDKCall_PrimaryAttack,
	g_SDKCall_CanAttack;

DynamicHook
	g_DynamicHook_ItemPostFrame;

ConVar
	cvar_l4d2_scar_cycletime,
	cvar_l4d2_scar_notify,
	cvar_l4d2_scar_default,
	cvar_l4d2_scar_button;

enum struct GlobalConVar
{
	float cycletime;
	bool  bNotify;
	bool  bAutodefault;
	int	  iButtons;
}

GlobalConVar
	cvar;

enum struct PlayerData
{
	bool  fullautomode;
	bool  needrelease;
	bool  shoveinreload;
	bool  inzoom;
	bool  bAutoResumeFullAuto;
	bool  bReloadStarted;

	int	  animcount;
	int	  lastAction;
	float primaryattacktime;
	float secondaryattacktime;
	float switchendtime;
	float reloadendtime;
	float lastshowinfotime;
	float fAutoResumeCheckTime;
}

PlayerData
	player[MAXPLAYERS + 1];

bool
	g_bWeaponHandling;

float
	g_fScarDefaultCycleTime;

bool IsScar(int weapon)
{
	if (weapon < 1 || !IsValidEntity(weapon))
		return false;
	return L4D2_GetWeaponId(weapon) == L4D2WeaponId_RifleDesert;
}

public void OnPluginStart()
{
	LoadGameData();
	cvar_l4d2_scar_cycletime = CreateConVar("miuwiki_autoscar_cycletime",
											"0.11", "SCAR全自动射击间隔(秒) [最小0.03]", FCVAR_NOTIFY, true, 0.03);
	cvar_l4d2_scar_notify	 = CreateConVar("miuwiki_autoscar_notify",
											"1", "1=显示聊天提示, 0=关闭聊天提示", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	cvar_l4d2_scar_default	 = CreateConVar("miuwiki_autoscar_default",
											"0", "玩家加入服务器时的默认模式: 0=三连发, 1=全自动", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	cvar_l4d2_scar_button	 = CreateConVar("miuwiki_autoscar_buttons",
											"524288", "切换全自动模式的按键, 131072=Shift, 32=使用键(E), 8192=换弹键(R), 524288=鼠标中键\n可以叠加使用, 例: 655360=Shift + 鼠标中键", FCVAR_NOTIFY);

	GetCvars();
	cvar_l4d2_scar_cycletime.AddChangeHook(ConVarChanged_Cvars);
	cvar_l4d2_scar_notify.AddChangeHook(ConVarChanged_Cvars);
	cvar_l4d2_scar_default.AddChangeHook(ConVarChanged_Cvars);
	cvar_l4d2_scar_button.AddChangeHook(ConVarChanged_Cvars);

	AutoExecConfig(true, "miuwiki_autoscar");

	AddCommandListener(CmdListen_weapon_reparse_server, "weapon_reparse_server");

	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("player_disconnect", Event_PlayerDisconnect);

	g_bWeaponHandling = LibraryExists("WeaponHandling");

	if (bLate)
	{
		LateLoad();
	}
}

void LateLoad()
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;

		OnClientPutInServer(client);
	}

	int entity = INVALID_ENT_REFERENCE;
	while ((entity = FindEntityByClassname(entity, "weapon_rifle_desert")) != INVALID_ENT_REFERENCE)
	{
		if (!IsValidEntity(entity))
			continue;

		g_DynamicHook_ItemPostFrame.HookEntity(Hook_Post, entity, DhookCallback_ItemPostFrame);
	}
}

void ConVarChanged_Cvars(ConVar hCvar, const char[] sOldVal, const char[] sNewVal)
{
	GetCvars();
}

public void OnLibraryAdded(const char[] name)
{
	if (strcmp(name, "WeaponHandling") == 0)
		g_bWeaponHandling = true;
}

public void OnLibraryRemoved(const char[] name)
{
	if (strcmp(name, "WeaponHandling") == 0)
		g_bWeaponHandling = false;
}

void GetCvars()
{
	cvar.cycletime	  = cvar_l4d2_scar_cycletime.FloatValue;
	cvar.bNotify	  = cvar_l4d2_scar_notify.BoolValue;
	cvar.bAutodefault = cvar_l4d2_scar_default.BoolValue;
	cvar.iButtons	  = cvar_l4d2_scar_button.IntValue;
}

#define ZOOM_Sound "weapons/hunting_rifle/gunother/hunting_rifle_zoom.wav"

public void OnMapStart()
{
	PrecacheSound(ZOOM_Sound);

	PrecacheSound(SCAR_SHOOT);
	PrecacheSound(SCAR_SHOOT_INCENDIARY);
	PrecacheSound(SCAR_SHOOT_EMPTY);
}

public void OnClientConnected(int client)
{
	if (IsFakeClient(client))
		return;

	player[client].inzoom				= false;
	// player[client].fullautomode           = false;
	player[client].needrelease			= false;
	player[client].shoveinreload		= false;
	player[client].bAutoResumeFullAuto	= false;
	player[client].bReloadStarted		= false;
	player[client].fAutoResumeCheckTime = 0.0;

	player[client].animcount			= 0;
	player[client].lastAction			= 0;	// 0=倖存者無法行動的時候, 1=切換成自動模式時候或是切槍的時候, 2=不做修改
	player[client].primaryattacktime	= 0.0;
	player[client].secondaryattacktime	= 0.0;
	player[client].switchendtime		= 0.0;
	player[client].reloadendtime		= 0.0;
	player[client].lastshowinfotime		= 0.0;
}

bool g_bFirstLoad = true;

public void OnConfigsExecuted()
{
	GetCvars();

	OnNextFrame_weapon_reparse_server();

	if (g_bFirstLoad)
	{
		for (int i = 1; i <= MaxClients; i++)
		{
			player[i].fullautomode = cvar.bAutodefault;
		}

		g_bFirstLoad = false;
	}
}

public void OnClientPutInServer(int client)
{
	if (IsFakeClient(client))
		return;

	SDKHook(client, SDKHook_WeaponSwitchPost, SDKCallback_SwitchDesert);
	SDKHook(client, SDKHook_PostThink, SDKCallback_OnClientPostThink);
}

//切換武器時觸發
//滾輪或Q切換武器時觸發
void SDKCallback_SwitchDesert(int client, int weapon)
{
	if (GetClientTeam(client) != 2)
	{
		return;
	}

	if (weapon < 1 || !IsValidEntity(weapon))
		return;

	if (!IsScar(weapon))
	{
		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 1);
		return;
	}

	if (player[client].fullautomode)
	{
		// since predict will cause sound problem and no ammo trace, we predict scar whatever which mode it use.
		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);
	}
	else
	{
		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 1);
	}

	float currenttime = GetEngineTime();
	if (currenttime - player[client].lastshowinfotime >= 30.0)
	{
		if (cvar.bNotify) PrintToChat(client, "\x04[鱼猫猫] \x05按 \x03开镜键\x04（默认中键） \x05可切换\x03全自动\x05喵. ");
		player[client].lastshowinfotime = currenttime;
	}
}

void SDKCallback_OnClientPostThink(int client)
{
	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");

	if (weapon < 1 || !IsValidEntity(weapon))
		return;

	if (!IsScar(weapon))
		return;

	int viewmodel = GetEntPropEnt(client, Prop_Send, "m_hViewModel");
	if (viewmodel < 1 || !IsValidEntity(viewmodel))
		return;

	int animcount = GetEntProp(viewmodel, Prop_Send, "m_nAnimationParity");
	if (player[client].fullautomode
		&& player[client].animcount != animcount
		&& GetEntProp(viewmodel, Prop_Send, "m_nLayerSequence") == SCAR_SWITCH_SEQUENCE)
	{
		player[client].lastAction	 = 1;
		player[client].needrelease	 = true;
		player[client].switchendtime = GetGameTime() + (0.97 / GetWeaponPlaybackRate(weapon));
		player[client].reloadendtime = NOT_IN_RELOAD;
	}

	player[client].animcount = animcount;
}

Action CmdListen_weapon_reparse_server(int client, const char[] command, int argc)
{
	RequestFrame(OnNextFrame_weapon_reparse_server);

	return Plugin_Continue;
}

void OnNextFrame_weapon_reparse_server()
{
	g_iMaxScarClip	  = L4D2_GetIntWeaponAttribute("weapon_rifle_desert", L4D2IWA_ClipSize);
	g_fScarReloadTime = L4D2_GetFloatWeaponAttribute("weapon_rifle_desert", L4D2FWA_ReloadDuration);
	if (g_fScarReloadTime <= 0.0) g_fScarReloadTime = 3.32;	   // just in case

	g_fScarDefaultCycleTime = L4D2_GetFloatWeaponAttribute("weapon_rifle_desert", L4D2FWA_CycleTime);
	if (g_fScarDefaultCycleTime <= 0.0) g_fScarDefaultCycleTime = 0.1;
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	for (int i = 0; i <= MaxClients; i++)
	{
		player[i].lastAction		   = 0;
		player[i].primaryattacktime	   = 0.0;
		player[i].secondaryattacktime  = 0.0;
		player[i].switchendtime		   = 0.0;
		player[i].reloadendtime		   = 0.0;
		player[i].lastshowinfotime	   = 0.0;
		player[i].bAutoResumeFullAuto  = false;
		player[i].bReloadStarted	   = false;
		player[i].fAutoResumeCheckTime = 0.0;
	}
}

void Event_PlayerDisconnect(Event event, const char[] name, bool dontBroadcast)
{
	int client					= GetClientOfUserId(event.GetInt("userid"));

	player[client].fullautomode = cvar.bAutodefault;
}

/**
 * this function trigger when player holding scar
 * -手持scar步槍才會觸發此涵式
 * -爬梯時會觸發, 被打飛時會觸發
 * -拿著地圖機槍不會觸發
 * -被Smoker拉走拖曳時不觸發
 * -被特感控會觸發
 */
MRESReturn DhookCallback_ItemPostFrame(int pThis)
{
	int client = GetEntPropEnt(pThis, Prop_Send, "m_hOwnerEntity");
	if (client < 1 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
		return MRES_Ignored;

	if (player[client].bAutoResumeFullAuto && !player[client].fullautomode)
	{
		float currenttime = GetGameTime();
		if (currenttime >= player[client].fAutoResumeCheckTime
			&& !GetEntProp(pThis, Prop_Send, "m_bInReload"))
		{
			int clip = GetEntProp(pThis, Prop_Send, "m_iClip1");
			if (clip > 0 && (player[client].bReloadStarted || currenttime >= player[client].fAutoResumeCheckTime + 0.5))
			{
				float nextAttack = GetEntPropFloat(pThis, Prop_Send, "m_flNextPrimaryAttack");
				if (nextAttack > currenttime && nextAttack < currenttime + 10.0)
					player[client].switchendtime = nextAttack;
				else
					player[client].switchendtime = currenttime + (0.3 / GetWeaponPlaybackRate(pThis));

				player[client].fullautomode		   = true;
				player[client].bAutoResumeFullAuto = false;
				player[client].bReloadStarted	   = false;
				SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);
				player[client].lastAction		 = 1;
				player[client].needrelease		 = false;
				player[client].reloadendtime	 = NOT_IN_RELOAD;
				player[client].primaryattacktime = player[client].switchendtime;
			}
		}
	}

	if (!player[client].fullautomode)	 // although we are not in automode, but we have weapon on hand so set the tickcount/
	{
		player[client].lastAction = 0;
		return MRES_Ignored;
	}

	if (GetEntProp(pThis, Prop_Send, "m_bInReload"))
		return MRES_Ignored;

	int		   clip		   = GetEntProp(pThis, Prop_Send, "m_iClip1");
	float	   currenttime = GetGameTime();
	static int button;
	button			 = GetClientButtons(client);
	int reserverammo = L4D_GetReserveAmmo(client, pThis);

	if (((button & IN_RELOAD) || clip == 0) && clip < g_iMaxScarClip && reserverammo > 0)
	{
		player[client].fullautomode			= false;
		player[client].bAutoResumeFullAuto	= true;
		player[client].bReloadStarted		= false;
		player[client].fAutoResumeCheckTime = currenttime + 0.3;

		SetEntPropFloat(pThis, Prop_Send, "m_flNextPrimaryAttack", currenttime);
		SetEntPropFloat(pThis, Prop_Send, "m_flNextSecondaryAttack", currenttime);

		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 1);
		player[client].lastAction	 = 0;
		player[client].reloadendtime = NOT_IN_RELOAD;

		return MRES_Ignored;
	}

	for (int i = 0; i < 3; i++)
	{
		SetEntData(pThis, g_Offset_BrustAttackTime + (4 * i), 0);
	}

	SetEntPropFloat(pThis, Prop_Send, "m_flNextPrimaryAttack", currenttime + 100);
	SetEntPropFloat(pThis, Prop_Send, "m_flNextSecondaryAttack", currenttime + 100);

	if (player[client].lastAction == 0)
	{
		player[client].needrelease	 = true;
		player[client].switchendtime = currenttime + (0.3 / GetWeaponPlaybackRate(pThis));
		player[client].reloadendtime = NOT_IN_RELOAD;
		player[client].lastAction	 = 2;
		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);

		return MRES_Ignored;
	}
	else if (player[client].lastAction == 1)
	{
		player[client].needrelease = true;
		player[client].lastAction  = 2;
		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);
		return MRES_Ignored;
	}
	else
	{
		if (IsGettingUp(client))	// || IsClientOnLadder(client)
		{
			player[client].reloadendtime = NOT_IN_RELOAD;
			player[client].lastAction	 = 0;
			SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);

			return MRES_Ignored;
		}
	}

	// seondary first
	if ((button & IN_ATTACK2) && CanSecondaryAttack(client))
	{
		if (currenttime > player[client].secondaryattacktime)
		{
			SetEntPropFloat(pThis, Prop_Send, "m_flNextSecondaryAttack", currenttime);
			SDKCall(g_SDKCall_SeondaryAttack, pThis);
			player[client].secondaryattacktime = currenttime + DEFAULT_ATTACK2_TIME;

			// 推击被游戏内部拦截时 m_flNextPrimaryAttack 还是本帧写的 +100, 要过滤掉,
			// 不然 primaryattacktime 被污染成 +100 秒会导致长时间无法开枪 (被特感控时按着右键最容易触发)
			float nextPrimary = GetEntPropFloat(pThis, Prop_Send, "m_flNextPrimaryAttack");
			if (nextPrimary > currenttime && nextPrimary < currenttime + 10.0)
				player[client].primaryattacktime = nextPrimary;
		}
		return MRES_Ignored;
	}

	if ((button & IN_ATTACK) && CanPrimaryAttack(client, clip))
	{
		if (currenttime > player[client].primaryattacktime
			&& currenttime > player[client].secondaryattacktime)	// not allow in attack2
		{
			SetEntPropFloat(pThis, Prop_Send, "m_flNextPrimaryAttack", currenttime);
			SDKCall(g_SDKCall_PrimaryAttack, pThis);
			SetEntPropFloat(pThis, Prop_Send, "m_flNextPrimaryAttack", currenttime + 100.0);
			player[client].primaryattacktime = currenttime + cvar.cycletime;
		}
		return MRES_Ignored;	// ignore IN_RELOAD when pushing attack button.
	}

	return MRES_Ignored;
}

bool CanSecondaryAttack(int client)
{
	if (!SDKCall(g_SDKCall_CanAttack, client))
		return false;

	return true;
}

bool CanPrimaryAttack(int client, int clip)
{
	if (clip == 0 || player[client].switchendtime > GetGameTime())
		return false;

	if (player[client].reloadendtime != NOT_IN_RELOAD)
		return false;

	if (!SDKCall(g_SDKCall_CanAttack, client))
		return false;

	return true;
}

void LoadGameData()
{
	char sPath[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, sPath, sizeof(sPath), "gamedata/%s.txt", GAMEDATA);
	if (!FileExists(sPath))
		SetFailState("\n==========\nMissing required file: \"%s\".\n==========", sPath);

	GameData hGameData = new GameData(GAMEDATA);
	if (hGameData == null)
		SetFailState("Failed to load \"%s.txt\" gamedata.", GAMEDATA);

	char func[256];
	FormatEx(func, sizeof(func), "CRifle_Desert::PrimaryAttack");
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(hGameData, SDKConf_Virtual, func);
	if (!(g_SDKCall_PrimaryAttack = EndPrepSDKCall()))
		SetFailState("failed to start sdkcall \"%s\"", func);

	FormatEx(func, sizeof(func), "CTerrorWeapon::SecondaryAttack");
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(hGameData, SDKConf_Virtual, func);
	PrepSDKCall_SetReturnInfo(SDKType_PlainOldData, SDKPass_Plain);
	if (!(g_SDKCall_SeondaryAttack = EndPrepSDKCall()))
		SetFailState("failed to start sdkcall \"%s\"", func);

	FormatEx(func, sizeof(func), "CTerrorPlayer::CanAttack");
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(hGameData, SDKConf_Virtual, func);
	PrepSDKCall_SetReturnInfo(SDKType_Bool, SDKPass_Plain);
	if (!(g_SDKCall_CanAttack = EndPrepSDKCall()))
		SetFailState("failed to start sdkcall \"%s\"", func);

	FormatEx(func, sizeof(func), "CRifle_Desert::ItemPostFrame");
	g_DynamicHook_ItemPostFrame = DynamicHook.FromConf(hGameData, func);
	if (!g_DynamicHook_ItemPostFrame)
		SetFailState("Failed to start dynamic hook about \"%s\".", func);

	g_Offset_BrustAttackTime = hGameData.GetOffset("ScarBrustTime");
	delete hGameData;
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (!IsValidEntityIndex(entity))
		return;

	if (IsScar(entity))
	{
		g_DynamicHook_ItemPostFrame.HookEntity(Hook_Post, entity, DhookCallback_ItemPostFrame);
	}
}

// fix that keeping press IN_ATTACK before switch weapon will not fire again after switch complete.
public Action OnPlayerRunCmd(int client, int &buttons)
{
	if (!player[client].needrelease)
		return Plugin_Continue;

	if (!IsClientInGame(client) || IsFakeClient(client) || GetClientTeam(client) != 2)
		return Plugin_Continue;

	buttons &= ~(IN_ATTACK | IN_RELOAD);
	player[client].needrelease = false;

	return Plugin_Changed;
}

public void OnPlayerRunCmdPost(int client, int buttons)
{
	if (!IsClientInGame(client) || IsFakeClient(client) || GetClientTeam(client) != 2)
		return;

	if (IsUsingMinigun(client))
	{
		player[client].lastAction = 0;
		return;
	}

	if (player[client].bAutoResumeFullAuto)
	{
		float currenttime = GetGameTime();
		if (currenttime >= player[client].fAutoResumeCheckTime)
		{
			int auto_weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
			if (auto_weapon > 0 && IsValidEntity(auto_weapon))
			{
				if (IsScar(auto_weapon))
				{
					bool bInReload = GetEntProp(auto_weapon, Prop_Send, "m_bInReload") != 0;

					if (bInReload)
					{
						player[client].bReloadStarted = true;
					}
					else if (player[client].bReloadStarted)
					{
						int auto_clip = GetEntProp(auto_weapon, Prop_Send, "m_iClip1");
						if (auto_clip > 0)
						{
							float nextAttack = GetEntPropFloat(auto_weapon, Prop_Send, "m_flNextPrimaryAttack");
							if (nextAttack > currenttime && nextAttack < currenttime + 10.0)
								player[client].switchendtime = nextAttack;
							else
								player[client].switchendtime = currenttime + (0.3 / GetWeaponPlaybackRate(auto_weapon));

							player[client].fullautomode		   = true;
							player[client].bAutoResumeFullAuto = false;
							player[client].bReloadStarted	   = false;
							SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);
							player[client].lastAction		 = 1;
							player[client].needrelease		 = false;
							player[client].reloadendtime	 = NOT_IN_RELOAD;
							player[client].primaryattacktime = player[client].switchendtime;
						}
					}
				}
			}
		}
	}

	if (cvar.iButtons & buttons == cvar.iButtons)
	{
		if (player[client].inzoom)
			return;

		if (IsPlayerPinned(client) || IsGettingUp(client))
		{
			player[client].inzoom = true;
			return;
		}

		int active_weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
		if (active_weapon < 1 || !IsValidEntity(active_weapon))
			return;

		if (!IsScar(active_weapon))
			return;

		float now = GetGameTime();
		if (player[client].switchendtime > now)
		{
			return;
		}

		bool bInReload		  = GetEntProp(active_weapon, Prop_Send, "m_bInReload") != 0;

		player[client].inzoom = true;

		if (bInReload)
		{
			if (player[client].bAutoResumeFullAuto)
			{
				player[client].bAutoResumeFullAuto = false;
			}
			else
			{
				player[client].bAutoResumeFullAuto = true;
				player[client].bReloadStarted	   = true;
			}
			PlaySoundAroundClient(client, ZOOM_Sound);
			// if (cvar.bNotify) PrintHintText(client, player[client].bAutoResumeFullAuto ? "换弹完成后：全自动" : "换弹完成后：三连发");
			if (cvar.bNotify) PrintHintText(client, player[client].bAutoResumeFullAuto ? "当前模式：全自动" : "当前模式：三连发");
			return;
		}

		if (player[client].bAutoResumeFullAuto)
		{
			player[client].bAutoResumeFullAuto = false;
			player[client].fullautomode		   = false;
			PlaySoundAroundClient(client, ZOOM_Sound);
			if (cvar.bNotify) PrintHintText(client, "当前模式：三连发");
			SetEntPropFloat(active_weapon, Prop_Send, "m_flNextPrimaryAttack", GetGameTime() + 0.1);
			SetEntPropFloat(active_weapon, Prop_Send, "m_flNextSecondaryAttack", GetGameTime() + 0.2);
			SetEntProp(client, Prop_Data, "m_bPredictWeapons", 1);
			player[client].lastAction = 0;
			return;
		}

		player[client].bAutoResumeFullAuto = false;
		player[client].fullautomode		   = !player[client].fullautomode;
		PlaySoundAroundClient(client, ZOOM_Sound);
		if (!player[client].fullautomode)
		{
			SetEntPropFloat(active_weapon, Prop_Send, "m_flNextPrimaryAttack", GetGameTime() + 0.1);
			SetEntPropFloat(active_weapon, Prop_Send, "m_flNextSecondaryAttack", GetGameTime() + 0.2);
			if (cvar.bNotify) PrintHintText(client, "当前模式：三连发");

			SetEntProp(client, Prop_Data, "m_bPredictWeapons", 1);
			player[client].lastAction = 0;
		}
		else
		{
			if (cvar.bNotify) PrintHintText(client, "当前模式：全自动");

			SetEntProp(client, Prop_Data, "m_bPredictWeapons", 0);
			player[client].lastAction	 = 1;
			player[client].needrelease	 = true;
			player[client].switchendtime = GetGameTime() + (0.2 / GetWeaponPlaybackRate(active_weapon));
			player[client].reloadendtime = NOT_IN_RELOAD;
		}
	}
	else
	{
		player[client].inzoom = false;
	}
}
void PlaySoundAroundClient(int client, const char[] sSoundName)
{
	EmitSoundToAll(sSoundName, client, SNDCHAN_AUTO, SNDLEVEL_AIRCRAFT, SND_NOFLAGS, SNDVOL_NORMAL, SNDPITCH_NORMAL, -1, NULL_VECTOR, NULL_VECTOR, true, 0.0);
}

bool IsPlayerPinned(int client)
{
	if (GetEntPropEnt(client, Prop_Send, "m_tongueOwner") > 0)
		return true;
	if (GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0)
		return true;
	if (GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0)
		return true;
	if (GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0)
		return true;
	if (GetEntPropEnt(client, Prop_Send, "m_carryAttacker") > 0)
		return true;

	return false;
}

bool IsGettingUp(int client)
{
	int Activity;

	Activity = PlayerAnimState.FromPlayer(client).GetMainActivity();

	switch (Activity)
	{
			// case L4D2_ACT_TERROR_SHOVED_FORWARD_MELEE, // 633, 634, 635, 636: stumble
			//	L4D2_ACT_TERROR_SHOVED_BACKWARD_MELEE,
			//	L4D2_ACT_TERROR_SHOVED_LEFTWARD_MELEE,
			//	L4D2_ACT_TERROR_SHOVED_RIGHTWARD_MELEE:
			//		return true;

		case L4D2_ACT_TERROR_POUNCED_TO_STAND:	  // 771: get up from hunter
			return true;

		case L4D2_ACT_TERROR_HIT_BY_TANKPUNCH,	  // 521, 522, 523: HIT BY TANK PUNCH
			L4D2_ACT_TERROR_IDLE_FALL_FROM_TANKPUNCH,
			L4D2_ACT_TERROR_TANKPUNCH_LAND:
			return true;

		case L4D2_ACT_TERROR_CHARGERHIT_LAND_SLOW:	  // 526: get up from charger
			return true;

		case L4D2_ACT_TERROR_HIT_BY_CHARGER,	// 524, 525, 526: flung by a nearby Charger impact
			L4D2_ACT_TERROR_IDLE_FALL_FROM_CHARGERHIT:
			return true;

			// case L4D2_ACT_TERROR_INCAP_TO_STAND: // 697, revive from incap or death
			//{
			//	if(!L4D_IsPlayerIncapacitated(client)) // 被電擊器救起來
			//	{
			//		return true;
			//	}
			// }
	}

	return false;
}

float GetWeaponPlaybackRate(int weapon)
{
	if (g_bWeaponHandling && weapon > 0 && IsValidEntity(weapon))
	{
		float rate = GetEntPropFloat(weapon, Prop_Send, "m_flPlaybackRate");
		if (rate > 0.0)
			return rate;
	}
	return 1.0;
}

bool IsValidEntityIndex(int entity)
{
	return (MaxClients + 1 <= entity <= GetMaxEntities());
}

// Native

int Native_IsClientHoldAutoScar(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	}

	if (!IsClientInGame(client))
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Client %d is not in game", client);
	}

	if (IsFakeClient(client) || GetClientTeam(client) != L4D_TEAM_SURVIVOR || !IsPlayerAlive(client))
	{
		return false;
	}

	int active_weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (active_weapon < 1 || !IsValidEntity(active_weapon))
		return false;

	if (!IsScar(active_weapon))
		return false;

	return player[client].fullautomode;
}

any Native_GetAutoScarSwitchTime(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	}

	if (!IsClientInGame(client))
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Client %d is not in game", client);
	}

	return player[client].switchendtime;
}

any Native_GetAutoScarReloadTime(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	}

	if (!IsClientInGame(client))
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Client %d is not in game", client);
	}

	return player[client].reloadendtime;
}

any Native_GetAutoScarPrimaryAttackTime(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	}

	if (!IsClientInGame(client))
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Client %d is not in game", client);
	}

	return player[client].primaryattacktime;
}

any Native_GetAutoScarSecondaryAttackTime(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	}

	if (!IsClientInGame(client))
	{
		return ThrowNativeError(SP_ERROR_NATIVE, "Client %d is not in game", client);
	}

	return player[client].secondaryattacktime;
}

#if defined _WeaponHandling_included
public void WH_OnGetRateOfFire(int client, int weapon, L4D2WeaponType weapontype, float& speedmodifier)
{
	if (!g_bWeaponHandling)
		return;

	if (weapontype != L4D2WeaponType_RifleDesert)
		return;

	if (!player[client].fullautomode)
		return;

	if (g_fScarDefaultCycleTime > 0.0 && cvar.cycletime > 0.0)
		speedmodifier *= g_fScarDefaultCycleTime / cvar.cycletime;
}
#endif