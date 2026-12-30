// SPDX-License-Identifier: GPL-3.0-or-later
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#undef REQUIRE_PLUGIN
#include <l4d2_nativevote>
#define REQUIRE_PLUGIN

#define VERSION "0.9.0"
#define CONFIG_FILE "l4d2_multispecials.cfg"
#define CONFIG_BACKUP_SUFFIX ".previous"
#define CLASS_COUNT 6

enum SpawnMode
{
    Mode_Vanilla,
    Mode_Director,
    Mode_Queue,
    Mode_Debug
}

enum
{
    Engine_MaxPlayers,
    Engine_Minions,
    Engine_Range,
    Engine_SafeRange,
    Engine_DiscardRange,
    Engine_Flow,
    Engine_Mobs,
    Engine_Specials,
    Engine_Bosses,
    Engine_ClassFirst,
    Engine_Count = Engine_ClassFirst + CLASS_COUNT
}

char g_ClassNames[CLASS_COUNT][] =
{
    "smoker", "boomer", "hunter", "spitter", "jockey", "charger"
};
static const char g_ClassKeys[CLASS_COUNT][] =
{
    "SmokerLimit", "BoomerLimit", "HunterLimit", "SpitterLimit", "JockeyLimit", "ChargerLimit"
};
char g_ModeNames[][] = { "原版", "导演刷特", "插件刷特", "导演系统关闭" };
char g_ShortModeNames[][] = { "原版", "导演", "插件", "关闭" };

ConVar g_Mode, g_GameMode, g_DirectorMax, g_Dominator, g_DirectorInterval, g_DirectorFlow, g_FlowPolicy;
ConVar g_DirectorMinDist, g_DirectorMaxDist, g_Assault, g_Aggressive, g_DirectorClass[CLASS_COUNT];
ConVar g_Engine[Engine_Count];
bool g_EngineOwned[Engine_Count], g_MaxBoundOwned, g_SavedMaxBoundEnabled;
float g_SavedMaxBound, g_MapFlow;
char g_EngineOriginal[Engine_Count][32], g_EngineApplied[Engine_Count][32];

ArrayList g_ConfigVars, g_ConfigNotes;
SpawnMode g_Active = Mode_Vanilla;
bool g_MapLive, g_ConfigReady, g_RoundOver, g_LeftStart, g_FinaleLive, g_DebugPaused, g_Late;
bool g_BridgeTouched, g_BridgeWarned, g_DirectorOptionsApplied;
bool g_LoadedDefaults;
bool g_HoldSettings;
ArrayList g_MapSettings;
int g_VoteRevision;
Handle g_RefreshTimer;

char g_ClassLabels[][] = {"烟鬼", "胖子", "猎人", "口水", "猴子", "牛"};
int g_NoticeDepth;
bool g_NoticeSent;

void BeginNotices()
{
    if (g_NoticeDepth++ == 0) g_NoticeSent = false;
}

void EndNotices()
{
    if (--g_NoticeDepth == 0) g_NoticeSent = false;
}

void BroadcastNotice(const char[] module, const char[] format, any ...)
{
    char message[384];
    VFormat(message, sizeof(message), format, 3);
    PrintToChatAll("[%s] %s", g_NoticeSent ? module : "立牌特感管理", message);
    if (g_NoticeDepth > 0) g_NoticeSent = true;
}

#include "multispecials/population.sp"
#include "multispecials/queue.sp"
#include "multispecials/diagnostics.sp"
#include "multispecials/locator.sp"
#include "multispecials/director.sp"
#include "multispecials/status.sp"
#include "multispecials/config.sp"
#include "multispecials/panel.sp"
#include "multispecials/presets.sp"
#include "multispecials/ballot.sp"

public Plugin myinfo =
{
    name = "立牌特感管理",
    author = "6sixven7, Codex; credits in README",
    description = "管理导演刷特和插件刷特，支持参数投票与全局暂停",
    version = VERSION,
    url = "github.com/6sixven7"
};

public APLRes AskPluginLoad2(Handle self, bool late, char[] error, int maxlen)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, maxlen, "L4D2 only.");
        return APLRes_SilentFailure;
    }
    g_Late = late;
    return APLRes_Success;
}

