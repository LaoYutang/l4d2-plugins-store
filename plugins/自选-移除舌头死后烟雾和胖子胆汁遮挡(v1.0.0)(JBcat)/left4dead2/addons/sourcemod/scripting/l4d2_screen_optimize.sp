#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <dhooks>
#include <left4dhooks>

#define PLUGIN_NAME		   "l4d2_screen_optimize"
#define PLUGIN_VERSION	   "1.0.0"
#define PLUGIN_AUTHOR	   "JBcat"
#define PLUGIN_DESCRIPTION "移除舌头死后烟雾、胖子糊脸胆汁"
#define PLUGIN_LINK		   "https://space.bilibili.com/13824918"

#define GAMEDATA		   PLUGIN_NAME
#define GAMEDATA_VERSION   1

#define IT_SCREEN_CUTOFF   17.0

bool
	g_bVomitEnabled;

ConVar
	g_hCvar_SmokeEnable,
	g_hCvar_VomitEnable;

DynamicDetour
	g_hVecAngles,
	g_hVecStart;

methodmap GameDataWrapper < GameData
{

public 	GameDataWrapper(const char[] file)
	{
		GameData gd = new GameData(file);
		if (!gd) SetFailState("[GameData] Missing gamedata of file \"%s\".", file);
		return view_as<GameDataWrapper>(gd);
	}

public 	DynamicDetour CreateDetourOrFail(const char[] name, bool bNow = true, DHookCallback preHook = INVALID_FUNCTION, DHookCallback postHook = INVALID_FUNCTION)
	{
		DynamicDetour hSetup = DynamicDetour.FromConf(this, name);

		if (!hSetup)
			SetFailState("[Detour] Missing detour setup section \"%s\".", name);

		if (bNow)
		{
			if (preHook != INVALID_FUNCTION && !hSetup.Enable(Hook_Pre, preHook))
				SetFailState("[Detour] Failed to pre-detour of section \"%s\".", name);

			if (postHook != INVALID_FUNCTION && !hSetup.Enable(Hook_Post, postHook))
				SetFailState("[Detour] Failed to post-detour of section \"%s\".", name);
		}

		return hSetup;
	}
}

public Plugin myinfo =
{
	name		= PLUGIN_NAME,
	version		= PLUGIN_VERSION,
	author		= PLUGIN_AUTHOR,
	description = PLUGIN_DESCRIPTION,
	url			= PLUGIN_LINK,
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	if (GetEngineVersion() != Engine_Left4Dead2)
	{
		strcopy(error, err_max, "仅支持三块五喵~");
		return APLRes_SilentFailure;
	}

	return APLRes_Success;
}

