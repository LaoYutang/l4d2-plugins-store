// SPDX-License-Identifier: GPL-3.0-or-later
// Quantity is a simultaneous cap. Only opening a new wave grants a batch.
enum
{
    Refill_All,
    Refill_Shared,
    Refill_Waves,
    Refill_Individual
}
char g_WayLabels[][] = {"定时补满", "死亡后一起补", "按波次刷特", "每只单独计时"};
ConVar g_FirstLow, g_FirstHigh, g_WaveLow, g_WaveHigh;
ConVar g_DeathLow, g_DeathHigh, g_Penalty, g_ControlCap;
int g_BatchIndex, g_BatchDraw, g_BatchCarry, g_BatchNew, g_BatchSpawned, g_BatchDropped;
float g_FrozenAt = -1.0;
Handle g_SwitchTimer;
ConVar g_WaveSlots, g_WaveGap, g_WaveWindow, g_WaveClass;
int g_BatchByClass[CLASS_COUNT], g_BatchTimedOut, g_BatchCut, g_BatchShort;
int g_LastFree, g_SkippedFor;
bool g_ForceBatch;
float g_BatchUntil, g_BatchNext;
char g_PriorBatch[320], g_LastBlock[72];
ConVar g_Recheck, g_WaveControl;
float g_RecheckAt;
char g_ShortReason[192];

ConVar g_WavePattern, g_SecondAt, g_WaveOrder, g_VariablePick, g_WaveSeparation;
// Only an actual opening snapshots the next formation. A failed slot check
// keeps both the gate and the successful origins of the previous wave.
float g_SecondGate, g_BatchPoints[32][3];
int g_PointCount, g_BatchSeparation;
int g_BatchSpread;
bool g_PointSecond[32];
ConVar g_SpreadMode;
ConVar g_RiskAvoid;
bool g_BatchRisk;
bool RiskEnabled()
{
    return (g_QueueWay.IntValue == Refill_Waves ? g_BatchRisk : g_RiskAvoid.BoolValue)
        && g_PathCheck.BoolValue && g_IdleEnabled.BoolValue;
}
ConVar g_PairMode;
int g_PairGoal, g_PairCapacity;
ConVar g_CloseBias;
ConVar g_TeamBias;
bool g_BatchClose, g_BatchTeam;
ConVar g_ClassPick, g_SyncWait;
int g_BatchPick, g_BatchClassPick;
bool g_SyncActive, g_Released[2], g_Led[2], g_TriedLead[2], g_TriedSupport[2];
float g_SyncUntil[2];
int g_SyncUser[MAXPLAYERS + 1], g_SyncWave[MAXPLAYERS + 1], g_SyncHalf[MAXPLAYERS + 1], g_SyncRole[MAXPLAYERS + 1];

void ResetFormation()
{
    g_SecondGate = 0.0;
    g_PointCount = g_BatchSeparation = 0;
    g_PairGoal = g_PairCapacity = 0;
    g_BatchSpread = 0;
    g_BatchRisk = false;
    g_BatchClose = g_BatchTeam = false;
    g_BatchPick = g_BatchClassPick = 0;
    if (g_SyncActive)
        for (int i = 1; i <= MaxClients; i++) g_SyncUser[i] = 0;
    g_SyncActive = false;
    for (int h = 0; h < 2; h++)
    {
        g_Released[h] = g_Led[h] = g_TriedLead[h] = g_TriedSupport[h] = false;
        g_SyncUntil[h] = 0.0;
    }
}

float TaskDue(SpawnTask task)
{
    return task.second && g_SecondGate > task.readyAt ? g_SecondGate : task.readyAt;
}

void PrioritizeSupport(int slot, float now)
{
    SpawnTask support, other;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, support);
        if (IsControl(support.type) || support.readyAt > now || (slot > 0 && i == 0)) continue;
        // Stable move, including when the next support was in the first half.
        int step = i < slot ? 1 : -1;
        for (int j = i; j != slot; j += step)
        {
            g_Tasks.GetArray(j + step, other);
            g_Tasks.SetArray(j, other);
        }
        g_Tasks.SetArray(slot, support);
        return;
    }
}

// Reserve leaders across both halves before assigning support. Move complete
// tasks, including the retry deadline of any task carried from an older wave.
int ReserveRole(bool control, float gate, bool used[32])
{
    SpawnTask task;
    int choice = -1;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        if (used[i]) continue;
        g_Tasks.GetArray(i, task);
        if (IsControl(task.type) != control) continue;
        if (choice < 0) choice = i;
        if (task.readyAt <= gate)
        {
            choice = i;
            break;
        }
    }
    if (choice >= 0) used[choice] = true;
    return choice;
}

