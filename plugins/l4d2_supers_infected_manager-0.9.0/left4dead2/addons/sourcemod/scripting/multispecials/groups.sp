// SPDX-License-Identifier: GPL-3.0-or-later

int DraftNumber(int client, int param)
{
    return g_DraftSet[client][param] ? g_DraftValue[client][param] : RoundToNearest(g_Params[param].cvar.FloatValue * 100.0);
}

int DraftCount(int client)
{
    int count;
    for (int i = 0; i < g_ParamCount; i++)
        if (g_DraftSet[client][i]) count++;
    return count;
}

int DraftSetting(int client, ConVar cvar)
{
    return DraftNumber(client, PresetParam(cvar)) / 100;
}

void AddGroupLink(Menu menu, MenuGroup group)
{
    char key[24];
    Format(key, sizeof(key), "s|%d", group);
    menu.AddItem(key, g_GroupNames[group]);
}

void AddReview(Menu menu, int client)
{
    char oldValue[64], next[64], label[220], name[96];
    menu.AddItem("confirm", "发起投票");
    if (CanManage(client) && g_AdminDirect.BoolValue) menu.AddItem("direct", "直接应用（管理员）");
    menu.AddItem("discard", "丢弃全部草稿");
    for (int i = 0; i < g_ParamCount; i++)
    {
        if (!g_DraftSet[client][i]) continue;
        ParamTitle(i, name, sizeof(name));
        FormatParam(i, RoundToNearest(g_Params[i].cvar.FloatValue * 100.0), oldValue, sizeof(oldValue));
        FormatParam(i, g_DraftValue[client][i], next, sizeof(next));
        Format(label, sizeof(label), "%s：%s → %s", name, oldValue, next);
        menu.AddItem("_", label, ITEMDRAW_DISABLED);
    }
}

void StageNumber(int client, int param, int value)
{
    g_DraftSet[client][param] = value != RoundToNearest(g_Params[param].cvar.FloatValue * 100.0);
    g_DraftValue[client][param] = value;
}

bool ValidDraftPair(int client, ConVar lower, ConVar upper, bool strict, bool zeroFixed, const char[] label)
{
    int a = PresetParam(lower), b = PresetParam(upper);
    if (!g_DraftSet[client][a] && !g_DraftSet[client][b]) return true;
    int lo = DraftNumber(client, a), hi = DraftNumber(client, b);
    if (lo < 0 || hi < 0 || (zeroFixed && hi == 0) || (strict ? lo < hi : lo <= hi)) return true;
    PrintToChat(client, "[立牌特感管理] %s的下限必须%s上限，请修改后再提交。", label, strict ? "小于" : "小于或等于");
    return false;
}

bool ValidateDraft(int client)
{
    if ((g_DraftSet[client][PresetParam(g_FirstLow)] || g_DraftSet[client][PresetParam(g_FirstHigh)])
        && ((DraftSetting(client, g_FirstLow) == 0) != (DraftSetting(client, g_FirstHigh) == 0)))
    {
        PrintToChat(client, "[立牌特感管理] 首波上下限请同时填 0，或同时填正整数。");
        return false;
    }
    if (!ValidDraftPair(client, g_DirectorMax, g_DirUpper, false, true, "导演基础数量")
        || !ValidDraftPair(client, g_QueueBase, g_QueueUpper, false, true, "插件基础数量")
        || !ValidDraftPair(client, g_FirstLow, g_FirstHigh, false, false, "首波计划量")
        || !ValidDraftPair(client, g_WaveLow, g_WaveHigh, false, false, "后续每波计划量")
        || !ValidDraftPair(client, g_DeathLow, g_DeathHigh, false, false, "逐只补位延迟")
        || !ValidDraftPair(client, g_TimeMin, g_TimeMax, false, false, "常规刷新间隔")
        || !ValidDraftPair(client, g_DirectorMinDist, g_DirectorMaxDist, true, false, "导演出生距离")
        || !ValidDraftPair(client, g_QueueMinDist, g_QueueMaxDist, true, false, "插件通用出生距离")) return false;
    for (int i = 0; i < CLASS_COUNT; i++)
        if (!ValidDraftPair(client, g_RoleMin[i], g_RoleMax[i], true, false, g_ClassLabels[i])) return false;
    return true;
}