public void OnPluginStart()
{
    g_ConfigVars = new ArrayList();
    g_ConfigNotes = new ArrayList(ByteCountToCells(384));
    g_Mode = Setting("l4d2_ms_mode", "0", "刷特模式。0 原版，1 导演，2 插件。选择 2 时还需将 ss_spawn_enabled 设为 1。", 0.0, 2.0);
    g_GameMode = FindConVar("mp_gamemode");
    g_DirectorMax = Setting("l4d2_si_max", "8", "导演模式的基础在场上限。启用随机范围时，这是下限。人数调整在取值后计算。", 1.0, 28.0);
    g_Dominator = Setting("l4d2_si_dominator", "8", "导演模式下控制型特感的合计上限。-1 禁止控制型特感。", -1.0, 28.0);
    g_DirectorInterval = Setting("l4d2_si_interval", "15.0", "导演模式的特感槽位复活间隔，单位为秒。实际生效值见 /sinfo。", 0.0, 45.0);
    g_DirectorFlow = Setting("l4d2_si_flow_travel", "-1", "导演放松阶段允许的推进距离。-1 沿用游戏设置。菜单档位最高 10000，自定义或 CFG 最高 65535。", -1.0, 65535.0);
    g_FlowPolicy = Setting("l4d2_si_flow_override_mode", "0", "有地图推进距离时如何取值。0 地图优先，1 取地图值和手动值中的较小值，2 只用手动值。", 0.0, 2.0);
    // SourceMod may reuse a ConVar registered by the previous version on hot reload.
    g_DirectorFlow.SetBounds(ConVarBound_Upper, true, 65535.0);
    g_FlowPolicy.SetBounds(ConVarBound_Upper, true, 2.0);
    g_DirectorMinDist = Setting("l4d2_si_min_spawn_distance", "-1", "导演允许的最近出生距离，单位为游戏单位。-1 沿用游戏设置。", -1.0, 3000.0);
    g_DirectorMaxDist = Setting("l4d2_si_spawn_range", "-1", "导演允许的最远出生距离。-1 沿用游戏设置，手动设置时实际值至少为 500 个游戏单位。", -1.0, 3000.0);
    g_Assault = Setting("l4d2_si_assault", "-1", "导演和插件刷特共用特感强攻。-1 沿用游戏设置，0 关闭，1 开启。", -1.0, 1.0);
    // Old main CFGs are executed by the engine. Consume the retired flag once
    // without registering a second setting in the menu, snapshots or config writer.
    ConVar legacyFast = FindConVar("ss_fast_response");
    if (legacyFast == null)
        RegServerCmd("ss_fast_response", CmdLegacyFast, "旧版配置兼容，请改用 l4d2_si_assault。", FCVAR_HIDDEN);
    else
    {
        // SourceMod can retain the old ConVar during a hot upgrade.
        legacyFast.BoolValue = false;
        legacyFast.AddChangeHook(OnLegacyFast);
    }
    g_Aggressive = Setting("cm_AggressiveSpecials", "-1", "导演和插件刷特共用。让特感更积极进攻、减少躲藏。-1 沿用游戏设置，0 关闭，1 开启。", -1.0, 1.0);

    static const char cvars[Engine_ClassFirst][] =
    {
        "z_max_player_zombies", "z_minion_limit", "z_spawn_range", "z_safe_spawn_range",
        "z_discard_range", "director_relax_max_flow_travel", "director_no_mobs",
        "director_no_specials", "director_no_bosses"
    };
    for (int i = 0; i < sizeof(cvars); i++)
        g_Engine[i] = FindConVar(cvars[i]);

    char name[64], classNote[192];
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        Format(name, sizeof(name), "l4d2_si_limit_%s", g_ClassKeys[i]);
        // Remove the trailing "Limit" so legacy director CFG names still work.
        name[strlen(name) - 5] = '\0';
        Format(classNote, sizeof(classNote), "%s的导演在场上限。触发人数自动配额时，使用自动计算值。", g_ClassLabels[i]);
        g_DirectorClass[i] = Setting(name, "2", classNote, 0.0, 28.0);
        Format(name, sizeof(name), "z_%s_limit", g_ClassNames[i]);
        g_Engine[Engine_ClassFirst + i] = FindConVar(name);
    }

    QueueInit();
    LocatorInit();
    DirectorInit();
    PanelInit();
    HookEvent("round_start_post_nav", EventRoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", EventRoundOver, EventHookMode_PostNoCopy);
    HookEvent("mission_lost", EventRoundOver, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_leaving", EventRoundOver, EventHookMode_PostNoCopy);
    HookEventEx("finale_start", EventFinaleStart, EventHookMode_PostNoCopy);
    HookEventEx("gauntlet_finale_start", EventFinaleStart, EventHookMode_PostNoCopy);
    HookEvent("player_spawn", EventClientSpawn);
    HookEvent("player_death", EventClientDeath);
    HookEvent("player_hurt", EventClientHurt);
    HookEvent("player_team", EventQueueTeam);
    HookEventEx("tank_spawn", EventQueueTank);
    HookEventEx("charger_charge_start", EventBatchAction);
    HookEventEx("lunge_pounce", EventBatchAction);
    HookEventEx("tongue_grab", EventBatchAction);
    HookEventEx("jockey_ride", EventBatchAction);
    HookEventEx("player_bot_replace", EventQueueReplace);
    HookEventEx("bot_player_replace", EventQueueReplace);
    HookEventEx("player_incapacitated", EventQueueRecipientChanged, EventHookMode_PostNoCopy);
    HookEventEx("revive_success", EventQueueRecipientChanged, EventHookMode_PostNoCopy);
    char mainCfg[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, mainCfg, sizeof(mainCfg), "../../cfg/sourcemod/" ... CONFIG_FILE);
    if (!FileExists(mainCfg)) SaveSettings();
    // Load the server default once per plugin lifetime. Map changes retain live ConVars.
    if (g_Late) ResetMapState();
}

ConVar Setting(const char[] name, const char[] initial, const char[] description,
    float min = 0.0, float max = 0.0, bool bounded = true)
{
    ConVar cvar = CreateConVar(name, initial, description, 0, bounded, min, bounded, max);
    g_ConfigVars.Push(cvar);
    g_ConfigNotes.PushString(description);
    cvar.AddChangeHook(SettingChanged);
    return cvar;
}

public Action CmdLegacyFast(int args)
{
    if (args == 1 && g_Assault.IntValue < 0)
    {
        char value[32];
        GetCmdArg(1, value, sizeof(value));
        if (DecimalValue(value) && StringToFloat(value) == 1.0) g_Assault.IntValue = 1;
    }
    return Plugin_Handled;
}

void OnLegacyFast(ConVar cvar, const char[] oldValue, const char[] newValue)
{
    if (!cvar.BoolValue) return;
    cvar.BoolValue = false;
    if (g_Assault.IntValue < 0) g_Assault.IntValue = 1;
}

public void SettingChanged(ConVar cvar, const char[] oldValue, const char[] newValue)
{
    if (g_HoldSettings) return;
    g_VoteRevision++;
    ApplySettingChange(cvar);
}

void ApplySettingChange(ConVar cvar)
{
    if (!g_MapLive || !g_ConfigReady) return;
    QueueSettingChanged(cvar);
    if (cvar == g_Mode || cvar == g_QueueEnabled)
    {
        RefreshController();
        return;
    }

    char name[64];
    cvar.GetName(name, sizeof(name));
    if ((g_Active == Mode_Director && (StrContains(name, "l4d2_si_") == 0 || cvar == g_Aggressive
        || cvar == g_DirChallenge || cvar == g_DirBaseClass))
        || (g_Active == Mode_Queue && (cvar == g_QueueMinDist || cvar == g_QueueMaxDist
            || cvar == g_Assault || cvar == g_Aggressive)))
    {
        // Pair edits from the same menu choice before applying them to the engine.
        delete g_RefreshTimer;
        g_RefreshTimer = CreateTimer(0.1, TimerRefreshController, _, TIMER_FLAG_NO_MAPCHANGE);
    }
}

void ResetMapState()
{
    g_DirectorRange.low = g_QueueRange.low = 0;
    g_MapLive = true;
    g_ConfigReady = false;
    g_RoundOver = g_LeftStart = g_FinaleLive = false;
    g_MapFlow = 0.0;
    g_BridgeWarned = false;
    g_VotePending = false;
    QueueResetMetrics();
    g_VoteRevision++;
}

public void OnMapStart()
{
    g_MapGeneration++;
    ResetMapState();
    // Recover the previous map's settings before the new map's explicit CFGs run.
    if (g_MapSettings != null)
    {
        char value[192];
        for (int i = 0; i < g_MapSettings.Length; i++)
        {
            g_MapSettings.GetString(i, value, sizeof(value));
            ConVar setting = g_ConfigVars.Get(i);
            setting.SetString(value);
        }
        delete g_MapSettings;
    }
}

public void OnConfigsExecuted()
{
    if (!g_LoadedDefaults)
    {
        g_LoadedDefaults = true;
        g_RouteFront.RestoreDefault();
        g_PathCheck.RestoreDefault();
        RestoreWaveDefaults();
        g_QueueWay.RestoreDefault();
        ServerCommand("exec \"sourcemod/" ... CONFIG_FILE ... "\"");
        ServerExecute();
    }
    ResumePresetAfterReload();
    g_ConfigReady = true;
    QueueReadType();
    if (g_Engine[Engine_Flow] != null && !g_EngineOwned[Engine_Flow])
        g_MapFlow = g_Engine[Engine_Flow].FloatValue;

    if (L4D_HasAnySurvivorLeftSafeArea()) g_LeftStart = true;
    RefreshController();
}

public void OnMapEnd()
{
    if (g_ConfigReady)
    {
        delete g_MapSettings;
        g_MapSettings = new ArrayList(ByteCountToCells(192));
        char value[192];
        for (int i = 0; i < g_ConfigVars.Length; i++)
        {
            ConVar setting = g_ConfigVars.Get(i);
            setting.GetString(value, sizeof(value));
            g_MapSettings.PushString(value);
        }
    }
    if (g_VotePending)
    {
        g_VotePending = false;
        ReturnVoters(true);
    }
    if (g_ReopenTimer != null && g_ReopenGeneration == g_MapGeneration)
    {
        g_ReopenGeneration++;
        g_ReopenDeadline = GetEngineTime() + 120.0;
    }
    delete g_PanelWatch;
    for (int client = 1; client <= MaxClients; client++)
    {
        delete g_InputTimer[client];
        g_OpenPanel[client] = null;
    }
    StopController(false);
    LocatorStop();
    g_VoteRevision++;
    g_VotePending = false;
    g_ConfigReady = g_MapLive = g_RoundOver = g_LeftStart = g_FinaleLive = false;
    g_BridgeTouched = false;
}

public void OnPluginEnd()
{
    StopController();
    LocatorStop();
}

public void EventRoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_RoundOver = g_LeftStart = g_FinaleLive = false;
    g_DirectorRange.low = g_QueueRange.low = 0;
    g_VoteRevision++;
    QueueStop();
    if (g_RandomType && DesiredMode() == Mode_Queue) QueueRollType();
    delete g_RefreshTimer;
    g_RefreshTimer = CreateTimer(0.2, TimerRefreshController, _, TIMER_FLAG_NO_MAPCHANGE);
}

