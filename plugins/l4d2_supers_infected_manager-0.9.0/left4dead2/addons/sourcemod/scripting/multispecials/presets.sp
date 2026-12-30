// SPDX-License-Identifier: GPL-3.0-or-later
// Player proposals contain typed ConVar assignments. Only the explicit
// administrator legacy action delegates a file to the server command parser.
enum struct PresetEntry
{
    ConVar cvar;
    char value[192];
}

char g_PreviewName[MAXPLAYERS + 1][PLATFORM_MAX_PATH];
bool g_PreviewDirector[MAXPLAYERS + 1];
int g_PreviewRevision[MAXPLAYERS + 1];

bool DecimalValue(const char[] text)
{
    int i, digits;
    bool dot;
    if (text[0] == '-' || text[0] == '+') i++;
    for (; text[i]; i++)
    {
        if (IsCharNumeric(text[i])) digits++;
        else if (text[i] == '.' && !dot) dot = true;
        else return false;
    }
    return digits > 0;
}

bool ProfileValue(const char[] text, int maximum)
{
    char parts[7][16];
    if (ExplodeString(text, ";", parts, sizeof(parts), sizeof(parts[])) != CLASS_COUNT) return false;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        int value;
        if (!parts[i][0] || strlen(parts[i]) > 6 || StringToIntEx(parts[i], value) != strlen(parts[i])
            || value < -1 || value > maximum) return false;
    }
    return true;
}

int PresetParam(ConVar cvar)
{
    for (int i = 0; i < g_ParamCount; i++)
        if (g_Params[i].cvar == cvar) return i;
    return -1;
}

bool ParsePresetLine(const char[] line, bool director, PresetEntry entry, bool &oldFast)
{
    oldFast = false;
    char key[64], arg[192];
    int after = BreakString(line, key, sizeof(key));
    if (after < 0 || strlen(line[after]) >= sizeof(arg)) return false;
    strcopy(arg, sizeof(arg), line[after]);
    TrimString(arg);
    StripQuotes(arg);
    // The old switch only forced assault on. Zero left the map in control.
    if (StrEqual(key, "ss_fast_response", false))
    {
        if (!DecimalValue(arg)) return false;
        float fast = StringToFloat(arg);
        if (fast != 0.0 && fast != 1.0) return false;
        oldFast = true;
        entry.cvar = g_Assault;
        strcopy(entry.value, sizeof(entry.value), fast == 1.0 ? "1" : "-1");
        return true;
    }
    if (StrEqual(key, "sm_si_gamemode", false))
    {
        if (!SafeGameKey(arg)) return false;
        entry.cvar = g_GameMode;
        strcopy(entry.value, sizeof(entry.value), arg);
        return true;
    }
    ConVar cv = FindConVar(key);
    if (cv == null) return false;
    int param = PresetParam(cv);
    if (param >= 0)
    {
        bool shared = g_Params[param].page == Params_Common || cv == g_FlowPolicy || cv == g_DirChallenge;
        if (!shared && (g_Params[param].page == Params_Director) != director) return false;
    }
    else if (cv != g_Mode && (director || (cv != g_CountSpectators && cv != g_TankLimits && cv != g_TankWeights && cv != g_QueueEnabled && cv != g_QueueDebug))) return false;

    if (cv == g_TankLimits || cv == g_TankWeights)
    {
        if (!ProfileValue(arg, cv == g_TankLimits ? 32 : 10000)) return false;
    }
    else
    {
        if (!DecimalValue(arg)) return false;
        float n = StringToFloat(arg), bound;
        if ((cv.GetBounds(ConVarBound_Lower, bound) && n < bound) || (cv.GetBounds(ConVarBound_Upper, bound) && n > bound))
            return false;
        if ((cv == g_SecondAt || cv == g_SyncWait) && FloatAbs(n * 10.0 - float(RoundToNearest(n * 10.0))) > 0.0001) return false;
        if (((cv == g_Mode || cv == g_QueueType || cv == g_QueueWay || cv == g_FirstLow || cv == g_FirstHigh
            || cv == g_WaveLow || cv == g_WaveHigh || cv == g_WaveSlots || cv == g_WaveClass
            || cv == g_SpreadMode
            || cv == g_RiskAvoid
            || cv == g_PairMode
            || cv == g_CloseBias
            || cv == g_TeamBias
            || cv == g_ClassPick || cv == g_WavePattern || cv == g_WaveOrder || cv == g_VariablePick || cv == g_WaveSeparation
            || cv == g_Recheck || cv == g_WaveControl || cv == g_ControlCap || cv == g_Penalty) && n != float(RoundToFloor(n))) || (cv == g_LocatorMode && n != 1.0 && n != 2.0 && n != 4.0)) return false;
    }
    entry.cvar = cv;
    strcopy(entry.value, sizeof(entry.value), arg);
    return true;
}

