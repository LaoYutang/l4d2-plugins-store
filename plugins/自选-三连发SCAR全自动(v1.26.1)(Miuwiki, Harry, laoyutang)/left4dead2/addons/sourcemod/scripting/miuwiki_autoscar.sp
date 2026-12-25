// Miuwiki, Harry — store 1.26h-2026/08/21. Reload fix by laoyutang, 2026-12-25.
// See README.md and LICENSE at the root of this plugin package (GPLv3).
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>
#include <sdktools>
#include <dhooks>
#include <left4dhooks>
#include <miuwiki_autoscar>
// The stock in weaponhandling.inc shadows Left 4 DHooks' WeaponType enum.
#define WeaponType AutoScarWeaponType
#tryinclude <weaponhandling>
#undef WeaponType

#define PLUGIN_VERSION "1.26.1"

public Plugin myinfo =
{
	name		= "[L4D2] Full Auto Scar",
	author		= "Miuwiki, Harry, laoyutang",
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
#define RELOAD_RETRY_TIME    0.35
#define MAX_RELOAD_RETRY     1.2

int g_Offset_BrustAttackTime;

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
	// Mode belongs to the player. All action state belongs to this specific equip.
	bool fullautomode;
	bool inzoom;
	bool syntheticReload;
	float lastshowinfotime;

	int weaponRef;
	int animcount;
	bool needrelease;
	bool reloading;
	float primaryattacktime;
	float secondaryattacktime;
	float switchendtime;
	float retryUntil;
	int requestClip;
	bool heldAttack;

	// Only used around the native ItemPostFrame call, never between commands.
	float guard;
	float savedPrimary;
	float savedSecondary;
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
	CreateConVar("miuwiki_autoscar_version", PLUGIN_VERSION, "Full Auto Scar version", FCVAR_NOTIFY | FCVAR_DONTRECORD);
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
	HookEvent("player_death", Event_PlayerDeath);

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

		HookScar(entity);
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

void ResetWeapon(int client)
{
	player[client].syntheticReload = false;
	player[client].weaponRef = INVALID_ENT_REFERENCE;
	player[client].animcount = 0;
	player[client].needrelease = false;
	player[client].reloading = false;
	player[client].primaryattacktime = 0.0;
	player[client].secondaryattacktime = 0.0;
	player[client].switchendtime = 0.0;
	player[client].retryUntil = 0.0;
	player[client].guard = 0.0;
}

void ReleaseWeapon(int client)
{
	if (player[client].weaponRef == INVALID_ENT_REFERENCE)
		return;

	ResetWeapon(client);
	if (IsClientInGame(client))
		SetEntProp(client, Prop_Data, "m_bPredictWeapons", 1);
}

public void OnClientConnected(int client)
{
	ResetWeapon(client);
	player[client].fullautomode = cvar.bAutodefault;
	player[client].inzoom = false;
	player[client].lastshowinfotime = 0.0;
}

public void OnClientDisconnect(int client)
{
	ResetWeapon(client);
}

public void OnPluginEnd()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && !IsFakeClient(i))
			ReleaseWeapon(i);
	}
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
	SDKHook(client, SDKHook_WeaponDropPost, SDKCallback_DropDesert);
	SDKHook(client, SDKHook_PostThink, SDKCallback_OnClientPostThink);
}

void UpdatePrediction(int client)
{
	bool nativeMode = !player[client].fullautomode || player[client].reloading;
	SetEntProp(client, Prop_Data, "m_bPredictWeapons", nativeMode ? 1 : 0);
}