public void EventRoundOver(Event event, const char[] name, bool dontBroadcast)
{
    g_RoundOver = true;
    g_VoteRevision++;
    QueueStop();
}

public void EventFinaleStart(Event event, const char[] name, bool dontBroadcast)
{
    g_FinaleLive = L4D_IsMissionFinalMap();
    if (g_Active == Mode_Director) ApplyEngineRules();
    if (g_Active == Mode_Queue && !g_RoundOver && !g_LeftStart)
    {
        BeginNotices();
        g_LeftStart = true;
        QueueStart(true);
        AnnounceDeparture();
        EndNotices();
    }
}

public void L4D_OnFirstSurvivorLeftSafeArea_Post(int client)
{
    if (!g_MapLive || g_RoundOver || g_LeftStart) return;
    BeginNotices();
    g_LeftStart = true;
    if (g_Active == Mode_Queue) QueueStart(true);
    AnnounceDeparture();
    EndNotices();
}

void AnnounceDeparture()
{
    if (!g_DepartTips.BoolValue || g_DebugPaused) return;
    if (g_Active == Mode_Director)
        BroadcastNotice("出门播报", "导演刷特｜上限 %d 只｜复活间隔设为 %.1fs", g_DirActiveMax, g_DirectorInterval.FloatValue);
    else if (g_Active == Mode_Queue)
    {
        if (g_QueueWay.IntValue == Refill_Waves)
            BroadcastNotice("出门播报", "按波次刷特｜上限 %d 只｜首波等待 %.1fs｜后续每波计划 %d–%d 只", QueueTarget(), g_FirstTime.FloatValue, g_WaveLow.IntValue, g_WaveHigh.IntValue);
        else if (g_QueueWay.IntValue == Refill_Individual)
            BroadcastNotice("出门播报", "每只单独计时｜上限 %d 只｜首波等待 %.1fs｜每只延迟 %.1f–%.1fs", QueueTarget(), g_FirstTime.FloatValue, g_DeathLow.FloatValue, g_DeathHigh.FloatValue);
        else if (g_DifficultyScale.BoolValue)
            BroadcastNotice("出门播报", "插件刷特｜上限 %d 只｜首波等待 %.1fs｜按难度间隔 %.1fs", QueueTarget(),
                g_FirstTime.FloatValue, QueueDelay(g_LiveTotal, QueueTarget()));
        else BroadcastNotice("出门播报", "插件刷特｜上限 %d 只｜首波等待 %.1fs｜常规间隔 %.1f–%.1fs",
            QueueTarget(), g_FirstTime.FloatValue, g_TimeMin.FloatValue, g_TimeMax.FloatValue);
    }
    else BroadcastNotice("出门播报", "原版刷特，由游戏导演安排。");
}

