// SPDX-License-Identifier: GPL-3.0-or-later
// Adapted from Special Spawner 2.2.2 by Tordecybombo, breezy and laoyutang.

#define ROLE_SURVIVOR 7
#define ROLE_TANK 8
#define ROLE_OTHER_SURVIVOR 9

#define TASK_SPACING 0.1
#define TASK_WAIT_POLL 1.25
#define RECIPIENT_CACHE_TIME 0.45
#define ROSTER_CHECK_TIME 2.5
#define IDLE_REFILL_TIME 1.0

enum QueueWait
{
    Wait_Wave,
    Wait_Ready,
    Wait_Slots,
    Wait_Survivor,
    Wait_Backoff,
    Wait_Quota,
    Wait_Protected
}

enum struct SpawnTask
{
    int type;
    int attempts;
    float readyAt;
    bool second;
}

ConVar g_QueueEnabled, g_QueueBase, g_QueuePlayers, g_QueueIncrease, g_Reserve;
ConVar g_FirstTime, g_TimeMin, g_TimeMax, g_TimeMode, g_QueueMinDist, g_QueueMaxDist;
ConVar g_WeightScale, g_TankAction, g_TankLimits, g_TankWeights, g_RushDistance, g_InactiveTime, g_QueueDebug;
ConVar g_QueueClass[CLASS_COUNT], g_QueueWeight[CLASS_COUNT];
ConVar g_QueueWay, g_QueueTank, g_DownPause, g_DownLimit;
ConVar g_DifficultyScale, g_Difficulty, g_DifficultySeconds[4], g_IdleEnabled;
ConVar g_CountBots, g_CountDead, g_CountSpectators, g_QueueType, g_QueueTypeRandom;
ConVar g_PlayerStep, g_QueueTips, g_QueueUpper, g_QueueScale, g_QueueLoss;
BaseRange g_QueueRange;
ArrayList g_Tasks;
Handle g_WaveTimer, g_TaskTimer, g_InactiveTimer, g_IdleRefillTimer;
int g_QueueDirection, g_EffectiveLimit[CLASS_COUNT], g_EffectiveWeight[CLASS_COUNT], g_TrackedTarget;
int g_Roles[MAXPLAYERS + 1], g_LiveByClass[CLASS_COUNT], g_TankCount, g_LiveTotal;
int g_Leader, g_Alternate, g_FailedSeekStreak;
int g_Tail, g_DownedCount;
int g_FallbackCursor;
bool g_FirstWaveDone;
float g_LeadGap, g_TailGap;
int g_SingleType = -1, g_TypeBag[CLASS_COUNT], g_TypeBagAt = CLASS_COUNT;
int g_SeekAttempts, g_SeekFound, g_SeekSpawned;
int g_LastAttempts, g_LastFound, g_LastSpawned;
bool g_QueueSpawning, g_TankActive, g_QueueTracking, g_QueueManual;
bool g_TasksNeedPrune, g_RulesChanged, g_Rusher, g_RandomType;
float g_ScheduledInterval;
float g_LastThreat[MAXPLAYERS + 1], g_RecipientExpires, g_SeekNotBefore, g_NextWave, g_NextTask;
float g_BiledAt[MAXPLAYERS + 1];
float g_SeekMillis, g_SeekWorst, g_LastSeekMillis, g_LastSeekWorst;
QueueWait g_QueueWait;

#include "routes.sp"
#include "waves.sp"