void ImplyDefault(ArrayList items, ConVar cv)
{
    if (items.FindValue(cv) >= 0) return;
    PresetEntry entry;
    entry.cvar = cv;
    cv.GetDefault(entry.value, sizeof(entry.value));
    items.PushArray(entry);
}

float PresetNumber(ArrayList items, ConVar cv)
{
    int index = items.FindValue(cv);
    if (index < 0) return cv.FloatValue;
    PresetEntry entry;
    items.GetArray(index, entry);
    return StringToFloat(entry.value);
}

bool PresetPair(ArrayList items, ConVar lower, ConVar upper, bool inherit = false, bool fixedUpper = false)
{
    if (items.FindValue(lower) < 0 && items.FindValue(upper) < 0) return true;
    float lo = PresetNumber(items, lower), hi = PresetNumber(items, upper);
    if (fixedUpper && hi == 0.0) return true;
    if (inherit && ((lo == 0.0) != (hi == 0.0))) return false;
    return lo <= hi;
}

void PreviewProfile(ArrayList items, ConVar cv, int values[CLASS_COUNT], int maximum)
{
    int index = items.FindValue(cv);
    if (index < 0)
    {
        QueueApplyProfile(cv, values, maximum);
        return;
    }
    PresetEntry entry;
    items.GetArray(index, entry);
    ApplyProfileText(entry.value, values, maximum);
}

int PresetInt(ArrayList items, ConVar cv)
{
    return RoundToFloor(PresetNumber(items, cv));
}

int BatchCapacity(const int limits[CLASS_COUNT], const int weights[CLASS_COUNT], int cap, int perClass)
{
    int bounded[CLASS_COUNT];
    for (int i = 0; i < CLASS_COUNT; i++)
        bounded[i] = perClass > 0 && perClass < limits[i] ? perClass : limits[i];
    return ProfileCapacity(bounded, weights, cap);
}