public Action TimerRefreshController(Handle timer)
{
    g_RefreshTimer = null;
    RefreshController();
    return Plugin_Stop;
}

SpawnMode DesiredMode()
{
    return view_as<SpawnMode>(g_Mode.IntValue);
}

bool QueueCanRun()
{
    return g_MapLive && g_ConfigReady && !g_RoundOver && g_Active == Mode_Queue
        && !g_DebugPaused && g_QueueEnabled.BoolValue && (g_LeftStart || g_QueueManual);
}

bool BehaviorCanRun()
{
    if (g_Active == Mode_Director)
        return g_MapLive && g_ConfigReady && !g_RoundOver && !g_DebugPaused;
    return g_QueueTracking && QueueCanRun();
}

void RefreshController()
{
    if (!g_MapLive || !g_ConfigReady) return;
    SpawnMode next = g_DebugPaused ? Mode_Debug : DesiredMode();
    if (next == Mode_Queue && !g_QueueEnabled.BoolValue) next = Mode_Vanilla;

    if (next != g_Active)
    {
        StopController();
        g_Active = next;
    }

    if (g_Active == Mode_Queue && !g_RoundOver) g_QueueRange.Update(g_QueueBase, g_QueueUpper);
    ApplyEngineRules();
    if (g_Active == Mode_Director && BehaviorCanRun()) StartBehaviorTracking();
    else if (QueueCanRun() && !g_QueueTracking) QueueStart(false);
}