void QueueInit()
{
    g_Tasks = new ArrayList(sizeof(SpawnTask));
    g_QueueEnabled = Setting("ss_spawn_enabled", "1", "插件刷特开关。1 允许插件模式运行，仍需将 l4d2_ms_mode 设为 2。0 暂用原版刷特。", 0.0, 1.0);
    g_QueueBase = Setting("ss_base_limit", "4", "插件模式的基础在场上限。启用随机范围时，这是下限。独立波次的每波计划量另设。", 1.0, 32.0);
    g_QueuePlayers = Setting("ss_base_players", "4", "插件人数调整的基准人数。只有超过基准的部分才计算增量。", 1.0, 32.0);
    g_QueueIncrease = Setting("ss_extra_limit", "1.0", "每满一档增加的特感上限。可填小数，所有档位的增量相加后再取整。", 0.0, 32.0);
    g_PlayerStep = Setting("ss_player_step", "1", "插件模式下，超过基准后每多几人算一档。未满一档不增加。", 1.0, 8.0);
    g_Reserve = Setting("ss_reserved_slots", "2", "为其他客户端预留的服务器槽位数。即使场上特感未满，也可能因槽位不足而等待。", 0.0, 32.0);
    g_FirstTime = Setting("ss_first_time", "10.0", "首名生还者离开安全区后，等待多少秒首次安排刷特。0 表示尽快尝试，仍需满足生成条件。", 0.0, 100.0);
    g_TimeMin = Setting("ss_time_min", "15.0", "常规刷新间隔下限，单位为秒。逐只计时或按难度计时时不使用。", 0.1, 100.0);
    g_TimeMax = Setting("ss_time_max", "25.0", "常规刷新间隔上限，单位为秒。与下限相同可固定间隔。逐只计时或按难度计时时不使用。", 1.0, 100.0);
    g_TimeMode = Setting("ss_time_mode", "1", "常规间隔算法。0 区间随机，1 在场越多间隔越长，2 在场越多间隔越短。按安排计时时的在场数量计算。", 0.0, 2.0);
    g_QueueMinDist = Setting("ss_spawnrange_min", "500.0", "通用最近出生距离，供引擎寻位和噩梦采样使用。可变寻位的职业距离另设。", 0.0, 3000.0);
    g_QueueMaxDist = Setting("ss_spawnrange_max", "1500.0", "通用最远出生距离，供引擎寻位和噩梦采样使用。应高于通用最近距离。", 500.0, 3000.0);
    g_WeightScale = Setting("ss_scale_weights", "1", "混合职业的权重计算。0 使用原权重，1 将权重乘以该职业剩余可用名额。", 0.0, 1.0);
    g_RushDistance = Setting("ss_rush_distance", "1500.0", "首尾生还者的路线进度差超过此值时，引擎寻位倾向前方。与严格路线前方独立。", 0.0, 10000.0);
    g_InactiveTime = Setting("ss_suicide_time", "25.0", "无威胁清理前的等待秒数。隔墙停滞观察期至少 15 秒。面板最高 120 秒，CFG 最高 180 秒。", 1.0, 180.0);
    g_TankAction = Setting("ss_tankstatus_action", "1", "坦克在场时的职业设置。0 沿用普通配置，1 使用下方专属上限和权重。单职业规则优先。", 0.0, 1.0);
    g_TankLimits = Setting("ss_tankstatus_limits", "2;1;4;1;4;4", "坦克期职业上限。依次填烟鬼、胖子、猎人、口水、猴子、牛，用分号分隔。-1 沿用该职业普通上限。", 0.0, 0.0, false);
    g_TankWeights = Setting("ss_tankstatus_weights", "100;400;100;200;100;100", "坦克期职业权重。依次填烟鬼、胖子、猎人、口水、猴子、牛，用分号分隔。-1 沿用该职业普通权重。", 0.0, 0.0, false);
    g_QueueDebug = Setting("ss_queue_debug", "0", "寻位诊断。0 关闭，1 在 /sinfo 查看次数和耗时，2 额外写入逐次日志。排查后建议恢复 0。", 0.0, 2.0);
    g_QueueTips = Setting("ss_show_tips", "0", "插件计算的在场上限变化时，在聊天栏播报。0 关闭，1 开启。", 0.0, 1.0);
    g_QueueWay = Setting("ss_spawn_way", "0", "补位方式。0 成批补齐，1 共用计时补位，2 独立波次，3 逐只计时补位。独立波次按计划量开波，波间死亡不单独补位。", 0.0, 3.0);
    g_QueueWay.SetBounds(ConVarBound_Upper, true, 3.0);
    InitWaves();
    g_QueueType = Setting("ss_special_mode", "7", "职业组合。1 牛，2 胖子，3 口水，4 烟鬼，5 猴子，6 猎人，7 混合。随机单职业开启时优先使用随机结果。", 1.0, 7.0);
    g_QueueTypeRandom = Setting("ss_random_type", "0", "每回合随机一种职业。0 使用指定组合，1 随机单职业。单职业按在场总上限刷，忽略混合职业配额。", 0.0, 1.0);
    g_CountBots = Setting("ss_count_bots", "0", "插件按人数调整时是否计入生还者机器人。0 不计，1 计入。", 0.0, 1.0);
    g_CountDead = Setting("ss_count_dead", "1", "插件模式的阵亡规则。0 只计存活者，1 阵亡者仍计入，2 计入后按阵亡人数扣减。编号与导演模式不同。", 0.0, 2.0);
    g_CountSpectators = Setting("ss_count_spectators", "0", "仅兼容旧配置。无论填 0 或 1，旁观者都不计入人数。", 0.0, 1.0);
    g_CountDead.SetBounds(ConVarBound_Upper, true, 2.0);
    g_QueueUpper = Setting("ss_base_limit_upper", "0", "插件模式的基础上限随机范围终点。0 或不高于起点时固定用起点，否则开波时随机取值。", 0.0, 32.0);
    g_QueueScale = Setting("ss_player_scale", "1", "插件模式是否按生还者人数调整在场上限。0 使用基础值，1 按人数调整。", 0.0, 1.0);
    g_QueueLoss = Setting("ss_loss_per_death", "1", "插件阵亡规则为 2 时，每名阵亡者扣减的上限。仅人数超过基准且上限大于 4 时扣减，最低扣至 4。", 0.0, 32.0);
    g_QueueTank = Setting("ss_spawn_tank_alive", "1", "坦克在场时是否继续补特。0 暂停并保留剩余时间，1 继续。", 0.0, 1.0);
    g_DownPause = Setting("ss_pause_on_down", "0", "倒地人数达到阈值时暂停插件补位和相关计时。0 关闭，1 开启。所有保护解除后续计。", 0.0, 1.0);
    g_DownLimit = Setting("ss_down_count", "1", "触发倒地保护的最低倒地人数，需开启倒地保护。", 1.0, 32.0);
    g_IdleEnabled = Setting("ss_clear_stuck", "1", "1 清理长期失去威胁的常规特感机器人，0 关闭。开启路径检查后还会检查长期隔墙停滞。", 0.0, 1.0);
    g_Difficulty = FindConVar("z_difficulty");
    g_DifficultyScale = Setting("ss_time_by_difficulty", "0", "后续间隔来源。0 常规算法，1 按当前难度。逐只计时始终使用独立延迟。", 0.0, 1.0);
    g_DifficultySeconds[0] = Setting("ss_time_easy", "25", "按难度计时时，简单难度的刷新间隔，单位为秒。", 0.1, 100.0);
    g_DifficultySeconds[1] = Setting("ss_time_normal", "20", "按难度计时时，普通难度的刷新间隔，单位为秒。", 0.1, 100.0);
    g_DifficultySeconds[2] = Setting("ss_time_hard", "15", "按难度计时时，高级难度的刷新间隔，单位为秒。", 0.1, 100.0);
    g_DifficultySeconds[3] = Setting("ss_time_expert", "10", "按难度计时时，专家难度的刷新间隔，单位为秒。", 0.1, 100.0);

    g_FirstTime.SetBounds(ConVarBound_Upper, true, 100.0);
    g_TimeMin.SetBounds(ConVarBound_Upper, true, 100.0);
    g_TimeMax.SetBounds(ConVarBound_Upper, true, 100.0);
    for (int i = 0; i < sizeof(g_DifficultySeconds); i++)
        g_DifficultySeconds[i].SetBounds(ConVarBound_Upper, true, 100.0);

    static const char defaults[CLASS_COUNT][] = { "2", "2", "4", "2", "4", "4" };
    char name[64], classNote[192];
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        Format(name, sizeof(name), "ss_%s_limit", g_ClassNames[i]);
        Format(classNote, sizeof(classNote), "%s的混合职业在场上限。0 禁用该职业，排队也占名额。", g_ClassLabels[i]);
        g_QueueClass[i] = Setting(name, defaults[i], classNote, 0.0, 32.0);
        Format(name, sizeof(name), "ss_%s_weight", g_ClassNames[i]);
        Format(classNote, sizeof(classNote), "%s的相对抽取权重。混合模式下 0 不抽取，面板最高 1000，CFG 最高 10000。", g_ClassLabels[i]);
        g_QueueWeight[i] = Setting(name, (i == 1 || i == 3) ? "200" : "100", classNote, 0.0, 10000.0);
    }
}

void QueueSettingChanged(ConVar cvar)
{
    if (cvar == g_QueueDebug) QueueResetMetrics();
    if (cvar == g_IdleEnabled || cvar == g_PathCheck) ResetRouteMemory();
    if (cvar == g_QueueType || cvar == g_QueueTypeRandom) QueueReadType();
    if ((cvar == g_QueueBase || cvar == g_QueueUpper) && g_Active == Mode_Queue)
        g_QueueRange.Update(g_QueueBase, g_QueueUpper);
    if (!g_QueueTracking) return;
    if (cvar == g_Recheck || cvar == g_WaveSlots)
    {
        if (g_QueueWay.IntValue == Refill_Waves && g_SkippedFor > 0 && g_NextWave > 0.0 && !g_ForceBatch)
        {
            PlanRecheck();
            ArmWaveTimer();
        }
        return;
    }
    if (cvar == g_CountBots || cvar == g_CountDead)
    {
        QueueReconcileRoster();
        QueueRulesChanged();
        return;
    }
    if (cvar == g_QueueWay)
    {
        RestartSchedule();
        return;
    }
    if (cvar == g_QueueTank || cvar == g_DownPause || cvar == g_DownLimit)
    {
        QueueCountDowned();
        QueueProtected();
        QueueWake();
    }
    if (cvar == g_Reserve)
    {
        QueueWakeForSlot();
        return;
    }
    if (cvar == g_RushDistance)
    {
        g_RecipientExpires = 0.0;
        return;
    }
    if (cvar == g_WaveControl || cvar == g_WaveClass || cvar == g_ControlCap || cvar == g_QueueBase || cvar == g_QueuePlayers || cvar == g_QueueUpper || cvar == g_QueueScale || cvar == g_QueueLoss || cvar == g_QueueIncrease || cvar == g_PlayerStep
        || cvar == g_TankAction || cvar == g_TankLimits || cvar == g_TankWeights || cvar == g_WeightScale)
    {
        QueueRulesChanged();
        return;
    }

    for (int i = 0; i < CLASS_COUNT; i++)
    {
        if (cvar != g_QueueClass[i] && cvar != g_QueueWeight[i]) continue;
        QueueRulesChanged();
        return;
    }
}