void WavePreview(Menu menu, ArrayList items)
{
    bool mixed = PresetInt(items, g_QueueType) == 7 && !PresetInt(items, g_QueueTypeRandom);
    int pick = PresetInt(items, g_ClassPick);
    int order = PresetInt(items, g_WaveOrder);
    bool waves = PresetInt(items, g_QueueWay) == Refill_Waves;
    if (mixed && pick == 1) AddPresetNote(menu, "优先补缺时，只有占用比例相同才比较权重。");
    if (!mixed && pick) AddPresetNote(menu, "单职业不使用抽取策略，切回混合后生效。");
    if (order && (!mixed || !waves)) AddPresetNote(menu, "出场顺序仅对混合职业的按波次刷特模式生效。");
    if (PresetInt(items, g_VariablePick) && PresetInt(items, g_LocatorMode) != 4)
        AddPresetNote(menu, "已保留选点策略，切到分职业选点后生效。");
    if ((!mixed || !waves || order != 3) && FloatAbs(PresetNumber(items, g_SyncWait) - 0.6) > 0.0001)
        AddPresetNote(menu, "协同等待仅在混合职业、按波次刷特、协同进攻下生效。");
    if (PresetInt(items, g_WaveSeparation) > 0 && (!waves
        || PresetInt(items, g_LocatorMode) != 4 || PresetInt(items, g_VariablePick) < 1))
        AddPresetNote(menu, "同波间距需要按波次刷特、分职业选点和择优策略。");
    if (PresetInt(items, g_SpreadMode))
    {
        if (!(PresetInt(items, g_LocatorMode) == 4 && waves && PresetInt(items, g_VariablePick) == 2))
            AddPresetNote(menu, "方向分散需要按波次刷特、分职业选点和职业战术择优。");
        else AddPresetNote(menu, "分向影响出生点，仍可能从同一出口接敌。");
    }
    if (PresetInt(items, g_RiskAvoid))
    {
        if (!(PresetInt(items, g_LocatorMode) == 4 && PresetInt(items, g_VariablePick) >= 1 && PresetInt(items, g_PathCheck) && PresetInt(items, g_IdleEnabled)))
            AddPresetNote(menu, "降低重复卡点优先级需分职业选点、择优、路径检查和自动清理。");
        else AddPresetNote(menu, "重复卡点附近优先级降低，清理时间不变。");
    }
    if (PresetInt(items, g_PairMode))
    {
        if (!(waves && PresetInt(items, g_QueueType) == 7 && !PresetInt(items, g_QueueTypeRandom) && PresetInt(items, g_WaveOrder) == 3))
            AddPresetNote(menu, "协同编组需要混合职业、按波次刷特和协同进攻。");
        else AddPresetNote(menu, "名额不足时尽量配对，不额外刷特。");
    }
    if (PresetInt(items, g_CloseBias))
    {
        if (!(PresetInt(items, g_LocatorMode) == 4 && PresetInt(items, g_VariablePick) == 2))
            AddPresetNote(menu, "距离倾向需要分职业选点和职业战术择优。");
        else AddPresetNote(menu, "近距突袭保留原距离下限和视野限制。");
    }
    if (PresetInt(items, g_TeamBias))
    {
        if (!(PresetInt(items, g_LocatorMode) == 4 && PresetInt(items, g_VariablePick) == 2))
            AddPresetNote(menu, "选点偏向需要分职业选点和职业战术择优。");
        else AddPresetNote(menu, "队伍覆盖按队员位置加分，查路目标不变。");
    }
    if (PresetInt(items, g_QueueWay) != Refill_Waves) return;
    int base = PresetInt(items, g_QueueBase);
    int upper = PresetInt(items, g_QueueUpper);
    if (upper > base) base = upper;
    int slots = PresetInt(items, g_WaveSlots);
    int high = PresetInt(items, g_WaveHigh);
    int first = PresetInt(items, g_FirstHigh);
    if (first > high) high = first;
    int perClass = PresetInt(items, g_WaveClass);
    float gap = PresetNumber(items, g_WaveGap);
    float window = PresetNumber(items, g_WaveWindow);
    char label[192];
    int waveControl = mixed ? PresetInt(items, g_WaveControl) : 0;
    if (!PresetInt(items, g_QueueScale))
    {
        if (slots > base) AddPresetNote(menu, "所需空位超过在场上限，后续常规检查将无法开波。");
        if (high > base)
        {
            AddPresetNote(menu, "计划量超过在场上限，最多按可用空位安排。");
            high = base;
        }
    }
    if (PresetInt(items, g_WavePattern) && high >= 4)
    {
        float gate = PresetNumber(items, g_SecondAt);
        int a = high / 2, b = high - a;
        float continuous = TASK_SPACING + float(a) * gap;
        float last = (gate > continuous ? gate : continuous) + float(b - 1) * gap;
        float check = PresetNumber(items, g_TimeMin);
        float upperTime = PresetNumber(items, g_TimeMax);
        if (check > upperTime) check = upperTime;
        if (PresetInt(items, g_DifficultyScale) && g_Difficulty != null)
        {
            char diff[20];
            g_Difficulty.GetString(diff, sizeof(diff));
            int index = StrEqual(diff, "Easy", false) ? 0 : (StrEqual(diff, "Hard", false) ? 2 : (StrEqual(diff, "Impossible", false) ? 3 : 1));
            check = PresetNumber(items, g_DifficultySeconds[index]);
        }
        float end = window > 0.0 && window < check ? window : check;
        Format(label, sizeof(label), "最多 %d 只，分 %d+%d。二批 %.1fs 开放，末只最早约 %.2fs，最短检查间隔 %.1fs。", high, a, b, gate, last, check);
        AddPresetNote(menu, label);
        if (gate <= continuous + 0.0001) AddPresetNote(menu, "两批可能连续出场。若要拉开间隔，请推迟第二批。");
        if (window <= 0.0 && last + 0.0001 >= end)
            AddPresetNote(menu, "未完成的任务可带到下一波，届时重新分批。");
        else if (gate + 0.0001 >= end) AddPresetNote(menu, "按最短可用时间估算，第二批可能来不及开始。");
        else if (last + 0.0001 >= end) AddPresetNote(menu, "按最短可用时间估算，本波可能刷不满。");
    }
    else if (window > 0.0 && window <= TASK_SPACING + float(high - 1) * gap + 0.0001)
        AddPresetNote(menu, "计入首次调度后，生成时限不足以刷满计划量。");
    if (!mixed) return;
    int limits[CLASS_COUNT], weights[CLASS_COUNT];
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        limits[i] = PresetInt(items, g_QueueClass[i]);
        weights[i] = PresetInt(items, g_QueueWeight[i]);
    }
    int cap = PresetInt(items, g_ControlCap);
    // Empty-field preview. Both caps apply to the same controls at wave start.
    if (waveControl > 0 && (cap == 0 || waveControl < cap)) cap = waveControl;
    int normal = BatchCapacity(limits, weights, cap, perClass);
    if (normal < high)
    {
        Format(label, sizeof(label), "普通职业配额每波最多支持 %d 只，计划最多 %d 只。", normal, high);
        AddPresetNote(menu, label);
    }
    if (!PresetInt(items, g_QueueTank) || !PresetInt(items, g_TankAction)) return;
    PreviewProfile(items, g_TankLimits, limits, 32);
    PreviewProfile(items, g_TankWeights, weights, 10000);
    int tank = BatchCapacity(limits, weights, cap, perClass);
    if (tank < high)
    {
        Format(label, sizeof(label), "坦克期职业配额每波最多支持 %d 只，计划最多 %d 只。", tank, high);
        AddPresetNote(menu, label);
    }
}