void ArrangeLeaders(int first, bool split, float now)
{
    bool used[32];
    int halves = split ? 2 : 1;
    int lead[2], support[2];
    for (int h = 0; h < halves; h++)
        lead[h] = ReserveRole(true, h ? g_SecondGate : now, used);
    for (int h = 0; h < halves; h++)
        support[h] = (g_SyncActive || h < g_PairGoal) ? ReserveRole(false, h ? g_SecondGate : now, used) : -1;

    SpawnTask ordered[32];
    int cursor, out;
    for (int h = 0; h < halves; h++)
    {
        int end = h ? g_Tasks.Length : first;
        if (lead[h] >= 0) g_Tasks.GetArray(lead[h], ordered[out++]);
        if (support[h] >= 0) g_Tasks.GetArray(support[h], ordered[out++]);
        while (out < end)
        {
            while (used[cursor]) cursor++;
            g_Tasks.GetArray(cursor++, ordered[out++]);
        }
    }
    for (int i = 0; i < out; i++) g_Tasks.SetArray(i, ordered[i]);
}

void ArrangeBatch()
{
    int count = g_Tasks.Length;
    bool split = g_WavePattern.BoolValue && count >= 4;
    int first = split ? count / 2 : count;
    float now = QueueClock();
    g_BatchPick = g_VariablePick.IntValue;
    g_BatchRisk = g_RiskAvoid.BoolValue;
    g_BatchClose = g_CloseBias.BoolValue;
    g_BatchTeam = g_TeamBias.BoolValue;
    g_BatchSpread = g_BatchPick == 2 ? g_SpreadMode.IntValue : 0;
    if (!split && g_BatchSpread == 2) g_BatchSpread = 1;
    g_BatchSeparation = g_BatchPick ? g_WaveSeparation.IntValue : 0;
    int order = g_SingleType < 0 ? g_WaveOrder.IntValue : 0;
    if (order == 1 && count)
    {
        PrioritizeSupport(0, now);
        if (split) PrioritizeSupport(first, now);
    }
    if (split) g_SecondGate = now + g_SecondAt.FloatValue;
    if (order >= 2 && count)
    {
        float wait = g_SyncWait.FloatValue;
        g_SyncActive = order == 3 && wait > 0.0;
        if (g_SyncActive)
        {
            g_SyncUntil[0] = now + wait;
            if (split) g_SyncUntil[1] = g_SecondGate + wait;
        }
        ArrangeLeaders(first, split, now);
    }
    SpawnTask task;
    for (int i = 0; i < count; i++)
    {
        g_Tasks.GetArray(i, task);
        task.second = i >= first;
        g_Tasks.SetArray(i, task);
    }
}

void ReleaseSupport(int half, const char[] why)
{
    if (g_Released[half]) return;
    g_Released[half] = true;
    if (g_QueueDebug.IntValue == 2)
        LogMessage("[MS sync] wave=%d batch=%d release=%s", g_BatchIndex, half + 1, why);
}

bool CurrentLeader(int client)
{
    return client > 0 && g_SyncUser[client] > 0 && g_SyncWave[client] == g_BatchIndex
        && ReadQueueRole(client) == g_SyncRole[client] && IsFakeClient(client)
        && GetClientUserId(client) == g_SyncUser[client];
}

void RegisterLeader(int client, int type, int half)
{
    if (!IsControl(type) || !IsFakeClient(client) || ReadQueueRole(client) != type + 1) return;
    g_Led[half] = true;
    g_SyncUser[client] = GetClientUserId(client);
    g_SyncWave[client] = g_BatchIndex;
    g_SyncHalf[client] = half;
    g_SyncRole[client] = type + 1;
}

// All four events identify the acting SI by userid. Never spawn in the hook.
public void EventBatchAction(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_SyncActive || !g_QueueTracking || g_FrozenAt >= 0.0 || !g_Tasks.Length || !QueueCanRun()) return;
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!CurrentLeader(client)) return;
    int half = g_SyncHalf[client];
    if (g_Released[half] || (half && QueueClock() < g_SecondGate)) return;
    int role = StrEqual(name, "charger_charge_start") ? 6 : (StrEqual(name, "lunge_pounce") ? 3 :
        (StrEqual(name, "tongue_grab") ? 1 : (StrEqual(name, "jockey_ride") ? 5 : 0)));
    if (role != g_SyncRole[client]) return;
    ReleaseSupport(half, name);
    QueueScheduleTask(TASK_SPACING, Wait_Ready, true);
}

bool LiveLeader(int half)
{
    if (!g_Led[half]) return false;
    for (int i = 1; i <= MaxClients; i++)
        if (g_SyncHalf[i] == half && CurrentLeader(i)) return true;
    return false;
}

bool TightWindow(float until, int second)
{
    if (g_BatchUntil <= 0.0) return false;
    float end = g_NextWave > 0.0 && g_NextWave < g_BatchUntil ? g_NextWave : g_BatchUntil;
    float gap = g_WaveGap.FloatValue;
    if (until < g_BatchNext) until = g_BatchNext;
    if (until < g_SeekNotBefore) until = g_SeekNotBefore;
    float last = until + float(g_Tasks.Length - 1) * gap;
    if (second && g_SecondGate + float(second - 1) * gap > last)
        last = g_SecondGate + float(second - 1) * gap;
    return last + 0.0001 >= end;
}