DeathPolicy QueueDeathPolicy()
{
    switch (g_CountDead.IntValue)
    {
        case 0: return CountLiving;
        case 2: return DeductDead;
    }
    return CountDead;
}

int QueueTarget()
{
    TeamPopulation team;
    team.Read(g_CountBots.BoolValue);
    int growth, loss;
    int base = g_QueueRange.low > 0 ? g_QueueRange.value : g_QueueBase.IntValue;
    return ScaledQuantity(team, base, g_QueueScale.BoolValue, QueueDeathPolicy(),
        g_QueuePlayers.IntValue, g_PlayerStep.IntValue, g_QueueIncrease.FloatValue, g_QueueLoss.IntValue, 32, growth, loss);
}

int ReadQueueRole(int client)
{
    if (!IsClientInGame(client) || IsClientInKickQueue(client)) return 0;
    int team = GetClientTeam(client);
    if (team == 2) return SurvivorQueueRole(client, IsPlayerAlive(client));
    if (team != 3 || !IsPlayerAlive(client)) return 0;

    int role = GetEntProp(client, Prop_Send, "m_zombieClass");
    return role >= 1 && role <= CLASS_COUNT || role == ROLE_TANK ? role : 0;
}

int SurvivorQueueRole(int client, bool alive)
{
    if ((!g_CountBots.BoolValue && IsFakeClient(client)) || !alive)
        return ROLE_OTHER_SURVIVOR;
    return ROLE_SURVIVOR;
}

bool IsSurvivorQueueRole(int role)
{
    return role == ROLE_SURVIVOR || role == ROLE_OTHER_SURVIVOR;
}

void AdjustQueueRole(int role, int change)
{
    if (role == ROLE_TANK) g_TankCount += change;
    else if (role >= 1 && role <= CLASS_COUNT)
    {
        g_LiveTotal += change;
        g_LiveByClass[role - 1] += change;
    }
}

void SetQueueRole(int client, int role)
{
    int previous = g_Roles[client];
    if (role == previous) return;
    if (g_SyncUser[client])
    {
        g_SyncUser[client] = 0;
        if (g_SyncActive) QueueScheduleTask(TASK_SPACING, Wait_Ready, true);
    }

    AdjustQueueRole(previous, -1);
    AdjustQueueRole(role, 1);
    g_Roles[client] = role;
    ResetMovement(client);
    ForgetQueueSpawn(client);
    if (role >= 1 && role <= CLASS_COUNT) g_LastThreat[client] = GetGameTime();
    if (IsSurvivorQueueRole(role) || IsSurvivorQueueRole(previous)) g_RecipientExpires = 0.0;
    if (g_QueueSpawning) return;
    if (role == ROLE_TANK || previous == ROLE_TANK) QueueProtected();

    if (((IsSurvivorQueueRole(role) || IsSurvivorQueueRole(previous)) && (g_RulesChanged || g_TrackedTarget != QueueTarget())) || g_TankActive != (g_TankAction.BoolValue && g_TankCount > 0))
        QueueRulesChanged();
    else
    {
        g_TasksNeedPrune = true;
        QueueWake();
    }
}

// World events apply one client's new role immediately. The maintenance timer
// also reconciles slots to handle ownership transfers and missed game events.
void QueueObserveClient(int client)
{
    if (!g_QueueTracking || client < 1 || client > MaxClients) return;
    SetQueueRole(client, ReadQueueRole(client));
    if (IsSurvivorQueueRole(g_Roles[client])) QueueWakeForRecipient();
}

void QueueObserveDeath(int client)
{
    if (!g_QueueTracking) return;
    SetQueueRole(client, GetClientTeam(client) == 2 ? SurvivorQueueRole(client, false) : 0);
    if (IsSurvivorQueueRole(g_Roles[client])) QueueWakeForRecipient();
}

void QueueForgetClient(int client)
{
    if (g_QueueTracking) SetQueueRole(client, 0);
}

void QueueReconcileRoster()
{
    for (int client = 1; client <= MaxClients; client++)
        SetQueueRole(client, ReadQueueRole(client));
}

int QueueLiveCount()
{
    if (g_QueueTracking) return g_LiveTotal;
    int live;
    for (int client = 1; client <= MaxClients; client++)
    {
        int role = ReadQueueRole(client);
        if (role >= 1 && role <= CLASS_COUNT) live++;
    }
    return live;
}

float QueueDelay(int alive, int target)
{
    if (g_DifficultyScale.BoolValue && g_Difficulty != null)
    {
        char difficulty[20];
        g_Difficulty.GetString(difficulty, sizeof(difficulty));
        if (StrEqual(difficulty, "Easy", false)) return g_DifficultySeconds[0].FloatValue;
        if (StrEqual(difficulty, "Hard", false)) return g_DifficultySeconds[2].FloatValue;
        if (StrEqual(difficulty, "Impossible", false)) return g_DifficultySeconds[3].FloatValue;
        return g_DifficultySeconds[1].FloatValue;
    }
    float low = g_TimeMin.FloatValue, high = g_TimeMax.FloatValue;
    if (low > high) low = high;
    int mode = g_TimeMode.IntValue;
    if (mode == 0) return low + GetURandomFloat() * (high - low);
    if (target <= 1 || alive >= target) return high;
    float position = float(alive) / float(target - 1);
    return mode == 1 ? low + position * (high - low) : high - position * (high - low);
}