void AddCapacityPreview(Menu menu, ArrayList items)
{
    if (PresetNumber(items, g_QueueType) != 7.0 || PresetNumber(items, g_QueueTypeRandom) != 0.0) return;
    int limits[CLASS_COUNT], weights[CLASS_COUNT];
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        limits[i] = RoundToFloor(PresetNumber(items, g_QueueClass[i]));
        weights[i] = RoundToFloor(PresetNumber(items, g_QueueWeight[i]));
    }
    int cap = RoundToFloor(PresetNumber(items, g_ControlCap));
    int target = RoundToFloor(PresetNumber(items, g_QueueBase));
    int upper = RoundToFloor(PresetNumber(items, g_QueueUpper));
    if (upper > target) target = upper;
    int normal = ProfileCapacity(limits, weights, cap);
    if (PresetNumber(items, g_TankAction) > 0.0)
    {
        PreviewProfile(items, g_TankLimits, limits, 32);
        PreviewProfile(items, g_TankWeights, weights, 10000);
    }
    int tank = ProfileCapacity(limits, weights, cap);
    char label[192];
    if (PresetNumber(items, g_QueueTank) > 0.0)
        Format(label, sizeof(label), "按基础数量估算，普通期可用 %d/%d 只，坦克期 %d/%d 只。",
            normal < target ? normal : target, target, tank < target ? tank : target, target);
    else Format(label, sizeof(label), "按基础数量估算，普通期可用 %d/%d 只，坦克期暂停。", normal < target ? normal : target, target);
    AddPresetNote(menu, label);
}