// Share a read-only projection with /sinfo. Only the spawn scheduler latches
// a release. A blocked support cannot hide a ready control or the next half.
void PlanSync(float now, bool commit, float hold[2], int preferred[2])
{
    int control[2] = {-1, -1}, helper[2] = {-1, -1}, second;
    bool pending[2];
    SpawnTask task;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, task);
        int h = task.second ? 1 : 0;
        second += h;
        if (h && now < g_SecondGate) continue;
        if (QueueClassRoom(task.type, 0) == 0) continue;
        bool ctrl = IsControl(task.type);
        if (!ctrl) pending[h] = true;
        if (task.readyAt > now) continue;
        if (ctrl && control[h] < 0) control[h] = i;
        if (!ctrl && helper[h] < 0) helper[h] = i;
    }
    for (int h = 0; h < 2; h++)
    {
        preferred[h] = -1;
        if (!pending[h] || g_TriedSupport[h]) continue;
        // Keep the first control attempt even under a tight window. Once
        // released, repeated misses must not take the helper's turn.
        if (!g_TriedLead[h] && control[h] >= 0 && !g_Released[h]) preferred[h] = control[h];
        if (!g_Released[h])
        {
            bool missing = control[h] < 0 && !LiveLeader(h);
            bool timeout = now >= g_SyncUntil[h];
            if (!missing && !timeout && !TightWindow(g_SyncUntil[h], second))
            {
                hold[h] = g_SyncUntil[h];
                continue;
            }
            if (commit) ReleaseSupport(h, missing ? "no-control" : (timeout ? "timeout" : "window"));
        }
        if (preferred[h] < 0) preferred[h] = helper[h];
    }
}

float SyncDue(SpawnTask task, const float hold[2])
{
    float due = TaskDue(task);
    float gate = hold[task.second ? 1 : 0];
    return gate > due && !IsControl(task.type) ? gate : due;
}

void RecheckAfterMiss(float now)
{
    // Global seek backoff can outlast a task's retry. Latch the release now
    // if the last eligible control just moved to the retry queue.
    float hold[2];
    int preferred[2];
    PlanSync(now, true, hold, preferred);
}

void PrintSplitStatus(int client)
{
    int second;
    SpawnTask task;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, task);
        if (task.second) second++;
    }
    char state[96];
    float left = g_SecondGate - QueueClock();
    if (!second) strcopy(state, sizeof(state), "第二批无剩余任务");
    else if (left > 0.0) Format(state, sizeof(state), "第二批 %.1fs 后可出场", left);
    else strcopy(state, sizeof(state), "第二批已开放");
    if (g_SyncActive)
    {
        float hold[2];
        int preferred[2];
        PlanSync(QueueClock(), false, hold, preferred);
        char firstState[64], secondState[64];
        strcopy(firstState, sizeof(firstState), hold[0] > 0.0 ? "首批辅助等待中" : "首批无需再等");
        if (g_SecondGate <= 0.0)
        {
            ReplyToCommand(client, "[第 %d 波] 排队 %d 只｜%s%s", g_BatchIndex, g_Tasks.Length, firstState, g_FrozenAt >= 0.0 ? "（暂停）" : "");
            return;
        }
        if (!second || left > 0.0) strcopy(secondState, sizeof(secondState), state);
        else strcopy(secondState, sizeof(secondState), hold[1] > 0.0 ? "二批辅助等待中" : "二批无需再等");
        Format(state, sizeof(state), "%s / %s", firstState, secondState);
    }
    ReplyToCommand(client, "[第 %d 波] 首批排队 %d 只｜二批排队 %d 只｜%s%s", g_BatchIndex,
        g_Tasks.Length - second, second, state, g_FrozenAt >= 0.0 ? "（暂停）" : "");
}