void StartBehaviorTracking()
{
    if (g_InactiveTimer != null) return;
    float now = GetGameTime();
    for (int client = 1; client <= MaxClients; client++)
    {
        g_LastThreat[client] = now;
        g_BiledAt[client] = 0.0;
        ResetMovement(client);
    }
    g_InactiveTimer = CreateTimer(ROSTER_CHECK_TIME, TimerInactiveSpecials, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

void QueueEnsureTracking()
{
    if (g_QueueTracking) return;
    g_QueueRange.Update(g_QueueBase, g_QueueUpper);
    g_QueueTracking = true;
    g_RulesChanged = true;
    g_TankCount = g_LiveTotal = 0;
    for (int i = 0; i < CLASS_COUNT; i++) g_LiveByClass[i] = 0;
    for (int client = 1; client <= MaxClients; client++) g_Roles[client] = 0;
    StartBehaviorTracking();
    QueueReconcileRoster();
    QueueCountDowned();
    QueueApplyPlan();
}

// g_NextWave is always the normal deadline. A short check shares its timer
// and must never move that deadline or reroll a random interval.
void PlanRecheck()
{
    g_RecheckAt = 0.0;
    if (g_Recheck.IntValue <= 0 || g_WaveSlots.IntValue <= 0) return;
    float check = QueueClock() + float(g_Recheck.IntValue);
    if (check < g_NextWave - 0.001) g_RecheckAt = check;
}

void ArmWaveTimer()
{
    delete g_WaveTimer;
    if (g_FrozenAt >= 0.0 || g_NextWave <= 0.0) return;
    float due = g_RecheckAt > 0.0 ? g_RecheckAt : g_NextWave;
    float delay = due - QueueClock();
    if (delay < TASK_SPACING) delay = TASK_SPACING;
    g_WaveTimer = CreateTimer(delay, TimerWave, _, TIMER_FLAG_NO_MAPCHANGE);
}

void QueueScheduleWave(float delay, bool skipped = false)
{
    if (delay < TASK_SPACING) delay = TASK_SPACING;
    g_ScheduledInterval = delay;
    g_NextWave = QueueClock() + delay;
    g_RecheckAt = 0.0;
    if (skipped) PlanRecheck();
    ArmWaveTimer();
}

void QueueStart(bool first)
{
    if (!QueueCanRun() || g_WaveTimer != null) return;
    QueueEnsureTracking();
    LocatorStart();
    QueueProtected();
    QueueScheduleWave(first ? g_FirstTime.FloatValue : (g_QueueWay.IntValue == Refill_Individual ? IndividualDelay() : QueueDelay(g_LiveTotal, g_TrackedTarget)));
}

void QueueStop()
{
    delete g_SwitchTimer;
    g_FrozenAt = -1.0;
    ResetBatch();
    ResetRouteMemory();
    g_QueueRange.low = 0;
    delete g_WaveTimer;
    delete g_TaskTimer;
    delete g_InactiveTimer;
    delete g_IdleRefillTimer;
    if (g_Tasks != null) g_Tasks.Clear();
    g_QueueTracking = g_QueueManual = g_QueueSpawning = g_TankActive = false;
    g_FirstWaveDone = false;
    g_FallbackCursor = 0;
    g_TasksNeedPrune = g_RulesChanged = false;
    g_QueueWait = Wait_Wave;
    g_RecipientExpires = g_SeekNotBefore = g_NextWave = g_NextTask = 0.0;
    g_FailedSeekStreak = 0;
}

void QueueRulesChanged()
{
    g_RulesChanged = true;
    // In death-refill mode an empty queue has no periodic wave to wake it.
    // The timer coalesces simultaneous roster/config changes and preserves the first wave.
    if (g_FirstWaveDone && g_QueueWay.IntValue == Refill_Shared && g_NextWave <= 0.0 && g_SwitchTimer == null
        && g_Tasks.Length == 0 && QueueCanRun() && QueueTarget() > g_LiveTotal)
        QueueScheduleWave(QueueDelay(g_LiveTotal, QueueTarget()));
    QueueWake();
}

void QueueReadClassRules()
{
    g_TankActive = g_TankAction.BoolValue && g_TankCount > 0;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        g_EffectiveLimit[i] = g_QueueClass[i].IntValue;
        g_EffectiveWeight[i] = g_QueueWeight[i].IntValue;
    }

    if (g_TankActive)
    {
        QueueApplyProfile(g_TankLimits, g_EffectiveLimit, 32);
        QueueApplyProfile(g_TankWeights, g_EffectiveWeight, 10000);
    }

    if (g_SingleType < 0) return;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        if (i == g_SingleType)
        {
            g_EffectiveLimit[i] = g_TrackedTarget;
            if (g_EffectiveWeight[i] == 0) g_EffectiveWeight[i] = 1;
        }
        else g_EffectiveLimit[i] = 0;
    }
}

void QueueApplyProfile(ConVar profile, int values[CLASS_COUNT], int maximum)
{
    char text[96];
    profile.GetString(text, sizeof(text));
    ApplyProfileText(text, values, maximum);
}

void ApplyProfileText(const char[] text, int values[CLASS_COUNT], int maximum)
{
    char fields[CLASS_COUNT][12];
    int count = ExplodeString(text, ";", fields, sizeof(fields), sizeof(fields[]));
    for (int i = 0; i < count; i++)
    {
        int value;
        if (StringToIntEx(fields[i], value) > 0 && value >= 0 && value <= maximum) values[i] = value;
    }
}

void QueueApplyPlan(bool opening = false)
{
    bool changed = g_RulesChanged;
    bool hadTasks = g_Tasks.Length > 0;
    if (changed)
    {
        int previous = g_TrackedTarget;
        g_TrackedTarget = QueueTarget();
        QueueReadClassRules();
        if (g_QueueTips.BoolValue && previous != g_TrackedTarget)
            BroadcastNotice("动态缩放", "在场上限已调整为 %d 只。", g_TrackedTarget);
    }
    g_RulesChanged = false;
    if (hadTasks && (changed || g_TasksNeedPrune)) QueuePrune();
    g_TasksNeedPrune = false;
    if (opening || g_SwitchTimer != null) return;
    int way = g_QueueWay.IntValue;
    if (way == Refill_Individual)
    {
        // One reservation per genuinely vacant slot. Death, cleanup and
        // maintenance can all report the same vacancy without duplicating it.
        if (g_FirstWaveDone && g_NextWave <= 0.0 && !g_QueueSpawning)
        {
            int previous = g_Tasks.Length;
            QueueFill(g_TrackedTarget, true);
            if (g_Tasks.Length > previous) QueueWake();
        }
    }
    else if (way != Refill_Waves && changed && hadTasks) QueueFill(g_TrackedTarget);
}

int QueueClassRoom(int role, int planned, int plannedControls = 0)
{
    if (g_EffectiveWeight[role] <= 0) return 0;
    if (IsControl(role) && ControlFull(plannedControls)) return 0;
    int room = g_EffectiveLimit[role] - g_LiveByClass[role] - planned;
    if (g_QueueWay.IntValue == Refill_Waves && g_SingleType < 0 && g_WaveClass.IntValue > 0)
    {
        int waveRoom = g_WaveClass.IntValue - g_BatchByClass[role] - planned;
        if (room > waveRoom) room = waveRoom;
    }
    return room > 0 ? room : 0;
}

void QueuePrune(int maxPending = 32)
{
    int allowed = g_TrackedTarget - g_LiveTotal;
    if (allowed > maxPending) allowed = maxPending;
    int before = g_Tasks.Length;
    int kept[CLASS_COUNT], to;
    SpawnTask task;
    for (int from = 0; from < g_Tasks.Length; from++)
    {
        g_Tasks.GetArray(from, task);
        if (to >= allowed) break;
        if (QueueClassRoom(task.type, kept[task.type], ControlCount(kept)) == 0)
        {
            if (g_QueueWay.IntValue != Refill_Individual) continue;
            // Retain the original deadline when a profile changes mid-countdown.
            task.type = PickWeightedClass(kept);
            if (task.type < 0) continue;
            task.attempts = 0;
        }
        g_Tasks.SetArray(to, task);
        kept[task.type]++;
        to++;
    }
    if (to != g_Tasks.Length) g_Tasks.Resize(to);
    if (g_QueueWay.IntValue == Refill_Waves) g_BatchDropped += before - to;
}

void QueueFill(int maxPending, bool delayed = false)
{
    int missing = BatchRoom(g_TrackedTarget, g_LiveTotal, maxPending) - g_Tasks.Length;
    if (missing <= 0) return;

    int planned[CLASS_COUNT];
    SpawnTask task;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, task);
        planned[task.type]++;
    }
    for (int i = 0; i < missing; i++)
    {
        task.type = PickWeightedClass(planned);
        if (task.type < 0) break;
        task.attempts = 0;
        task.second = false;
        task.readyAt = delayed ? QueueClock() + IndividualDelay() : 0.0;
        g_Tasks.PushArray(task);
        planned[task.type]++;
    }
}