ArrayList ReadPreset(bool director, const char[] name, bool &legacy)
{
    legacy = false;
    if (!PresetExists(director, name)) return null;
    char path[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, path, sizeof(path), "../../cfg/sourcemod/%s/%s", director ? CFG_DIRECTOR_PRESETS : CFG_QUEUE_PRESETS, name);
    File f = OpenFile(path, "r");
    if (f == null) return null;
    ArrayList items = new ArrayList(sizeof(PresetEntry));
    char line[512];
    PresetEntry entry;
    int legacyAssault = -2;
    while (f.ReadLine(line, sizeof(line)))
    {
        // A long or nonstandard CFG remains available through the legacy action.
        if (strlen(line) >= sizeof(line)-1 || items.Length >= 256)
        {
            legacy = true;
            break;
        }
        if (line[0] == 0xEF && line[1] == 0xBB && line[2] == 0xBF)
            strcopy(line, sizeof(line), line[3]);
        int comment = StrContains(line, "//");
        if (comment >= 0) line[comment] = 0;
        TrimString(line);
        if (!line[0]) continue;
        bool oldFast;
        if (!ParsePresetLine(line, director, entry, oldFast))
        {
            // Reject malformed wave assignments before offering a legacy exec.
            char key[64];
            BreakString(line, key, sizeof(key));
            ConVar cv = FindConVar(key);
            if (!director && (cv == g_QueueWay || cv == g_FirstLow || cv == g_FirstHigh
                || cv == g_WaveLow || cv == g_WaveHigh || cv == g_DeathLow || cv == g_DeathHigh
                || cv == g_WaveSlots || cv == g_WaveClass || cv == g_WaveGap || cv == g_WaveWindow
                || cv == g_Recheck || cv == g_WaveControl
                || cv == g_SpreadMode
                || cv == g_RiskAvoid
                || cv == g_PairMode
                || cv == g_CloseBias
                || cv == g_TeamBias
                || cv == g_ClassPick || cv == g_SyncWait || cv == g_WavePattern || cv == g_SecondAt || cv == g_WaveOrder || cv == g_VariablePick || cv == g_WaveSeparation
                || cv == g_ControlCap || cv == g_Penalty))
            {
                delete f;
                delete items;
                return null;
            }
            legacy = true;
            entry.cvar = null;
            strcopy(entry.value, sizeof(entry.value), line);
        }
        // Repeated assignments may intentionally depend on order. Keep these
        // in the administrator's legacy path rather than simulating side effects.
        else if (entry.cvar == g_CountSpectators) continue;
        else if (oldFast)
        {
            legacyAssault = StringToInt(entry.value);
            continue;
        }
        else if (items.FindValue(entry.cvar) != -1) legacy = true;
        items.PushArray(entry);
    }
    delete f;
    if (!legacy && legacyAssault != -2 && items.FindValue(g_Assault) < 0)
    {
        entry.cvar = g_Assault;
        IntToString(legacyAssault, entry.value, sizeof(entry.value));
        items.PushArray(entry);
    }
    // Single-value presets from 0.7.3 predate the upper endpoint. Include the
    // implied assignments in the preview and ballot as well as in the commit.
    if (!legacy && items.FindValue(director ? g_DirectorMax : g_QueueBase) >= 0)
    {
        ConVar upper = director ? g_DirUpper : g_QueueUpper;
        if (items.FindValue(upper) < 0)
        {
            entry.cvar = upper;
            strcopy(entry.value, sizeof(entry.value), "0");
            items.PushArray(entry);
        }
        // A full pre-0.7.6 profile must not inherit a previous front-only selection.
        if (!director && items.FindValue(g_RouteFront) < 0)
        {
            entry.cvar = g_RouteFront;
            strcopy(entry.value, sizeof(entry.value), "0");
            items.PushArray(entry);
        }
        if (!director)
        {
            ImplyDefault(items, g_QueueWay);
            ImplyDefault(items, g_FirstLow);
            ImplyDefault(items, g_FirstHigh);
            ImplyDefault(items, g_WaveLow);
            ImplyDefault(items, g_WaveHigh);
            ImplyDefault(items, g_WaveSlots);
            ImplyDefault(items, g_WaveGap);
            ImplyDefault(items, g_WaveWindow);
            ImplyDefault(items, g_WaveClass);
            ImplyDefault(items, g_Recheck);
            ImplyDefault(items, g_WaveControl);
            ImplyDefault(items, g_WavePattern);
            ImplyDefault(items, g_SecondAt);
            ImplyDefault(items, g_SpreadMode);
            ImplyDefault(items, g_RiskAvoid);
            ImplyDefault(items, g_PairMode);
            ImplyDefault(items, g_CloseBias);
            ImplyDefault(items, g_TeamBias);
            ImplyDefault(items, g_ClassPick);
            ImplyDefault(items, g_SyncWait);
            ImplyDefault(items, g_WaveOrder);
            ImplyDefault(items, g_VariablePick);
            ImplyDefault(items, g_WaveSeparation);
            ImplyDefault(items, g_DeathLow);
            ImplyDefault(items, g_DeathHigh);
            ImplyDefault(items, g_Penalty);
            ImplyDefault(items, g_ControlCap);
        }
        int growth = items.FindValue(g_QueueIncrease);
        if (!director && growth >= 0 && items.FindValue(g_QueueScale) < 0)
        {
            items.GetArray(growth, entry);
            bool dynamic = StringToFloat(entry.value) > 0.0;
            entry.cvar = g_QueueScale;
            strcopy(entry.value, sizeof(entry.value), dynamic ? "1" : "0");
            items.PushArray(entry);
        }
    }
    if (!legacy && !director && (!PresetPair(items, g_FirstLow, g_FirstHigh, true)
        || !PresetPair(items, g_WaveLow, g_WaveHigh) || !PresetPair(items, g_DeathLow, g_DeathHigh)
        || !PresetPair(items, g_TimeMin, g_TimeMax) || !PresetPair(items, g_QueueBase, g_QueueUpper, false, true)))
    {
        delete items;
        return null;
    }
    return items;
}

bool EntryChanged(PresetEntry entry)
{
    if (entry.cvar == g_GameMode || entry.cvar == g_TankLimits || entry.cvar == g_TankWeights)
    {
        char current[192];
        entry.cvar.GetString(current, sizeof(current));
        return !StrEqual(current, entry.value, entry.cvar != g_GameMode);
    }
    return entry.cvar.FloatValue != StringToFloat(entry.value);
}