void InitWaves()
{
    g_SpreadMode = Setting("ss_wave_spread_mode", "0", "独立波次使用职业战术择优时的方向偏好。0 关闭，1 同批分向，2 两批错开。单批时 2 按 1 执行。可能仍走同一出口。", 0.0, 2.0);
    g_RiskAvoid = Setting("ss_repeat_stall_avoid", "0", "可变寻位的两种择优策略可用。1 降低重复隔墙受阻区域附近的选点优先级，0 关闭。需同时开启路径检查和自动清理。", 0.0, 1.0);
    g_PairMode = Setting("ss_wave_pair_mode", "0", "协同进攻时如何编组。0 沿用抽取，1 整波尽量一控一辅，2 每批尽量一控一辅。名额不足时不额外增刷。", 0.0, 2.0);
    g_CloseBias = Setting("ss_variable_close", "0", "职业战术择优时的距离偏好。0 沿用职业偏好，1 近距突袭。只将理想位置在距离区间内的比例乘以 0.75，保留上下限。", 0.0, 1.0);
    g_TeamBias = Setting("ss_variable_team", "0", "职业战术择优时的评分方式。0 按选点目标，1 按队员位置给覆盖多人区域加分。查路目标和路线前方的判断不变。", 0.0, 1.0);
    g_WavePattern = Setting("ss_wave_pattern", "0", "独立波次的出场节奏。0 连续，1 两段。实际安排少于 4 只时不拆批，奇数时第二批多 1 只。", 0.0, 1.0);
    g_SecondAt = Setting("ss_wave_second_at", "2.6", "两段出场时，第二批从开波后第几秒起可以生成。两批共用生成间隔和时限。", 0.1, 60.0);
    g_SyncWait = Setting("ss_wave_sync_wait", "0.6", "协同进攻时，从每批开放起最多等几秒再放行辅助。0 不等待，仍可编组。放行后还要满足生成间隔。", 0.0, 2.0);
    g_ClassPick = Setting("ss_class_pick", "0", "混合职业抽取。0 权重随机，1 优先选择占用比例最低的职业，并列时按权重，2 权重与补缺结合。", 0.0, 2.0);
    g_WaveOrder = Setting("ss_wave_order", "0", "混合职业独立波次的出场顺序。0 抽取顺序，1 辅助优先，2 控制优先，3 协同进攻。辅助为胖子和口水。", 0.0, 3.0);
    g_VariablePick = Setting("ss_variable_pick", "0", "可变寻位的选点策略。0 首个合格点，1 多点择优，2 职业战术择优。择优时最多比较 6 个候选。", 0.0, 2.0);
    g_WaveSeparation = Setting("ss_wave_separation", "0", "独立波次使用可变寻位的择优策略时，优先与本波成功点保持的距离。0 关闭。只有近点时仍可使用。", 0.0, 600.0);
    g_Recheck = Setting("ss_wave_recheck", "0", "独立波次未达到开波空位要求时，隔几秒复查。0 等下次常规检查。复查不推迟常规检查。", 0.0, 10.0);
    g_WaveControl = Setting("ss_wave_control_limit", "0", "混合职业独立波次中，烟鬼、猎人、猴子、牛每波的合计上限。含已生成和排队，死亡不返还。0 不额外限制。", 0.0, 32.0);
    g_WaveSlots = Setting("ss_wave_min_slots", "0", "后续开波至少需要的在场空位。0 不限制。首波和管理员强制开波不受此限制。服务器槽位另查。", 0.0, 32.0);
    g_WaveGap = Setting("ss_wave_spawn_gap", "0.1", "独立波次中，两次成功生成之间的最短间隔，单位为秒。两批共用，寻位失败另行重试。", 0.1, 2.0);
    g_WaveWindow = Setting("ss_wave_window", "0", "独立波次从开波起的生成时限。0 允许跨波保留。正值在到期或下次常规检查时取消剩余任务，以较早者为准。", 0.0, 60.0);
    g_WaveClass = Setting("ss_wave_class_limit", "0", "混合职业独立波次中，每个职业每波最多安排几只。已生成和排队合计，死亡不返还名额。0 不额外限制。", 0.0, 32.0);
    g_FirstLow = Setting("ss_first_wave_min", "0", "独立波次的首波计划下限。首波上下限都为 0 时沿用后续波量。", 0.0, 32.0);
    g_FirstHigh = Setting("ss_first_wave_max", "0", "独立波次的首波计划上限。自定义首波时上下限都填正整数，下限不得大于上限。", 0.0, 32.0);
    g_WaveLow = Setting("ss_wave_min", "6", "独立波次的后续计划下限。跨波保留任务也计入本波，实际生成受空位和配额限制。", 1.0, 32.0);
    g_WaveHigh = Setting("ss_wave_max", "8", "独立波次的后续计划上限。与下限相同可固定计划量，无法保证每波刷满。", 1.0, 32.0);
    g_DeathLow = Setting("ss_death_delay_min", "15", "逐只计时的补位延迟下限，单位为秒。每个空位独立计时。", 1.0, 100.0);
    g_DeathHigh = Setting("ss_death_delay_max", "15", "逐只计时的补位延迟上限。与下限相同时固定延迟，已有任务保留原到期时间。", 1.0, 100.0);
    g_Penalty = Setting("ss_repeat_penalty", "0", "混合职业独立波次中，每重复安排一次同职业，权重降低的百分比。0 关闭，50 减半。正权重最低为 1。", 0.0, 100.0);
    g_ControlCap = Setting("ss_control_limit", "0", "混合职业中烟鬼、猎人、猴子、牛的在场合计上限。排队也占名额。0 不额外限制。", 0.0, 32.0);
}