int PickWeightedClass(const int planned[CLASS_COUNT])
{
    int weights[CLASS_COUNT], total;
    int strategy = g_SingleType < 0 ? (g_QueueWay.IntValue == Refill_Waves ? g_BatchClassPick : g_ClassPick.IntValue) : 0;
    int least = 1, limit = 1, choices;
    int controls = ControlCount(planned);
    int required = g_PairGoal && g_QueueWay.IntValue == Refill_Waves ? RequiredRole(controls) : 0;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        if (required && IsControl(i) != (required == 1)) continue;
        int slots = QueueClassRoom(i, planned[i], controls);
        if (slots <= 0) continue;
        weights[i] = g_EffectiveWeight[i] * (g_WeightScale.BoolValue ? slots : 1);
        if (g_QueueWay.IntValue == Refill_Waves && g_SingleType < 0)
            weights[i] = ReducedWeight(weights[i], planned[i], g_Penalty.IntValue);
        if (strategy > 0)
        {
            int used = g_LiveByClass[i] + planned[i], cap = g_EffectiveLimit[i];
            if (strategy == 1)
            {
                int diff = used * limit - least * cap;
                if (diff > 0)
                {
                    weights[i] = 0;
                    continue;
                }
                if (diff < 0)
                {
                    for (int j = 0; j < i; j++) weights[j] = 0;
                    total = choices = 0;
                    least = used;
                    limit = cap;
                }
            }
            else
            {
                float q = float(used) / float(cap);
                float factor = g_WeightScale.BoolValue ? 1.25 - 0.5 * q : 1.5 - q;
                weights[i] = RoundToNearest(float(weights[i]) * factor);
                if (weights[i] < 1) weights[i] = 1;
            }
        }
        choices++;
        total += weights[i];
    }
    if (total == 0) return -1;

    int roll = strategy == 1 && choices == 1 ? 1 : GetRandomInt(1, total);
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        roll -= weights[i];
        if (roll <= 0)
        {
            if (strategy && g_QueueDebug.IntValue == 2)
                LogMessage("[MS pick] strategy=%d class=%s occupied=%d/%d weight=%d/%d", strategy,
                    g_ClassNames[i], g_LiveByClass[i] + planned[i], g_EffectiveLimit[i], weights[i], total);
            return i;
        }
    }
    return -1;
}

public Action TimerWave(Handle timer)
{
    g_WaveTimer = null;
    if (!QueueCanRun()) return Plugin_Stop;

    if (g_SwitchTimer != null || QueueProtected()) return Plugin_Stop;
    int way = g_QueueWay.IntValue;
    bool first = !g_FirstWaveDone;
    bool forced = g_ForceBatch;
    bool shortCheck = g_RecheckAt > 0.0 && way == Refill_Waves && !first && !forced
        && QueueClock() < g_NextWave - 0.001;
    if (shortCheck)
    {
        // Refresh missed roster events without kicking bots or opening a wave.
        QueueReconcileRoster();
        if (g_DownPause.BoolValue) QueueCountDowned();
        if (QueueProtected()) return Plugin_Stop;
    }
    else
    {
        ExpireBatch(true);
        g_QueueRange.Update(g_QueueBase, g_QueueUpper, g_FirstWaveDone);
        g_FirstWaveDone = true;
        // Release dead infected bots once per normal check.
        for (int client = 1; client <= MaxClients; client++)
        {
            if (IsClientInGame(client) && IsFakeClient(client) && GetClientTeam(client) == 3
                && !IsPlayerAlive(client) && !IsClientInKickQueue(client))
                KickClient(client, "Release an infected bot slot");
        }
    }
    g_ForceBatch = false;
    g_RecheckAt = 0.0;
    g_RulesChanged = true;
    QueueApplyPlan(true);
    if (way == Refill_Waves && SkipBatch(first, forced))
    {
        QueueWake();
        if (shortCheck)
        {
            PlanRecheck();
            ArmWaveTimer();
        }
        else QueueScheduleWave(QueueDelay(g_LiveTotal, g_TrackedTarget), true);
        return Plugin_Stop;
    }
    g_NextWave = 0.0;
    QueueCloseMetricsWindow();
    if (way == Refill_Waves) OpenBatch(first);
    else QueueFill(g_TrackedTarget);
    QueueWake();
    if (way == Refill_All || way == Refill_Waves) QueueScheduleWave(QueueDelay(g_LiveTotal, g_TrackedTarget));
    else g_NextWave = 0.0;
    return Plugin_Stop;
}

void QueueScheduleTask(float delay, QueueWait reason, bool wake = false)
{
    if (g_FrozenAt >= 0.0 || g_SwitchTimer != null) return;
    if (!QueueCanRun() || !g_QueueTracking || g_QueueSpawning || g_Tasks.Length == 0) return;
    float now = GetGameTime();
    if (delay < TASK_SPACING) delay = TASK_SPACING;
    if (g_QueueWay.IntValue == Refill_Waves)
    {
        if (now + delay < g_BatchNext) delay = g_BatchNext - now;
        if (g_BatchUntil > 0.0 && now + delay > g_BatchUntil)
        {
            delay = g_BatchUntil - now;
            if (delay < TASK_SPACING) delay = TASK_SPACING;
        }
    }
    if (g_TaskTimer != null)
    {
        if (!wake || g_NextTask <= now + delay) return;
        delete g_TaskTimer;
    }

    g_QueueWait = reason;
    g_NextTask = now + delay;
    g_TaskTimer = CreateTimer(delay, TimerSpawnTask, _, TIMER_FLAG_NO_MAPCHANGE);
}

void QueueWake()
{
    // Start a new batch or reconsider blocked capacity. Never shorten a seek backoff.
    bool wake = g_QueueWait == Wait_Quota || g_QueueWait == Wait_Protected || g_QueueWay.IntValue == Refill_Individual;
    QueueScheduleTask(TASK_SPACING, Wait_Ready, wake);
}

void QueueWakeForSlot()
{
    if (g_QueueWait == Wait_Slots)
        QueueScheduleTask(TASK_SPACING, Wait_Ready, true);
}

void QueueWakeForRecipient()
{
    g_RecipientExpires = 0.0;
    if (g_DownPause.BoolValue) QueueCountDowned();
    if (QueueProtected()) return;
    if (g_QueueWait == Wait_Protected) QueueWake();
    if (g_QueueWait == Wait_Survivor)
        QueueScheduleTask(TASK_SPACING, Wait_Ready, true);
}

bool CanTargetSurvivor(int client)
{
    return client > 0 && IsClientInGame(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client)
        && !GetEntProp(client, Prop_Send, "m_isIncapacitated");
}