bool HasPresetChanges(ArrayList items)
{
    PresetEntry entry;
    for (int i = 0; i < items.Length; i++)
    {
        items.GetArray(i, entry);
        if (entry.cvar != null && EntryChanged(entry)) return true;
    }
    return false;
}

bool PresetVoteAllowed(ArrayList items)
{
    if (items == null || !g_VotePresets.BoolValue || !HasPresetChanges(items)) return false;
    PresetEntry entry;
    for (int i = 0; i < items.Length; i++)
    {
        items.GetArray(i, entry);
        if (entry.cvar == null) return false;
        if (!EntryChanged(entry)) continue;
        int param = PresetParam(entry.cvar);
        if (param >= 0)
        {
            if (!PlayerCategoryAllowed(param) || !PlayerValueAllowed(entry.cvar, StringToFloat(entry.value))) return false;
        }
        else if (entry.cvar == g_GameMode) { if (!g_VoteGame.BoolValue) return false; }
        else if (entry.cvar == g_Mode || entry.cvar == g_QueueEnabled) { if (!g_VoteMode.BoolValue) return false; }
        else if (entry.cvar == g_TankLimits) { if (!g_VoteNumber.BoolValue || !g_VoteAdvanced.BoolValue) return false; }
        else if (entry.cvar == g_TankWeights) { if (!g_VoteAdvanced.BoolValue) return false; }
        else return false;
    }
    return true;
}

bool SamePreset(ArrayList a, ArrayList b)
{
    if (a == null || b == null || a.Length != b.Length) return false;
    PresetEntry left, right;
    for (int i = 0; i < a.Length; i++)
    {
        a.GetArray(i, left);
        b.GetArray(i, right);
        if (left.cvar != right.cvar || !StrEqual(left.value, right.value)) return false;
    }
    return true;
}

ArrayList g_ReloadPreset;
char g_ReloadMode[40], g_ReloadMap[PLATFORM_MAX_PATH];
bool g_ReloadVoted;

// Suppress intermediate change hooks, including temporary defaults during a
// main CFG reload. Only the final effective values can affect a running wave.
ArrayList BeginSettings()
{
    ArrayList snapshot = new ArrayList(ByteCountToCells(192));
    char value[192];
    for (int i = 0; i < g_ConfigVars.Length; i++)
    {
        ConVar cv = g_ConfigVars.Get(i);
        cv.GetString(value, sizeof(value));
        snapshot.PushString(value);
    }
    g_HoldSettings = true;
    return snapshot;
}

bool ChangesSchedule(ConVar cv)
{
    if (cv == g_TimeMin || cv == g_TimeMax || cv == g_TimeMode || cv == g_DifficultyScale
        || cv == g_FirstLow || cv == g_FirstHigh || cv == g_WaveLow || cv == g_WaveHigh
        || cv == g_WaveWindow || cv == g_WaveGap || cv == g_DeathLow || cv == g_DeathHigh
        || cv == g_QueueType || cv == g_QueueTypeRandom || cv == g_LocatorMode || cv == g_RouteFront) return true;
    for (int i = 0; i < sizeof(g_DifficultySeconds); i++)
        if (cv == g_DifficultySeconds[i]) return true;
    return false;
}

void CommitSettings(ArrayList snapshot, bool full = false)
{
    g_HoldSettings = false;
    bool restart, controller, recheck, changed;
    char old[192], value[192];
    for (int i = 0; i < snapshot.Length; i++)
    {
        ConVar cv = g_ConfigVars.Get(i);
        snapshot.GetString(i, old, sizeof(old));
        cv.GetString(value, sizeof(value));
        if (StrEqual(old, value) || (DecimalValue(old) && DecimalValue(value) && StringToFloat(old) == StringToFloat(value))) continue;
        changed = true;
        if (cv == g_Mode || cv == g_QueueEnabled) controller = true;
        else if (cv == g_QueueWay) restart = true;
        else if (cv == g_WaveSlots || cv == g_Recheck) recheck = true;
        else
        {
            if (full && ChangesSchedule(cv)) restart = true;
            ApplySettingChange(cv);
        }
    }
    delete snapshot;
    if (!changed) return;
    g_VoteRevision++;
    if (!g_MapLive || !g_ConfigReady) return;
    bool tracking = g_QueueTracking;
    if (controller) RefreshController();
    if (!tracking || !g_QueueTracking) return;
    if (restart) RestartSchedule();
    else
    {
        if (recheck) QueueSettingChanged(g_Recheck);
        if (g_RulesChanged && !g_QueueSpawning) QueueApplyPlan();
    }
}