bool TrackScar(int client, int weapon)
{
	if (weapon <= MaxClients || !IsValidEntity(weapon))
	{
		ReleaseWeapon(client);
		return false;
	}

	int ref = EntIndexToEntRef(weapon);
	if ((player[client].weaponRef != ref && !IsScar(weapon))
		|| GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") != client)
	{
		ReleaseWeapon(client);
		return false;
	}
	if (player[client].weaponRef != ref)
	{
		ResetWeapon(client);
		player[client].weaponRef = ref;
		player[client].reloading = GetEntProp(weapon, Prop_Send, "m_bInReload") != 0;
		if (player[client].fullautomode)
		{
			player[client].switchendtime = GetGameTime() + 0.3 / GetWeaponPlaybackRate(weapon);
			player[client].needrelease = true;
		}
		UpdatePrediction(client);
	}
	return true;
}

void SDKCallback_DropDesert(int client, int weapon)
{
	if (EntRefToEntIndex(player[client].weaponRef) == weapon)
		ReleaseWeapon(client);
}

void SDKCallback_SwitchDesert(int client, int weapon)
{
	if (!IsSurvivor(client) || !TrackScar(client, weapon))
		return;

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

	if (!player[client].fullautomode || weapon <= MaxClients
		|| EntRefToEntIndex(player[client].weaponRef) != weapon)
		return;

	int viewmodel = GetEntPropEnt(client, Prop_Send, "m_hViewModel");
	if (viewmodel < 1 || !IsValidEntity(viewmodel))
		return;

	int animcount = GetEntProp(viewmodel, Prop_Send, "m_nAnimationParity");
	if (player[client].animcount != animcount
		&& GetEntProp(viewmodel, Prop_Send, "m_nLayerSequence") == SCAR_SWITCH_SEQUENCE)
	{
		player[client].needrelease	 = true;
		player[client].switchendtime = GetGameTime() + (0.97 / GetWeaponPlaybackRate(weapon));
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
	g_fScarDefaultCycleTime = L4D2_GetFloatWeaponAttribute("weapon_rifle_desert", L4D2FWA_CycleTime);
	if (g_fScarDefaultCycleTime <= 0.0) g_fScarDefaultCycleTime = 0.1;
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && !IsFakeClient(i))
			ReleaseWeapon(i);
		player[i].inzoom = false;
		player[i].lastshowinfotime = 0.0;
	}
}

void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0 && !IsFakeClient(client))
		ReleaseWeapon(client);
}

bool IsSurvivor(int client)
{
	return 0 < client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client)
		&& GetClientTeam(client) == L4D_TEAM_SURVIVOR && IsPlayerAlive(client);
}

// The engine owns both ammo and reload timing. A cancelled reload can end with
// an empty clip. Neither cancellation nor an expired request changes the mode.
void ObserveReload(int client, int weapon)
{
	bool active = GetEntProp(weapon, Prop_Send, "m_bInReload") != 0;
	if (active == player[client].reloading)
		return;

	player[client].reloading = active;
	player[client].retryUntil = 0.0;
	player[client].needrelease = false;
	UpdatePrediction(client);
}

void ClearBurst(int weapon)
{
	for (int i = 0; i < 3; i++)
		SetEntData(weapon, g_Offset_BrustAttackTime + (4 * i), 0);
}

void HookScar(int weapon)
{
	g_DynamicHook_ItemPostFrame.HookEntity(Hook_Pre, weapon, PreItemPostFrame);
	g_DynamicHook_ItemPostFrame.HookEntity(Hook_Post, weapon, DhookCallback_ItemPostFrame);
}