public void OnPluginStart()
{
	g_hCvar_SmokeEnable = CreateConVar(PLUGIN_NAME... "_smoke_enable", "1", "移除舌头死后烟雾\n(0=禁用, 1=启用)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_hCvar_VomitEnable = CreateConVar(PLUGIN_NAME... "_vomit_enable", "1", "移除胖子糊脸胆汁\n(0=禁用, 1=启用)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_hCvar_VomitEnable.AddChangeHook(ConVarChanged_VomitEnable);
	InitGameData();
	UpdateVomitHook();
	// AutoExecConfig(true, PLUGIN_NAME);
}

public void OnPluginEnd()
{
	delete g_hVecAngles;
	delete g_hVecStart;
}

public void OnConfigsExecuted()
{
	UpdateVomitHook();
}

public void ConVarChanged_VomitEnable(ConVar convar, const char[] oldValue, const char[] newValue)
{
	UpdateVomitHook();
}

void UpdateVomitHook()
{
	bool bEnable = g_hCvar_VomitEnable.BoolValue;

	if (g_bVomitEnabled == false && bEnable == true)
	{
		HookEvent("bot_player_replace", Event_PlayerReplace);
		g_bVomitEnabled = true;
	}

	else if (g_bVomitEnabled == true && bEnable == false)
	{
		UnhookEvent("bot_player_replace", Event_PlayerReplace);
		g_bVomitEnabled = false;
	}
}

void InitGameData()
{
	CheckGameDataFile();

	GameDataWrapper hGameData = new GameDataWrapper(GAMEDATA);

	g_hVecAngles			  = hGameData.CreateDetourOrFail("DispatchParticleEffect_VecAngles", false);
	g_hVecStart				  = hGameData.CreateDetourOrFail("DispatchParticleEffect_VecStartAngles", false);

	delete hGameData;

	g_hVecAngles.AddParam(HookParamType_CharPtr);
	g_hVecStart.AddParam(HookParamType_CharPtr);

	if (!g_hVecAngles.Enable(Hook_Pre, Hook_VecAngles_Pre) || !g_hVecStart.Enable(Hook_Pre, Hook_VecStartAngles_Pre))
	{
		SetFailState("DispatchParticleEffect 挂钩失败");
	}
}

public MRESReturn Hook_VecAngles_Pre(DHookParam hParams)
{
	if (!g_hCvar_SmokeEnable.BoolValue)
	{
		return MRES_Ignored;
	}

	char name[64];
	DHookGetParamString(hParams, 1, name, sizeof(name));
	if (StrEqual(name, "smoker_smokecloud"))
	{
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

public MRESReturn Hook_VecStartAngles_Pre(DHookParam hParams)
{
	if (!g_hCvar_SmokeEnable.BoolValue)
	{
		return MRES_Ignored;
	}

	char name[64];
	DHookGetParamString(hParams, 1, name, sizeof(name));
	if (StrEqual(name, "smoker_smokecloud_camera"))
	{
		return MRES_Supercede;
	}
	return MRES_Ignored;
}

public void L4D_OnVomitedUpon_Post(int victim, int attacker, bool boomerExplosion)
{
	if (g_bVomitEnabled)
	{
		HideVomitScreen(victim);
	}
}

public void L4D2_OnHitByVomitJar_Post(int victim, int attacker)
{
	if (g_bVomitEnabled)
	{
		HideVomitScreen(victim);
	}
}

public void Event_PlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
	if (g_bVomitEnabled)
	{
		int client = GetClientOfUserId(event.GetInt("player"));
		if (client && IsClientInGame(client) && IsFakeClient(client) == false)
		{
			HideVomitScreen(client);
		}
	}
}

void HideVomitScreen(int client)
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
		return;

	float now		= GetGameTime();

	float timestamp = GetEntPropFloat(client, Prop_Send, "m_itTimer", 1);
	if (timestamp <= now)
		return;

	float duration = GetEntPropFloat(client, Prop_Send, "m_itTimer", 0);

	float elapsed  = now - timestamp + duration;
	if (elapsed >= IT_SCREEN_CUTOFF)
		return;

	float remaining = timestamp - now;
	SetEntPropFloat(client, Prop_Send, "m_itTimer", remaining + IT_SCREEN_CUTOFF + 1.0, 0);
	SetEntPropFloat(client, Prop_Send, "m_itTimer", now + remaining, 1);
}

void CheckGameDataFile()
{
	char sPath[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, sPath, sizeof(sPath), "gamedata/%s.txt", GAMEDATA);

	bool bNeedUpdate = false;
	if (FileExists(sPath))
	{
		File hFile = OpenFile(sPath, "r");
		if (hFile)
		{
			char buffer[64];
			if (hFile.ReadLine(buffer, sizeof(buffer)))
			{
				TrimString(buffer);
				char expected[64];
				FormatEx(expected, sizeof(expected), "//%d", GAMEDATA_VERSION);
				if (!StrEqual(buffer, expected, false))
					bNeedUpdate = true;
			}
			else
			{
				bNeedUpdate = true;
			}
			delete hFile;
		}
		else
		{
			bNeedUpdate = true;
		}
	}
	else
	{
		bNeedUpdate = true;
	}

	if (!bNeedUpdate)
		return;

	File hFile = OpenFile(sPath, "w");
	if (!hFile)
	{
		LogError("无法创建 gamedata 文件: %s", sPath);
		return;
	}

	hFile.WriteLine("//%d", GAMEDATA_VERSION);
	hFile.WriteLine("\"Games\"");
	hFile.WriteLine("{");
	hFile.WriteLine("	\"left4dead2\"");
	hFile.WriteLine("	{");
	hFile.WriteLine("		\"Functions\"");
	hFile.WriteLine("		{");
	hFile.WriteLine("			\"DispatchParticleEffect_VecAngles\"");
	hFile.WriteLine("			{");
	hFile.WriteLine("				\"signature\"	\"DispatchParticleEffect_VecAngles\"");
	hFile.WriteLine("				\"callconv\"	\"cdecl\"");
	hFile.WriteLine("				\"return\"	\"void\"");
	hFile.WriteLine("				\"this\"		\"ignore\"");
	hFile.WriteLine("			}");
	hFile.WriteLine("");
	hFile.WriteLine("			\"DispatchParticleEffect_VecStartAngles\"");
	hFile.WriteLine("			{");
	hFile.WriteLine("				\"signature\"	\"DispatchParticleEffect_VecStartAngles\"");
	hFile.WriteLine("				\"callconv\"	\"cdecl\"");
	hFile.WriteLine("				\"return\"	\"void\"");
	hFile.WriteLine("				\"this\"		\"ignore\"");
	hFile.WriteLine("			}");
	hFile.WriteLine("		}");
	hFile.WriteLine("");
	hFile.WriteLine("		\"Signatures\"");
	hFile.WriteLine("		{");
	hFile.WriteLine("			\"DispatchParticleEffect_VecAngles\"");
	hFile.WriteLine("			{");
	hFile.WriteLine("				\"library\"	\"server\"");
	hFile.WriteLine("				\"linux\"		\"\\x55\\x89\\xE5\\x53\\x83\\xEC\\x44\\x8B\\x45\\x08\\x8B\\x5D\\x28\\x89\\x04\\x24\\xE8\\x2A\\x2A\\x2A\\x2A\\x8B\\x55\\x2C\\x0F\\xB6\\xDB\\x8B\\x4D\\x10\\x89\\x5C\\x24\\x2C\\x8B\\x5D\\x0C\"");
	hFile.WriteLine("				\"windows\"	\"\\x55\\x8B\\xEC\\x8B\\x45\\x08\\x56\\x57\\x50\\xE8\\x2A\\x2A\\x2A\\x2A\\x8B\\x4D\\x2C\\x8B\\x55\\x28\\x8B\\x75\\x10\\x8B\\x7D\\x14\\x83\\xC4\\x04\\x51\\x8B\\x4D\\x24\\x52\\x8B\\x55\\x18\\x51\\x83\\xEC\\x0C\\x8B\\xCC\\x89\\x11\\x8B\\x55\\x1C\"");
	hFile.WriteLine("			}");
	hFile.WriteLine("");
	hFile.WriteLine("			\"DispatchParticleEffect_VecStartAngles\"");
	hFile.WriteLine("			{");
	hFile.WriteLine("				\"library\"	\"server\"");
	hFile.WriteLine("				\"linux\"		\"\\x55\\x89\\xE5\\x57\\x56\\x53\\x83\\xEC\\x1C\\x8B\\x45\\x08\\x8B\\x5D\\x34\\x8B\\x75\\x30\\x8B\\x7D\\x38\\x89\\x04\\x24\\xE8\\x2A\\x2A\\x2A\\x2A\\x0F\\xB6\\xDB\\x89\\x5D\\x34\\x89\\x7D\\x38\\x89\\x75\\x30\"");
	hFile.WriteLine("				\"windows\"	\"\\x55\\x8B\\xEC\\x8B\\x45\\x08\\x50\\xE8\\x2A\\x2A\\x2A\\x2A\\x8B\\x4D\\x38\\x8B\\x55\\x34\\x83\\xC4\\x04\\x51\\x8B\\x4D\\x30\\x52\\x8B\\x55\\x24\\x51\\x83\\xEC\\x0C\\x8B\\xCC\\x89\\x11\\x8B\\x55\\x28\\x89\\x51\\x04\\x8B\\x55\\x2C\"");
	hFile.WriteLine("			}");
	hFile.WriteLine("		}");
	hFile.WriteLine("	}");
	hFile.WriteLine("}");
	delete hFile;

	PrintToServer("已生成 gamedata 文件: %s", sPath);
}