void ApplyPresetValues(ArrayList items)
{
    if (!HasPresetChanges(items)) return;
    ArrayList snapshot = BeginSettings();
    PresetEntry entry;
    int mode = -1;
    for (int i = 0; i < items.Length; i++)
    {
        items.GetArray(i, entry);
        if (entry.cvar == g_GameMode || !EntryChanged(entry)) continue;
        if (entry.cvar == g_Mode) mode = StringToInt(entry.value);
        else entry.cvar.SetString(entry.value);
    }
    if (mode >= 0) g_Mode.IntValue = mode;
    CommitSettings(snapshot, items.FindValue(g_QueueBase) >= 0);
}

void ResumePresetAfterReload()
{
    if (g_ReloadPreset == null) return;
    char game[40], map[PLATFORM_MAX_PATH];
    g_GameMode.GetString(game, sizeof(game));
    GetCurrentMap(map, sizeof(map));
    if (StrEqual(game, g_ReloadMode, false) && StrEqual(map, g_ReloadMap, false))
    {
        if (!g_ReloadVoted || PresetVoteAllowed(g_ReloadPreset)) ApplyPresetValues(g_ReloadPreset);
        else PrintToChatAll("[立牌特感管理] 换图后投票规则已变化，预设未应用。请重新发起投票。");
    }
    delete g_ReloadPreset;
}

void ApplyTypedPreset(ArrayList items, const char[] name, bool voted = false)
{
    if (!HasPresetChanges(items)) return;
    PresetEntry entry;
    for (int i = 0; i < items.Length; i++)
    {
        items.GetArray(i, entry);
        if (entry.cvar != g_GameMode || !EntryChanged(entry)) continue;
        GetCurrentMap(g_ReloadMap, sizeof(g_ReloadMap));
        if (!IsMapValid(g_ReloadMap)) return;
        delete g_ReloadPreset;
        g_ReloadPreset = items.Clone();
        strcopy(g_ReloadMode, sizeof(g_ReloadMode), entry.value);
        g_ReloadVoted = voted;
        ApplyGameMode(entry.value);
        return;
    }
    BeginNotices();
    ApplyPresetValues(items);
    BroadcastNotice("预设", "已应用预设 %s。", name);
    EndNotices();
}