void StopController(bool restoreScript = true)
{
    delete g_RefreshTimer;
    QueueStop();
    DirectorStop(restoreScript);
    g_DirectorOptionsApplied = false;
    g_Active = Mode_Vanilla;
    if (restoreScript && g_BridgeTouched && g_MapLive)
    {
        char result[16];
        if (L4D2_GetVScriptOutput("<RETURN>(\"MSpecialsBridge\" in getroottable()) ? MSpecialsBridge.Restore() : \"OK\"</RETURN>",
            result, sizeof(result)) && StrEqual(result, "OK"))
            g_BridgeTouched = false;
        else
            LogError("[立牌特感管理] 恢复原 DirectorOptions 失败，请检查地图脚本和服务器日志。");
    }
    RestoreEngine();
}

void WriteEngine(int index, float value)
{
    ConVar cvar = g_Engine[index];
    if (cvar == null) return;
    char current[32];
    cvar.GetString(current, sizeof(current));
    if (!g_EngineOwned[index] || !StrEqual(current, g_EngineApplied[index]))
        strcopy(g_EngineOriginal[index], sizeof(g_EngineOriginal[]), current);

    g_EngineOwned[index] = true;
    if (cvar.FloatValue != value) cvar.SetFloat(value);
    cvar.GetString(g_EngineApplied[index], sizeof(g_EngineApplied[]));
}

void RestoreEngine()
{
    char current[32];
    bool restoreMax;
    if (g_MaxBoundOwned)
    {
        g_Engine[Engine_MaxPlayers].GetString(current, sizeof(current));
        restoreMax = StrEqual(current, g_EngineApplied[Engine_MaxPlayers]);
        g_Engine[Engine_MaxPlayers].SetBounds(ConVarBound_Upper, g_SavedMaxBoundEnabled, g_SavedMaxBound);
        g_MaxBoundOwned = false;
    }
    for (int i = 0; i < Engine_Count; i++)
    {
        if (!g_EngineOwned[i]) continue;
        g_EngineOwned[i] = false;
        g_Engine[i].GetString(current, sizeof(current));
        if ((i == Engine_MaxPlayers && restoreMax) || StrEqual(current, g_EngineApplied[i]))
            g_Engine[i].SetString(g_EngineOriginal[i]);
    }
}

void RestoreEngineVar(int index)
{
    if (!g_EngineOwned[index]) return;
    char current[32];
    g_EngineOwned[index] = false;
    g_Engine[index].GetString(current, sizeof(current));
    if (StrEqual(current, g_EngineApplied[index])) g_Engine[index].SetString(g_EngineOriginal[index]);
}

float DirectorFlow()
{
    float requested = g_DirectorFlow.FloatValue;
    if (requested < 0.0) return -1.0;
    if (g_FlowPolicy.IntValue == 2 || g_MapFlow <= 0.0) return requested;
    if (g_FlowPolicy.IntValue == 0 || g_MapFlow < requested) return g_MapFlow;
    return requested;
}

