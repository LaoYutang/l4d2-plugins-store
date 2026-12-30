// SPDX-License-Identifier: GPL-3.0-or-later

bool SystemVoteReady()
{
    return g_MapLive && g_ConfigReady && !g_RoundOver;
}

bool VoteReady(ProposalKind kind)
{
    if (kind == Proposal_System || kind == Proposal_Defaults) return SystemVoteReady();
    return PanelReady();
}

// A reload ballot is tied to the exact server-owned file that existed at launch.
ArrayList ReadMainFile()
{
    char path[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, path, sizeof(path), "../../cfg/sourcemod/" ... CONFIG_FILE);
    File file = OpenFile(path, "rb");
    if (file == null) return null;
    ArrayList snapshot = new ArrayList();
    int bytes[256], read;
    while ((read = file.Read(bytes, sizeof(bytes), 1)) > 0)
        for (int i = 0; i < read; i++) snapshot.Push(bytes[i]);
    bool ok = read == 0 && file.EndOfFile();
    delete file;
    if (!ok) { delete snapshot; return null; }
    return snapshot;
}

bool MainFileUnchanged()
{
    ArrayList current = ReadMainFile();
    bool same = current != null && g_DefaultSnapshot != null && current.Length == g_DefaultSnapshot.Length;
    if (same)
        for (int i = 0; i < current.Length; i++)
            if (current.Get(i) != g_DefaultSnapshot.Get(i)) { same = false; break; }
    delete current;
    return same;
}

void ParamTitle(int param, char[] label, int size)
{
    char mode[16];
    if (g_Params[param].page == Params_Common) strcopy(mode, sizeof(mode), "通用");
    else strcopy(mode, sizeof(mode), g_Params[param].group == Group_Tools ? "提示" : (g_Params[param].page == Params_Director ? "导演" : "插件"));
    if (g_Params[param].page >= Params_ClassFirst)
        Format(label, size, "%s · %s · %s", mode, g_ClassLabels[view_as<int>(g_Params[param].page) - view_as<int>(Params_ClassFirst)], g_Params[param].name);
    else Format(label, size, "%s · %s", mode, g_Params[param].name);
}

void SettingDiff(ConVar cv, const char[] before, const char[] after, char[] line, int size)
{
    int i = PresetParam(cv);
    char key[128], old[192], next[192];
    if (i >= 0)
    {
        ParamTitle(i, key, sizeof(key));
        FormatParam(i, RoundToNearest(StringToFloat(before) * 100.0), old, sizeof(old));
        FormatParam(i, RoundToNearest(StringToFloat(after) * 100.0), next, sizeof(next));
    }
    else if (cv == g_GameMode)
    {
        strcopy(key, sizeof(key), "游戏模式");
        GameModeName(before, old, sizeof(old));
        GameModeName(after, next, sizeof(next));
    }
    else if (cv == g_Mode)
    {
        strcopy(key, sizeof(key), "刷特模式");
        strcopy(old, sizeof(old), g_ModeNames[StringToInt(before)]);
        strcopy(next, sizeof(next), g_ModeNames[StringToInt(after)]);
    }
    else
    {
        cv.GetName(key, sizeof(key));
        strcopy(old, sizeof(old), before);
        strcopy(next, sizeof(next), after);
        char suffix[8];
        if (cv == g_PlayerMinCount || cv == g_PlayerMaxCount) suffix = " 只";
        if (cv == g_VoteSeconds || cv == g_PlayerMinTime || cv == g_PlayerMaxTime) suffix = "s";
        StrCat(old, sizeof(old), suffix);
        StrCat(next, sizeof(next), suffix);
        float lower, upper;
        if (cv.GetBounds(ConVarBound_Lower, lower) && cv.GetBounds(ConVarBound_Upper, upper) && lower == 0.0 && upper == 1.0)
        {
            strcopy(old, sizeof(old), StringToInt(before) ? "开启" : "关闭");
            strcopy(next, sizeof(next), StringToInt(after) ? "开启" : "关闭");
        }
    }
    Format(line, size, "%s：%s → %s", key, old, next);
}

void ProposalLine(int client, const char[] line, const char[] module = "投票提案")
{
    if (client < 0) PrintToChatAll("[%s] %s", module, line);
    else ReplyToCommand(client, "[%s] %s", module, line);
}