// Block only an actual fire/shove input during this native call. The old +100
// lock survived into the next command, so the engine saw R before the unlock.
MRESReturn PreItemPostFrame(int weapon)
{
	int client = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
	if (!IsSurvivor(client) || !player[client].fullautomode
		|| GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") != weapon || !TrackScar(client, weapon))
		return MRES_Ignored;

	ObserveReload(client, weapon);
	if (player[client].reloading)
		return MRES_Ignored;

	int buttons = GetClientButtons(client);
	if (!(buttons & (IN_ATTACK | IN_ATTACK2)))
		return MRES_Ignored;

	float now = GetGameTime();
	float guard = now + GetTickInterval() * 0.5;
	player[client].guard = guard;
	player[client].savedPrimary = GetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack");
	player[client].savedSecondary = GetEntPropFloat(weapon, Prop_Send, "m_flNextSecondaryAttack");
	if ((buttons & IN_ATTACK) && player[client].savedPrimary <= now
		&& GetEntProp(weapon, Prop_Send, "m_iClip1") > 0)
		SetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack", guard);
	if ((buttons & IN_ATTACK2) && player[client].savedSecondary <= now)
		SetEntPropFloat(weapon, Prop_Send, "m_flNextSecondaryAttack", guard);
	return MRES_Ignored;
}

void RestoreAttackTimes(int client, int weapon)
{
	float guard = player[client].guard;
	if (guard == 0.0)
		return;

	player[client].guard = 0.0;
	if (GetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack") == guard)
		SetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack", player[client].savedPrimary);
	if (GetEntPropFloat(weapon, Prop_Send, "m_flNextSecondaryAttack") == guard)
		SetEntPropFloat(weapon, Prop_Send, "m_flNextSecondaryAttack", player[client].savedSecondary);
}

bool StillHolding(int client, int weapon, int ref)
{
	return player[client].weaponRef == ref && EntRefToEntIndex(ref) == weapon
		&& IsSurvivor(client) && GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") == weapon
		&& GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") == client;
}

MRESReturn DhookCallback_ItemPostFrame(int weapon)
{
	int client = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
	if (!IsSurvivor(client) || !player[client].fullautomode
		|| player[client].weaponRef != EntIndexToEntRef(weapon)
		|| GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") != weapon)
		return MRES_Ignored;

	RestoreAttackTimes(client, weapon);
	ObserveReload(client, weapon);
	if (player[client].reloading)
		return MRES_Ignored;

	int buttons = GetClientButtons(client);
	if (!(buttons & (IN_ATTACK | IN_ATTACK2)) || (buttons & IN_RELOAD) || IsGettingUp(client))
		return MRES_Ignored;

	float now = GetGameTime();
	if (now < player[client].secondaryattacktime || now < GetEntPropFloat(client, Prop_Send, "m_flNextAttack"))
		return MRES_Ignored;

	if (buttons & IN_ATTACK2)
	{
		if (now >= GetEntPropFloat(weapon, Prop_Send, "m_flNextSecondaryAttack")
			&& SDKCall(g_SDKCall_CanAttack, client))
		{
			int ref = player[client].weaponRef;
			SDKCall(g_SDKCall_SeondaryAttack, weapon);
			if (StillHolding(client, weapon, ref))
				player[client].secondaryattacktime = now + DEFAULT_ATTACK2_TIME;
		}
		return MRES_Ignored;
	}

	if (now >= player[client].switchendtime && now >= player[client].primaryattacktime
		&& now >= GetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack")
		&& GetEntProp(weapon, Prop_Send, "m_iClip1") > 0 && SDKCall(g_SDKCall_CanAttack, client))
	{
		int ref = player[client].weaponRef;
		SDKCall(g_SDKCall_PrimaryAttack, weapon);
		if (!StillHolding(client, weapon, ref))
			return MRES_Ignored;

		// PrimaryAttack (and WeaponHandling) may schedule the remaining burst.
		// Clear it before a reload, drop or hand-off can bypass the next frame.
		ClearBurst(weapon);
		if (!GetEntProp(weapon, Prop_Send, "m_bInReload"))
		{
			player[client].primaryattacktime = now + cvar.cycletime;
			SetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack", player[client].primaryattacktime);
		}
	}
	return MRES_Ignored;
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
	if (g_Offset_BrustAttackTime <= 0)
		SetFailState("Missing ScarBrustTime offset");
	delete hGameData;
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (!IsValidEntityIndex(entity))
		return;

	if (strcmp(classname, "weapon_rifle_desert") == 0)
	{
		HookScar(entity);
	}
}

// The viewmodel sequence can be missing during a quick switch. Wait through
// known short cooldowns without advancing the game's or another plugin's clocks.
float ReloadDeadline(int client, int weapon, float now)
{
	float ready = player[client].switchendtime;
	float next = GetEntPropFloat(client, Prop_Send, "m_flNextAttack");
	if (next > ready) ready = next;
	next = GetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack");
	if (next > ready) ready = next;
	next = GetEntPropFloat(weapon, Prop_Send, "m_flNextSecondaryAttack");
	if (next > ready) ready = next;

	float until = ready + 0.1;
	if (until < now + RELOAD_RETRY_TIME)
		return now + RELOAD_RETRY_TIME;
	return until < now + MAX_RELOAD_RETRY ? until : now + MAX_RELOAD_RETRY;
}

// Keep R on the original command. Retry a tap across a short fire/deploy
// cooldown without guessing capacity, reserve ammo or the reload duration.
public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	player[client].syntheticReload = false;
	if (!IsSurvivor(client) || !player[client].fullautomode)
		return Plugin_Continue;

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (!TrackScar(client, active))
		return Plugin_Continue;

	if ((weapon > 0 && weapon != active) || IsUsingMinigun(client))
	{
		player[client].retryUntil = 0.0;
		return Plugin_Continue;
	}

	ObserveReload(client, active);
	int original = buttons;
	if (player[client].needrelease || player[client].reloading)
	{
		buttons &= ~IN_ATTACK;
		player[client].needrelease = false;
	}

	if (!player[client].reloading)
	{
		int clip = GetEntProp(active, Prop_Send, "m_iClip1");
		float now = GetGameTime();
		if (buttons & IN_RELOAD)
		{
			player[client].requestClip = clip;
			player[client].heldAttack = (original & IN_ATTACK) != 0;
			player[client].retryUntil = ReloadDeadline(client, active, now);
		}
		else if (player[client].retryUntil > 0.0)
		{
			// A fresh shot can cancel a refused request. Holding the same trigger
			// through the last shot's cooldown must not eat a one-command R.
			if (now >= player[client].retryUntil || clip != player[client].requestClip
				|| (buttons & IN_ATTACK2) || ((buttons & IN_ATTACK) && !player[client].heldAttack))
				player[client].retryUntil = 0.0;
			if (!(original & IN_ATTACK))
				player[client].heldAttack = false;
		}

		// Leave empty-clip auto reload to the game, even with infinite reserve.
		if (player[client].retryUntil > now)
		{
			player[client].syntheticReload = !(buttons & IN_RELOAD);
			buttons |= IN_RELOAD;
			buttons &= ~IN_ATTACK;
		}
	}
	return buttons != original ? Plugin_Changed : Plugin_Continue;
}

public void OnPlayerRunCmdPost(int client, int buttons)
{
	if (!IsSurvivor(client))
		return;

	// Do not interpret a retried R as a physical mode switch.
	if (player[client].syntheticReload)
		buttons &= ~IN_RELOAD;
	if (!cvar.iButtons || (buttons & cvar.iButtons) != cvar.iButtons)
	{
		player[client].inzoom = false;
		return;
	}

	if (player[client].inzoom || IsUsingMinigun(client))
		return;

	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (!TrackScar(client, weapon) || IsPlayerPinned(client) || IsGettingUp(client))
		return;

	float now = GetGameTime();
	ObserveReload(client, weapon);
	if (!player[client].reloading && player[client].switchendtime > now)
		return;

	player[client].inzoom = true;
	player[client].fullautomode = !player[client].fullautomode;
	player[client].retryUntil = 0.0;
	player[client].needrelease = false;
	UpdatePrediction(client);

	if (!player[client].reloading && player[client].fullautomode)
	{
		ClearBurst(weapon);
		player[client].needrelease = true;
		player[client].switchendtime = now + 0.2 / GetWeaponPlaybackRate(weapon);
	}

	PlaySoundAroundClient(client, ZOOM_Sound);
	if (cvar.bNotify)
		PrintHintText(client, player[client].fullautomode ? "当前模式：全自动" : "当前模式：三连发");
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

	return player[client].fullautomode && GetEntPropEnt(active_weapon, Prop_Send, "m_hOwnerEntity") == client
		&& !GetEntProp(active_weapon, Prop_Send, "m_bInReload");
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

	int weapon = EntRefToEntIndex(player[client].weaponRef);
	if (weapon > 0 && GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") == client
		&& GetEntProp(weapon, Prop_Send, "m_bInReload"))
		return GetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack");
	return 0.0;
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

	if (!IsSurvivor(client) || !player[client].fullautomode
		|| GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") != weapon
		|| EntRefToEntIndex(player[client].weaponRef) != weapon
		|| GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") != client
		|| GetEntProp(weapon, Prop_Send, "m_bInReload"))
		return;

	if (g_fScarDefaultCycleTime > 0.0 && cvar.cycletime > 0.0)
		speedmodifier *= g_fScarDefaultCycleTime / cvar.cycletime;
}
#endif
