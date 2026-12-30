#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <left4dhooks>

#define CVAR_FLAGS FCVAR_NOTIFY
#define PLUGIN_VERSION "2.3.1"

public Plugin myinfo = {
	name = "Tank Anti-Stuck",
	author = "Dragokas, X光, laoyutang",
	description = "Teleport tank if he was stuck within collision and can't move",
	version = PLUGIN_VERSION,
	url = "https://github.com/dragokas"
}

/*
	ChangeLog:

	2.3.1 (30-December-2026) - laoyutang
	 修复坦克死亡、失控或交接后旧定时器误传送玩家的问题，分开记录每只坦克的跑图检测次数。

	2.3 (06-December-2023)
	 插件作者只维护到2.2版本,2.3版本全新修改.
	 1. 坦克卡住传送为设置目标附近视野盲区有效位置,惩罚传送为最前方超过设置值距离附近.
	 2. 新增目标选择最前方的幸存者.
	 3. 精简代码,增加插件指令开关功能.

	2.2 (03-Sep-2019)
	 - Returned to the previous stuck detection method (radius position-based)
	 with removing false positives when tank finishes off incapped player nearby or attacking in place.
	 - Some code optimizations, comments, removed some unused.
	 - "On ladder" logic is changed.

	2.1 (09-Aug-2019)
	 - Prevent rush punishment when tank count is 1 elapsed
	 - Tank is react faster when he is blocked on the ladder

	2.0 (05-May-2019)
	 - Collision with another clients (include other tanks) is now not considered as stuck.
	 - Fixed case when TR_DidHit() could return wrong result due to extracting info from global trace.
	 - Added "l4d_TankAntiStuck_dest_object" ConVar to control the destination,
	 where you want to teleport tank to:
	 (0 - next to current tank, 1 - next to another tank, 2 - next to player). By default: 1 (previously, it was: 2).

	 - Added new violations (punishment is teleporting tank directly to player):
	 1. Punish the player who doesn't move (tank stucker / inactive player)
	 2. Punish the player who rush too far from the nearest tank (and thus, from the team, including team rush).

	 Punishments are enabled by default. To disable, use below ConVars:
	 - l4d_TankAntiStuck_idler_punish
	 - l4d_TankAntiStuck_rusher_punish

	 For detail adjustments, see more new ConVars in the thread.

	 - Code optimization
	 - Tank angry detection is improved
	 - Tank stuck detection is improved to avoid false positives

	1.3
	 - Added some missing ConVar hooks.

	1.2 (05-Mar-2019)
	 - Added all user's ConVars.
	 - Added late loading code.
	 - Included anti-losing tank control ConVar (thanks to cravenge)

	1.1 (01-Mar-2019)
	 - Added more reliable logic

	1.0 (05-Jan-2019)
	 - Initial release

==========================================================================================

	Credits:

*	Peace-Maker - for some examples on TraceHull filter.

*	stinkyfax - for examples of teleporting in direction math.

*	cravenge - for some ConVar, possibly, preventing tank from losing control when getting stuck.

* 	midnight9, PatriotGames - who tried to help me with another ConVars against losing tank control.

==========================================================================================

	Related topics:
	https://forums.alliedmods.net/showthread.php?t=313696
	https://forums.alliedmods.net/showthread.php?p=2133193
	https://forums.alliedmods.net/showthread.php?t=101998

*/

#define DEBUG 0

ConVar
	g_cEnabled,
	g_cNonAngryTime,
	g_cTankDistanceMax,
	g_cStuckInterval,
	g_cNonStuckRadius,
	g_cAllIntellect,
	g_cApplyConVar,
	g_cStuckFailsafe,
	g_cTankClawRangeDown,
	g_cTankClawRange,
	g_cDestObject,
	g_cMinTransmit,
	g_cMaxTransmit,
	g_cRusherPunish,
	g_cRusherDist,
	g_cRusherCheckTimes,
	g_cRusherCheckInterv,
	g_cRusherMinPlayers,
	g_cRusherEnable;

float g_fPos[MAXPLAYERS+1][3];
float g_fMaxNonAngryDist, g_fNonAngryTime, g_fMinTransmit, g_fMaxTransmit, g_fTankClawRange;

bool g_bEnabled, g_bMapStarted;
bool g_bAngry[MAXPLAYERS+1];