bool VisibleParam(int client, ConVar cv, MenuGroup group, int locator)
{
    if (group == Group_DScale || group == Group_Who)
    {
        ConVar scale = group == Group_DScale ? g_DirPlayerScale : g_QueueScale;
        if (cv != scale && !DraftSetting(client, scale)) return false;
        if (cv == g_DirAliveStep) return DraftSetting(client, g_DirAliveScale) == 1;
        if (cv == g_QueueLoss) return DraftSetting(client, g_CountDead) == 2;
    }
    if (cv == g_QueueTypeRandom) return false; // The combination picker edits both values.
    int way = DraftSetting(client, g_QueueWay);
    if (cv == g_SpreadMode) return locator == 4 && way == Refill_Waves && DraftSetting(client, g_VariablePick) == 2;
    if (cv == g_RiskAvoid) return locator == 4 && DraftSetting(client, g_VariablePick) >= 1 && DraftSetting(client, g_PathCheck) && DraftSetting(client, g_IdleEnabled);
    if (cv == g_PairMode) return way == Refill_Waves && DraftSetting(client, g_QueueType) == 7 && !DraftSetting(client, g_QueueTypeRandom) && DraftSetting(client, g_WaveOrder) == 3;
    if (cv == g_CloseBias) return locator == 4 && DraftSetting(client, g_VariablePick) == 2;
    if (cv == g_TeamBias) return locator == 4 && DraftSetting(client, g_VariablePick) == 2;
    if (cv == g_WavePattern) return way == Refill_Waves;
    if (cv == g_SecondAt) return way == Refill_Waves && DraftSetting(client, g_WavePattern) == 1;
    if (cv == g_ClassPick || cv == g_SyncWait)
        return DraftSetting(client, g_QueueType) == 7 && !DraftSetting(client, g_QueueTypeRandom)
            && (cv == g_ClassPick || (way == Refill_Waves && DraftSetting(client, g_WaveOrder) == 3));
    if (cv == g_WaveOrder) return way == Refill_Waves && DraftSetting(client, g_QueueType) == 7 && !DraftSetting(client, g_QueueTypeRandom);
    if (cv == g_VariablePick) return locator == 4;
    if (cv == g_WaveSeparation) return locator == 4 && way == Refill_Waves && DraftSetting(client, g_VariablePick) >= 1;
    if (cv == g_Recheck) return way == Refill_Waves && DraftSetting(client, g_WaveSlots) > 0;
    if (cv == g_WaveSlots || cv == g_WaveGap || cv == g_WaveWindow) return way == Refill_Waves;
    if (cv == g_FirstLow || cv == g_FirstHigh || cv == g_WaveLow || cv == g_WaveHigh) return way == Refill_Waves;
    if (cv == g_DeathLow || cv == g_DeathHigh) return way == Refill_Individual;
    if (way == Refill_Individual && (cv == g_TimeMin || cv == g_TimeMax || cv == g_TimeMode || cv == g_DifficultyScale)) return false;
    if ((cv == g_Penalty || cv == g_WaveClass || cv == g_WaveControl) && way != Refill_Waves) return false;
    if (cv == g_WaveControl || cv == g_WaveClass || cv == g_WeightScale || cv == g_Penalty || cv == g_ControlCap) return DraftSetting(client, g_QueueType) == 7 && !DraftSetting(client, g_QueueTypeRandom);
    if (cv == g_TimeMin || cv == g_TimeMax || cv == g_TimeMode) return !DraftSetting(client, g_DifficultyScale);
    if (cv == g_FlowPolicy) return DraftSetting(client, g_DirectorFlow) >= 0;
    if (cv == g_VariableVisible || cv == g_RouteFront) return locator == 4;
    if (locator == 4 && group == Group_RoleSpot && cv == g_RoleFront[g_GroupClass[client]] && DraftSetting(client, g_RouteFront)) return false;
    if (cv == g_DownLimit) return DraftSetting(client, g_DownPause) != 0;
    if (cv == g_TankAction) return DraftSetting(client, g_QueueTank) != 0;
    if (cv == g_InactiveTime) return DraftSetting(client, g_IdleEnabled) != 0;
    if (cv == g_CatchFastDist) return DraftSetting(client, g_CatchFast) != 0;
    if (cv == g_CatchSlowDist) return DraftSetting(client, g_CatchSlow) != 0;
    if (cv == g_BiledWindow) return DraftSetting(client, g_AttackBiled) != 0;
    if (cv == g_IdleTargetTime) return DraftSetting(client, g_AttackIdle) != 0;
    return true;
}