void ApplyEngineRules()
{
    if (g_Active == Mode_Vanilla) return;
    if (g_Active == Mode_Debug)
    {
        WriteEngine(Engine_Mobs, 1.0);
        WriteEngine(Engine_Specials, 1.0);
        WriteEngine(Engine_Bosses, 1.0);
    }
    else if (g_Active == Mode_Director)
    {
        DirectorRefresh();
        float maxdist = g_DirectorMaxDist.FloatValue;
        float mindist = g_DirectorMinDist.FloatValue;
        if (maxdist >= 0.0) WriteEngine(Engine_Range, maxdist < 500.0 ? 500.0 : maxdist);
        else RestoreEngineVar(Engine_Range);
        if (mindist >= 0.0) WriteEngine(Engine_SafeRange, maxdist < 0.0 || mindist < maxdist ? mindist : maxdist);
        else RestoreEngineVar(Engine_SafeRange);
        float flow = DirectorFlow();
        if (flow >= 0.0) WriteEngine(Engine_Flow, flow);
        else RestoreEngineVar(Engine_Flow);
    }
    else
    {
        if (!g_MaxBoundOwned && g_Engine[Engine_MaxPlayers] != null)
        {
            g_SavedMaxBoundEnabled = g_Engine[Engine_MaxPlayers].GetBounds(ConVarBound_Upper, g_SavedMaxBound);
            g_Engine[Engine_MaxPlayers].SetBounds(ConVarBound_Upper, true, float(MaxClients));
            g_MaxBoundOwned = true;
        }
        WriteEngine(Engine_MaxPlayers, float(MaxClients));
        WriteEngine(Engine_Minions, float(MaxClients));
        float maxdist = g_QueueMaxDist.FloatValue;
        float mindist = g_QueueMinDist.FloatValue;
        WriteEngine(Engine_Range, maxdist);
        WriteEngine(Engine_DiscardRange, maxdist + 500.0);
        WriteEngine(Engine_SafeRange, mindist < maxdist ? mindist : maxdist);
    }

    for (int i = 0; i < CLASS_COUNT; i++)
        WriteEngine(Engine_ClassFirst + i,
            g_Active == Mode_Director ? float(g_DirClassLimit[i]) : 0.0);

    ApplyDirectorScript();
}

void ApplyDirectorScript()
{
    g_DirectorOptionsApplied = false;
    if (g_Active == Mode_Queue && !g_BridgeTouched && g_Assault.IntValue < 0 && g_Aggressive.IntValue < 0) return;
    char result[16], code[220];
    bool ready = L4D2_ExecVScriptCode(
        "if (!(\"MSpecialsBridge\" in getroottable())) IncludeScript(\"multispecials/realism\",getroottable());");
    if (ready)
    {
        if (g_Active == Mode_Debug)
            strcopy(code, sizeof(code), "<RETURN>MSpecialsBridge.StopSpawns()</RETURN>");
        else if (g_Active == Mode_Queue)
        {
            // Apply only AI options. Apply() restores previous overrides first.
            int assault = g_Assault.IntValue, aggressive = g_Aggressive.IntValue;
            if (assault >= 0 && aggressive >= 0)
                Format(code, sizeof(code), "<RETURN>MSpecialsBridge.Apply({SpecialInfectedAssault=%d,cm_AggressiveSpecials=%d})</RETURN>", assault, aggressive);
            else if (assault >= 0)
                Format(code, sizeof(code), "<RETURN>MSpecialsBridge.Apply({SpecialInfectedAssault=%d})</RETURN>", assault);
            else if (aggressive >= 0)
                Format(code, sizeof(code), "<RETURN>MSpecialsBridge.Apply({cm_AggressiveSpecials=%d})</RETURN>", aggressive);
            else strcopy(code, sizeof(code), "<RETURN>MSpecialsBridge.Restore()</RETURN>");
        }
        else
            Format(code, sizeof(code), "<RETURN>MSpecialsBridge.DirectorMode(%d,%d,%.1f,%.1f,%d,%d,%d,%d,%d,[%d,%d,%d,%d,%d,%d])</RETURN>",
                g_DirActiveMax, g_Dominator.IntValue, g_DirectorInterval.FloatValue, DirectorFlow(),
                g_Assault.IntValue, g_Aggressive.IntValue, g_DirChallenge.IntValue, g_DirBaseClass.IntValue, g_DirForce.IntValue,
                g_DirClassLimit[0], g_DirClassLimit[1], g_DirClassLimit[2], g_DirClassLimit[3], g_DirClassLimit[4], g_DirClassLimit[5]);
        g_BridgeTouched = true;
        if (L4D2_GetVScriptOutput(code, result, sizeof(result)) && StrEqual(result, "OK"))
        {
            g_DirectorOptionsApplied = g_Active == Mode_Director;
            if (g_Active == Mode_Queue && g_Assault.IntValue < 0 && g_Aggressive.IntValue < 0)
                g_BridgeTouched = false;
            return;
        }
    }
    if (!g_BridgeWarned)
    {
        g_BridgeWarned = true;
        LogError("[立牌特感管理] DirectorOptions 接口不可用。请检查 scripts/vscripts/multispecials/realism.nut。刷特限制仍生效。");
    }
}