int g_iPunish = 1;
int g_iStuckTimes[MAXPLAYERS+1], g_iRushTimes[MAXPLAYERS+1][MAXPLAYERS+1];

enum struct TankTrace {
	int serial;
	int generation; // 检测愤怒改为检测位置时换句柄，但仍是同一代
	DataPack pending;
	Handle check; // 先检测愤怒，进入战斗后改为检测位置
	Handle timeout;
	Handle rusher;
}
TankTrace g_Trace[MAXPLAYERS+1];

public void OnPluginStart() {
	CreateConVar("l4d_tank_anti_stuck_version", PLUGIN_VERSION, "Plugin Version", FCVAR_DONTRECORD);

	g_cEnabled = CreateConVar("l4d_TankAntiStuck_enable",							"1",		"是否开启插件(0=关闭, 1=开启).", CVAR_FLAGS);
	g_cNonAngryTime = CreateConVar("l4d_TankAntiStuck_non_angry_time",				"30.0",		"如果在指定的多少秒坦克出现但没有行动(响起BGM)则自动传送坦克(0=禁用).", CVAR_FLAGS);
	g_cTankDistanceMax = CreateConVar("l4d_TankAntiStuck_tank_distance_max",		"2000.0",	"坦克与最近的幸存者允许的最远距离(BGM响起时),如果超过这个距离则传送坦克(0=禁用).", CVAR_FLAGS);
	g_cStuckInterval = CreateConVar("l4d_TankAntiStuck_check_interval",				"10.0",		"多少秒检测一次坦克是否被卡住.", CVAR_FLAGS);
	g_cNonStuckRadius = CreateConVar("l4d_TankAntiStuck_non_stuck_radius",			"50.0",		"在指定秒内未移动时,坦克被判定为未卡住的最大半径.", CVAR_FLAGS);
	g_cDestObject = CreateConVar("l4d_TankAntiStuck_dest_object",					"3",		"坦克传送到什么物体旁边(0=当前坦克附近, 1=别的坦克附近, 2=随机幸存者附近, 3=最前方幸存者附近).", CVAR_FLAGS);
	g_cMinTransmit = CreateConVar("l4d_TankAntiStuck_min_transmit",					"300.0",	"坦克防卡传送距离目标以及所有幸存者最近距离.", CVAR_FLAGS);
	g_cMaxTransmit = CreateConVar("l4d_TankAntiStuck_max_transmit",					"1000.0",	"坦克防卡传送距离目标最远距离(找不到有效位置自动扩大范围).", CVAR_FLAGS);
	g_cAllIntellect = CreateConVar("l4d_TankAntiStuck_all_intellect",				"1",		"防卡死应用的目标(0=只有BOT, 1=玩家和BOT).", CVAR_FLAGS);
	g_cApplyConVar = CreateConVar("l4d_TankAntiStuck_apply_convar",					"1",		"防止坦克因为卡住而自杀(0=关闭, 1=开启).", CVAR_FLAGS);
	g_cRusherPunish = CreateConVar("l4d_TankAntiStuck_rusher_punish",				"1",		"是否惩罚(把坦克传送到他附近)跑图(出了坦克不打,一个人跑)的玩家(0=关闭, 1=开启).", CVAR_FLAGS);
	g_cRusherDist = CreateConVar("l4d_TankAntiStuck_rusher_dist",					"2000.0",	"离坦克这么远被认为是在跑图.", CVAR_FLAGS);
	g_cRusherCheckTimes = CreateConVar("l4d_TankAntiStuck_rusher_check_times",		"1",		"检测多少次玩家如果在跑图,下一次达到设置检测时间后就执行惩罚传送.", CVAR_FLAGS);
	g_cRusherCheckInterv = CreateConVar("l4d_TankAntiStuck_rusher_check_interval",	"5.0",		"多少秒检测一次玩家是否跑图.", CVAR_FLAGS);
	g_cRusherMinPlayers = CreateConVar("l4d_TankAntiStuck_rusher_minplayers",		"2",		"至少要这么多玩家才考虑检查是否有人跑图.", CVAR_FLAGS);
	g_cRusherEnable = CreateConVar("l4d_TankAntiStuck_rusher_Enable",				"1",		"救援关是否检测跑图(0=关闭, 1=开启).", CVAR_FLAGS);

	g_cStuckFailsafe = FindConVar("tank_stuck_failsafe");
	g_cTankClawRange = FindConVar("claw_range");
	g_cTankClawRangeDown = FindConVar("claw_range_down");

	RegAdminCmd("sm_tkfk", Cmd_TankAntiStuck, ADMFLAG_ROOT, "插件开关指令");

	HookConVarChange(g_cAllIntellect,		ConVarChanged);
	HookConVarChange(g_cEnabled,			ConVarChanged);
	HookConVarChange(g_cTankDistanceMax,	ConVarChanged);
	HookConVarChange(g_cMinTransmit,		ConVarChanged);
	HookConVarChange(g_cMaxTransmit,		ConVarChanged);
	HookConVarChange(g_cNonAngryTime,		ConVarChanged);
	HookConVarChange(g_cRusherPunish,		ConVarChanged);
	HookConVarChange(g_cRusherEnable,		ConVarChanged);

	// 开关关闭期间也要观察回合边界，避免重开后沿用上一回合的状态。
	HookEvent("tank_spawn", Event_TankSpawn);
	HookEvent("player_spawn", Event_PlayerSpawn);
	HookEvent("player_death", Event_Retire, EventHookMode_Pre);
	HookEvent("tank_frustrated", Event_Retire, EventHookMode_Pre);
	HookEvent("player_team", Event_PlayerTeam, EventHookMode_Pre);
	HookEvent("player_bot_replace", Event_Replace, EventHookMode_Pre);
	HookEvent("bot_player_replace", Event_Replace, EventHookMode_Pre);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("finale_win", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("mission_lost", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("map_transition", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("finale_vehicle_leaving", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEntityOutput("trigger_finale", "FinaleStart", OnFinaleStart);

	AutoExecConfig(true, "l4d_tank_antistuck");
}

bool IsLiveTank(int client) {
	return client > 0 && client <= MaxClients && IsClientInGame(client) && IsPlayerAlive(client)
		&& GetClientTeam(client) == 3 && GetEntProp(client, Prop_Send, "m_zombieClass") == 8
		&& !GetEntProp(client, Prop_Send, "m_isGhost") && !GetEntProp(client, Prop_Send, "m_isIncapacitated");
}

bool CanTrace(int client) {
	return g_bEnabled && g_bMapStarted && IsLiveTank(client)
		&& (g_cAllIntellect.BoolValue || IsFakeClient(client));
}

public void OnConfigsExecuted() {
	GetCvars();
	if (g_cApplyConVar.BoolValue) {
		if (g_cStuckFailsafe != null)
			g_cStuckFailsafe.SetInt(0);
	}
	g_fTankClawRange = g_cTankClawRangeDown.FloatValue;

	if (g_cTankClawRange.FloatValue > g_fTankClawRange)
		g_fTankClawRange = g_cTankClawRange.FloatValue;

	g_fTankClawRange *= 2; // to be sure
	for (int client = 1; client <= MaxClients; client++) {
		if (g_bMapStarted && IsLiveTank(client))
			BeginTankTracing(client);
	}
}

public void ConVarChanged(ConVar convar, const char[] oldValue, const char[] newValue) {
	GetCvars();
	if (convar != g_cEnabled && convar != g_cAllIntellect && convar != g_cRusherPunish && convar != g_cRusherEnable)
		return;

	// 仅恢复已确认的坦克。掉控事件可能比队伍和职业属性的更新更早到达。
	for (int client = 1; client <= MaxClients; client++) {
		if (!g_bEnabled)
			g_Trace[client].pending = null;
		if (!g_Trace[client].serial)
			continue;
		if (!IsLiveTank(client) || GetClientSerial(client) != g_Trace[client].serial)
			StopTracing(client);
		else if (convar == g_cEnabled || convar == g_cAllIntellect)
			BeginTankTracing(client);
		else if (g_Trace[client].check != null)
			UpdateRusherTimer(client);
	}
}

void GetCvars() {
	g_bEnabled = g_cEnabled.BoolValue;
	g_fMaxNonAngryDist = g_cTankDistanceMax.FloatValue;
	g_fNonAngryTime = g_cNonAngryTime.FloatValue;
	g_fMinTransmit = g_cMinTransmit.FloatValue;
	g_fMaxTransmit = g_cMaxTransmit.FloatValue;
}

Action Cmd_TankAntiStuck(int client, int args) {
	g_cEnabled.BoolValue = !g_bEnabled;
	if (client == 0)
		ReplyToCommand(client, "[提示] 坦克传送功能已%s.", g_bEnabled ? "开启" : "关闭");
	else
		PrintToChat(client, "\x04[提示]\x05坦克传送功能已\x03%s\x05.", g_bEnabled ? "开启" : "关闭");

	return Plugin_Handled;
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast) {
	OnMapStart();
}

void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast) {
	OnMapEnd();
}

public void OnMapStart() {
	g_bMapStarted = true;
}

public void OnMapEnd() {
	g_iPunish = 1;
	g_bMapStarted = false;
	for (int client = 1; client <= MaxClients; client++)
		StopTracing(client);
}

public void OnClientDisconnect(int client) {
	RetireClient(client);
}

void OnFinaleStart(const char[] output, int caller, int activator, float delay) {
	if (!g_bMapStarted)
		return;
	int entity = FindEntityByClassname(-1, "trigger_finale");

	if (entity != -1)
		g_iPunish = GetEntProp(entity, Prop_Data, "m_type");
}

// 当前回调由 Plugin_Stop 结束。其他定时器立即释放，迟到回调不得操作新一代句柄。
void CancelTraceTimer(Handle &slot, Handle running) {
	if (slot == running)
		slot = null;
	else
		delete slot;
}

void StopTracing(int client, Handle running = null) {
	if (client <= 0 || client > MaxClients)
		return;

	g_Trace[client].pending = null; // DataPack 由已排队的帧回调释放
	g_Trace[client].serial = 0;
	g_Trace[client].generation++;
	CancelTraceTimer(g_Trace[client].check, running);
	CancelTraceTimer(g_Trace[client].timeout, running);
	CancelTraceTimer(g_Trace[client].rusher, running);
}

// 旧定时器即使遇到同一连接再次成为坦克，也只能结束自己。
bool CheckTrace(int client, Handle timer) {
	if (client <= 0 || client > MaxClients || timer == null)
		return false;
	if (timer != g_Trace[client].check && timer != g_Trace[client].timeout && timer != g_Trace[client].rusher)
		return false;
	if (CanTrace(client) && GetClientSerial(client) == g_Trace[client].serial)
		return true;

	StopTracing(client, timer);
	return false;
}

void RetireClient(int client) {
	if (client <= 0 || client > MaxClients)
		return;
	StopTracing(client);
	for (int tank = 1; tank <= MaxClients; tank++)
		g_iRushTimes[tank][client] = 0;
}

void Event_Retire(Event event, const char[] name, bool dontBroadcast) {
	RetireClient(GetClientOfUserId(event.GetInt("userid")));
}

void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast) {
	if (event.GetInt("team") != 3)
		RetireClient(GetClientOfUserId(event.GetInt("userid")));
}

public void L4D_OnEnterGhostState(int client) {
	StopTracing(client);
}

public void L4D_OnMaterializeFromGhost(int client) {
	ObserveSpawn(client, false);
}

void Event_TankSpawn(Event event, const char[] name, bool dontBroadcast) {
	ObserveSpawn(GetClientOfUserId(event.GetInt("userid")), true);
}

void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast) {
	ObserveSpawn(GetClientOfUserId(event.GetInt("userid")), false);
}

void ObserveSpawn(int client, bool tankSpawn) {
	if (!g_bMapStarted || client <= 0 || client > MaxClients || g_Trace[client].pending != null)
		return;
	if (IsLiveTank(client)) {
		BeginTankTracing(client);
		return;
	}
	// player_spawn 可能早于接管方的队伍更新，不撤销尚待确认的交接。
	if (g_Trace[client].serial)
		StopTracing(client);
	if (tankSpawn)
		QueueTankCheck(client);
}

// ReplaceTank 在引擎完成交接前触发。BOT 接管还会走两个方向相反的 replace 事件。
public void L4D_OnReplaceTank(int tank, int newtank) {
	if (tank == newtank)
		return;
	StopTracing(tank);
	QueueTankCheck(newtank);
}

void Event_Replace(Event event, const char[] name, bool dontBroadcast) {
	int player = GetClientOfUserId(event.GetInt("player"));
	int bot = GetClientOfUserId(event.GetInt("bot"));
	bool toBot = StrEqual(name, "player_bot_replace");
	int previous = toBot ? player : bot;
	int next = toBot ? bot : player;
	if (previous == next)
		return;

	// 反向接管后，迟到的旧通知和下一次交接可能同名。若只有交出方仍是活坦克，
	// 等接收方真的成为坦克再撤销原追踪，不能仅凭两个仍有效的 UserID 判断。
	if (IsLiveTank(previous) && g_Trace[previous].check != null && !IsLiveTank(next)) {
		QueueTankCheck(next, previous);
		return;
	}
	StopTracing(previous);
	QueueTankCheck(next);
}

// 同一连接一帧内可能连续转交。只接受最后仍有效的请求，死亡、失控和轮末均能撤销。
void QueueTankCheck(int client, int previous = 0) {
	if (!g_bEnabled || !g_bMapStarted || client <= 0 || client > MaxClients || !IsClientConnected(client)
		|| g_Trace[client].check != null || (!previous && g_Trace[client].pending != null))
		return;

	DataPack request = new DataPack();
	request.WriteCell(GetClientSerial(client));
	request.WriteCell(previous);
	request.WriteCell(g_Trace[previous].generation);
	g_Trace[client].pending = request;
	RequestFrame(Frame_CheckTank, request);
}

void Frame_CheckTank(DataPack request) {
	request.Reset();
	int client = GetClientFromSerial(request.ReadCell());
	int previous = request.ReadCell();
	int generation = request.ReadCell();
	bool current = client > 0 && g_Trace[client].pending == request;
	delete request;
	if (!current)
		return;
	g_Trace[client].pending = null;
	if (!g_bMapStarted || !IsLiveTank(client))
		return;
	if (previous && generation == g_Trace[previous].generation)
		StopTracing(previous);
	BeginTankTracing(client);
}

void BeginTankTracing(int client) {
	int serial = GetClientSerial(client);
	bool enabled = CanTrace(client);
	if (enabled && g_Trace[client].check != null && g_Trace[client].serial == serial)
		return; // 同一次出生可收到 tank_spawn、player_spawn 和接管通知

	StopTracing(client);
	g_Trace[client].serial = serial;
	if (!enabled)
		return;

	g_iStuckTimes[client] = 0;
	g_bAngry[client] = false;
	GetClientAbsOrigin(client, g_fPos[client]);

	g_Trace[client].check = CreateTimer(2.0, Timer_CheckAngry, client, TIMER_REPEAT|TIMER_FLAG_NO_MAPCHANGE);
	if (g_fNonAngryTime != 0.0)
		g_Trace[client].timeout = CreateTimer(g_fNonAngryTime, Timer_CheckAngryTimeout, client, TIMER_FLAG_NO_MAPCHANGE);
	UpdateRusherTimer(client);
	#if (DEBUG)
		PrintToChatAll("%N (id: %i) 出现了.", client, client);
	#endif
}

void UpdateRusherTimer(int client) {
	if (g_iPunish != 1 || !g_cRusherPunish.BoolValue || (!g_cRusherEnable.BoolValue && IsFinalMap())) {
		delete g_Trace[client].rusher;
		return;
	}
	if (g_Trace[client].rusher != null)
		return;
	for (int i = 1; i <= MaxClients; i++)
		g_iRushTimes[client][i] = 0;
	g_Trace[client].rusher = CreateTimer(g_cRusherCheckInterv.FloatValue, Timer_CheckRusher, client, TIMER_REPEAT|TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_CheckRusher(Handle timer, int tank) {
	if (!CheckTrace(tank, timer))
		return Plugin_Stop;
	if (g_iPunish != 1) {
		g_Trace[tank].rusher = null;
		return Plugin_Stop;
	}
	if (GetEntProp(tank, Prop_Data, "m_iMaxHealth") == GetEntProp(tank, Prop_Data, "m_iHealth"))
		return Plugin_Continue;

	int target = GetAheadSurvivor();
	if (target <= 0 || GetSurvivorCountAlive() < g_cRusherMinPlayers.IntValue)
		return Plugin_Continue;

	float pos[3], postank[3];
	GetClientAbsOrigin(target, pos);
	GetClientAbsOrigin(tank, postank);
	if (GetVectorDistance(pos, postank) <= g_cRusherDist.FloatValue)
		g_iRushTimes[tank][target] = 0;
	else if (g_iRushTimes[tank][target] < g_cRusherCheckTimes.IntValue)
		g_iRushTimes[tank][target]++;
	else {
		pos[0] -= 20.0;
		if (!TeleportTank(tank, timer, pos))
			return Plugin_Stop;
		g_iRushTimes[tank][target] = 0;
		if (IsClientInGame(target))
			PrintToChatAll("\x04[提示]\x05惩罚启动\x03坦克%s\x05传送到跑图玩家\x03%s\x05身边.", GetPlayerName(tank), GetTrueName(target));
	}
	return Plugin_Continue;
}

Action Timer_CheckAngry(Handle timer, int client) {
	if (!CheckTrace(client, timer))
		return Plugin_Stop;
	if (!IsAngry(client) && !g_bAngry[client])
		return Plugin_Continue;

	#if (DEBUG)
		PrintToChatAll("%N 发起了进攻.", client);
	#endif
	g_Trace[client].check = CreateTimer(g_cStuckInterval.FloatValue, Timer_CheckPos, client, TIMER_REPEAT|TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Stop;
}

bool IsAngry(int tank) {
	if (GetEntProp(tank, Prop_Send, "m_zombieState") != 0)
		return true;

	if (GetEntProp(tank, Prop_Send, "m_hasVisibleThreats") != 0)
		return true;

	return false;
}

bool IsIncappedNearBy(float vOrigin[3]) {
	static float vOriginPlayer[3];

	for (int i = 1; i <= MaxClients; i++) {
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && !IsPlayerState(i) && IsPlayerAlive(i)) {
			GetClientAbsOrigin(i, vOriginPlayer);
			if (GetVectorDistance(vOriginPlayer, vOrigin) <= g_fTankClawRange)
				return true;
		}
	}
	return false;
}

bool IsTankAttacking(int tank) {
	return GetEntProp(tank, Prop_Send, "m_fireLayerSequence") > 0;
}

Action Timer_CheckPos(Handle timer, int tank) {
	if (!CheckTrace(tank, timer))
		return Plugin_Stop;

	float pos[3];
	GetClientAbsOrigin(tank, pos);
	L4D_WarpToValidPositionIfStuck(tank);
	if (!CheckTrace(tank, timer))
		return Plugin_Stop;

	float distance = GetVectorDistance(pos, g_fPos[tank]);
	if (distance < g_cNonStuckRadius.FloatValue && !IsIncappedNearBy(pos) && !IsTankAttacking(tank)) {
		if (g_fMaxNonAngryDist != 0.0 && (GetDistanceToNearestClient(tank) > g_fMaxNonAngryDist || g_iStuckTimes[tank] > 2)) {
			TeleportToObject(tank, timer);
			if (!CheckTrace(tank, timer))
				return Plugin_Stop;
		}
		g_iStuckTimes[tank]++;
		#if (DEBUG)
			PrintToChatAll("%N stuck ++: %i, dist: %f, ladder: %i", tank, g_iStuckTimes[tank], distance, GetEntityMoveType(tank) == MOVETYPE_LADDER);
		#endif
	}
	else
		g_iStuckTimes[tank] = 0;
	g_fPos[tank] = pos;
	return Plugin_Continue;
}

Action Timer_CheckAngryTimeout(Handle timer, int client) {
	if (!CheckTrace(client, timer))
		return Plugin_Stop;
	if (GetEntProp(client, Prop_Send, "m_zombieState") == 0) {
		TeleportToObject(client, timer);
		if (!CheckTrace(client, timer))
			return Plugin_Stop;
	}
	g_Trace[client].timeout = null;
	SetEntProp(client, Prop_Send, "m_zombieState", 1);
	g_bAngry[client] = true;
	#if (DEBUG)
		PrintToChatAll("%N 进攻超时.", client);
	#endif
	return Plugin_Stop;
}

// 找落点、解卡或传送均可能触发其他插件。执行前和返回后都要确认仍是本次追踪。
bool TeleportTank(int client, Handle timer, const float pos[3]) {
	if (!CheckTrace(client, timer))
		return false;
	SetEntProp(client, Prop_Send, "m_bDucked", 1);
	SetEntityFlags(client, GetEntityFlags(client) | FL_DUCKING);
	TeleportEntity(client, pos, NULL_VECTOR, NULL_VECTOR);
	return CheckTrace(client, timer);
}

void TeleportToObject(int client, Handle timer) {
	if (!CheckTrace(client, timer))
		return;

	int target;
	float pos[3];

	switch(g_cDestObject.IntValue) {
		case 0: {
			//当前坦克附近.
			target = client;
		}
		case 1: {
			//别的坦克附近,如果没有多余坦克则随机获取一个幸存者附近.
			target = GetNearestTank(client) > 0 ? GetNearestTank(client) : GetAnyRandomSurvivor();
		}
		case 2: {
			//随机幸存者附近.
			target = GetAnyRandomSurvivor();
		}
		case 3: {
			//最前方幸存者附近,如果获取不到方向时则随机获取一个幸存者附近.
			target = GetAheadSurvivor() > 0 ? GetAheadSurvivor() : GetAnyRandomSurvivor();
		}
	}

	if (target > 0 && FindValidLocations(target, pos) && TeleportTank(client, timer, pos) && IsClientInGame(target)) {
		int ahead = GetAheadSurvivor();
		PrintToChatAll("\x04[提示]\x05防卡启动\x03坦克%s\x05%s传送到%s%s\x03%s\x05附近.",
			GetPlayerName(client), target != ahead ? "随机" : "", target == ahead ? "前方" : "", g_cDestObject.IntValue >= 2 ? "玩家" : "", GetTrueName(target));
	}
}

bool FindValidLocations(int client, float IsValidPos[3]) {
	static int i;

	for (i = 1; i <= 8; i++) {
		if (L4D_GetRandomPZSpawnPosition(client, i, 10, IsValidPos)) {
			if (!GetSingleCompareDist(client, IsValidPos))
				return true;
		}
	}

	for (i = 0; i < MaxClients; i++) {
		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[0] += Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[1] += Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[0] -= Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[1] -= Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[0] += Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[1] -= Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[0] -= Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[1] += Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[0] += Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[0] -= Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[1] += Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;

		GetClientAbsOrigin(client, IsValidPos);
		IsValidPos[1] -= Math_GetRandomFloat(g_fMinTransmit, g_fMaxTransmit);
		IsValidPos[2] = GetHeightFromGround(IsValidPos);
		if (!GetAllCompareDist(IsValidPos) && isValidNavArea(IsValidPos) && !IsPosStuck(client, IsValidPos))
			return true;
	}

	if (L4D_GetRandomPZSpawnPosition(client, 8, 10, IsValidPos))
		return true;

	return false;
}

void CopyVectors(float origin[3], float result[3]) {
	result[0] = origin[0];
	result[1] = origin[1];
	result[2] = origin[2];
}

bool TR_EntityFilter(int entity, int mask) {
	if (entity <= MaxClients)
		return false;
	else if (entity > MaxClients) {
		char classname[16] = {'\0'};
		GetEdictClassname(entity, classname, sizeof(classname));
		if (strcmp(classname, "infected") == 0 || strcmp(classname, "witch") == 0 || strcmp(classname, "prop_physics") == 0 || strcmp(classname, "tank_rock") == 0)
			return false;
	}

	return true;
}

bool IsPosStuck(int client, float refpos[3]) {
	bool stuck = false;
	float vMins[3], vMaxs[3], vEnd[3];
	GetClientMins(client, vMins);
	GetClientMaxs(client, vMaxs);
	CopyVectors(refpos, vEnd);
	vEnd[2] += 72.0;
	TR_TraceHullFilter(refpos, vEnd, vMins, vMaxs, MASK_NPCSOLID_BRUSHONLY, TR_EntityFilter);
	stuck = TR_DidHit();

	return stuck;
}

float GetHeightFromGround(float vPos[3]) {
	float vDown[3];
	vPos[2] += 40.0;
	vDown[2] -= 100000.0;
	Handle hndl = TR_TraceHullFilterEx(vPos, vDown, view_as<float>({-16.0, -16.0, 0.0}), view_as<float>({16.0, 16.0, 72.0}), MASK_PLAYERSOLID, TR_EntityFilter);
	if (TR_DidHit(hndl)) {
		TR_GetEndPosition(vPos, hndl);
		delete hndl;
		return vPos[2];
	}
	delete hndl;

	return vPos[2] - 40.0;
}

bool isValidNavArea(float vPos[3]) {
	return L4D2Direct_GetTerrorNavArea(vPos) != Address_Null;
}

float Math_GetRandomFloat(float min, float max) {
	return (GetURandomFloat() * (max  - min)) + min;
}

char[] GetPlayerName(int client) {
	char sName[32];

	if (!IsFakeClient(client))
		FormatEx(sName, sizeof(sName), "\x04%N", client);
	else {
		GetClientName(client, sName, sizeof(sName));
		SplitString(sName, "Tank", sName, sizeof(sName));
	}

	return sName;
}

char[] GetTrueName(int client) {
	char sName[32];
	int Bot = IsClientIdle(client);

	if (Bot != 0)
		FormatEx(sName, sizeof(sName), "闲置:%N", Bot);
	else
		GetClientName(client, sName, sizeof(sName));

	return sName;
}

int IsClientIdle(int client) {
	if (!HasEntProp(client, Prop_Send, "m_humanSpectatorUserID"))
		return 0;

	return GetClientOfUserId(GetEntProp(client, Prop_Send, "m_humanSpectatorUserID"));
}

bool GetSingleCompareDist(int client, float vPos[3]) {
	static float pos[3], distance;

	if (IsClientInGame(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client)) {
		GetClientAbsOrigin(client, pos);
		distance = GetVectorDistance(vPos, pos, false);
		if (distance > g_fMaxTransmit)
			return true;
	}

	return false;
}

bool GetAllCompareDist(float vPos[3]) {
	static float pos[3], distance;

	for (int i = 1; i <= MaxClients; i++) {
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && IsPlayerAlive(i)) {
			GetClientAbsOrigin(i, pos);
			distance = GetVectorDistance(vPos, pos, false);
			if (distance < g_fMinTransmit)
				return true;
		}
	}

	return false;
}

float GetDistanceToNearestClient(int client) {
	float tpos[3], spos[3], dist, mindist;
	GetClientAbsOrigin(client, tpos);

	for (int i = 1; i <= MaxClients; i++) {
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && IsPlayerAlive(i)) {
			GetClientAbsOrigin(i, spos);
			dist = GetVectorDistance(tpos, spos, false);
			if (dist < mindist || mindist == 0.0)
				mindist = dist;
		}
	}

	return mindist;
}

int GetAnyRandomSurvivor() {
	int client;
	ArrayList aClients = new ArrayList();

	for (int i = 1; i <= MaxClients; i++) {
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && IsPlayerState(i) && IsPlayerAlive(i))
			aClients.Push(i);
	}
	if (aClients.Length > 0) {
		SetRandomSeed(GetGameTickCount());
		client = aClients.Get(GetRandomInt(0, aClients.Length - 1));
	}
	delete aClients;

	return client;
}

