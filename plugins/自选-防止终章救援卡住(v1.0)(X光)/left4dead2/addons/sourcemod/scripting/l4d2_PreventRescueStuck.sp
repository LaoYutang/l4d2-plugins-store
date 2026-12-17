/*
 *	v1.0
 *	1:构思原理救援开关打开后开始计时,计时中途如果出现坦克击杀后计时重置,达到设置时间没有坦克就强制跳阶段.
 *	2:根据需求手动输入指令开关插件功能和强制进入下一个救援阶段功能.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <left4dhooks>

#define PLUGIN_VERSION "1.0"

ConVar g_cStageSwitch, g_cPanicTimeout;

bool g_bStageSwitch;

float g_fPanicTimeout;

int g_iStageTankCount;

Handle g_hStageTimer;

public Plugin myinfo =
{
	name = "l4d2_PreventRescueStuck",
	author = "X光",
	description = "防止救援阶段卡住",
	version = PLUGIN_VERSION,
	url = "QQ群59046067"
};

public void OnPluginStart()
{
	CreateConVar("l4d2_prevent_rescue_stuck_version", PLUGIN_VERSION, "Plugin Version", FCVAR_DONTRECORD|FCVAR_NOTIFY);

	g_cStageSwitch = CreateConVar("l4d2_prevent_rescue_stuck_stage_switch", "1", "插件开关(0=关闭, 1=开启).", FCVAR_NOTIFY);
	g_cPanicTimeout = CreateConVar("l4d2_prevent_rescue_stuck_panicstage_timeout", "180.0", "救援开始后达到多少秒坦克都没有产生就强制跳阶段.", FCVAR_NOTIFY);
	g_cStageSwitch.AddChangeHook(convar_changed);
	g_cPanicTimeout.AddChangeHook(convar_changed);

	HookEvent("round_end", Event_RoundEnd);
	HookEvent("tank_killed", Event_TankKilled);
	HookEntityOutput("trigger_finale", "FinaleStart", OnFinaleStart);

	RegAdminCmd("sm_kgkg", CmdStageSwitch, ADMFLAG_ROOT, "插件开关.");
	RegAdminCmd("sm_xyjd", CmdNextStage, ADMFLAG_ROOT, "强制进入下一个救援阶段.");

	//AutoExecConfig(true, "l4d2_PreventRescueStuck");
}

void convar_changed(ConVar convar, const char[] oldValue, const char[] newValue)
{
	get_cvars();
}

void get_cvars()
{
	g_bStageSwitch = g_cStageSwitch.BoolValue;
	g_fPanicTimeout = g_cPanicTimeout.FloatValue;
}

public void OnConfigsExecuted()
{
	get_cvars();
}

Action CmdStageSwitch(int client, int args)
{
	g_cStageSwitch.BoolValue = !g_bStageSwitch;
	PrintToChat(client, "\x04[提示]\x05防止救援阶段卡住已\x03%s\x05.", g_bStageSwitch ? "开启" : "关闭");
	return Plugin_Handled;
}

Action CmdNextStage(int client, int args)
{
	int StageMode = L4D2_GetCurrentFinaleStage();

	if (!g_bStageSwitch)
		PrintToChat(client, "\x04[提示]\x05防止救援阶段卡住功能未开启.");
	else if (StageMode == 6)
		PrintToChat(client, "\x04[提示]\x05当前已是最后一个救援阶段.");
	else if (StageMode == 18)
		PrintToChat(client, "\x04[提示]\x05当前未在救援阶段进行中.");
	else
	{
		L4D2_ForceNextStage();
		PrintToChat(client, "\x04[提示]\x05强制进入下一个救援阶段.");
	}
	return Plugin_Handled;
}

bool IsValidTankStage()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && GetEntProp(i, Prop_Send, "m_zombieClass") == 8 && IsFakeClient(i) && IsPlayerAlive(i))
			return true;
	}
	return false;
}

int GetAnyRandomSurvivor()
{
	int client;
	ArrayList aClients = new ArrayList();

	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && IsPlayerAlive(i))
			aClients.Push(i);
	}

	if (aClients.Length > 0)
	{
		SetRandomSeed(GetGameTickCount());
		client = aClients.Get(GetRandomInt(0, aClients.Length - 1));
	}
	delete aClients;

	return client;
}

void SpawnTank()
{
	float spawnpos[3];
	int client = GetAnyRandomSurvivor();

	if (!IsValidTankStage() && L4D2_GetCurrentFinaleStage() != 5 && client > 0 && L4D_GetRandomPZSpawnPosition(client, 8, 10, spawnpos))
		L4D2_SpawnTank(spawnpos, NULL_VECTOR);

	g_iStageTankCount++;
}

public void OnMapEnd()
{
	g_iStageTankCount = 0;
	delete g_hStageTimer;
}

void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	OnMapEnd();
}

void Event_TankKilled(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	int StageMode = L4D2_GetCurrentFinaleStage();

	if (StageMode == 6 || StageMode > 10 || client <= 0 || !IsClientInGame(client) || !IsFakeClient(client))
		return;

	if (g_iStageTankCount >= 2)
		L4D2_ForceNextStage();

	if (StageMode > 6)
		StageInspect();
}

void OnFinaleStart(const char[] output, int caller, int activator, float delay)
{
	StageInspect();
}

void StageInspect()
{
	delete g_hStageTimer;
	g_hStageTimer = CreateTimer(g_fPanicTimeout, StageInspectTimer, _, TIMER_REPEAT);
}

Action StageInspectTimer(Handle timer)
{
	int StageMode = L4D2_GetCurrentFinaleStage();

	if (!g_bStageSwitch || StageMode == 6 || StageMode > 10)
		return Plugin_Continue;

	if (StageMode < 6 && g_iStageTankCount < 2)
	{
		SpawnTank();
		return Plugin_Continue;
	}

	if (!IsValidTankStage())
		L4D2_ForceNextStage();

	return Plugin_Continue;
}