void RestoreWaveDefaults()
{
    g_SpreadMode.RestoreDefault();
    g_RiskAvoid.RestoreDefault();
    g_PairMode.RestoreDefault();
    g_CloseBias.RestoreDefault();
    g_TeamBias.RestoreDefault();
    g_WavePattern.RestoreDefault();
    g_SecondAt.RestoreDefault();
    g_SyncWait.RestoreDefault();
    g_ClassPick.RestoreDefault();
    g_WaveOrder.RestoreDefault();
    g_VariablePick.RestoreDefault();
    g_WaveSeparation.RestoreDefault();
    g_Recheck.RestoreDefault();
    g_WaveControl.RestoreDefault();
    g_WaveSlots.RestoreDefault();
    g_WaveGap.RestoreDefault();
    g_WaveWindow.RestoreDefault();
    g_WaveClass.RestoreDefault();
    g_FirstLow.RestoreDefault();
    g_FirstHigh.RestoreDefault();
    g_WaveLow.RestoreDefault();
    g_WaveHigh.RestoreDefault();
    g_DeathLow.RestoreDefault();
    g_DeathHigh.RestoreDefault();
    g_Penalty.RestoreDefault();
    g_ControlCap.RestoreDefault();
}

void ResetBatchCounters()
{
    ResetFormation();
    for (int i = 0; i < CLASS_COUNT; i++) g_BatchByClass[i] = 0;
    g_BatchDropped = g_BatchSpawned = g_BatchTimedOut = g_BatchCut = g_BatchShort = 0;
    g_BatchUntil = g_BatchNext = 0.0;
    g_LastBlock[0] = 0;
    g_ShortReason[0] = 0;
}

void ResetBatch()
{
    ResetBatchCounters();
    g_BatchIndex = g_BatchDraw = g_BatchCarry = g_BatchNew = 0;
    g_LastFree = g_SkippedFor = 0;
    g_RecheckAt = 0.0;
    g_ForceBatch = false;
    g_PriorBatch[0] = 0;
}

// A bounded batch expires at the first of its own deadline and the next
// scheduled check. Both callbacks check this so callback order is immaterial.
bool ExpireBatch(bool atCheck = false)
{
    if (g_BatchUntil <= 0.0) return false;
    float now = QueueClock();
    if (!atCheck && now < g_BatchUntil && (g_NextWave <= 0.0 || now < g_NextWave)) return false;
    g_BatchUntil = 0.0;
    if (!g_Tasks.Length) return false;
    g_BatchTimedOut += g_Tasks.Length;
    QueueClearTasks();
    return true;
}

void BatchBlocked(const char[] reason)
{
    if (g_QueueWay.IntValue == Refill_Waves) strcopy(g_LastBlock, sizeof(g_LastBlock), reason);
}

bool SkipBatch(bool first, bool forced)
{
    g_LastFree = BatchRoom(g_TrackedTarget, g_LiveTotal, 32);
    g_SkippedFor = 0;
    if (first || forced || g_LastFree >= g_WaveSlots.IntValue) return false;
    g_SkippedFor = g_WaveSlots.IntValue;
    return true;
}

// At this point carry has been pruned and the old wave's spent quota reset.
// Capacity includes these retained tasks. Do not count them twice.
void PlanPairs(int room)
{
    int mode = g_PairMode.IntValue;
    if (mode == 0 || room < 2 || g_SingleType >= 0 || g_WaveOrder.IntValue != 3) return;
    int controls, helpers;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        int slots = QueueClassRoom(i, 0);
        if (IsControl(i)) controls += slots;
        else helpers += slots;
    }
    int cap = ControlLimit();
    if (cap > 0)
    {
        int left = cap - ControlCount(g_LiveByClass);
        if (left < 0) left = 0;
        if (controls > left) controls = left;
    }
    int wave = WaveControlLimit();
    if (wave > 0 && controls > wave) controls = wave;
    g_PairCapacity = controls + helpers;
    if (g_PairCapacity > room) g_PairCapacity = room;
    int carried = PendingControls();
    int support = g_Tasks.Length - carried;
    int desired = mode == 2 && g_WavePattern.BoolValue && g_PairCapacity >= 4 ? 2 : 1;
    for (int goal = desired; goal > 0; goal--)
    {
        if (controls < goal || helpers < goal) continue;
        int needed = (carried > goal ? carried : goal) + (support > goal ? support : goal);
        if (needed > g_PairCapacity) continue;
        g_PairGoal = goal;
        break;
    }
    if (g_QueueDebug.IntValue == 2)
        LogMessage("[MS pair] wave=%d target=%d attainable=%d capacity=%d carry=%d", g_BatchIndex,
            desired, g_PairGoal, g_PairCapacity, g_Tasks.Length);
}

// Only narrow the pool when spending another slot on the other category
// would lose a feasible pair. Within the pool the selected picker is unchanged.
int RequiredRole(int controls)
{
    int remaining = g_PairCapacity - g_Tasks.Length;
    if (remaining <= 0) return 0;
    if (g_PairGoal - controls >= remaining) return 1;
    if (g_PairGoal - (g_Tasks.Length - controls) >= remaining) return 2;
    return 0;
}