public Action L4D_OnGetScriptValueInt(const char[] key, int &value)
{
    if (g_Active == Mode_Director || g_Active == Mode_Queue)
    {
        if (StrEqual(key, "SpecialInfectedAssault", false) && g_Assault.IntValue >= 0)
            value = g_Assault.IntValue;
        else if (StrEqual(key, "cm_AggressiveSpecials", false) && g_Aggressive.IntValue >= 0)
            value = g_Aggressive.IntValue;
        else return GetSpawnScriptValue(key, value);
        return Plugin_Handled;
    }
    return Plugin_Continue;
}

Action GetSpawnScriptValue(const char[] key, int &value)
{
    if (g_Active == Mode_Queue && g_QueueSpawning)
    {
        if (StrEqual(key, "PreferredSpecialDirection", false)) value = g_QueueDirection;
        else if (StrEqual(key, "MaxSpecials", false) || StrEqual(key, "cm_MaxSpecials", false))
            value = QueueTarget();
        else return Plugin_Continue;
        return Plugin_Handled;
    }
    if (g_Active != Mode_Director) return Plugin_Continue;
    if (StrEqual(key, "MaxSpecials", false) || StrEqual(key, "cm_MaxSpecials", false))
    {
        if (g_DirectorOptionsApplied) return Plugin_Continue;
        value = g_DirActiveMax;
    }
    else if (StrEqual(key, "DominatorLimit", false) || StrEqual(key, "cm_DominatorLimit", false))
        value = g_Dominator.IntValue;
    else if (StrEqual(key, "cm_BaseSpecialLimit", false)) value = g_DirBaseClass.IntValue;
    else if (StrEqual(key, "ActiveChallenge", false)) value = g_DirChallenge.IntValue;
    else if (g_DirForce.IntValue == 1 && StrEqual(key, "LockTempo", false)) value = 1;
    else if (g_DirForce.IntValue == 2 && StrEqual(key, "ShouldAllowSpecialsWithTank", false)) value = 1;
    else
    {
        for (int i = 0; i < CLASS_COUNT; i++)
        {
            if (!StrEqual(key, g_ClassKeys[i], false)) continue;
            value = g_DirClassLimit[i];
            return Plugin_Handled;
        }
        return Plugin_Continue;
    }
    return Plugin_Handled;
}

public Action L4D_OnGetScriptValueFloat(const char[] key, float &value)
{
    if (g_Active != Mode_Director) return Plugin_Continue;
    if (StrEqual(key, "SpecialRespawnInterval", false) || StrEqual(key, "cm_SpecialRespawnInterval", false))
    {
        if (g_DirectorOptionsApplied) return Plugin_Continue;
        value = g_DirectorInterval.FloatValue;
    }
    else if (g_DirectorFlow.FloatValue >= 0.0 && StrEqual(key, "RelaxMaxFlowTravel", false))
        value = DirectorFlow();
    else return Plugin_Continue;
    return Plugin_Handled;
}

public Action L4D_OnSpawnSpecial(int &zombieClass, const float pos[3], const float ang[3])
{
    if (g_DebugPaused || (g_Active == Mode_Queue && !g_QueueSpawning)) return Plugin_Handled;
    if (g_Active == Mode_Director || g_Active == Mode_Queue)
    {
        TeamPopulation team;
        team.Read(false);
        if (!team.humans) return Plugin_Handled;
    }
    return Plugin_Continue;
}

public Action L4D_OnSpawnMob(int &amount)
{
    return g_DebugPaused ? Plugin_Handled : Plugin_Continue;
}

public Action L4D_OnSpawnITMob(int &amount)
{
    return g_DebugPaused ? Plugin_Handled : Plugin_Continue;
}

public Action L4D_OnSpawnTank(const float pos[3], const float ang[3])
{
    return g_DebugPaused ? Plugin_Handled : Plugin_Continue;
}

public Action L4D_OnSpawnWitch(const float pos[3], const float ang[3])
{
    return g_DebugPaused ? Plugin_Handled : Plugin_Continue;
}

public Action L4D2_OnSpawnWitchBride(const float pos[3], const float ang[3])
{
    return g_DebugPaused ? Plugin_Handled : Plugin_Continue;
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (g_DebugPaused && (StrEqual(classname, "infected") || StrEqual(classname, "witch")))
        RequestFrame(FrameRemoveEntity, EntIndexToEntRef(entity));
}

public void FrameRemoveEntity(any reference)
{
    if (!g_DebugPaused) return;
    int entity = EntRefToEntIndex(reference);
    if (entity > MaxClients && IsValidEntity(entity)) AcceptEntityInput(entity, "Kill");
}

public void EventClientSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int userid = event.GetInt("userid");
    int client = GetClientOfUserId(userid);
    QueueObserveClient(client);
    if (client <= 0 || !IsClientInGame(client)) return;
    ResetMovement(client);
    g_LastThreat[client] = GetGameTime();
    g_BiledAt[client] = 0.0;
    if (g_DebugPaused && GetClientTeam(client) == 3) RequestFrame(FrameRemoveSpawnedInfected, userid);
}