void ShowPresetPreview(int client, bool director, const char[] name, bool afterNotice = false)
{
    bool legacy;
    delete g_Preview[client];
    g_Preview[client] = ReadPreset(director, name, legacy);
    if (g_Preview[client] == null)
    {
        PrintToChat(client, "[%s] 读取 %s 失败，请核对文件、参数取值及上下限。", afterNotice ? "预设" : "立牌特感管理", name);
        return;
    }
    g_PreviewRevision[client] = g_VoteRevision;
    g_PreviewDirector[client] = director;
    strcopy(g_PreviewName[client], sizeof(g_PreviewName[]), name);
    Menu menu = new Menu(PreviewAction);
    int chosen = view_as<int>(DesiredMode());
    bool enabled = g_QueueEnabled.BoolValue;
    PresetEntry preview;
    for (int i = 0; !legacy && i < g_Preview[client].Length; i++)
    {
        g_Preview[client].GetArray(i, preview);
        if (preview.cvar == g_Mode) chosen = StringToInt(preview.value);
        else if (preview.cvar == g_QueueEnabled) enabled = StringToInt(preview.value) != 0;
    }
    char path[PLATFORM_MAX_PATH + 48], heading[PRESET_TITLE_BYTES + 1];
    Format(path, sizeof(path), "%s/%s", director ? CFG_DIRECTOR_PRESETS : CFG_QUEUE_PRESETS, name);
    if (legacy)
        strcopy(heading, sizeof(heading), "旧式命令配置 · 将执行整个文件，请先核对原文");
    else
        Format(heading, sizeof(heading), "%s预设 → %s%s", director ? "导演" : "插件", g_ModeNames[chosen],
            chosen == view_as<int>(Mode_Queue) && !enabled ? "（队列关闭，沿用原版）" : "");
    bool pathInTitle = strlen(heading) + 1 + strlen(path) <= PRESET_TITLE_BYTES;
    if (pathInTitle) menu.SetTitle("%s\n%s", heading, path);
    else menu.SetTitle("%s", heading);
    bool allowed = CanManage(client) || (!legacy && EligibleToVote(client) && PresetVoteAllowed(g_Preview[client]));
    bool unchanged = !legacy && !HasPresetChanges(g_Preview[client]);
    if (unchanged) AddPresetNote(menu, "设置与当前一致，无需应用。");
    else menu.AddItem(legacy ? "legacy" : "apply", legacy ? "执行整个文件（含额外命令）" : (CanManage(client) ? "应用预设" : "按此清单发起投票"), allowed ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    if (!pathInTitle) AddPresetNote(menu, path);
    // Additional diagnostics belong to direct preset loading, never a vote diff.
    if (!director && !legacy && CanManage(client) && !unchanged)
    {
        WavePreview(menu, g_Preview[client]);
        AddCapacityPreview(menu, g_Preview[client]);
    }
    PresetEntry entry;
    char old[192], label[420];
    int changes;
    for (int i = 0; i < g_Preview[client].Length; i++)
    {
        g_Preview[client].GetArray(i, entry);
        if (entry.cvar == null) strcopy(label, sizeof(label), entry.value);
        else
        {
            if (!EntryChanged(entry)) continue;
            entry.cvar.GetString(old, sizeof(old));
            SettingDiff(entry.cvar, old, entry.value, label, sizeof(label));
        }
        changes++;
        AddPresetNote(menu, label);
    }
    if (!changes && legacy) AddPresetNote(menu, "旧式或过长的文件，请核对原 CFG。");
    if (!unchanged && !allowed) AddPresetNote(menu, "当前权限不足或超出可投范围，请联系管理员。");
    FitPresetPages(menu);
    menu.Display(client, MENU_TIME_FOREVER);
}

public int PreviewAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && InGame(client)) ShowPresets(client, g_PreviewDirector[client]);
    else if (action == MenuAction_Select && InGame(client) && PanelReady() && g_Preview[client] != null)
    {
        char key[12], name[PLATFORM_MAX_PATH];
        menu.GetItem(item, key, sizeof(key));
        strcopy(name, sizeof(name), g_PreviewName[client]);
        bool director = g_PreviewDirector[client], legacy;
        ArrayList latest = ReadPreset(director, name, legacy);
        bool same = g_PreviewRevision[client] == g_VoteRevision && SamePreset(latest, g_Preview[client]) && legacy == StrEqual(key, "legacy");
        delete latest;
        if (!same)
        {
            PrintToChat(client, "[立牌特感管理] 设置或 %s 已变化，请重新预览并确认。", name);
            ShowPresetPreview(client, director, name, true);
        }
        else if (CanManage(client))
        {
            if (legacy) ApplyPreset(director, name);
            else ApplyTypedPreset(g_Preview[client], name);
            ShowPanel(client);
        }
        else if (!legacy && PresetVoteAllowed(g_Preview[client]))
        {
            if (!StartProposal(client, director ? Proposal_DirectorPreset : Proposal_QueuePreset, 0, name, name)) ShowPanel(client);
        }
    }
    return 0;
}

bool ProposalStillAllowed()
{
    if (g_Proposal == Proposal_System)
        return g_VoteMode.BoolValue && g_ProposedValue == (g_DebugPaused ? 1 : 0);
    if (g_Proposal == Proposal_Defaults)
        return g_VotePresets.BoolValue && MainFileUnchanged();
    if (g_Proposal == Proposal_DirectorPreset || g_Proposal == Proposal_QueuePreset)
    {
        bool legacy;
        ArrayList current = ReadPreset(g_Proposal == Proposal_DirectorPreset, g_ProposedText, legacy);
        bool ok = !legacy && SamePreset(current, g_VotePreset) && PresetVoteAllowed(g_VotePreset);
        delete current;
        return ok;
    }
    if (g_Proposal != Proposal_Parameters) return true;
    int admin = GetClientOfUserId(g_ProposalAdmin);
    if (admin > 0 && CanManage(admin)) return true;
    for (int i = 0; i < g_ParamCount; i++)
        if (g_VotedParam[i] && (!PlayerCategoryAllowed(i) || !PlayerValueAllowed(g_Params[i].cvar, float(g_VotedValue[i]) / 100.0))) return false;
    return true;
}

public Action CmdVoteDetails(int client, int args)
{
    if (!g_VotePending || g_ProposedRevision != g_VoteRevision)
        ReplyToCommand(client, "[立牌特感管理] 当前没有进行中的提案。");
    else
    {
        ReplyToCommand(client, "[立牌特感管理] 本次投票的改动清单");
        DescribeProposal(client);
    }
    return Plugin_Handled;
}