// Format the approved snapshot before applying it, while old values are still available.
void DescribeProposal(int client)
{
    char line[420], old[192], next[192], key[128];
    if (g_Proposal == Proposal_Parameters)
    {
        for (int i = 0; i < g_ParamCount; i++)
        {
            if (!g_VotedParam[i]) continue;
            ParamTitle(i, key, sizeof(key));
            FormatParam(i, RoundToNearest(g_Params[i].cvar.FloatValue * 100.0), old, sizeof(old));
            FormatParam(i, g_VotedValue[i], next, sizeof(next));
            Format(line, sizeof(line), "%s：%s → %s", key, old, next);
            ProposalLine(client, line, g_GroupNames[g_Params[i].group]);
        }
    }
    else if (g_Proposal == Proposal_DirectorPreset || g_Proposal == Proposal_QueuePreset)
    {
        PresetEntry entry;
        Format(line, sizeof(line), "加载预设 %s", g_ProposedText);
        ProposalLine(client, line);
        for (int i = 0; i < g_VotePreset.Length; i++)
        {
            g_VotePreset.GetArray(i, entry);
            if (!EntryChanged(entry)) continue;
            entry.cvar.GetString(old, sizeof(old));
            SettingDiff(entry.cvar, old, entry.value, line, sizeof(line));
            int param = PresetParam(entry.cvar);
            ProposalLine(client, line, param < 0 ? "预设" : g_GroupNames[g_Params[param].group]);
        }
    }
    else
    {
        if (g_Proposal == Proposal_SpawnMode)
            Format(line, sizeof(line), "刷特模式 %s → %s", g_ModeNames[g_Active], g_ModeNames[g_ProposedValue]);
        else if (g_Proposal == Proposal_GameMode)
        {
            g_GameMode.GetString(old, sizeof(old));
            SettingDiff(g_GameMode, old, g_ProposedText, line, sizeof(line));
        }
        else if (g_Proposal == Proposal_System)
            strcopy(line, sizeof(line), g_ProposedValue ? "导演系统 关闭 → 开启" : "导演系统 开启 → 关闭（清场停刷）");
        else strcopy(line, sizeof(line), "重新读取 " ... CONFIG_FILE);
        ProposalLine(client, line);
    }
}

void ReloadMainWithReport()
{
    ArrayList before = new ArrayList(ByteCountToCells(192));
    char old[192], now[192], line[420];
    for (int i = 0; i <= g_ConfigVars.Length; i++)
    {
        ConVar cv = i == g_ConfigVars.Length ? g_GameMode : g_ConfigVars.Get(i);
        cv.GetString(old, sizeof(old));
        before.PushString(old);
    }
    ArrayList snapshot = BeginSettings();
    g_RouteFront.RestoreDefault();
    g_PathCheck.RestoreDefault();
    RestoreWaveDefaults();
    g_QueueWay.RestoreDefault();
    ServerCommand("exec \"sourcemod/" ... CONFIG_FILE ... "\"");
    ServerExecute();
    CommitSettings(snapshot, true);
    int changed;
    for (int i = 0; i < before.Length; i++)
    {
        ConVar cv = i == g_ConfigVars.Length ? g_GameMode : g_ConfigVars.Get(i);
        before.GetString(i, old, sizeof(old));
        cv.GetString(now, sizeof(now));
        if (StrEqual(old, now)) continue;
        if (DecimalValue(old) && DecimalValue(now) && StringToFloat(old) == StringToFloat(now)) continue;
        SettingDiff(cv, old, now, line, sizeof(line));
        ProposalLine(-1, line, "重读主 CFG");
        changed++;
    }
    if (!changed) ProposalLine(-1, "已读取 " ... CONFIG_FILE ... "，设置未变化。", "重读主 CFG");
    delete before;
}

bool VoteReloadsMap()
{
    if (g_Proposal == Proposal_GameMode)
    {
        char current[48];
        g_GameMode.GetString(current, sizeof(current));
        return !StrEqual(current, g_ProposedText, false);
    }
    if (g_Proposal != Proposal_DirectorPreset && g_Proposal != Proposal_QueuePreset) return false;
    PresetEntry entry;
    for (int i = 0; i < g_VotePreset.Length; i++)
    {
        g_VotePreset.GetArray(i, entry);
        if (entry.cvar == g_GameMode && EntryChanged(entry)) return true;
    }
    return false;
}

enum struct MenuRecipient
{
    int serial;
    int account;
}

ArrayList g_ReopenMenus;
int g_MapGeneration, g_ReopenGeneration;
float g_ReopenDeadline;
Handle g_ReopenTimer;

void MarkVoter(int client)
{
    if (!InGame(client)) return;
    MenuRecipient who;
    who.serial = GetClientSerial(client);
    who.account = GetSteamAccountID(client, false);
    if (g_VoteViewers.FindValue(who.serial) == -1) g_VoteViewers.PushArray(who);
}

void ReturnVoters(bool afterMap)
{
    delete g_ReopenTimer;
    delete g_ReopenMenus;
    g_ReopenMenus = g_VoteViewers;
    g_VoteViewers = null;
    if (g_ReopenMenus == null) return;
    g_ReopenGeneration = g_MapGeneration + (afterMap ? 1 : 0);
    g_ReopenDeadline = GetEngineTime() + (afterMap ? 120.0 : 10.0);
    g_ReopenTimer = CreateTimer(0.5, ReopenVoteMenus, _, TIMER_REPEAT);
}

public Action ReopenVoteMenus(Handle timer)
{
    if (GetEngineTime() < g_ReopenDeadline && g_MapGeneration <= g_ReopenGeneration)
    {
        if (g_MapGeneration == g_ReopenGeneration && g_MapLive && g_ConfigReady)
        {
            MenuRecipient who;
            for (int i = g_ReopenMenus.Length - 1; i >= 0; i--)
            {
                g_ReopenMenus.GetArray(i, who);
                int client = GetClientFromSerial(who.serial);
                if (!client && who.account)
                    for (int j = 1; j <= MaxClients; j++)
                        if (InGame(j) && GetSteamAccountID(j, false) == who.account) { client = j; break; }
                if (!InGame(client)) continue;
                ShowPanel(client);
                g_ReopenMenus.Erase(i);
            }
        }
        if (g_ReopenMenus.Length) return Plugin_Continue;
    }
    delete g_ReopenMenus;
    g_ReopenTimer = null;
    return Plugin_Stop;
}