void OpenBatch(bool first)
{
    int draw = BatchDraw(first);
    int room = BatchRoom(g_TrackedTarget, g_LiveTotal, draw);
    // Previous successes have spent their old quota. Only pending tasks
    // retained after this prune count towards the new wave.
    for (int i = 0; i < CLASS_COUNT; i++) g_BatchByClass[i] = 0;
    QueuePrune(room);
    int carry = g_Tasks.Length;
    if (g_BatchIndex > 0)
        Format(g_PriorBatch, sizeof(g_PriorBatch), "第 %d 波｜计划 %d｜生成 %d｜空位不足 %d｜配额不足 %d｜超时 %d｜取消 %d｜转下波 %d%s%s",
            g_BatchIndex, g_BatchDraw, g_BatchSpawned, g_BatchCut, g_BatchShort, g_BatchTimedOut,
            g_BatchDropped, carry, g_LastBlock[0] ? "｜最近受阻 " : "", g_LastBlock);
    ResetBatchCounters();
    g_BatchIndex++;
    g_BatchDraw = draw;
    g_BatchCut = draw - room;
    g_BatchCarry = carry;
    g_BatchClassPick = g_ClassPick.IntValue;
    PlanPairs(room);
    QueueFill(room);
    ArrangeBatch();
    g_BatchNew = g_Tasks.Length - carry;
    g_BatchShort = room - g_Tasks.Length;
    if (g_BatchShort > 0) DescribeBatchShortage();
    if (g_Tasks.Length && g_WaveWindow.FloatValue > 0.0)
        g_BatchUntil = QueueClock() + g_WaveWindow.FloatValue;
    // Replace an old poll timer. The existing per-task retry and global
    // search cooldown still apply to the carried work.
    delete g_TaskTimer;
    g_QueueWait = Wait_Wave;
}

void BatchSuccess(int type)
{
    g_BatchSpawned++;
    g_BatchByClass[type]++;
    g_BatchNext = QueueClock() + g_WaveGap.FloatValue;
    if (!g_Tasks.Length) g_BatchUntil = 0.0;
}

bool IsControl(int type)
{
    return type == 0 || type == 2 || type == 4 || type == 5;
}

int ControlCount(const int counts[CLASS_COUNT])
{
    return counts[0] + counts[2] + counts[4] + counts[5];
}

int ControlLimit()
{
    return g_SingleType < 0 ? g_ControlCap.IntValue : 0;
}

int WaveControlLimit()
{
    return g_QueueWay.IntValue == Refill_Waves && g_SingleType < 0 ? g_WaveControl.IntValue : 0;
}

// Planned includes the pending prefix already accepted when pruning. Live
// controls from older waves consume only the simultaneous cap.
bool ControlFull(int planned)
{
    int total = ControlLimit(), batch = WaveControlLimit();
    return (total > 0 && ControlCount(g_LiveByClass) + planned >= total)
        || (batch > 0 && ControlCount(g_BatchByClass) + planned >= batch);
}

int PendingControls()
{
    int count;
    SpawnTask task;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, task);
        if (IsControl(task.type)) count++;
    }
    return count;
}

void DescribeBatchShortage()
{
    int pending = PendingControls();
    int batch = WaveControlLimit(), total = ControlLimit();
    bool batchFull = batch > 0 && ControlCount(g_BatchByClass) + pending >= batch;
    bool totalFull = total > 0 && ControlCount(g_LiveByClass) + pending >= total;
    if (batchFull || totalFull)
    {
        Format(g_ShortReason, sizeof(g_ShortReason), "%s控制型名额已满，胖子和口水共安排 %d 只，也已无可用名额。",
            batchFull && totalFull ? "单波和在场" : (batchFull ? "单波" : "在场"), g_Tasks.Length - pending);
    }
    else
        strcopy(g_ShortReason, sizeof(g_ShortReason), "职业名额已用完，请检查在场上限、单波上限和权重为 0 的职业。");
}

int ProfileCapacity(const int limits[CLASS_COUNT], const int weights[CLASS_COUNT], int cap)
{
    int controls, support;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        if (weights[i] <= 0) continue;
        if (IsControl(i)) controls += limits[i];
        else support += limits[i];
    }
    if (cap > 0 && controls > cap) controls = cap;
    return controls + support;
}

int BatchDraw(bool first)
{
    int lo = g_WaveLow.IntValue, hi = g_WaveHigh.IntValue;
    if (first && g_FirstLow.IntValue > 0 && g_FirstHigh.IntValue >= g_FirstLow.IntValue)
    {
        lo = g_FirstLow.IntValue;
        hi = g_FirstHigh.IntValue;
    }
    return hi > lo ? GetRandomInt(lo, hi) : lo;
}

int BatchRoom(int target, int live, int draw)
{
    int room = target - live;
    if (room <= 0) return 0;
    return room < draw ? room : draw;
}

int ReducedWeight(int weight, int copies, int penalty)
{
    if (weight < 1 || penalty <= 0 || copies <= 0) return weight;
    float reduced = float(weight) * Pow(1.0 - float(penalty) / 100.0, float(copies));
    return reduced < 1.0 ? 1 : RoundToNearest(reduced);
}