public void EventQueueTeam(Event event, const char[] name, bool dontBroadcast)
{
    if (g_QueueTracking) RequestFrame(FrameQueueObserve, event.GetInt("userid"));
}

public void EventQueueTank(Event event, const char[] name, bool dontBroadcast)
{
    if (g_QueueTracking) RequestFrame(FrameQueueObserve, event.GetInt("userid"));
}

public void EventQueueReplace(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_QueueTracking) return;
    RequestFrame(FrameQueueObserve, event.GetInt("player"));
    RequestFrame(FrameQueueObserve, event.GetInt("bot"));
}

public void FrameQueueObserve(any userid)
{
    QueueObserveClient(GetClientOfUserId(userid));
}

public void OnClientPutInServer(int client)
{
    ResetMovement(client);
    g_LastThreat[client] = GetGameTime();
    g_BiledAt[client] = 0.0;
    QueueObserveClient(client);
}

public void OnClientDisconnect(int client)
{
    delete g_InputTimer[client];
    g_OpenPanel[client] = null;
    delete g_Preview[client];
    QueueForgetClient(client);
}

public void OnClientDisconnect_Post(int client)
{
    QueueWakeForSlot();
}

public void EventQueueRecipientChanged(Event event, const char[] name, bool dontBroadcast)
{
    if (g_QueueTracking) QueueWakeForRecipient();
}

public void FrameRemoveSpawnedInfected(any userid)
{
    if (!g_DebugPaused) return;
    int client = GetClientOfUserId(userid);
    if (client > 0 && IsClientInGame(client) && GetClientTeam(client) == 3 && IsPlayerAlive(client))
        ForcePlayerSuicide(client);
}

public void EventClientDeath(Event event, const char[] name, bool dontBroadcast)
{
    int userid = event.GetInt("userid");
    int client = GetClientOfUserId(userid);
    if (client <= 0 || !IsClientInGame(client) || g_DebugPaused) return;
    if (g_Active == Mode_Director) DirectorQuickRefill(client);
    if (g_Active != Mode_Queue) return;
    int previous = g_QueueTracking ? g_Roles[client] : 0;
    QueueObserveDeath(client);
    QueueDeathRefill(previous);
    if (client > 0 && IsClientInGame(client) && GetClientTeam(client) == 3 && IsFakeClient(client)
        && (GetEntProp(client, Prop_Send, "m_zombieClass") != 4 || g_QueueWay.IntValue == Refill_Individual))
        RequestFrame(FrameReleaseDeadBot, userid);
}

public void FrameReleaseDeadBot(any userid)
{
    if (g_Active != Mode_Queue || g_DebugPaused) return;
    int client = GetClientOfUserId(userid);
    if (client > 0 && IsClientInGame(client) && IsFakeClient(client) && GetClientTeam(client) == 3
        && !IsPlayerAlive(client) && !IsClientInKickQueue(client))
        KickClient(client, "Release an infected bot slot");
}

public void EventClientHurt(Event event, const char[] name, bool dontBroadcast)
{
    if (!BehaviorCanRun()) return;
    int victim = GetClientOfUserId(event.GetInt("userid"));
    int attacker = GetClientOfUserId(event.GetInt("attacker"));
    float now = GetGameTime();
    if (victim > 0) { g_LastThreat[victim] = now; ResetMovement(victim); }
    if (attacker > 0) { g_LastThreat[attacker] = now; ResetMovement(attacker); }
}

void ClearExistingInfected()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client) && GetClientTeam(client) == 3 && IsPlayerAlive(client))
            ForcePlayerSuicide(client);
    }

    ClearEntityClass("infected");
    ClearEntityClass("witch");
    ClearEntityClass("witch_bride");
}

void ClearEntityClass(const char[] classname)
{
    int entity = FindEntityByClassname(-1, classname);
    while (entity != -1)
    {
        int next = FindEntityByClassname(entity, classname);
        AcceptEntityInput(entity, "Kill");
        entity = next;
    }
}

bool ToggleDebug(int client)
{
    if (!g_MapLive || !g_ConfigReady)
    {
        ReplyToCommand(client, "[立牌特感管理] 地图配置正在加载，请稍后重试。");
        return false;
    }

    BeginNotices();
    g_DebugPaused = !g_DebugPaused;
    g_VoteRevision++;
    RefreshController();

    if (g_DebugPaused)
    {
        ClearExistingInfected();
        BroadcastNotice("导演系统", "导演系统已关闭，已清场并暂停生成。");
    }
    else
        BroadcastNotice("导演系统", "导演系统已开启，当前模式为%s。", g_ModeNames[g_Active]);
    EndNotices();
    return true;
}
