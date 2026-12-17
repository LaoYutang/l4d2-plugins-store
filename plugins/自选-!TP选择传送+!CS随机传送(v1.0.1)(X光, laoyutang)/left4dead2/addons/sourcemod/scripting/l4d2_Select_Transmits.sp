/**
 * 原作 X光，指定传送菜单 v1.0，QQ群59046067。laoyutang 按原指令和配置重新实现。
 * 来源 https://github.com/GJKen/L4d2_plugins/commit/849a44d6ebe3aefcea92c507c40366dfdef362af
 * 原版随机函数注明的出处（本版改用 SourceMod 内置随机数）
 * https://github.com/bcserv/smlib/blob/2c14acb85314e25007f5a61789833b243e7d0cab/scripting/include/smlib/math.inc#L144-L163
 */
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define PLUGIN_VERSION "1.0.1"
#define TEAM_SURVIVOR 2
#define PREFIX "\x04[传送]\x01 "
#define ARRIVAL_TOLERANCE_SQ 0.01  // 允许服务器坐标回读有 0.1 单位的浮点误差。

public Plugin myinfo =
{
    name = "l4d2_Select_Transmits",
    author = "X光, laoyutang",
    description = "指定传送菜单",
    version = PLUGIN_VERSION,
    url = "QQ群59046067"
};

ConVar g_AnnounceDelay;
ConVar g_Limit;
int g_Used[MAXPLAYERS + 1];
bool g_Moving[MAXPLAYERS + 1];
bool g_Disconnecting[MAXPLAYERS + 1];
Menu g_Menu[MAXPLAYERS + 1];
int g_MenuOwner[MAXPLAYERS + 1];
int g_Round;
bool g_RoundEnded;

public void OnPluginStart()
{
    g_AnnounceDelay = CreateConVar("switch_message_time", "10.0",
        "进服提示延迟秒数。设为 0 同时关闭提示和传送。", FCVAR_NOTIFY);
    g_Limit = CreateConVar("transmits_limit", "5",
        "每人每回合 !tp 和 !cs 共用的传送次数。", FCVAR_NOTIFY);

    RegConsoleCmd("sm_tp", Command_Select, "选择要传送到的队友");
    RegConsoleCmd("sm_cs", Command_Random, "随机传送到一名队友身边");
    HookEvent("round_start", Event_Round, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_Round, EventHookMode_PostNoCopy);
    AutoExecConfig(true, "l4d2_Select_Transmits");
}

// 菜单交给 SourceMod 后只在 MenuAction_End 释放。清空引用即可拒绝旧回调。
void ResetClient(int client)
{
    g_Used[client] = 0;
    g_Moving[client] = false;
    g_Menu[client] = null;
    g_MenuOwner[client] = 0;
}

void SetRoundState(bool ended)
{
    g_Round++;
    g_RoundEnded = ended;
    for (int i = 1; i <= MaxClients; i++)
        ResetClient(i);
}

public void OnMapStart()
{
    SetRoundState(false);
}

public void OnMapEnd()
{
    SetRoundState(true);
}

public void Event_Round(Event event, const char[] name, bool dontBroadcast)
{
    SetRoundState(StrEqual(name, "round_end"));
}

public void OnClientDisconnect(int client)
{
    // 退出通知期间，引擎还可能返回有效的 userid 和在线状态。
    g_Disconnecting[client] = true;
    ResetClient(client);
}