float IndividualDelay()
{
    float lo = g_DeathLow.FloatValue, hi = g_DeathHigh.FloatValue;
    return hi > lo ? lo + GetURandomFloat() * (hi - lo) : lo;
}

float QueueClock()
{
    return g_FrozenAt >= 0.0 ? g_FrozenAt : GetGameTime();
}

// Freeze a single clock for overlapping tank/downed protections. All new
// deadlines created during protection are relative to the same frozen instant.
bool QueueProtected()
{
    if (!g_QueueTracking) return false;
    bool block = (!g_QueueTank.BoolValue && g_TankCount > 0)
        || (g_DownPause.BoolValue && g_DownedCount >= g_DownLimit.IntValue);
    if (block && g_FrozenAt < 0.0)
    {
        g_FrozenAt = GetGameTime();
        delete g_WaveTimer;
        delete g_TaskTimer;
        g_QueueWait = Wait_Protected;
    }
    else if (!block && g_FrozenAt >= 0.0)
    {
        float elapsed = GetGameTime() - g_FrozenAt;
        g_FrozenAt = -1.0;
        SpawnTask task;
        for (int i = 0; i < g_Tasks.Length; i++)
        {
            g_Tasks.GetArray(i, task);
            if (task.readyAt > 0.0) task.readyAt += elapsed;
            g_Tasks.SetArray(i, task);
        }
        if (g_SeekNotBefore > 0.0) g_SeekNotBefore += elapsed;
        if (g_BatchUntil > 0.0) g_BatchUntil += elapsed;
        if (g_BatchNext > 0.0) g_BatchNext += elapsed;
        if (g_SecondGate > 0.0) g_SecondGate += elapsed;
        if (g_SyncActive)
            for (int h = 0; h < 2; h++)
                if (g_SyncUntil[h] > 0.0) g_SyncUntil[h] += elapsed;
        if (g_NextWave > 0.0)
        {
            g_NextWave += elapsed;
            if (g_RecheckAt > 0.0) g_RecheckAt += elapsed;
            ArmWaveTimer();
        }
        g_QueueWait = Wait_Wave;
        QueueWake();
    }
    return block;
}

// Coalesce changes to a full preset or refill mode. Running SI are untouched.
void RestartSchedule()
{
    if (!g_QueueTracking || !QueueCanRun()) return;
    delete g_IdleRefillTimer;
    g_ForceBatch = false;
    g_RecheckAt = 0.0;
    // Preserve an already running opening countdown, including a frozen one.
    if (!g_FirstWaveDone && g_NextWave > 0.0)
    {
        g_RulesChanged = true;
        return;
    }
    delete g_WaveTimer;
    g_NextWave = 0.0;
    QueueClearTasks();
    ResetBatch();
    if (g_SwitchTimer == null)
        g_SwitchTimer = CreateTimer(TASK_SPACING, TimerSwitchSchedule, _, TIMER_FLAG_NO_MAPCHANGE);
}

public Action TimerSwitchSchedule(Handle timer)
{
    g_SwitchTimer = null;
    if (!QueueCanRun() || !g_QueueTracking) return Plugin_Stop;
    g_RulesChanged = true;
    QueueApplyPlan();
    QueueCountDowned();
    QueueProtected();
    if (!g_FirstWaveDone)
        QueueScheduleWave(g_FirstTime.FloatValue);
    else if (g_QueueWay.IntValue != Refill_Individual)
        QueueScheduleWave(QueueDelay(g_LiveTotal, g_TrackedTarget));
    return Plugin_Stop;
}

float EarliestTask()
{
    float next = -1.0;
    float hold[2];
    int preferred[2];
    if (g_SyncActive) PlanSync(QueueClock(), false, hold, preferred);
    SpawnTask task;
    for (int i = 0; i < g_Tasks.Length; i++)
    {
        g_Tasks.GetArray(i, task);
        if (g_SyncActive && !QueueClassRoom(task.type, 0)) continue;
        float wait = (g_SyncActive ? SyncDue(task, hold) : TaskDue(task)) - QueueClock();
        if (wait <= 0.0) return 0.0;
        if (next < 0.0 || wait < next) next = wait;
    }
    return next;
}