void AddGroupParams(Menu menu, int client, MenuGroup group, int locator)
{
    char info[24], label[240], formatted[96];
    for (int i = 0; i < g_ParamCount; i++)
    {
        if (g_Params[i].group != group) continue;
        ConVar cv = g_Params[i].cvar;
        if ((group == Group_QClass || group == Group_RoleSpot)
            && view_as<int>(g_Params[i].page) - view_as<int>(Params_ClassFirst) != g_GroupClass[client]) continue;
        if (!VisibleParam(client, cv, group, locator)) continue;
        FormatParam(i, DraftNumber(client, i), formatted, sizeof(formatted));
        bool changed = g_DraftSet[client][i];
        if (cv == g_QueueType)
        {
            if (DraftSetting(client, g_QueueTypeRandom)) strcopy(formatted, sizeof(formatted), "每回合随机单职业");
            changed = changed || g_DraftSet[client][PresetParam(g_QueueTypeRandom)];
        }
        Format(info, sizeof(info), "p|%d", i);
        Format(label, sizeof(label), "%s%s [%s]", changed ? "* " : "", g_Params[i].name, formatted);
        if (group == Group_DCount && g_Active == Mode_Director)
        {
            for (int role = 0; role < CLASS_COUNT; role++)
                if (cv == g_DirectorClass[role]) Format(label, sizeof(label), "%s%s [手动 %s / 当前 %d]", changed ? "* " : "", g_Params[i].name, formatted, g_DirClassLimit[role]);
        }
        menu.AddItem(info, label, CanEditParam(client, i) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    }
}

void ShowGroup(int client, MenuGroup group)
{
    if (!SameDraft(client))
    {
        PrintToChat(client, "[立牌特感管理] 设置或回合已变化，请重新打开参数页。");
        ShowPanel(client);
        return;
    }
    g_Group[client] = group;
    Menu menu = new Menu(GroupAction);
    char title[384], label[160], key[24];
    int locator = DraftSetting(client, g_LocatorMode);
    if (locator != 2 && locator != 4) locator = 1;
    int way = DraftSetting(client, g_QueueWay);
    bool director = group == Group_DNumber || group == Group_DScale;
    bool mixed = DraftSetting(client, g_QueueType) == 7 && !DraftSetting(client, g_QueueTypeRandom);
    strcopy(title, sizeof(title), g_GroupNames[group]);
    if (group == Group_RoleSpot || group == Group_QClass)
        Format(title, sizeof(title), "%s · %s", g_ClassLabels[g_GroupClass[client]], g_GroupNames[group]);
    else if ((group == Group_Director && g_Active != Mode_Director) || (group == Group_Plugin && g_Active != Mode_Queue))
        StrCat(title, sizeof(title), "\n当前模式未启用，可先调整设置");
    else if (group == Group_DNumber || group == Group_QNumber)
    {
        int lo = DraftSetting(client, director ? g_DirectorMax : g_QueueBase), hi = DraftSetting(client, director ? g_DirUpper : g_QueueUpper);
        if (hi <= lo) Format(title, sizeof(title), "%s\n基础上限 %d 只（固定）", g_GroupNames[group], lo);
        else Format(title, sizeof(title), "%s\n随机范围 %d–%d 只（%s抽取）", g_GroupNames[group], lo, hi, director ? "每回合" : "开波时");
    }
    else if (group == Group_Who || group == Group_DScale)
    {
        if (DraftSetting(client, director ? g_DirPlayerScale : g_QueueScale))
            Format(title, sizeof(title), "按生还者人数调整 · 不计旁观者\n超过 %d 人后，每满 %d 人增加 %.1f 只",
                DraftSetting(client, director ? g_DirThreshold : g_QueuePlayers), DraftSetting(client, director ? g_DirStride : g_PlayerStep),
                float(DraftNumber(client, PresetParam(director ? g_DirPlayerStep : g_QueueIncrease))) / 100.0);
    }
    else if (group == Group_DCount && g_Active == Mode_Director)
        Format(title, sizeof(title), "职业上限 · 当前%s配额", (g_DirPlayerScale.BoolValue && g_DirectorTeam.Count(DirectorDeathPolicy()) > g_DirThreshold.IntValue) ? "自动" : "手动");
    else if (group == Group_DFlow && g_Active == Mode_Director)
    {
        float flow = L4D2_GetScriptValueFloat("RelaxMaxFlowTravel", g_Engine[Engine_Flow] != null ? g_Engine[Engine_Flow].FloatValue : g_MapFlow);
        Format(title, sizeof(title), "导演休整期推进距离\n地图 %.0f / 生效 %.0f 单位", g_MapFlow, flow);
    }
    else if (group == Group_DTempo && g_Active == Mode_Director)
    {
        int cap; float seconds; char timing[32];
        ReadDirectorRules(cap, seconds);
        FormatSeconds(seconds, timing, sizeof(timing));
        Format(title, sizeof(title), "复活间隔与加速补位\n当前复活间隔 %s", timing);
    }
    else if (group == Group_QCount && !mixed) StrCat(title, sizeof(title), "\n单职业按总上限生成，不使用混合配额");
    else if (group == Group_QCount)
    {
        int limits[CLASS_COUNT], weights[CLASS_COUNT];
        for (int i = 0; i < CLASS_COUNT; i++)
        {
            limits[i] = DraftSetting(client, g_QueueClass[i]);
            weights[i] = DraftSetting(client, g_QueueWeight[i]);
        }
        int cap = DraftSetting(client, g_ControlCap);
        int normal = ProfileCapacity(limits, weights, cap);
        if (DraftSetting(client, g_TankAction))
        {
            QueueApplyProfile(g_TankLimits, limits, 32);
            QueueApplyProfile(g_TankWeights, weights, 10000);
        }
        if (DraftSetting(client, g_QueueTank))
            Format(label, sizeof(label), "\n职业合计上限 · 普通 %d 只 / 坦克期 %d 只，仍受总上限限制", normal, ProfileCapacity(limits, weights, cap));
        else Format(label, sizeof(label), "\n职业合计上限 %d 只 / 坦克期暂停", normal);
        StrCat(title, sizeof(title), label);
    }
    else if (group == Group_Protect) StrCat(title, sizeof(title), "\n所有保护解除后继续剩余倒计时");
    else if (group == Group_Behavior) StrCat(title, sizeof(title), "\n导演刷特与插件刷特共用");
    else if (group == Group_Clear && !DraftSetting(client, g_PathCheck))
        StrCat(title, sizeof(title), "\n路径检查已关闭，仅检查无威胁");
    else if (group == Group_Spot && locator == 4) StrCat(title, sizeof(title), "\n通用距离用于引擎寻位，职业距离另设");
    if (locator == 4 && DraftSetting(client, g_RouteFront) && (group == Group_Target || group == Group_RoleSpot || group == Group_Locate))
        StrCat(title, sizeof(title), group == Group_Target ? "\n仅路线前方已开启，固定围绕最靠前的队员" : "\n只在全队路线前方出生，忽略视角概率");
    if (way == Refill_Waves && group == Group_QNumber)
        StrCat(title, sizeof(title), "\n首波和强制开波不受空位门槛限制。复查见“首波与补位计时”。");
    if (group == Group_QCount && mixed && DraftSetting(client, g_ClassPick) == 1)
        StrCat(title, sizeof(title), "\n优先补缺仅在占用比例相同时比较权重");
    if (way == Refill_Waves && group == Group_QCount && mixed && DraftSetting(client, g_WaveOrder) == 3)
        StrCat(title, sizeof(title), "\n辅助等待时间见“首波与补位计时”");
    if (way == Refill_Waves && group == Group_QCount && mixed)
        StrCat(title, sizeof(title), "\n控制型含烟鬼、猎人、猴子和牛。死亡腾出在场名额，不返还本波名额。");
    if (way == Refill_Waves && group == Group_Time)
    {
        int slots = DraftSetting(client, g_WaveSlots);
        Format(label, sizeof(label), "\n后续每波计划 %d–%d 只", DraftSetting(client, g_WaveLow), DraftSetting(client, g_WaveHigh));
        StrCat(title, sizeof(title), label);
        if (slots > 0)
        {
            Format(label, sizeof(label), "｜至少空 %d 位才开波", slots);
            StrCat(title, sizeof(title), label);
        }
        StrCat(title, sizeof(title), "\n按成功出场计算间隔。时限 0 可跨波保留。");
    }
    menu.SetTitle("%s", title);
    int count = DraftCount(client);
    if (group == Group_Review) AddReview(menu, client);
    else
    {
        if (count)
        {
            Format(label, sizeof(label), "查看草稿（%d 项待生效）", count);
            menu.AddItem("review", label);
        }
        AddGroupParams(menu, client, group, locator);
        for (MenuGroup child = Group_Director; child < Group_Review; child++)
        {
            if (child == group || g_GroupParents[child] != group || child == Group_RoleSpot || child == Group_QClass) continue;
            if (child == Group_Difficulty && (way == Refill_Individual || !DraftSetting(client, g_DifficultyScale))) continue;
            if ((child == Group_RoleList || child == Group_Target) && locator != 4) continue;
            if (child == Group_AdvancedSpot && locator == 1) continue;
            if (group == Group_Plugin || child == Group_DScale || child == Group_Who)
            {
                Format(key, sizeof(key), "s|%d", child);
                if (child == Group_Locate)
                    Format(label, sizeof(label), "%s [%s%s]", g_GroupNames[child], g_LocatorLabels[locator == 2 ? 1 : (locator == 4 ? 2 : 0)],
                        locator == 4 && DraftSetting(client, g_RouteFront) ? " · 仅路线前方" : "");
                else if (child == Group_QNumber)
                {
                    int lo = DraftSetting(client, g_QueueBase), hi = DraftSetting(client, g_QueueUpper);
                    char base[40];
                    if (hi > lo) Format(base, sizeof(base), "%d–%d 只", lo, hi);
                    else Format(base, sizeof(base), "%d 只", lo);
                    if (way == Refill_Waves)
                        Format(label, sizeof(label), "%s [基础 %s｜每波 %d–%d 只]", g_GroupNames[child], base, DraftSetting(client, g_WaveLow), DraftSetting(client, g_WaveHigh));
                    else Format(label, sizeof(label), "%s [基础 %s]", g_GroupNames[child], base);
                }
                else if (child == Group_Time)
                {
                    if (way != Refill_Individual && DraftSetting(client, g_DifficultyScale))
                        Format(label, sizeof(label), "%s [%s｜按难度]", g_GroupNames[child], g_WayLabels[way]);
                    else
                    {
                        char low[20], high[20];
                        FormatSeconds(float(DraftNumber(client, PresetParam(way == Refill_Individual ? g_DeathLow : g_TimeMin))) / 100.0, low, sizeof(low));
                        FormatSeconds(float(DraftNumber(client, PresetParam(way == Refill_Individual ? g_DeathHigh : g_TimeMax))) / 100.0, high, sizeof(high));
                        if (StrEqual(low, high))
                            Format(label, sizeof(label), "%s [%s｜%s]", g_GroupNames[child], g_WayLabels[way], low);
                        else
                            Format(label, sizeof(label), "%s [%s｜%s–%s]", g_GroupNames[child], g_WayLabels[way], low, high);
                    }
                }
                else if (child == Group_QCount)
                    Format(label, sizeof(label), "%s [%s%s]", g_GroupNames[child], mixed ? "混合" : "单职业",
                        mixed && way == Refill_Waves && DraftSetting(client, g_Penalty) ? "｜重复职业降权" : "");
                else if (child == Group_Protect) Format(label, sizeof(label), "%s [预留 %d 个]", g_GroupNames[child], DraftSetting(client, g_Reserve));
                else Format(label, sizeof(label), "%s [%s]", g_GroupNames[child], DraftSetting(client, child == Group_DScale ? g_DirPlayerScale : g_QueueScale) ? "开启" : "关闭");
                menu.AddItem(key, label);
            }
            else AddGroupLink(menu, child);
            if (child == Group_DTempo || child == Group_Locate)
                menu.AddItem("presets", child == Group_DTempo ? "加载导演预设" : "加载插件预设",
                    CanManage(client) || g_VotePresets.BoolValue ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
        }
        if (group == Group_RoleList || (group == Group_QCount && mixed))
            for (int i = 0; i < CLASS_COUNT; i++)
            {
                Format(key, sizeof(key), "c|%d", i);
                menu.AddItem(key, g_ClassLabels[i]);
            }
        if (group == Group_Target && DraftSetting(client, g_CatchIdle))
        {
            int param = PresetParam(g_IdleTargetTime);
            Format(key, sizeof(key), "p|%d", param);
            Format(label, sizeof(label), "%s [%ds]", g_Params[param].name, DraftSetting(client, g_IdleTargetTime));
            menu.AddItem(key, label, CanEditParam(client, param) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
        }
        if (group == Group_Tank && DraftSetting(client, g_QueueTank) && DraftSetting(client, g_TankAction))
            menu.AddItem("tank", "查看坦克期职业上限和权重");
        if (group == Group_Tools)
        {
            Format(label, sizeof(label), "只读 · 出门播报 [%s]｜寻位诊断 [%d]", g_DepartTips.BoolValue ? "开启" : "关闭", g_QueueDebug.IntValue);
            menu.AddItem("_", label, ITEMDRAW_DISABLED);
        }
    }
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

void ShowTankProfile(int client)
{
    Menu menu = new Menu(TankProfileAction);
    menu.SetTitle("坦克期职业配置 · 混合模式\n-1 沿用普通设置。单职业规则优先。");
    int caps[CLASS_COUNT], weights[CLASS_COUNT];
    for (int i = 0; i < CLASS_COUNT; i++) { caps[i] = -1; weights[i] = -1; }
    QueueApplyProfile(g_TankLimits, caps, 32);
    QueueApplyProfile(g_TankWeights, weights, 10000);
    char line[160], a[48], b[48];
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        if (caps[i] < 0) Format(a, sizeof(a), "沿用 %d", DraftSetting(client, g_QueueClass[i]));
        else IntToString(caps[i], a, sizeof(a));
        if (weights[i] < 0) Format(b, sizeof(b), "沿用 %d", DraftSetting(client, g_QueueWeight[i]));
        else IntToString(weights[i], b, sizeof(b));
        Format(line, sizeof(line), "%s · 上限 %s / 权重 %s", g_ClassLabels[i], a, b);
        menu.AddItem("_", line, ITEMDRAW_DISABLED);
    }
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int TankProfileAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && InGame(client)) ShowGroup(client, Group_Tank);
    return 0;
}

void ShowStatusMenu(int client)
{
    Menu menu = new Menu(StatusMenuAction);
    menu.SetTitle("状态与管理工具");
    menu.AddItem("brief", "简要状态");
    menu.AddItem("detail", "详细状态");
    menu.AddItem("vote", "查看当前投票改动");
    menu.AddItem("tools", "管理 · 立即操作队列", PanelReady() && g_Active == Mode_Queue && CanManage(client) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.AddItem("tips", "提示与诊断", PanelReady() ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int StatusMenuAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && InGame(client)) ShowPanel(client);
    else if (action == MenuAction_Select && InGame(client))
    {
        char key[16];
        menu.GetItem(item, key, sizeof(key));
        if (StrEqual(key, "tools") && PanelReady() && g_Active == Mode_Queue && CanManage(client)) ShowQueueTools(client);
        else if (StrEqual(key, "tips") && PanelReady()) BeginDraft(client, false, false, true);
        else
        {
            ReplySource previous = SetCmdReplySource(SM_REPLY_TO_CHAT);
            if (StrEqual(key, "vote")) CmdVoteDetails(client, 0);
            else if (StrEqual(key, "brief") || StrEqual(key, "detail")) ReplyStatus(client, StrEqual(key, "detail"));
            SetCmdReplySource(previous);
            ShowStatusMenu(client);
        }
    }
    return 0;
}

public int GroupAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    if (action != MenuAction_Select && !(action == MenuAction_Cancel && item == MenuCancel_ExitBack)) return 0;
    if (!InGame(client)) return 0;
    if (!SameDraft(client)) { ShowPanel(client); return 0; }
    MenuGroup group = g_Group[client];
    if (action == MenuAction_Cancel)
    {
        if (group == Group_Review) ShowGroup(client, g_ReviewReturn[client]);
        else if (group == Group_Director || group == Group_Plugin || group == Group_Behavior || group == Group_Tools)
        {
            if (!DraftCount(client))
            {
                if (group == Group_Tools) ShowStatusMenu(client);
                else ShowPanel(client);
            }
            else { g_ReviewReturn[client] = group; ShowGroup(client, Group_Review); }
        }
        else ShowGroup(client, g_GroupParents[group]);
        return 0;
    }
    char info[32];
    menu.GetItem(item, info, sizeof(info));
    if (StrEqual(info, "review"))
    {
        g_ReviewReturn[client] = group;
        ShowGroup(client, Group_Review);
    }
    else if (StrEqual(info, "discard")) BeginDraft(client, g_DraftDirector[client], g_BehaviorDraft[client], g_TipsDraft[client]);
    else if (StrEqual(info, "confirm")) ConfirmDraft(client);
    else if (StrEqual(info, "direct") && CanManage(client) && g_AdminDirect.BoolValue)
    {
        if (!ValidateDraft(client)) { ShowGroup(client, Group_Review); return 0; }
        int count = DraftCount(client);
        BeginNotices();
        ArrayList snapshot = BeginSettings();
        for (int i = 0; i < g_ParamCount; i++)
            if (g_DraftSet[client][i]) g_Params[i].cvar.FloatValue = float(g_DraftValue[client][i]) / 100.0;
        CommitSettings(snapshot);
        PrintToChat(client, "[%s] 已应用 %d 项修改。", g_NoticeSent ? "参数修改" : "立牌特感管理", count);
        EndNotices();
        BeginDraft(client, g_DraftDirector[client], g_BehaviorDraft[client], g_TipsDraft[client]);
    }
    else if (StrEqual(info, "presets"))
    {
        if (DraftCount(client))
        {
            PrintToChat(client, "[立牌特感管理] 仍有未提交的修改。请先提交或放弃，再加载预设。");
            g_ReviewReturn[client] = group;
            ShowGroup(client, Group_Review);
        }
        else ShowPresets(client, g_DraftDirector[client]);
    }
    else if (StrEqual(info, "tank")) ShowTankProfile(client);
    else if (StrContains(info, "s|") == 0) ShowGroup(client, view_as<MenuGroup>(StringToInt(info[2])));
    else if (StrContains(info, "c|") == 0)
    {
        g_GroupClass[client] = StringToInt(info[2]);
        ShowGroup(client, group == Group_RoleList ? Group_RoleSpot : Group_QClass);
    }
    else if (StrContains(info, "p|") == 0)
    {
        int i = StringToInt(info[2]);
        if (i >= 0 && i < g_ParamCount && CanEditParam(client, i)) ShowParamValues(client, i);
    }
    return 0;
}

// Group a distance into 5000- and 500-unit bands. Only the leaf selects a value.
int g_DistanceParam[MAXPLAYERS+1], g_DistanceBlock[MAXPLAYERS+1], g_DistanceBand[MAXPLAYERS+1];

void ShowDistance(int client, int param, int block, int band)
{
    g_DistanceParam[client] = param;
    g_DistanceBlock[client] = block;
    g_DistanceBand[client] = band;
    int lo = g_Params[param].low / 100, hi = g_Params[param].high / 100;
    int maxGrid = hi - hi % 50;
    Menu menu = new Menu(DistanceAction);
    menu.SetTitle("%s · 每档 50 个游戏单位", g_Params[param].name);
    char key[24], label[96];
    ConVar cvar = g_Params[param].cvar;
    if (cvar == g_WaveSeparation)
    {
        menu.SetTitle("同波出生点尽量相距 · 无远点时可选近点");
        static const int values[] = {0, 120, 180, 240, 300, 400, 600};
        for (int i = 0; i < sizeof(values); i++)
        {
            Format(key, sizeof(key), "v|%d", values[i]);
            FormatParam(param, values[i] * 100, label, sizeof(label));
            menu.AddItem(key, label);
        }
        menu.AddItem("custom", "自定义值（0–600）");
        menu.ExitBackButton = true;
        menu.Display(client, MENU_TIME_FOREVER);
        return;
    }
    if ((block < 0 && band < 0) || (band == 0 && lo == 0))
        menu.AddItem("custom", "自定义值");
    if (block < 0 && band < 0)
    {
        if (cvar == g_DirectorFlow || cvar == g_DirectorMinDist || cvar == g_DirectorMaxDist)
            menu.AddItem("v|-1", "沿用游戏设置（-1）");
        if (hi != maxGrid)
        {
            Format(key, sizeof(key), "v|%d", hi);
            Format(label, sizeof(label), "上限 %d", hi);
            menu.AddItem(key, label);
        }
    }
    bool blocks = block < 0 && maxGrid >= 5000;
    int start = blocks || block < 0 ? 0 : block;
    int end = maxGrid;
    if (block >= 0 && end > block + 4950) end = block + 4950;
    int stride = blocks ? 5000 : 500;
    if (band >= 0)
    {
        start = band;
        if (end > band + 450) end = band + 450;
        stride = 50;
    }
    for (int value = start; value <= end; value += stride)
    {
        int last = value + stride - 50;
        if (last > end) last = end;
        if (last < lo) continue;
        int first = value < lo ? lo : value;
        if (first == last)
        {
            Format(key, sizeof(key), "v|%d", first);
            IntToString(first, label, sizeof(label));
        }
        else
        {
            Format(key, sizeof(key), "%s|%d", blocks ? "b" : "r", value);
            Format(label, sizeof(label), "%d – %d", first, last);
        }
        menu.AddItem(key, label);
    }
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int DistanceAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    if (action != MenuAction_Select && !(action == MenuAction_Cancel && item == MenuCancel_ExitBack)) return 0;
    if (!InGame(client)) return 0;
    if (!SameDraft(client)) { ShowPanel(client); return 0; }
    int param = g_DistanceParam[client], block = g_DistanceBlock[client];
    if (action == MenuAction_Cancel)
    {
        if (g_DistanceBand[client] >= 0) ShowDistance(client, param, block, -1);
        else if (block >= 0) ShowDistance(client, param, -1, -1);
        else ShowGroup(client, g_Group[client]);
        return 0;
    }
    char key[24];
    menu.GetItem(item, key, sizeof(key));
    if (StrEqual(key, "custom") && CanEditParam(client, param)) { PromptDistance(client, param); return 0; }
    int value = StringToInt(key[2]);
    if (key[0] == 'b') ShowDistance(client, param, value, -1);
    else if (key[0] == 'r') ShowDistance(client, param, block, value);
    else if (key[0] == 'v' && CanEditParam(client, param))
    {
        StageDistance(client, param, value);
    }
    return 0;
}


float g_InputUntil[MAXPLAYERS + 1];

void CustomBounds(int param, int &lo, int &hi)
{
    ConVar cv = g_Params[param].cvar;
    float bound;
    lo = cv.GetBounds(ConVarBound_Lower, bound) ? RoundToCeil(bound) : g_Params[param].low / 100;
    hi = cv.GetBounds(ConVarBound_Upper, bound) ? RoundToFloor(bound) : g_Params[param].high / 100;
    if (lo < 0) lo = 0;
    if (cv == g_DirectorMaxDist && lo < 500) lo = 500;
}

void PromptDistance(int client, int param)
{
    delete g_InputTimer[client];
    int lo, hi;
    CustomBounds(param, lo, hi);
    g_InputUntil[client] = GetEngineTime() + 10.0;
    g_InputTimer[client] = CreateTimer(10.0, ExpireDistance, GetClientSerial(client), TIMER_FLAG_NO_MAPCHANGE);
    PrintToChat(client, "[立牌特感管理] %s 请在 10 秒内通过聊天输入 %d–%d 的整数。输入后先存入草稿。", g_Params[param].name, lo, hi);
}

public Action ExpireDistance(Handle timer, any serial)
{
    int client = GetClientFromSerial(serial);
    if (client && g_InputTimer[client] == timer)
    {
        g_InputTimer[client] = null;
        if (InGame(client))
        {
            PrintToChat(client, "[立牌特感管理] 输入已超时，请重新选择自定义值。");
            if (SameDraft(client)) ShowGroup(client, g_Group[client]);
            else ShowPanel(client);
        }
    }
    return Plugin_Stop;
}

bool ReadDistanceDigits(const char[] message, int maximum, int &result)
{
    if (!message[0]) return false;
    result = 0;
    for (int i = 0; message[i]; i++)
    {
        int digit = message[i] - '0';
        if (digit < 0 || digit > 9 || result > maximum / 10) return false;
        result = result * 10 + digit;
        if (result > maximum) return false;
    }
    return true;
}

void StageDistance(int client, int param, int value)
{
    g_DraftValue[client][param] = value * 100;
    g_DraftSet[client][param] = value * 100 != RoundToNearest(g_Params[param].cvar.FloatValue * 100.0);
    ShowGroup(client, g_Group[client]);
}

public Action OnClientSayCommand(int client, const char[] command, const char[] sArgs)
{
    if (!InGame(client) || g_InputTimer[client] == null) return Plugin_Continue;
    if (sArgs[0] == '/' || sArgs[0] == '!') return Plugin_Continue;
    int param = g_DistanceParam[client];
    if (GetEngineTime() >= g_InputUntil[client] || !SameDraft(client) || !CanEditParam(client, param))
    {
        delete g_InputTimer[client];
        PrintToChat(client, "[立牌特感管理] 此次输入已失效，请重新选择自定义值。");
        return Plugin_Continue;
    }
    int lo, hi, value;
    CustomBounds(param, lo, hi);
    if (!ReadDistanceDigits(sArgs, hi, value) || value < lo)
    {
        PrintToChat(client, "[立牌特感管理] 请输入 %d–%d 的整数。倒计时仍从首次提示开始。", lo, hi);
        return Plugin_Handled;
    }
    delete g_InputTimer[client];
    StageDistance(client, param, value);
    return Plugin_Handled;
}