void RefreshRecipients(float now)
{
    g_Leader = g_Alternate = 0;
    g_Tail = 0;
    float sum;
    int count;
    float first = -1.0, second = -1.0, last = -1.0;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivorQueueRole(g_Roles[client]) || !CanTargetSurvivor(client)) continue;
        float flow = L4D2Direct_GetFlowDistance(client);
        if (flow < 0.0) continue;
        sum += flow;
        count++;
        if (last < 0.0 || flow < last)
        {
            last = flow;
            g_Tail = client;
        }
        if (flow > first)
        {
            g_Alternate = g_Leader;
            second = first;
            g_Leader = client;
            first = flow;
        }
        else if (flow > second)
        {
            g_Alternate = client;
            second = flow;
        }
    }
    g_Rusher = g_Leader > 0 && first - last > g_RushDistance.FloatValue;
    float average = count > 0 ? sum / float(count) : 0.0;
    g_LeadGap = first - average;
    g_TailGap = average - last;
    g_RecipientExpires = now + RECIPIENT_CACHE_TIME;
}

int QueueRecipient(float now, int attempts)
{
    if (g_RecipientExpires <= now || (g_Leader > 0 && !CanTargetSurvivor(g_Leader)))
        RefreshRecipients(now);
    if (g_Leader == 0)
    {
        // Without flow data every standing survivor is still a valid anchor.
        for (int i = 0; i < MaxClients; i++)
        {
            g_FallbackCursor = g_FallbackCursor % MaxClients + 1;
            if (CanTargetSurvivor(g_FallbackCursor)) return g_FallbackCursor;
        }
        return 0;
    }
    if (attempts % 2 == 1 && CanTargetSurvivor(g_Alternate)) return g_Alternate;
    return VariableRecipient(g_Leader, attempts);
}

int ReadyTask(float now, float &wait)
{
    float hold[2];
    int preferred[2];
    if (g_SyncActive) PlanSync(now, true, hold, preferred);
    SpawnTask candidate;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, candidate);
        if (QueueClassRoom(candidate.type, 0) == 0) continue;
        float due = g_SyncActive ? SyncDue(candidate, hold) : TaskDue(candidate);
        if (due <= now)
        {
            int h = candidate.second ? 1 : 0;
            return g_SyncActive && preferred[h] >= 0 ? preferred[h] : i;
        }
        float until = due - now;
        if (wait == 0.0 || until < wait) wait = until;
    }
    return -1;
}

float RetryDelay(int failures)
{
    if (failures <= 1) return 0.20;
    if (failures <= 2) return 0.45;
    if (failures <= 3) return 0.90;
    if (failures <= 4) return 1.8;
    return 3.0;
}

float SeekCooldown(int failures)
{
    if (failures <= 2) return TASK_SPACING;
    if (failures <= 4) return 0.25;
    if (failures <= 6) return 0.5;
    return 1.0;
}

public Action TimerSpawnTask(Handle timer)
{
    g_TaskTimer = null;
    if (!QueueCanRun() || g_SwitchTimer != null || QueueProtected()) return Plugin_Stop;
    if (ExpireBatch()) return Plugin_Stop;
    if (g_TrackedTarget != QueueTarget()) g_RulesChanged = true;
    QueueApplyPlan();
    if (g_Tasks.Length == 0)
    {
        g_QueueWait = Wait_Wave;
        return Plugin_Stop;
    }

    if (g_LiveTotal >= g_TrackedTarget)
    {
        QueueScheduleTask(TASK_WAIT_POLL, Wait_Quota);
        return Plugin_Stop;
    }
    if (GetClientCount(false) >= MaxClients - g_Reserve.IntValue)
    {
        BatchBlocked("预留后服务器槽位不足");
        QueueScheduleTask(TASK_WAIT_POLL, Wait_Slots);
        return Plugin_Stop;
    }

    float now = GetGameTime();
    if (now < g_BatchNext)
    {
        QueueScheduleTask(g_BatchNext - now, Wait_Ready);
        return Plugin_Stop;
    }
    if (g_SeekNotBefore > now)
    {
        QueueScheduleTask(g_SeekNotBefore - now, Wait_Backoff);
        return Plugin_Stop;
    }

    SpawnTask task;
    float wait;
    int index = ReadyTask(now, wait);
    if (index < 0)
    {
        QueueScheduleTask(wait > 0.0 ? wait : TASK_WAIT_POLL, wait > 0.0 ? Wait_Backoff : Wait_Quota);
        return Plugin_Stop;
    }

    g_Tasks.GetArray(index, task);
    int client = QueueRecipient(now, task.attempts);
    if (client == 0)
    {
        BatchBlocked("没有可行动的生还者");
        QueueScheduleTask(TASK_WAIT_POLL, Wait_Survivor);
        return Plugin_Stop;
    }

    if (g_FinaleLive && task.attempts < 2) g_QueueDirection = 2;
    else if (task.attempts >= 2) g_QueueDirection = -1;
    else if (g_Leader == 0) g_QueueDirection = -1;
    else g_QueueDirection = g_Rusher ? 7 : 9;

    float pos[3];
    int zombie;
    g_QueueSpawning = true;
    bool diagnostics = g_QueueDebug.BoolValue;
    float started = diagnostics ? GetEngineTime() : 0.0;
    if (g_SyncActive)
    {
        int half = task.second ? 1 : 0;
        if (IsControl(task.type)) g_TriedLead[half] = true;
        else g_TriedSupport[half] = true;
    }
    bool found = FindSpawnPosition(client, task.type, task.attempts, pos, task.second);
    float elapsed;
    if (diagnostics)
    {
        elapsed = (GetEngineTime() - started) * 1000.0;
        QueueRecordSearch(found, elapsed);
    }
    int spawnedType = task.type;
    if (found)
    {
        zombie = L4D2_SpawnSpecial(task.type + 1, pos, NULL_VECTOR);
    }
    // A spawn may deliver player_spawn synchronously. Confirm the result here
    // as well, without allowing either callback to schedule work mid-attempt.
    bool success = zombie > 0 && zombie <= MaxClients && IsClientInGame(zombie) && GetClientTeam(zombie) == 3;
    if (success)
    {
        int actual = ReadQueueRole(zombie);
        if (actual == 0) actual = task.type + 1;
        SetQueueRole(zombie, actual);
        TrackQueueSpawn(zombie, pos);
        if (actual != task.type + 1)
        {
            g_TasksNeedPrune = true;
            if (actual > 0 && actual <= CLASS_COUNT) spawnedType = actual - 1;
        }
    }
    g_QueueSpawning = false;

    if (diagnostics) RecordPlacement(client, task.type, pos, found, success, elapsed);
    g_Tasks.Erase(index);
    if (success)
    {
        if (g_QueueWay.IntValue == Refill_Waves)
        {
            BatchSuccess(spawnedType);
            if (g_SyncActive) RegisterLeader(zombie, spawnedType, task.second ? 1 : 0);
            if ((g_BatchSeparation > 0 || g_BatchSpread > 0) && g_PointCount < sizeof(g_BatchPoints))
            {
                g_BatchPoints[g_PointCount] = pos;
                g_PointSecond[g_PointCount] = task.second;
                g_PointCount++;
            }
        }
        if (diagnostics) g_SeekSpawned++;
        g_FailedSeekStreak = 0;
        g_SeekNotBefore = 0.0;
    }
    else
    {
        if (found) BatchBlocked("已找到出生点，引擎生成失败");
        else if (LocatorMode() == 4 && g_RouteFront.BoolValue) BatchBlocked("未找到符合要求的路线前方出生点");
        else BatchBlocked("未找到符合要求的出生点");
        task.attempts++;
        task.readyAt = now + RetryDelay(task.attempts);
        g_Tasks.PushArray(task);
        if (g_FailedSeekStreak < 7) g_FailedSeekStreak++;
        g_SeekNotBefore = now + SeekCooldown(g_FailedSeekStreak);
        if (g_SyncActive && IsControl(task.type)) RecheckAfterMiss(now);
    }
    if (g_Tasks.Length > 0)
        QueueScheduleTask(success ? TASK_SPACING : SeekCooldown(g_FailedSeekStreak), success ? Wait_Ready : Wait_Backoff);
    else g_QueueWait = Wait_Wave;
    return Plugin_Stop;
}