public void OnClientPutInServer(int client)
{
    g_Disconnecting[client] = false;
    ResetClient(client);
    float delay = g_AnnounceDelay.FloatValue;
    if (delay > 0.0 && !IsFakeClient(client))
        CreateTimer(delay, Timer_Announce, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

bool InGame(int client)
{
    return client >= 1 && client <= MaxClients && !g_Disconnecting[client]
        && IsClientInGame(client) && !IsClientInKickQueue(client);
}

public Action Timer_Announce(Handle timer, int userId)
{
    int client = GetClientOfUserId(userId);
    if (InGame(client) && !IsFakeClient(client) && GetClientTeam(client) != 3
        && !g_RoundEnded && g_AnnounceDelay.FloatValue > 0.0 && g_Limit.IntValue > 0)
    {
        PrintToChat(client, PREFIX ... "卡住时可输入 \x03!tp\x01 选择队友，或输入 \x03!cs\x01 随机传送。");
    }
    return Plugin_Stop;
}

bool IsPinned(int client)
{
    return GetEntPropEnt(client, Prop_Send, "m_tongueOwner") > 0
        || GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0
        || GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0
        || GetEntPropEnt(client, Prop_Send, "m_carryAttacker") > 0
        || GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0;
}

// 倒地本身不限制传送。双方使用相同的身体状态判定，只向调用者解释自身的限制。
bool Available(int client, bool explain = false)
{
    if (!InGame(client))
        return false;

    if (GetClientTeam(client) != TEAM_SURVIVOR)
    {
        if (explain)
            PrintToChat(client, PREFIX ... "只有生还者可以传送。");
    }
    else if (!IsPlayerAlive(client))
    {
        if (explain)
            PrintToChat(client, PREFIX ... "死亡时无法传送。");
    }
    else if (GetEntProp(client, Prop_Send, "m_isHangingFromLedge"))
    {
        if (explain)
            PrintToChat(client, PREFIX ... "挂边时无法传送。");
    }
    else if (IsPinned(client))
    {
        if (explain)
            PrintToChat(client, PREFIX ... "被特感控制时无法传送。");
    }
    else
        return true;
    return false;
}

bool CanUse(int client)
{
    if (!Available(client, true) || g_Moving[client])
        return false;

    if (g_RoundEnded || g_AnnounceDelay.FloatValue <= 0.0)
        PrintToChat(client, PREFIX ... "当前传送功能已关闭。");
    else if (g_Used[client] >= g_Limit.IntValue)
        PrintToChat(client, PREFIX ... "本回合的传送次数已用完。");
    else
        return true;
    return false;
}

public Action Command_Select(int client, int args)
{
    if (!CanUse(client))
        return Plugin_Handled;

    Menu menu = new Menu(SelectHandler);
    menu.SetTitle("选择传送目标");
    char id[12], playerName[MAX_NAME_LENGTH];
    for (int i = 1; i <= MaxClients; i++)
    {
        if (i == client || !Available(i))
            continue;
        IntToString(GetClientUserId(i), id, sizeof(id));
        GetClientName(i, playerName, sizeof(playerName));
        menu.AddItem(id, playerName);
    }

    if (!menu.ItemCount)
    {
        delete menu;
        PrintToChat(client, PREFIX ... "没有可传送的队友。");
        return Plugin_Handled;
    }

    g_Menu[client] = menu;
    g_MenuOwner[client] = GetClientUserId(client);
    menu.Display(client, MENU_TIME_FOREVER);
    return Plugin_Handled;
}

public int SelectHandler(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }
    if (client < 1 || client > MaxClients || g_Menu[client] != menu)
        return 0;
    if (action != MenuAction_Select && action != MenuAction_Cancel)
        return 0;

    // 先撤销菜单，重复选择、取消后的回调和换人后的回调都不能消费次数。
    g_Menu[client] = null;
    if (action != MenuAction_Select || !InGame(client)
        || GetClientUserId(client) != g_MenuOwner[client] || !CanUse(client))
        return 0;

    char id[12];
    if (item >= 0 && menu.GetItem(item, id, sizeof(id)))
        MoveToTeammate(client, GetClientOfUserId(StringToInt(id)), true);
    return 0;
}

// 优先级从高到低为地面站立、地面倒地、空中站立、空中倒地。同一档内等概率选一个。
int PickTeammate(int client)
{
    int candidates[MAXPLAYERS], count;
    int best = 4;
    float here[3], there[3];
    GetClientAbsOrigin(client, here);
    for (int i = 1; i <= MaxClients; i++)
    {
        if (i == client || !Available(i))
            continue;
        GetClientAbsOrigin(i, there);
        if (GetVectorDistance(here, there, true) == 0.0)
            continue;

        int rank = (GetEntityFlags(i) & FL_ONGROUND) ? 0 : 2;
        if (GetEntProp(i, Prop_Send, "m_isIncapacitated"))
            rank++;
        if (rank < best)
        {
            count = 0;
            best = rank;
        }
        if (rank == best)
            candidates[count++] = i;
    }
    return count ? candidates[GetRandomInt(0, count - 1)] : 0;
}

public Action Command_Random(int client, int args)
{
    // 在本次命令内完成选人和传送，不排队，也不把玩家槽位传给延迟回调。
    if (CanUse(client))
        MoveToTeammate(client, PickTeammate(client), false);
    return Plugin_Handled;
}

void MoveToTeammate(int client, int target, bool selected)
{
    if (target == client || !Available(target))
    {
        PrintToChat(client, PREFIX ... "%s", selected ? "该队友已不可用，请重新选择。" : "没有可传送的队友。");
        return;
    }

    float before[3], destination[3], after[3];
    GetClientAbsOrigin(client, before);
    GetClientAbsOrigin(target, destination);
    if (GetVectorDistance(before, destination, true) == 0.0)
    {
        PrintToChat(client, PREFIX ... "你已在队友的位置，未扣次数。");
        return;
    }

    int round = g_Round;
    int userId = GetClientUserId(client);
    int targetId = GetClientUserId(target);
    char targetName[MAX_NAME_LENGTH];
    if (selected)
        GetClientName(target, targetName, sizeof(targetName));

    int flags = GetEntityFlags(client);
    int ducked = GetEntProp(client, Prop_Send, "m_bDucked");
    g_Moving[client] = true;
    SetEntProp(client, Prop_Send, "m_bDucked", 1);
    SetEntityFlags(client, flags | FL_DUCKING);
    TeleportEntity(client, destination, NULL_VECTOR, NULL_VECTOR);

    // TeleportEntity 没有返回值。若在引擎调用中换人或重开，不能把结果记入新会话。
    if (round != g_Round || GetClientOfUserId(userId) != client || !InGame(client))
        return;
    g_Moving[client] = false;
    GetClientAbsOrigin(client, after);
    if (GetVectorDistance(before, after, true) == 0.0
        || GetVectorDistance(destination, after, true) > ARRIVAL_TOLERANCE_SQ)
    {
        SetEntProp(client, Prop_Send, "m_bDucked", ducked);
        if (!(flags & FL_DUCKING))
            SetEntityFlags(client, GetEntityFlags(client) & ~FL_DUCKING);
        PrintToChat(client, PREFIX ... "未能传送到队友的位置，未扣次数。");
        return;
    }

    g_Used[client]++;
    int left = g_Limit.IntValue - g_Used[client];
    if (left < 0)
        left = 0;
    if (!selected)
    {
        PrintToChat(client, PREFIX ... "传送成功，本回合还剩 \x03%d\x01 次。", left);
        return;
    }

    PrintToChat(client, PREFIX ... "已传送到 \x03%s\x01 身边，本回合还剩 \x03%d\x01 次。", targetName, left);
    if (round == g_Round && GetClientOfUserId(userId) == client && InGame(client)
        && GetClientOfUserId(targetId) == target && InGame(target) && !IsFakeClient(target))
        PrintToChat(target, PREFIX ... "\x03%N\x01 传送到了你身边。", client);
}
