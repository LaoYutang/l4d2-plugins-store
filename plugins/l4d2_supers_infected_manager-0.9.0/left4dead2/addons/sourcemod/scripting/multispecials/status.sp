// SPDX-License-Identifier: GPL-3.0-or-later

void FormatSeconds(float seconds, char[] text, int size)
{
    if (seconds < 0.0) { strcopy(text, size, "未知"); return; }
    Format(text, size, "%.2f", seconds);
    int last = strlen(text) - 1;
    while (last >= 0 && text[last] == '0') text[last--] = 0;
    if (last >= 0 && text[last] == '.') text[last] = 0;
    StrCat(text, size, "s");
}

void QueueIntervalText(char[] text, int size)
{
    if (g_QueueWay.IntValue == Refill_Individual && g_FirstWaveDone && g_NextWave <= 0.0)
        Format(text, size, "逐只 %.1f–%.1fs", g_DeathLow.FloatValue, g_DeathHigh.FloatValue);
    else if (g_WaveTimer != null || g_NextWave > 0.0) FormatSeconds(g_ScheduledInterval, text, size);
    else if (!g_FirstWaveDone) FormatSeconds(g_FirstTime.FloatValue, text, size);
    else if ((!g_DifficultyScale.BoolValue || g_Difficulty == null) && g_TimeMode.IntValue == 0)
    {
        float lo = g_TimeMin.FloatValue, hi = g_TimeMax.FloatValue;
        if (lo >= hi) FormatSeconds(hi, text, size);
        else
        {
            char a[24], b[24];
            FormatSeconds(lo, a, sizeof(a));
            FormatSeconds(hi, b, sizeof(b));
            a[strlen(a) - 1] = 0;
            Format(text, size, "%s–%s", a, b);
        }
    }
    else FormatSeconds(QueueDelay(g_LiveTotal, QueueTarget()), text, size);
}

void ReadDirectorRules(int &count, float &seconds)
{
    int base = g_Engine[Engine_Minions] == null ? -1 : g_Engine[Engine_Minions].IntValue;
    ConVar interval = FindConVar(g_FinaleLive ? "director_special_battlefield_respawn_interval" : "director_special_respawn_interval");
    float fallback = interval == null ? -1.0 : interval.FloatValue;
    if (g_Active == Mode_Director && !g_DirectorOptionsApplied)
    {
        base = g_DirActiveMax;
        fallback = g_DirectorInterval.FloatValue;
    }

    // Ask the director for its resolved values, including the active script
    // scope and hook results. A negative sentinel allows absent keys to fall through.
    count = L4D2_GetScriptValueInt("cm_MaxSpecials", -1);
    if (count < 0) count = L4D2_GetScriptValueInt("MaxSpecials", base);
    seconds = L4D2_GetScriptValueFloat("cm_SpecialRespawnInterval", -1.0);
    if (seconds < 0.0) seconds = L4D2_GetScriptValueFloat("SpecialRespawnInterval", fallback);
    if (g_Engine[Engine_Specials] != null && g_Engine[Engine_Specials].BoolValue) count = 0;
}

void FormatPanelHeader(int client, char[] text, int size)
{
    char quantity[24] = "未知", delay[48] = "未知";
    int count = -1;
    if (g_DebugPaused) { count = 0; FormatSeconds(0.0, delay, sizeof(delay)); }
    else if (g_MapLive && g_ConfigReady)
    {
        if (g_Active == Mode_Queue)
        {
            count = QueueTarget();
            QueueIntervalText(delay, sizeof(delay));
        }
        else
        {
            float interval;
            ReadDirectorRules(count, interval);
            FormatSeconds(interval, delay, sizeof(delay));
        }
    }
    if (count >= 0) Format(quantity, sizeof(quantity), "%d 只", count);
    Format(text, size, "立牌特感管理 v%s [%s]\n%s｜在场上限 %s｜计时设置 %s",
        VERSION, CanManage(client) ? "管理" : "投票", g_ShortModeNames[g_Active], quantity, delay);
}

void ShowPopulation(int client, bool director)
{
    TeamPopulation team;
    team.Read(director ? g_DirBots.BoolValue : g_CountBots.BoolValue);
    DeathPolicy policy = director ? DirectorDeathPolicy() : QueueDeathPolicy();
    bool scale = director ? g_DirPlayerScale.BoolValue : g_QueueScale.BoolValue;
    int lo, hi, base, gain, loss, total;
    if (director)
    {
        lo = g_DirectorRange.low; hi = g_DirectorRange.high; base = g_DirectorRange.value;
        gain = g_DirGrowth; loss = g_DirLoss; total = g_DirActiveMax;
    }
    else
    {
        lo = g_QueueBase.IntValue;
        hi = g_QueueUpper.IntValue > lo ? g_QueueUpper.IntValue : lo;
        base = g_QueueRange.low > 0 ? g_QueueRange.value : lo;
        total = ScaledQuantity(team, base, scale, policy, g_QueuePlayers.IntValue, g_PlayerStep.IntValue,
            g_QueueIncrease.FloatValue, g_QueueLoss.IntValue, 32, gain, loss);
    }
    char range[32];
    if (lo == hi) Format(range, sizeof(range), "%d 只", lo);
    else Format(range, sizeof(range), "%d–%d 只", lo, hi);
    ConVar upper = director ? g_DirUpper : g_QueueUpper;
    if (upper.IntValue > 0 && upper.IntValue < lo)
        ReplyToCommand(client, "[基础数量] 上限 %d 只低于下限 %d 只，按 %d 只计算。", upper.IntValue, lo, lo);
    if (scale)
        ReplyToCommand(client, "[人数调整] 计入 %d 人｜队内存活 %d、阵亡 %d｜旁观 %d 人不计", team.Count(policy), team.members - team.dead, team.dead, team.spectators);
    ReplyToCommand(client, "[在场上限] 基础 %s｜人数增加 %d 只｜阵亡扣减 %d 只｜%s %d 只",
        range, gain, loss, director ? "导演上限" : "插件上限", total);
    if (team.humans == 0) ReplyToCommand(client, "[人数调整] 等待真人加入生还者队。");
    else if (director && total == 0) ReplyToCommand(client, "[突变挑战] 等待救援事件开始后刷特。");
}