void QueueResetMetrics()
{
    ResetPlacementStats();
    g_SeekAttempts = g_SeekFound = g_SeekSpawned = g_LastAttempts = g_LastFound = g_LastSpawned = 0;
    g_SeekMillis = g_SeekWorst = g_LastSeekMillis = g_LastSeekWorst = 0.0;
}

void QueueRecordSearch(bool found, float millis)
{
    g_SeekAttempts++;
    if (found) g_SeekFound++;
    g_SeekMillis += millis;
    if (millis > g_SeekWorst) g_SeekWorst = millis;
}

void QueueCloseMetricsWindow()
{
    g_LastAttempts = g_SeekAttempts;
    g_LastFound = g_SeekFound;
    g_LastSpawned = g_SeekSpawned;
    g_LastSeekMillis = g_SeekMillis;
    g_LastSeekWorst = g_SeekWorst;
    g_SeekAttempts = g_SeekFound = g_SeekSpawned = 0;
    g_SeekMillis = g_SeekWorst = 0.0;
}

void QueueStatus(int client, bool detailed)
{
    char timing[64], state[100], mode[72];
    if (g_QueueWay.IntValue == Refill_Individual)
    {
        Format(timing, sizeof(timing), "%.1f–%.1fs", g_DeathLow.FloatValue, g_DeathHigh.FloatValue);
        strcopy(mode, sizeof(mode), "每只独立计时");
    }
    else if (g_DifficultyScale.BoolValue && g_Difficulty != null)
    {
        FormatSeconds(QueueDelay(g_LiveTotal, QueueTarget()), timing, sizeof(timing));
        strcopy(mode, sizeof(mode), "按难度");
    }
    else
    {
        float high = g_TimeMax.FloatValue, low = g_TimeMin.FloatValue;
        if (low >= high)
        {
            FormatSeconds(high, timing, sizeof(timing));
            strcopy(mode, sizeof(mode), "固定");
        }
        else
        {
            char a[24], b[24];
            FormatSeconds(low, a, sizeof(a));
            FormatSeconds(high, b, sizeof(b));
            a[strlen(a) - 1] = 0;
            Format(timing, sizeof(timing), "%s–%s", a, b);
            strcopy(mode, sizeof(mode), g_TimeMode.IntValue == 0 ? "随机" : (g_TimeMode.IntValue == 1 ? "在场越多间隔越长" : "在场越多间隔越短"));
        }
    }
    if (g_RoundOver) strcopy(state, sizeof(state), "回合已结束");
    else if (QueueTarget() == 0) strcopy(state, sizeof(state), "等待真人加入生还者队");
    else if (!g_FirstWaveDone)
    {
        char first[24];
        FormatSeconds(g_FirstTime.FloatValue, first, sizeof(first));
        Format(state, sizeof(state), "%s首波等待设为 %s", g_QueueTracking ? "" : "等待出门，", first);
    }
    else if (!g_QueueTank.BoolValue && g_TankCount > 0) strcopy(state, sizeof(state), "坦克在场，暂停补特");
    else if (g_DownPause.BoolValue && g_DownedCount >= g_DownLimit.IntValue) strcopy(state, sizeof(state), "倒地保护，暂停补特");
    else if (g_QueueWait == Wait_Slots) strcopy(state, sizeof(state), "预留后服务器槽位不足");
    else if (g_QueueWait == Wait_Survivor) strcopy(state, sizeof(state), "等待可用的选点目标");
    else if (g_QueueWay.IntValue == Refill_Individual && g_Tasks.Length && EarliestTask() > 0.0) strcopy(state, sizeof(state), "等待单只计时结束或重试");
    else if (g_SecondGate > QueueClock() && EarliestTask() >= g_SecondGate - QueueClock()) strcopy(state, sizeof(state), "等待第二批开放或重试");
    else if (g_SyncActive && g_QueueWait == Wait_Backoff) strcopy(state, sizeof(state), "等待协同放行或重试");
    else if (g_QueueWait == Wait_Backoff) strcopy(state, sizeof(state), "等待再次尝试生成");
    else if ((g_QueueWay.IntValue == Refill_Shared || g_QueueWay.IntValue == Refill_Individual) && g_NextWave <= 0.0 && !g_Tasks.Length && g_LiveTotal >= g_TrackedTarget) strcopy(state, sizeof(state), "已达上限，等待特感死亡");
    else if (g_QueueWay.IntValue == Refill_Waves && !g_Tasks.Length && g_NextWave > 0.0)
        strcopy(state, sizeof(state), g_SkippedFor > 0 ? "等待在场空位" : "等待下次开波检查");
    else if (g_QueueWait == Wait_Quota || (!g_Tasks.Length && !QueueHasClassRoom()))
        strcopy(state, sizeof(state), "已达总上限或职业配额");
    ReplyToCommand(client, "[补位] %s｜间隔 %s（%s）%s%s", g_WayLabels[g_QueueWay.IntValue],
        timing, mode, state[0] ? "｜" : "", state);
    if ((g_SecondGate > 0.0 || g_SyncActive) && g_Tasks.Length) PrintSplitStatus(client);
    if (!detailed) return;
    ShowPopulation(client, false);
    PrintWaveStatus(client);
    if (g_QueueWay.IntValue != Refill_Individual && (!g_DifficultyScale.BoolValue || g_Difficulty == null) && g_TimeMin.FloatValue > g_TimeMax.FloatValue)
        ReplyToCommand(client, "[补位间隔] 下限 %.2fs 高于上限 %.2fs，当前按上限计时。", g_TimeMin.FloatValue, g_TimeMax.FloatValue);
    ReportPlacementRange(client);
    char type[64];
    QueueTypeName(type, sizeof(type));
    ReplyToCommand(client, "[职业组合] %s", type);
    if (g_IdleRefillTimer != null) ReplyToCommand(client, "[特感清理] 清理后已安排补位。");


    if (g_QueueDebug.BoolValue)
    {
        PrintPlacementStats(client);
        ReplyToCommand(client, "[寻位·上个周期] 尝试 %d｜找到 %d｜生成 %d｜总耗时 %.2fms｜最慢 %.2fms",
            g_LastAttempts, g_LastFound, g_LastSpawned, g_LastSeekMillis, g_LastSeekWorst);
        ReplyToCommand(client, "[寻位·本周期] 尝试 %d｜找到 %d｜生成 %d｜总耗时 %.2fms｜最慢 %.2fms",
            g_SeekAttempts, g_SeekFound, g_SeekSpawned, g_SeekMillis, g_SeekWorst);
    }
}