void PrintWaveStatus(int client)
{
    int way = g_QueueWay.IntValue;
    if (way == Refill_Waves)
    {
        ReplyToCommand(client, "[按波次刷特] 后续 %d–%d 只｜需空 %d｜最短间隔 %.2fs｜时限 %.2fs（0 可跨波）｜每职业 %d（0 不限）",
            g_WaveLow.IntValue, g_WaveHigh.IntValue, g_WaveSlots.IntValue, g_WaveGap.FloatValue, g_WaveWindow.FloatValue, g_SingleType < 0 ? g_WaveClass.IntValue : 0);
        if (g_SkippedFor > 0)
            ReplyToCommand(client, "[开波检查] 空位不足｜当时空 %d 个，需 %d 个", g_LastFree, g_SkippedFor);
        else if (g_BatchIndex > 0)
            ReplyToCommand(client, "[开波检查] 已开第 %d 波｜开波时空 %d 个", g_BatchIndex, g_LastFree);
        if (g_BatchIndex > 0)
        {
            ReplyToCommand(client, "[第 %d 波] 计划 %d｜上波转入 %d｜新增 %d｜已生成 %d｜排队 %d｜超时 %d｜取消 %d",
                g_BatchIndex, g_BatchDraw, g_BatchCarry, g_BatchNew, g_BatchSpawned, g_Tasks.Length, g_BatchTimedOut, g_BatchDropped);
            if (g_BatchCut || g_BatchShort)
                ReplyToCommand(client, "[未排入] 空位不足 %d 只｜配额不足 %d 只", g_BatchCut, g_BatchShort);
            if (g_ShortReason[0]) ReplyToCommand(client, "[开波缺额] %s", g_ShortReason);
            if (g_SingleType < 0)
            {
                int used = ControlCount(g_BatchByClass), pending = PendingControls();
                ReplyToCommand(client, "[本波控制型] 已生成 %d｜排队 %d｜合计 %d｜上限 %d（0 不限）",
                    used, pending, used + pending, WaveControlLimit());
            }
            if (g_LastBlock[0]) ReplyToCommand(client, "[本波最近受阻] %s", g_LastBlock);
            if (g_Tasks.Length && g_BatchUntil > 0.0)
            {
                float end = g_NextWave > 0.0 && g_NextWave < g_BatchUntil ? g_NextWave : g_BatchUntil;
                float left = end - QueueClock();
                ReplyToCommand(client, "[本波生成时限] 剩余 %.2fs", left > 0.0 ? left : 0.0);
            }
        }
        if (g_PriorBatch[0]) ReplyToCommand(client, "[上波结算] %s", g_PriorBatch);
    }
    if (!g_QueueTracking) return;
    if (way == Refill_Waves)
    {
        int freeSlots = MaxClients - g_Reserve.IntValue - GetClientCount(false);
        ReplyToCommand(client, "[空位] 在场空位 %d｜已排队 %d｜预留后服务器空槽 %d",
            BatchRoom(g_TrackedTarget, g_LiveTotal, 32), g_Tasks.Length, freeSlots > 0 ? freeSlots : 0);
    }
    int remaining = g_TrackedTarget - g_LiveTotal - g_Tasks.Length;
    int capacity = ProfileCapacity(g_EffectiveLimit, g_EffectiveWeight, ControlLimit());
    ReplyToCommand(client, "[队列] 在场 %d｜排队 %d｜未占用 %d｜职业合计上限 %d｜在场控制型 %d",
        g_LiveTotal, g_Tasks.Length, remaining > 0 ? remaining : 0, capacity, ControlCount(g_LiveByClass));
    ReplyToCommand(client, "[在场/上限] 烟鬼 %d/%d｜胖子 %d/%d｜猎人 %d/%d｜口水 %d/%d｜猴子 %d/%d｜牛 %d/%d",
        g_LiveByClass[0], g_EffectiveLimit[0], g_LiveByClass[1], g_EffectiveLimit[1], g_LiveByClass[2], g_EffectiveLimit[2],
        g_LiveByClass[3], g_EffectiveLimit[3], g_LiveByClass[4], g_EffectiveLimit[4], g_LiveByClass[5], g_EffectiveLimit[5]);
    if (capacity < g_TrackedTarget)
        ReplyToCommand(client, "[职业限制] 当前配额与权重最多支持 %d 只，目标为 %d 只。", capacity, g_TrackedTarget);
    if (g_FrozenAt >= 0.0) ReplyToCommand(client, "[补位暂停] 所有保护解除后继续倒计时。");
    if (g_NextWave > 0.0)
    {
        float left = g_NextWave - QueueClock();
        if (g_RecheckAt > 0.0)
        {
            float check = g_RecheckAt - QueueClock();
            ReplyToCommand(client, "[等待空位] %.1fs 后复查｜%.1fs 后常规检查",
                check > 0.0 ? check : 0.0, left > 0.0 ? left : 0.0);
        }
        else ReplyToCommand(client, "[补位计时] 距下次检查 %.1fs", left > 0.0 ? left : 0.0);
    }
    if (g_Tasks.Length > 0)
    {
        float next = EarliestTask();
        if (g_BatchNext - QueueClock() > next) next = g_BatchNext - QueueClock();
        if (g_SeekNotBefore - QueueClock() > next) next = g_SeekNotBefore - QueueClock();
        if (g_BatchUntil > 0.0 && (QueueClock() + next >= g_BatchUntil
            || (g_NextWave > 0.0 && QueueClock() + next >= g_NextWave)))
            ReplyToCommand(client, "[排队] 剩余时间不足以重试，到期将取消。");
        else ReplyToCommand(client, "[排队] 最早 %.1fs 后可尝试，仍需满足槽位、保护和出生点条件。", next);
    }
}