int GetAheadSurvivor() {
	static int i;
	static float flow;
	static ArrayList flowList;
	flowList = new ArrayList(2);

	for (i = 1; i <= MaxClients; i++) {
		if (!IsClientInGame(i) || GetClientTeam(i) != 2 || !IsPlayerState(i) || !IsPlayerAlive(i))
			continue;

		flow = L4D2Direct_GetFlowDistance(i);
		if (flow && flow != -9999.0)
			flowList.Set(flowList.Push(flow), i, 1);
	}
	if (flowList.Length == 0) {
		delete flowList;
		return -1;
	}

	flow / L4D2Direct_GetMapMaxFlowDistance() * 100 > 0.0 ? flowList.Sort(Sort_Descending, Sort_Float) : flowList.Sort(Sort_Ascending, Sort_Float);
	i = flowList.Get(0, 1);
	delete flowList;

	return i;
}

int GetNearestTank(int client) {
	float tpos[3], spos[3], dist, mindist;
	int iNearClient;
	GetClientAbsOrigin(client, tpos);

	for (int i = 1; i <= MaxClients; i++) {
		if (i != client && IsLiveTank(i)) {
			GetClientAbsOrigin(i, spos);
			dist = GetVectorDistance(tpos, spos, false);
			if (dist < mindist || mindist == 0.0) {
				mindist = dist;
				iNearClient = i;
			}
		}
	}
	return iNearClient;
}

int GetSurvivorCountAlive() {
	int count;

	for (int i = 1; i <= MaxClients; i++) {
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && !IsFakeClient(i) && IsPlayerAlive(i))
			count++;
	}

	return count;
}

bool IsPlayerState(int client) {
	return !GetEntProp(client, Prop_Send, "m_isIncapacitated") && !GetEntProp(client, Prop_Send, "m_isHangingFromLedge");
}

bool IsFinalMap() {
	return FindEntityByClassname(-1, "info_changelevel") == -1 && FindEntityByClassname(-1, "trigger_changelevel") == -1;
}