bool QueueHasClassRoom()
{
    if (g_LiveTotal >= g_TrackedTarget) return false;
    for (int i = 0; i < CLASS_COUNT; i++)
        if (QueueClassRoom(i, 0) > 0) return true;
    return false;
}

void QueueClearTasks()
{
    ResetFormation();
    g_BatchNext = g_BatchUntil = 0.0;
    delete g_TaskTimer;
    delete g_IdleRefillTimer;
    g_Tasks.Clear();
    g_QueueWait = Wait_Wave;
    g_SeekNotBefore = g_NextTask = 0.0;
    g_FailedSeekStreak = 0;
}

void QueueForceWave(float seconds)
{
    // An explicit admin start can bypass the initial safe-area wait.
    g_QueueManual = true;
    delete g_SwitchTimer;
    QueueEnsureTracking();
    if (g_QueueWay.IntValue == Refill_Waves) g_BatchDropped += g_Tasks.Length;
    QueueClearTasks();
    g_SkippedFor = 0;
    g_RecheckAt = 0.0;
    g_ForceBatch = g_QueueWay.IntValue == Refill_Waves;
    QueueProtected();
    if (seconds < 0.0) seconds = g_QueueWay.IntValue == Refill_Individual ? IndividualDelay() : QueueDelay(g_LiveTotal, QueueTarget());
    QueueScheduleWave(seconds);
}

void QueueResetSpawns()
{
    QueueForceWave(g_QueueWay.IntValue == Refill_Individual ? IndividualDelay() : QueueDelay(0, QueueTarget()));
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client) && IsFakeClient(client) && GetClientTeam(client) == 3 && IsPlayerAlive(client))
        {
            int type = GetEntProp(client, Prop_Send, "m_zombieClass");
            if (type >= 1 && type <= CLASS_COUNT) ForcePlayerSuicide(client);
        }
    }
}

void QueueChangeType(int type, bool random)
{
    static const int modes[CLASS_COUNT] = { 4, 2, 6, 3, 5, 1 };
    if (random && g_QueueTypeRandom.BoolValue) QueueRollType();
    else if (random) g_QueueTypeRandom.BoolValue = true;
    else
    {
        g_QueueType.IntValue = type < 0 ? 7 : modes[type];
        g_QueueTypeRandom.BoolValue = false;
    }
}

void QueueReadType()
{
    static const int types[7] = { 5, 1, 3, 0, 4, 2, -1 };
    bool random = g_QueueTypeRandom.BoolValue;
    bool wasRandom = g_RandomType;
    g_RandomType = random;
    if (random)
    {
        if (!wasRandom) QueueRollType();
        return;
    }
    g_SingleType = types[g_QueueType.IntValue - 1];
    if (g_QueueTracking) QueueRulesChanged();
}

void QueueRollType()
{
    if (g_TypeBagAt >= CLASS_COUNT)
    {
        for (int i = 0; i < CLASS_COUNT; i++) g_TypeBag[i] = i;
        SortIntegers(g_TypeBag, CLASS_COUNT, Sort_Random);
        g_TypeBagAt = 0;
    }
    g_SingleType = g_TypeBag[g_TypeBagAt++];
    if (g_QueueTracking) QueueRulesChanged();
}

void QueueTypeName(char[] label, int size)
{
    if (g_SingleType < 0) strcopy(label, size, "混合");
    else if (g_RandomType) Format(label, size, "随机单职业（本回合 %s）", g_ClassLabels[g_SingleType]);
    else Format(label, size, "%s", g_ClassLabels[g_SingleType]);
}

int InactiveVictim(int client, int role)
{
    switch (role)
    {
        case 1: return GetEntPropEnt(client, Prop_Send, "m_tongueVictim");
        case 3: return GetEntPropEnt(client, Prop_Send, "m_pounceVictim");
        case 5: return GetEntPropEnt(client, Prop_Send, "m_jockeyVictim");
        case 6:
        {
            int victim = GetEntPropEnt(client, Prop_Send, "m_pummelVictim");
            return victim > 0 ? victim : GetEntPropEnt(client, Prop_Send, "m_carryVictim");
        }
    }
    return 0;
}

public Action TimerInactiveSpecials(Handle timer)
{
    if (!BehaviorCanRun())
    {
        g_InactiveTimer = null;
        return Plugin_Stop;
    }

    bool queue = g_Active == Mode_Queue;
    if (queue)
    {
        QueueReconcileRoster();
        if (g_TrackedTarget != QueueTarget()) QueueRulesChanged();
        if (g_DownPause.BoolValue) QueueCountDowned();
        QueueProtected();
        if (g_RulesChanged || g_QueueWay.IntValue == Refill_Individual) QueueApplyPlan();
    }
    if (!g_IdleEnabled.BoolValue) return Plugin_Continue;
    float now = GetGameTime();
    bool cleared;
    for (int client = 1; client <= MaxClients; client++)
    {
        int role = queue ? g_Roles[client] : ReadQueueRole(client);
        if (role < 1 || role > CLASS_COUNT || !IsFakeClient(client)) continue;
        bool pinning = InactiveVictim(client, role) > 0;
        float origin[3];
        bool stuck = StalledBehindWall(client, now, pinning, origin);
        if (!stuck && (pinning || GetEntProp(client, Prop_Send, "m_hasVisibleThreats")))
        {
            g_LastThreat[client] = now;
            continue;
        }
        if (!stuck && now - g_LastThreat[client] < g_InactiveTime.FloatValue) continue;
        if (queue && stuck)
        {
            if (RiskEnabled()) RecordStallIncident(client, origin, now);
            AvoidStalledSpawn(client, origin, now);
            g_StallClears++;
        }
        ForcePlayerSuicide(client);
        cleared = true;
    }
    if (queue && cleared && g_QueueWay.IntValue <= Refill_Shared && g_FirstWaveDone && g_IdleRefillTimer == null)
        g_IdleRefillTimer = CreateTimer(IDLE_REFILL_TIME, TimerIdleRefill, _, TIMER_FLAG_NO_MAPCHANGE);
    return Plugin_Continue;
}

public Action TimerIdleRefill(Handle timer)
{
    g_IdleRefillTimer = null;
    if (QueueCanRun() && g_FirstWaveDone && g_QueueWay.IntValue <= Refill_Shared && g_SwitchTimer == null)
    {
        QueueApplyPlan();
        QueueFill(g_TrackedTarget);
        QueueWake();
    }
    return Plugin_Stop;
}

void QueueCountDowned()
{
    g_DownedCount = 0;
    for (int client = 1; client <= MaxClients; client++)
        if (IsSurvivorQueueRole(g_Roles[client]) && IsClientInGame(client) && IsPlayerAlive(client)
            && GetEntProp(client, Prop_Send, "m_isIncapacitated")) g_DownedCount++;
}

void QueueDeathRefill(int role)
{
    if (role < 1 || role > CLASS_COUNT || !g_FirstWaveDone || !g_QueueTracking || !QueueCanRun() || g_SwitchTimer != null) return;
    if (g_QueueWay.IntValue == Refill_Individual)
    {
        QueueApplyPlan();
        return;
    }
    if (g_QueueWay.IntValue != Refill_Shared) return;
    float delay = QueueDelay(g_LiveTotal, QueueTarget());
    if (g_NextWave <= 0.0 || g_NextWave > QueueClock() + delay) QueueScheduleWave(delay);
}
