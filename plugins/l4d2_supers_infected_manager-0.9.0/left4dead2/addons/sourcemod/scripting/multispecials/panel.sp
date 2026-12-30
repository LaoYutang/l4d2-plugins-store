// SPDX-License-Identifier: GPL-3.0-or-later

#define PARAM_CAP 192
#define CFG_DIRECTOR_PRESETS "multispecials_director"
#define CFG_QUEUE_PRESETS "multispecials_plugin"

enum ParamPage
{
    Params_Director,
    Params_QueueMain,
    Params_QueueTiming,
    Params_QueueProtection,
    Params_QueueTargeting,
    Params_Common,
    Params_ClassFirst
}

enum MenuGroup
{
    Group_Director,
    Group_DNumber,
    Group_DScale,
    Group_DTempo,
    Group_DCount,
    Group_DFlow,
    Group_DDistance,
    Group_DRules,
    Group_Plugin,
    Group_QNumber,
    Group_Who,
    Group_Time,
    Group_Difficulty,
    Group_Locate,
    Group_Spot,
    Group_AdvancedSpot,
    Group_RoleList,
    Group_RoleSpot,
    Group_QCount,
    Group_QClass,
    Group_Protect,
    Group_Tank,
    Group_Behavior,
    Group_Attack,
    Group_AI,
    Group_Target,
    Group_Clear,
    Group_Tools,
    Group_Review
}

char g_GroupNames[][] =
{
    "导演刷特参数",
    "在场上限与人数调整",
    "按生还者人数调整",
    "复活间隔与加速补位",
    "职业上限",
    "导演休整期推进距离",
    "出生距离与遮蔽",
    "突变与特殊刷特规则",
    "插件刷特参数",
    "在场上限与每波数量",
    "按生还者人数调整",
    "首波与补位计时",
    "各难度的补位间隔",
    "出生点怎么选",
    "通用距离与可见性",
    "落点复检与采样",
    "分职业出生距离与方向",
    "职业选点",
    "职业、上限与抽取权重",
    "职业配额与权重",
    "暂停条件与预留槽位",
    "坦克期间",
    "通用特感行为",
    "进攻与躲藏",
    "出生后追谁",
    "分职业选点 · 围绕谁出生",
    "无威胁与卡住清理",
    "提示与诊断",
    "确认修改"
};

MenuGroup g_GroupParents[] =
{
    Group_Director,
    Group_Director,
    Group_DNumber,
    Group_Director,
    Group_Director,
    Group_Director,
    Group_Director,
    Group_Director,
    Group_Plugin,
    Group_Plugin,
    Group_QNumber,
    Group_Plugin,
    Group_Time,
    Group_Plugin,
    Group_Locate,
    Group_Locate,
    Group_Locate,
    Group_RoleList,
    Group_Plugin,
    Group_QCount,
    Group_Plugin,
    Group_Protect,
    Group_Behavior,
    Group_Behavior,
    Group_Behavior,
    Group_Locate,
    Group_Behavior,
    Group_Tools,
    Group_Review
};

MenuGroup g_Group[MAXPLAYERS + 1], g_ReviewReturn[MAXPLAYERS + 1];
int g_GroupClass[MAXPLAYERS + 1];

enum ParamVote
{
    Vote_Number,
    Vote_Time,
    Vote_Advanced
}

enum ProposalKind
{
    Proposal_SpawnMode,
    Proposal_GameMode,
    Proposal_DirectorPreset,
    Proposal_QueuePreset,
    Proposal_Parameters,
    Proposal_System,
    Proposal_Defaults
}

enum struct MenuParam
{
    ConVar cvar;
    char name[112];
    ParamPage page;
    MenuGroup group;
    ParamVote access;
    int low;
    int high;
    int step;
}

MenuParam g_Params[PARAM_CAP];
int g_ParamCount;
bool g_DraftSet[MAXPLAYERS + 1][PARAM_CAP], g_VotedParam[PARAM_CAP];
int g_DraftValue[MAXPLAYERS + 1][PARAM_CAP], g_VotedValue[PARAM_CAP];
int g_DraftRevision[MAXPLAYERS + 1];
bool g_BehaviorDraft[MAXPLAYERS + 1], g_TipsDraft[MAXPLAYERS + 1];
bool g_DraftDirector[MAXPLAYERS + 1];
ConVar g_VoteMode, g_VoteGame, g_VotePresets, g_VoteNumber, g_VoteTime, g_VoteAdvanced;
ConVar g_VotePercent, g_VoteMin, g_VoteSeconds;
ConVar g_PlayerMinCount, g_PlayerMaxCount, g_PlayerMinTime, g_PlayerMaxTime, g_AdminDirect, g_DepartTips;
int g_ProposalAdmin;
ArrayList g_Preview[MAXPLAYERS + 1], g_VotePreset;
Handle g_InputTimer[MAXPLAYERS + 1];
ArrayList g_VoteViewers, g_DefaultSnapshot;
bool g_VotePending;
ProposalKind g_Proposal;
int g_ProposedValue, g_ProposedRevision, g_RequiredVotes;
char g_ProposedText[PLATFORM_MAX_PATH];

void PanelInit()
{
    g_VoteMode = Setting("l4d2_ms_vote_mode", "1", "允许普通玩家投票切换刷特模式或开关导演系统。0 禁止，1 允许。关闭导演系统会清场。", 0.0, 1.0);
    g_VoteGame = Setting("l4d2_ms_vote_gamemode", "1", "允许普通玩家投票切换游戏模式。0 禁止，1 允许。切换后会重载当前地图。", 0.0, 1.0);
    g_VotePresets = Setting("l4d2_ms_vote_presets", "1", "允许普通玩家投票加载预设或重读主 CFG。0 禁止，1 允许。预设改动仍需通过各项权限检查。", 0.0, 1.0);
    g_VoteNumber = Setting("l4d2_ms_vote_number", "1", "允许普通玩家投票调整刷特数量和职业上限。0 禁止，1 允许。", 0.0, 1.0);
    g_VoteTime = Setting("l4d2_ms_vote_time", "1", "允许普通玩家投票调整补位方式和刷特时间。0 禁止，1 允许。", 0.0, 1.0);
    g_VoteAdvanced = Setting("l4d2_ms_vote_advanced", "1", "允许普通玩家投票调整寻位、权重、保护等高级选项。0 禁止，1 允许。", 0.0, 1.0);
    g_VotePercent = Setting("l4d2_ms_vote_percent", "80", "通过投票所需的最低赞成比例。以有投票资格的人数为基数，所需票数向上取整。", 1.0, 100.0);
    g_VoteMin = Setting("l4d2_ms_vote_min_players", "1", "发起投票至少需要多少名存活的真人生还者。机器人和旁观者不计入。", 1.0, 32.0);
    g_VoteSeconds = Setting("l4d2_ms_vote_seconds", "15", "每次投票开放的时长，单位为秒。", 5.0, 60.0);
    g_PlayerMinCount = Setting("l4d2_ms_vote_count_min", "1", "普通玩家可投的数量下限。适用于基础上限、波量和部分配额，特殊值 0 按各项规则处理。", 1.0, 32.0);
    g_PlayerMaxCount = Setting("l4d2_ms_vote_count_max", "32", "普通玩家可投的数量上限。适用于基础上限、波量和部分配额。", 1.0, 32.0);
    g_PlayerMinTime = Setting("l4d2_ms_vote_interval_min", "0", "普通玩家可投的时间下限，单位为秒。包括首波等待、补位延迟和协同等待等时间项。", 0.0, 180.0);
    g_PlayerMaxTime = Setting("l4d2_ms_vote_interval_max", "180", "普通玩家可投的时间上限，单位为秒。各参数自身的取值范围仍然有效。", 0.0, 180.0);
    g_AdminDirect = Setting("l4d2_ms_admin_direct", "0", "管理员提交参数草稿的方式。0 仅可投票，1 也可直接应用。普通玩家仍需投票。", 0.0, 1.0);
    g_DepartTips = Setting("l4d2_ms_depart_tips", "0", "首名生还者离开安全区时，在聊天栏播报本局刷特规则。0 关闭，1 开启。", 0.0, 1.0);

    RegAdminCmd("sm_si_gamemode", CmdConfigGame, ADMFLAG_ROOT, "切换游戏模式并重载当前地图。可选 mutation4、realism、coop");
    RegConsoleCmd("sm_si", CmdPanel, "打开立牌特感管理面板");
    RegConsoleCmd("sm_si_info", CmdStatus, "查看当前刷特模式和状态。加 detail 查看详情");
    RegConsoleCmd("sm_sinfo", CmdStatusDetail, "查看详细刷特状态");
    RegConsoleCmd("sm_sinfovt", CmdVoteDetails, "查看当前投票的改动清单");
    RegConsoleCmd("sm_si_voteinfo", CmdVoteDetails, "查看当前投票的改动清单");
    RegAdminCmd("sm_dc", CmdDebug, ADMFLAG_ROOT, "开关导演系统。关闭时清除感染者并暂停生成");
    RegAdminCmd("sm_ss", CmdQueueToggle, ADMFLAG_RCON, "开关插件队列。关闭后使用原版刷特");
    RegAdminCmd("sm_limit", CmdQueueLimit, ADMFLAG_RCON, "修改基础数量、人数增量或职业上限");
    RegAdminCmd("sm_timer", CmdQueueTimer, ADMFLAG_RCON, "修改常规刷新间隔或逐只补位延迟");
    RegAdminCmd("sm_weight", CmdQueueWeight, ADMFLAG_RCON, "设置混合职业抽取权重。使用 all、职业英文名或 reset");
    RegAdminCmd("sm_resetspawn", CmdResetSpawn, ADMFLAG_RCON, "清理常规特感机器人，取消排队并重新计时");
    RegAdminCmd("sm_forcetimer", CmdForceTimer, ADMFLAG_RCON, "取消排队并重新计时，可指定等待秒数");
    RegAdminCmd("sm_type", CmdQueueType, ADMFLAG_ROOT, "选择混合、固定单职业或随机单职业");

    RegisterParam(Params_Director, Group_DNumber, g_DirectorMax, "基础上限（固定值或起点）", Vote_Number, 1.0, 28.0);
    RegisterParam(Params_Director, Group_DNumber, g_DirUpper, "随机上限终点（0 关闭随机）", Vote_Number, 0.0, 28.0);

    RegisterParam(Params_Director, Group_DScale, g_DirPlayerScale, "按人数调整上限", Vote_Number, 0.0, 1.0);
    RegisterParam(Params_Director, Group_DScale, g_DirThreshold, "基准人数", Vote_Number, 1.0, 32.0);
    RegisterParam(Params_Director, Group_DScale, g_DirStride, "每增加几人算一档", Vote_Number, 1.0, 32.0);
    RegisterParam(Params_Director, Group_DScale, g_DirPlayerStep, "每档上限增加量", Vote_Number, 0.0, 10.0);
    RegisterParam(Params_Director, Group_DScale, g_DirBots, "计入生还者机器人", Vote_Number, 0.0, 1.0);
    RegisterParam(Params_Director, Group_DScale, g_DirAliveScale, "阵亡者如何计入人数", Vote_Number, 0.0, 2.0);
    RegisterParam(Params_Director, Group_DScale, g_DirAliveStep, "每阵亡一人扣减", Vote_Number, 0.0, 10.0);

    RegisterParam(Params_Director, Group_DTempo, g_DirectorInterval, "每个空位的复活间隔", Vote_Time, 0.0, 45.0, 1.0);
    RegisterParam(Params_Director, Group_DTempo, g_DirQuick, "死亡后加快补位（口水除外）", Vote_Advanced, 0.0, 1.0);

    RegisterParam(Params_Director, Group_DCount, g_Dominator, "控制型在场总上限", Vote_Number, -1.0, 28.0);
    RegisterParam(Params_Director, Group_DCount, g_DirBaseClass, "突变模式每职业基础上限", Vote_Number, 0.0, 12.0);

    RegisterParam(Params_Director, Group_DFlow, g_DirectorFlow, "导演休整期允许推进距离", Vote_Advanced, 0.0, 10000.0, 50.0);
    RegisterParam(Params_Director, Group_DFlow, g_FlowPolicy, "推进距离取值规则", Vote_Advanced, 0.0, 2.0);

    RegisterParam(Params_Director, Group_DDistance, g_DirectorMinDist, "最近出生距离", Vote_Advanced, 0.0, 3000.0, 50.0);
    RegisterParam(Params_Director, Group_DDistance, g_DirectorMaxDist, "最远出生距离", Vote_Advanced, 500.0, 3000.0, 50.0);
    RegisterParam(Params_Director, Group_DDistance, g_DirVisible, "允许在更多区域出生", Vote_Advanced, 0.0, 1.0);

    RegisterParam(Params_QueueMain, Group_QNumber, g_QueueBase, "基础上限（固定值或起点）", Vote_Number, 1.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QNumber, g_QueueUpper, "随机上限终点（0 关闭随机）", Vote_Number, 0.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QNumber, g_FirstLow, "首波计划最少几只", Vote_Number, 0.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QNumber, g_FirstHigh, "首波计划最多几只", Vote_Number, 0.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QNumber, g_WaveLow, "后续每波最少计划数", Vote_Number, 1.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QNumber, g_WaveHigh, "后续每波最多计划数", Vote_Number, 1.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QNumber, g_WaveSlots, "至少空几位才开下一波", Vote_Number, 0.0, 32.0);

    RegisterParam(Params_QueueMain, Group_Who, g_QueueScale, "按人数调整上限", Vote_Number, 0.0, 1.0);
    RegisterParam(Params_QueueMain, Group_Who, g_QueuePlayers, "基准人数", Vote_Number, 1.0, 32.0);
    RegisterParam(Params_QueueMain, Group_Who, g_PlayerStep, "每增加几人算一档", Vote_Number, 1.0, 8.0);
    RegisterParam(Params_QueueMain, Group_Who, g_QueueIncrease, "每档上限增加量", Vote_Number, 0.0, 8.0, 0.5);
    RegisterParam(Params_QueueMain, Group_Who, g_CountBots, "计入生还者机器人", Vote_Number, 0.0, 1.0);
    RegisterParam(Params_QueueMain, Group_Who, g_CountDead, "阵亡者如何计入人数", Vote_Number, 0.0, 2.0);
    RegisterParam(Params_QueueMain, Group_Who, g_QueueLoss, "每阵亡一人扣减", Vote_Number, 0.0, 32.0);

    RegisterParam(Params_QueueTiming, Group_Time, g_FirstTime, "出门后多久刷首波", Vote_Time, 0.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_QueueWay, "何时补特", Vote_Time, 0.0, 3.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_WavePattern, "波内出场节奏", Vote_Time, 0.0, 1.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_SyncWait, "辅助最多等控制几秒", Vote_Time, 0.0, 2.0, 0.1);
    RegisterParam(Params_QueueTiming, Group_Time, g_SecondAt, "第二批最早出场（开波起算）", Vote_Time, 0.1, 60.0, 0.1);
    RegisterParam(Params_QueueTiming, Group_Time, g_WaveGap, "同波两只出场的最短间隔", Vote_Time, 0.1, 2.0, 0.1);
    RegisterParam(Params_QueueTiming, Group_Time, g_WaveWindow, "本波刷特时限（0 可跨波）", Vote_Time, 0.0, 60.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_Recheck, "空位不足时多久再查", Vote_Time, 0.0, 10.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_DeathLow, "逐只补位延迟下限", Vote_Time, 1.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_DeathHigh, "逐只补位延迟上限", Vote_Time, 1.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_DifficultyScale, "后续间隔来源", Vote_Time, 0.0, 1.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_TimeMin, "常规刷新间隔下限", Vote_Time, 0.1, 100.0, 1.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_TimeMax, "常规刷新间隔上限", Vote_Time, 1.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Time, g_TimeMode, "刷新间隔怎么计算", Vote_Time, 0.0, 2.0);

    RegisterParam(Params_QueueTiming, Group_Difficulty, g_DifficultySeconds[0], "简单难度刷新间隔", Vote_Time, 1.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Difficulty, g_DifficultySeconds[1], "普通难度刷新间隔", Vote_Time, 1.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Difficulty, g_DifficultySeconds[2], "高级难度刷新间隔", Vote_Time, 1.0, 100.0);
    RegisterParam(Params_QueueTiming, Group_Difficulty, g_DifficultySeconds[3], "专家难度刷新间隔", Vote_Time, 1.0, 100.0);

    RegisterParam(Params_QueueTargeting, Group_Locate, g_LocatorMode, "出生点查找方式", Vote_Advanced, 1.0, 4.0);

    RegisterParam(Params_QueueTargeting, Group_Locate, g_PathCheck, "检查出生点、出口和路径", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_RiskAvoid, "降低重复卡点优先级", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_VariablePick, "候选出生点怎么选", Vote_Advanced, 0.0, 2.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_CloseBias, "距离倾向", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_TeamBias, "选点偏向个人或队伍", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_WaveSeparation, "同波出生点尽量相距", Vote_Advanced, 0.0, 600.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_SpreadMode, "尽量错开出生方向", Vote_Advanced, 0.0, 2.0);
    RegisterParam(Params_QueueTargeting, Group_Locate, g_RouteFront, "只在全队路线前方出生", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Spot, g_QueueMinDist, "通用最近出生距离", Vote_Advanced, 0.0, 3000.0, 50.0);
    RegisterParam(Params_QueueTargeting, Group_Spot, g_QueueMaxDist, "通用最远出生距离", Vote_Advanced, 500.0, 3000.0, 50.0);
    RegisterParam(Params_QueueTargeting, Group_Spot, g_RushDistance, "首尾相差多远时优先前方", Vote_Advanced, 0.0, 3000.0, 50.0);
    RegisterParam(Params_QueueTargeting, Group_Spot, g_VariableVisible, "允许在生还者视野内出生", Vote_Advanced, 0.0, 1.0);

    RegisterParam(Params_QueueTargeting, Group_AdvancedSpot, g_StrictSpot, "再次检查最终落点", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_AdvancedSpot, g_SparseScan, "优先搜索有导航区的网格", Vote_Advanced, 0.0, 1.0);

    RegisterParam(Params_QueueMain, Group_QCount, g_QueueType, "职业组合", Vote_Advanced, 1.0, 7.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_QueueTypeRandom, "每回合随机单职业", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_ClassPick, "混合时怎么抽职业", Vote_Advanced, 0.0, 2.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_WaveOrder, "出场顺序", Vote_Advanced, 0.0, 3.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_PairMode, "控制和辅助如何配对", Vote_Advanced, 0.0, 2.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_Penalty, "同职业每多一只降权", Vote_Advanced, 0.0, 100.0, 5.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_ControlCap, "控制型同时在场上限", Vote_Number, 0.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_WaveClass, "单波每种职业上限", Vote_Number, 0.0, 32.0);
    RegisterParam(Params_QueueMain, Group_QCount, g_WaveControl, "单波控制型总上限", Vote_Number, 0.0, 32.0);
    RegisterParam(Params_QueueProtection, Group_QCount, g_WeightScale, "剩余名额越多越容易抽中", Vote_Advanced, 0.0, 1.0);

    RegisterParam(Params_QueueProtection, Group_Tank, g_QueueTank, "坦克在场时继续补特", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueProtection, Group_Tank, g_TankAction, "启用坦克期职业配置", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueProtection, Group_Protect, g_DownPause, "倒地时暂停补特", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueProtection, Group_Protect, g_DownLimit, "触发暂停的倒地人数", Vote_Advanced, 1.0, 32.0);
    RegisterParam(Params_QueueMain, Group_Protect, g_Reserve, "为其他客户端预留槽位", Vote_Advanced, 0.0, 16.0);

    RegisterParam(Params_Director, Group_DRules, g_DirChallenge, "启用突变游戏规则", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_Common, Group_Attack, g_Assault, "特感强攻", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_Common, Group_Attack, g_Aggressive, "减少特感躲藏", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_Director, Group_DRules, g_DirForce, "导演特殊刷特规则", Vote_Advanced, 0.0, 2.0);

    RegisterParam(Params_Common, Group_AI, g_AttackIdle, "优先追击久未交战的队员", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_Common, Group_AI, g_IdleTargetTime, "未交战判定时长（共用）", Vote_Advanced, 3.0, 15.0);
    RegisterParam(Params_Common, Group_AI, g_AttackBiled, "优先追击沾胆汁者", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_Common, Group_AI, g_BiledWindow, "胆汁追击优先时长", Vote_Advanced, 1.0, 30.0);

    RegisterParam(Params_QueueTargeting, Group_Target, g_CatchFast, "优先围绕领跑者选点", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Target, g_CatchFastDist, "领先队伍平均进度多少算领跑", Vote_Advanced, 100.0, 3000.0, 50.0);
    RegisterParam(Params_QueueTargeting, Group_Target, g_CatchSlow, "优先围绕掉队者选点", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_QueueTargeting, Group_Target, g_CatchSlowDist, "落后队伍平均进度多少算掉队", Vote_Advanced, 100.0, 3000.0, 50.0);
    RegisterParam(Params_QueueTargeting, Group_Target, g_CatchIdle, "优先围绕未交战者选点", Vote_Advanced, 0.0, 1.0);

    RegisterParam(Params_Common, Group_Clear, g_IdleEnabled, "自动清理无威胁特感", Vote_Advanced, 0.0, 1.0);
    RegisterParam(Params_Common, Group_Clear, g_InactiveTime, "失去威胁多久后清理", Vote_Advanced, 1.0, 120.0);

    RegisterParam(Params_QueueMain, Group_Tools, g_QueueTips, "上限变化时发聊天提示", Vote_Advanced, 0.0, 1.0);

    char label[64];
    for (int type = 0; type < CLASS_COUNT; type++)
    {
        ParamPage page = view_as<ParamPage>(view_as<int>(Params_ClassFirst) + type);
        Format(label, sizeof(label), "%s在场上限", g_ClassLabels[type]);
        RegisterParam(Params_Director, Group_DCount, g_DirectorClass[type], label, Vote_Number, 0.0, 28.0);
        RegisterParam(page, Group_QClass, g_QueueClass[type], "在场上限", Vote_Number, 0.0, 32.0);
        RegisterParam(page, Group_QClass, g_QueueWeight[type], "相对抽取权重", Vote_Advanced, 0.0, 1000.0, 25.0);
        RegisterParam(page, Group_RoleSpot, g_RoleMin[type], "最近出生距离", Vote_Advanced, 100.0, 5000.0, 50.0);
        RegisterParam(page, Group_RoleSpot, g_RoleMax[type], "最远出生距离", Vote_Advanced, 100.0, 5000.0, 50.0);
        RegisterParam(page, Group_RoleSpot, g_RoleFront[type], "优先在目标面前出生的概率", Vote_Advanced, 0.0, 100.0, 5.0);
        RegisterParam(page, Group_RoleSpot, g_RoleArea[type], "可用出生区域", Vote_Advanced, 0.0, 1.0);
    }
}

void RegisterParam(ParamPage page, MenuGroup group, ConVar cvar, const char[] name, ParamVote access, float low, float high, float step = 1.0)
{
    if (g_ParamCount >= PARAM_CAP)
    {
        SetFailState("面板参数超过 PARAM_CAP 容量，请检查参数注册。");
        return;
    }
    for (int i = 0; i < g_ParamCount; i++)
    {
        if (g_Params[i].cvar != cvar) continue;
        SetFailState("同一参数被重复注册，请检查面板绑定。");
        return;
    }
    int index = g_ParamCount++;
    g_Params[index].cvar = cvar;
    strcopy(g_Params[index].name, sizeof(g_Params[].name), name);
    g_Params[index].page = page;
    g_Params[index].group = group;
    g_Params[index].access = access;
    g_Params[index].low = RoundToNearest(low * 100.0);
    g_Params[index].high = RoundToNearest(high * 100.0);
    g_Params[index].step = RoundToNearest(step * 100.0);
}

bool InGame(int client)
{
    return client > 0 && IsClientInGame(client) && !IsFakeClient(client);
}

bool CanManage(int client)
{
    return client == 0 || CheckCommandAccess(client, "sm_si_manage", ADMFLAG_ROOT, true);
}

bool CanDebug(int client)
{
    return client == 0 || CheckCommandAccess(client, "sm_dc", ADMFLAG_ROOT);
}

bool EligibleToVote(int client)
{
    return InGame(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

bool PanelReady()
{
    return g_MapLive && g_ConfigReady && !g_DebugPaused && !g_RoundOver;
}

public Action CmdPanel(int client, int args)
{
    if (InGame(client)) ShowPanel(client);
    else ReplyToCommand(client, "[立牌特感管理] 请在游戏内输入 /si 打开面板。服务器控制台可用 sm_si_info。");
    return Plugin_Handled;
}

public Action CmdStatus(int client, int args)
{
    char option[16];
    if (args > 0) GetCmdArg(1, option, sizeof(option));
    bool detail = StrEqual(option, "detail", false);
    if (args > 1 || (args == 1 && !detail))
    {
        ReplyToCommand(client, "[立牌特感管理] 用法：/si_info 或 /si_info detail");
        return Plugin_Handled;
    }
    return ReplyStatus(client, detail);
}

public Action CmdStatusDetail(int client, int args)
{
    if (args == 0) return ReplyStatus(client, true);
    ReplyToCommand(client, "[立牌特感管理] 用法：/sinfo");
    return Plugin_Handled;
}

Action ReplyStatus(int client, bool detail)
{
    if (!g_MapLive || !g_ConfigReady)
    {
        ReplyToCommand(client, "[立牌特感管理] 地图配置正在加载，请稍后重试。");
        return Plugin_Handled;
    }
    if (detail) ReplyToCommand(client, "[立牌特感管理] 详细状态 v%s", VERSION);
    char prefix[48];
    strcopy(prefix, sizeof(prefix), detail ? "当前模式" : "立牌特感管理");
    if (g_DebugPaused)
    {
        ReplyToCommand(client, "[%s] 导演系统已关闭｜重新开启后使用%s", prefix, g_ModeNames[DesiredMode()]);
        return Plugin_Handled;
    }
    if (g_Active == Mode_Queue)
    {
        int target = QueueTarget();
        char range[48];
        if (g_QueueRange.high > g_QueueRange.low)
            Format(range, sizeof(range), "｜基础 %d–%d 只", g_QueueRange.low, g_QueueRange.high);
        ReplyToCommand(client, "[%s] 插件刷特｜在场 %d 只｜上限 %d 只｜排队 %d 只%s", prefix, QueueLiveCount(), target, g_Tasks.Length, range);
        QueueStatus(client, detail);
        return Plugin_Handled;
    }

    int count;
    float seconds;
    ReadDirectorRules(count, seconds);
    char limit[24] = "未知", timing[32];
    if (count >= 0) Format(limit, sizeof(limit), "%d 只", count);
    FormatSeconds(seconds, timing, sizeof(timing));
    char range[48];
    if (g_Active == Mode_Director && g_DirectorRange.high > g_DirectorRange.low)
        Format(range, sizeof(range), "｜基础 %d–%d 只", g_DirectorRange.low, g_DirectorRange.high);
    ReplyToCommand(client, "[%s] %s｜在场 %d 只｜上限 %s｜复活间隔 %s%s", prefix,
        g_Active == Mode_Director ? "导演" : "原版", QueueLiveCount(), limit, timing, range);
    if (g_Active == Mode_Vanilla)
    {
        if (DesiredMode() == Mode_Queue) ReplyToCommand(client, "[当前模式] 插件队列已关闭，当前使用原版刷特。");
        if (detail) ReplyToCommand(client, "[原版刷特] 仅显示导演间隔，无法查看每个槽位的剩余时间。");
        return Plugin_Handled;
    }
    if (count >= 0 && count != g_DirActiveMax) ReplyToCommand(client, "[刷特数量] 计算上限 %d 只｜生效上限 %s", g_DirActiveMax, limit);
    if (seconds >= 0.0 && FloatAbs(seconds - g_DirectorInterval.FloatValue) > 0.005)
        ReplyToCommand(client, "[刷特时间] 设置间隔 %.2fs｜生效间隔 %s", g_DirectorInterval.FloatValue, timing);
    if (detail)
    {
        float flow = DirectorFlow();
        if (flow < 0.0) ReplyToCommand(client, "[推进距离] 沿用地图设置");
        else ReplyToCommand(client, "[推进距离] %.0f 单位", flow);
        ShowPopulation(client, true);
        ReplyToCommand(client, "[职业上限] 烟鬼 %d｜胖子 %d｜猎人 %d｜口水 %d｜猴子 %d｜牛 %d", g_DirClassLimit[0],
            g_DirClassLimit[1], g_DirClassLimit[2], g_DirClassLimit[3], g_DirClassLimit[4], g_DirClassLimit[5]);
    }
    return Plugin_Handled;
}



public Action CmdDebug(int client, int args)
{
    if (CanDebug(client)) ToggleDebug(client);
    return Plugin_Handled;
}

Menu g_OpenPanel[MAXPLAYERS + 1];
Handle g_PanelWatch;
char g_PanelHeading[MAXPLAYERS + 1][160];
char g_PanelGame[MAXPLAYERS + 1][96];
int g_PanelRevision[MAXPLAYERS + 1];
bool g_PanelReadyState[MAXPLAYERS + 1];

public Action WatchOpenPanels(Handle timer)
{
    bool watching;
    char title[160], game[96];
    g_GameMode.GetString(game, sizeof(game));
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_OpenPanel[client] == null || !InGame(client)) continue;
        watching = true;
        FormatPanelHeader(client, title, sizeof(title));
        if (!StrEqual(title, g_PanelHeading[client]) || !StrEqual(game, g_PanelGame[client])
            || g_PanelRevision[client] != g_VoteRevision
            || g_PanelReadyState[client] != PanelReady()) ShowPanel(client);
    }
    if (watching) return Plugin_Continue;
    g_PanelWatch = null;
    return Plugin_Stop;
}

void ShowPanel(int client)
{
    delete g_InputTimer[client];
    Menu menu = new Menu(PanelAction);
    char label[160], game[96];
    FormatPanelHeader(client, label, sizeof(label));
    strcopy(g_PanelHeading[client], sizeof(g_PanelHeading[]), label);
    g_PanelRevision[client] = g_VoteRevision;
    g_PanelReadyState[client] = PanelReady();
    if (!g_PanelReadyState[client] && !g_DebugPaused) StrCat(label, sizeof(label), "\n正在加载地图配置");
    menu.SetTitle(label);
    menu.AddItem("debug", g_DebugPaused ? "导演系统 [关]" : "导演系统 [开]",
        (CanDebug(client) || (SystemVoteReady() && EligibleToVote(client) && g_VoteMode.BoolValue)) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    bool ready = PanelReady();

    // Show the active controller. The submenu still identifies the configured choice.
    Format(label, sizeof(label), "刷特模式 [%s]", g_DebugPaused ? "关闭" :
        (g_MapLive && g_ConfigReady ? g_ShortModeNames[g_Active] : "加载中"));
    menu.AddItem("spawn", label, ready && (CanManage(client) || g_VoteMode.BoolValue) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    g_GameMode.GetString(g_PanelGame[client], sizeof(g_PanelGame[]));
    GameModeName(g_PanelGame[client], game, sizeof(game), true);
    Format(label, sizeof(label), "游戏模式 [%s]", game);
    menu.AddItem("game", label, ready && (CanManage(client) || g_VoteGame.BoolValue) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.AddItem("director", "导演刷特参数", ready ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.AddItem("plugin", "插件刷特参数", ready ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.AddItem("behavior", "通用特感行为", ready ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.AddItem("defaults", "主cfg",
        SystemVoteReady() && (CanManage(client) || (EligibleToVote(client) && g_VotePresets.BoolValue)) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.AddItem("status", "状态与管理工具");
    if (menu.Display(client, MENU_TIME_FOREVER))
    {
        g_OpenPanel[client] = menu;
        if (g_PanelWatch == null)
            g_PanelWatch = CreateTimer(1.0, WatchOpenPanels, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }
}

public int PanelAction(Menu menu, MenuAction action, int client, int item)
{
    if ((action == MenuAction_Cancel || action == MenuAction_Select) && client > 0 && g_OpenPanel[client] == menu)
        g_OpenPanel[client] = null;
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Select && InGame(client))
    {
        char key[24];
        menu.GetItem(item, key, sizeof(key));
        if (StrEqual(key, "debug"))
        {
            if (CanDebug(client)) ToggleDebug(client);
            else if (SystemVoteReady() && g_VoteMode.BoolValue
                && StartProposal(client, Proposal_System, g_DebugPaused ? 1 : 0, "",
                    g_DebugPaused ? "开启导演系统" : "关闭导演系统并清场（含坦克和真人感染者）")) return 0;
        }
        else if (StrEqual(key, "defaults") && SystemVoteReady())
        {
            if (CanManage(client))
            {
                Menu config = new Menu(ConfigAction);
                config.SetTitle("主配置 · 读取 / 保存\ncfg/sourcemod/" ... CONFIG_FILE);
                config.AddItem("load", "从主 CFG 读取并覆盖当前设置");
                config.AddItem("save", "保存到主 CFG（覆盖原文件）", PanelReady() ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
                config.ExitBackButton = true;
                config.Display(client, MENU_TIME_FOREVER);
                return 0;
            }
            if (g_VotePresets.BoolValue && StartProposal(client, Proposal_Defaults, 0, "", "重新读取 " ... CONFIG_FILE)) return 0;
        }
        else if (StrEqual(key, "status")) { ShowStatusMenu(client); return 0; }
        else if (PanelReady())
        {
            if (StrEqual(key, "director") || StrEqual(key, "plugin") || StrEqual(key, "behavior"))
            {
                BeginDraft(client, StrEqual(key, "director"), StrEqual(key, "behavior"));
                return 0;
            }
            if (StrEqual(key, "spawn") || StrEqual(key, "game"))
            {
                ShowModeChoices(client, StrEqual(key, "game"));
                return 0;
            }
        }
        ShowPanel(client);
    }
    return 0;
}

void GameModeName(const char[] key, char[] label, int size, bool compact = false)
{
    if (StrEqual(key, "mutation4", false)) strcopy(label, size, compact ? "绝境求生" : "绝境求生（Mutation4）");
    else if (StrEqual(key, "realism", false)) strcopy(label, size, compact ? "写实" : "写实模式（Realism）");
    else if (StrEqual(key, "coop", false)) strcopy(label, size, compact ? "战役" : "战役（Coop）");
    else if (StrEqual(key, "survival", false)) strcopy(label, size, compact ? "生存" : "生存（Survival）");
    else if (StrEqual(key, "versus", false)) strcopy(label, size, compact ? "对抗" : "对抗（Versus）");
    else if (StrEqual(key, "scavenge", false)) strcopy(label, size, compact ? "清道夫" : "清道夫（Scavenge）");
    else strcopy(label, size, key[0] ? key : "未知");
}

bool SafeGameKey(const char[] key)
{
    return StrEqual(key, "mutation4", false) || StrEqual(key, "realism", false) || StrEqual(key, "coop", false);
}

void AddGameMode(Menu menu, const char[] mode)
{
    if (!SafeGameKey(mode)) return;
    char info[48], label[96];
    Format(info, sizeof(info), "game|%s", mode);
    GameModeName(mode, label, sizeof(label));
    menu.AddItem(info, label);
}

void ShowModeChoices(int client, bool game)
{
    Menu menu = new Menu(ModeChoiceAction);
    if (!game)
    {
        menu.SetTitle("刷特模式 [已选 %s]", g_ModeNames[DesiredMode()]);
        menu.AddItem("spawn|0", "原版");
        menu.AddItem("spawn|1", "导演刷特");
        menu.AddItem("spawn|2", "插件刷特");
    }
    else
    {
        char mode[40], current[96];
        g_GameMode.GetString(mode, sizeof(mode));
        GameModeName(mode, current, sizeof(current));
        menu.SetTitle("游戏模式 [当前 %s]\n切换后将重载当前地图", current);
        AddGameMode(menu, "mutation4");
        AddGameMode(menu, "realism");
        AddGameMode(menu, "coop");
    }
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int ModeChoiceAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (InGame(client) && action == MenuAction_Cancel && item == MenuCancel_ExitBack) ShowPanel(client);
    else if (InGame(client) && action == MenuAction_Select && PanelReady())
    {
        char info[64], parts[2][48], label[96];
        menu.GetItem(item, info, sizeof(info));
        if (ExplodeString(info, "|", parts, sizeof(parts), sizeof(parts[])) != 2) return 0;
        if (StrEqual(parts[0], "game"))
        {
            GameModeName(parts[1], label, sizeof(label));
            if (CanManage(client)) ApplyGameMode(parts[1]);
            else if (g_VoteGame.BoolValue && StartProposal(client, Proposal_GameMode, 0, parts[1], label)) return 0;
        }
        else
        {
            int mode = StringToInt(parts[1]);
            if (CanManage(client)) ApplySpawnerMode(mode);
            else if (g_VoteMode.BoolValue && StartProposal(client, Proposal_SpawnMode, mode, "", g_ModeNames[mode])) return 0;
        }
        ShowPanel(client);
    }
    return 0;
}

void ApplySpawnerMode(int mode)
{
    if (mode < 0 || mode > 2) return;
    BeginNotices();
    if (mode == view_as<int>(Mode_Queue)) g_QueueEnabled.BoolValue = true;
    g_Mode.IntValue = mode;
    BroadcastNotice("当前模式", "当前刷特模式为%s。", g_ModeNames[mode]);
    EndNotices();
}

public Action CmdConfigGame(int client, int args)
{
    char mode[40];
    GetCmdArg(1, mode, sizeof(mode));
    if (args == 1 && SafeGameKey(mode)) ApplyGameMode(mode);
    else ReplyToCommand(client, "[立牌特感管理] 请用 sm_si_gamemode <mutation4|realism|coop>，切换后会重载地图。");
    return Plugin_Handled;
}

void ApplyGameMode(const char[] mode)
{
    if (!SafeGameKey(mode)) return;
    char current[PLATFORM_MAX_PATH], present[48], title[96];
    g_GameMode.GetString(present, sizeof(present));
    if (StrEqual(present, mode, false)) return;
    GetCurrentMap(current, sizeof(current));
    if (!IsMapValid(current)) return;
    GameModeName(mode, title, sizeof(title));
    g_VoteRevision++;
    g_GameMode.SetString(mode);
    BroadcastNotice("游戏模式", "即将切换至 %s 并重载当前地图。", title);
    ForceChangeLevel(current, "立牌特感管理 切换游戏模式");
}

bool CanEditParam(int client, int param)
{
    if (CanManage(client)) return true;
    return PlayerCategoryAllowed(param);
}

bool PlayerCategoryAllowed(int param)
{
    switch (g_Params[param].access)
    {
        case Vote_Number: return g_VoteNumber.BoolValue;
        case Vote_Time: return g_VoteTime.BoolValue;
        case Vote_Advanced: return g_VoteAdvanced.BoolValue;
    }
    return false;
}

public int ConfigAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && InGame(client)) ShowPanel(client);
    else if (action == MenuAction_Select && InGame(client) && CanManage(client) && SystemVoteReady())
    {
        if (item == 0)
        {
            char path[PLATFORM_MAX_PATH];
            BuildPath(Path_SM, path, sizeof(path), "../../cfg/sourcemod/" ... CONFIG_FILE);
            if (FileExists(path))
            {
                ServerCommand("exec \"sourcemod/" ... CONFIG_FILE ... "\"");
                PrintToChat(client, "[立牌特感管理] 已请求重新读取 %s。", CONFIG_FILE);
            }
            else PrintToChat(client, "[立牌特感管理] 未找到 cfg/sourcemod/%s，未读取设置。", CONFIG_FILE);
            ShowPanel(client);
        }
        else if (PanelReady())
        {
            Menu verify = new Menu(ConfirmSave);
            verify.SetTitle("用当前刷特和投票设置覆盖主 CFG？\n目标  " ... CONFIG_FILE ... "\n原文件备份  " ... CONFIG_FILE ... CONFIG_BACKUP_SUFFIX);
            verify.AddItem("save", "确认覆盖主 CFG");
            verify.AddItem("cancel", "取消并回主面板");
            verify.Display(client, MENU_TIME_FOREVER);
        }
    }
    return 0;
}

public int ConfirmSave(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Select && InGame(client) && CanManage(client) && PanelReady())
    {
        if (item == 0) PrintToChat(client, SaveSettings() ? "[立牌特感管理] 已保存 %s。" : "[立牌特感管理] 写入 %s 失败，请检查日志。", CONFIG_FILE);
        ShowPanel(client);
    }
    return 0;
}

bool PlayerValueAllowed(ConVar cvar, float value)
{
    if ((cvar == g_Recheck || cvar == g_WaveControl || cvar == g_WaveClass || cvar == g_WaveSlots || cvar == g_WaveWindow || cvar == g_FirstLow || cvar == g_FirstHigh || cvar == g_ControlCap || cvar == g_QueueUpper || cvar == g_DirUpper) && value == 0.0) return true;
    if (cvar == g_WaveControl || cvar == g_WaveClass || cvar == g_WaveSlots || cvar == g_FirstLow || cvar == g_FirstHigh || cvar == g_ControlCap || cvar == g_WaveLow || cvar == g_WaveHigh
        || cvar == g_QueueBase || cvar == g_DirectorMax || cvar == g_QueueUpper || cvar == g_DirUpper)
        return value >= g_PlayerMinCount.FloatValue && value <= g_PlayerMaxCount.FloatValue;
    bool interval = cvar == g_SyncWait || cvar == g_SecondAt || cvar == g_Recheck || cvar == g_WaveGap || cvar == g_WaveWindow || cvar == g_DeathLow || cvar == g_DeathHigh || cvar == g_DirectorInterval || cvar == g_TimeMin || cvar == g_TimeMax || cvar == g_FirstTime;
    for (int i = 0; i < sizeof(g_DifficultySeconds); i++)
        if (cvar == g_DifficultySeconds[i]) interval = true;
    return !interval || (value >= g_PlayerMinTime.FloatValue && value <= g_PlayerMaxTime.FloatValue);
}

void BeginDraft(int client, bool director, bool behavior = false, bool tips = false)
{
    g_TipsDraft[client] = tips;
    for (int i = 0; i < g_ParamCount; i++) g_DraftSet[client][i] = false;
    g_BehaviorDraft[client] = behavior;
    g_DraftDirector[client] = director;
    g_DraftRevision[client] = g_VoteRevision;
    ShowGroup(client, tips ? Group_Tools : (behavior ? Group_Behavior : (director ? Group_Director : Group_Plugin)));
}

bool SameDraft(int client)
{
    return PanelReady() && g_DraftRevision[client] == g_VoteRevision;
}

#include "groups.sp"

void FormatParam(int param, int value, char[] label, int size)
{
    ConVar cvar = g_Params[param].cvar;
    if (value == -100 && (cvar == g_DirectorFlow || cvar == g_DirectorMinDist || cvar == g_DirectorMaxDist
        || cvar == g_Assault || cvar == g_Aggressive))
    {
        strcopy(label, size, "沿用游戏设置");
        return;
    }
    if (cvar == g_SpreadMode)
    {
        strcopy(label, size, value == 200 ? "两批错开" : value == 100 ? "同批分向" : "关闭分向");
        return;
    }
    if (cvar == g_RiskAvoid)
    {
        strcopy(label, size, value == 100 ? "开启" : "关闭");
        return;
    }
    if (cvar == g_PairMode)
    {
        strcopy(label, size, value == 200 ? "分批配合" : value == 100 ? "整波配合" : "沿用抽取");
        return;
    }
    if (cvar == g_CloseBias)
    {
        strcopy(label, size, value == 100 ? "近距突袭" : "按职业偏好");
        return;
    }
    if (cvar == g_TeamBias)
    {
        strcopy(label, size, value == 100 ? "队伍覆盖" : "按选点目标");
        return;
    }
    if (cvar == g_ClassPick || cvar == g_WavePattern || cvar == g_WaveOrder || cvar == g_VariablePick || cvar == g_WaveSeparation)
    {
        if (cvar == g_WavePattern) strcopy(label, size, value ? "两段出场" : "连续出场");
        else if (cvar == g_WaveOrder) strcopy(label, size, value == 300 ? "协同进攻" : (value == 200 ? "控制优先" : (value == 100 ? "辅助优先" : "抽取顺序")));
        else if (cvar == g_VariablePick) strcopy(label, size, value == 200 ? "职业战术择优" : (value == 100 ? "多点择优" : "首个合格点"));
        else if (cvar == g_ClassPick) strcopy(label, size, value == 200 ? "权重与补缺结合" : (value == 100 ? "优先补缺" : "权重随机"));
        else if (value) Format(label, size, "%d 单位", value / 100);
        else strcopy(label, size, "关闭");
        return;
    }
    if (cvar == g_SyncWait)
    {
        if (value) Format(label, size, "%.1fs", float(value) / 100.0);
        else strcopy(label, size, "0s（辅助无需等待）");
        return;
    }
    if (!value && cvar == g_Recheck)
    {
        strcopy(label, size, "等下次常规检查");
        return;
    }
    if (!value && (cvar == g_WaveControl || cvar == g_WaveSlots || cvar == g_WaveClass || cvar == g_WaveWindow))
    {
        strcopy(label, size, cvar == g_WaveWindow ? "不限时，可跨波保留" : "不额外限制");
        return;
    }
    if (!value && (cvar == g_FirstLow || cvar == g_FirstHigh || cvar == g_ControlCap))
    {
        strcopy(label, size, cvar == g_ControlCap ? "不额外限制" : "沿用后续数量");
        return;
    }
    if ((cvar == g_DirUpper || cvar == g_QueueUpper) && !value)
    {
        strcopy(label, size, "固定使用基础下限");
        return;
    }
    if (cvar == g_DirPlayerScale || cvar == g_QueueScale)
    {
        strcopy(label, size, value ? "按生还者人数调整" : "仅用基础数量");
        return;
    }
    if (cvar == g_CountDead || cvar == g_DirAliveScale)
    {
        bool living = cvar == g_CountDead ? value == 0 : value == 200;
        bool deduct = cvar == g_CountDead ? value == 200 : value == 100;
        strcopy(label, size, living ? "仅计存活者" : (deduct ? "每阵亡一人扣减" : "阵亡者仍计入"));
        return;
    }
    if (cvar == g_FlowPolicy)
    {
        static const char policy[][] = {"地图优先", "取较小值", "使用设定值"};
        strcopy(label, size, policy[value / 100]);
        return;
    }
    if (cvar == g_DirForce)
    {
        static const char force[][] = {"常规", "锁定导演节奏", "坦克在场时也刷特"};
        strcopy(label, size, force[value / 100]);
        return;
    }
    if (g_Params[param].cvar == g_LocatorMode)
    {
        strcopy(label, size, g_LocatorLabels[value == 200 ? 1 : (value == 400 ? 2 : 0)]);
        return;
    }
    if (g_Params[param].cvar == g_QueueType)
    {
        static const char display[][] = { "牛", "胖子", "口水", "烟鬼", "猴子", "猎人", "混合" };
        strcopy(label, size, display[value / 100 - 1]);
        return;
    }
    if (cvar == g_TimeMode)
    {
        static const char modes[][] = {"随机", "在场越多，间隔越长", "在场越多，间隔越短"};
        strcopy(label, size, modes[value / 100]);
        return;
    }
    if (cvar == g_QueueWay)
    {
        strcopy(label, size, g_WayLabels[value / 100]);
        return;
    }
    if (cvar == g_DifficultyScale)
    {
        strcopy(label, size, value ? "按游戏难度" : "常规时间");
        return;
    }
    if (g_Params[param].low == 0 && g_Params[param].high == 100)
    {
        if (g_Params[param].group == Group_RoleSpot) strcopy(label, size, value ? "允许普通导航区" : "仅指定出生区");
        else strcopy(label, size, value ? "开启" : "关闭");
        return;
    }
    if (cvar == g_Dominator && value == -100)
    {
        strcopy(label, size, "禁止控制型特感");
        return;
    }
    if (value % 100 == 0) IntToString(value / 100, label, size);
    else Format(label, size, "%.2f", float(value) / 100.0);
    if (g_Params[param].step == 5000) StrCat(label, size, " 单位");
    else if (cvar == g_DirThreshold || cvar == g_DirStride || cvar == g_QueuePlayers || cvar == g_PlayerStep || cvar == g_DownLimit) StrCat(label, size, " 人");
    else if (cvar == g_WaveSlots || cvar == g_Reserve) StrCat(label, size, " 个");
    else if (cvar == g_WaveClass || cvar == g_WaveControl || cvar == g_DirBaseClass || (g_Params[param].group == Group_QClass && g_Params[param].access == Vote_Number) || g_Params[param].group == Group_DCount) StrCat(label, size, " 只");
    else if (cvar == g_Penalty || StrContains(g_Params[param].name, "概率") != -1) StrCat(label, size, "%");
    else if (g_Params[param].access == Vote_Time || cvar == g_IdleTargetTime || cvar == g_InactiveTime || cvar == g_BiledWindow)
        StrCat(label, size, "s");
    else if (cvar == g_DirectorMax || cvar == g_Dominator || cvar == g_DirPlayerStep || cvar == g_DirAliveStep
        || cvar == g_FirstLow || cvar == g_FirstHigh || cvar == g_ControlCap || cvar == g_WaveLow || cvar == g_WaveHigh
        || cvar == g_QueueBase || cvar == g_QueueIncrease || cvar == g_QueueUpper || cvar == g_DirUpper || cvar == g_QueueLoss) StrCat(label, size, " 只");
}

void ShowParamValues(int client, int param, bool all = false)
{
    if (g_Params[param].step == 5000 || g_Params[param].cvar == g_WaveSeparation)
    {
        ShowDistance(client, param, -1, -1);
        return;
    }
    Menu menu = new Menu(ParamValueAction);
    menu.SetTitle("%s", g_Params[param].name);
    char entry[32], label[96];
    ConVar cvar = g_Params[param].cvar;
    int low = g_Params[param].low, high = g_Params[param].high;
    if (cvar == g_CountDead || cvar == g_DirAliveScale || cvar == g_QueueType)
    {
        static const int directorPolicy[] = {0, 200, 100};
        static const int pluginPolicy[] = {100, 0, 200};
        static const int combination[] = {700, 400, 200, 600, 300, 500, 100, 0};
        int count = cvar == g_QueueType ? sizeof(combination) : sizeof(directorPolicy);
        for (int i = 0; i < count; i++)
        {
            int value;
            if (cvar == g_QueueType) value = combination[i];
            else value = cvar == g_CountDead ? pluginPolicy[i] : directorPolicy[i];
            Format(entry, sizeof(entry), "%d|%d", param, value);
            if (cvar == g_QueueType && !value) strcopy(label, sizeof(label), "每回合随机单职业");
            else FormatParam(param, value, label, sizeof(label));
            menu.AddItem(entry, label);
        }
        menu.ExitBackButton = true;
        menu.Display(client, MENU_TIME_FOREVER);
        return;
    }
    if (cvar == g_DirectorFlow || cvar == g_DirectorMinDist || cvar == g_DirectorMaxDist
        || cvar == g_Assault || cvar == g_Aggressive)
    {
        Format(entry, sizeof(entry), "%d|-100", param);
        menu.AddItem(entry, "沿用游戏设置");
    }
    if (cvar == g_TimeMin)
    {
        Format(entry, sizeof(entry), "%d|10", param);
        if (CanManage(client) || PlayerValueAllowed(cvar, 0.1)) menu.AddItem(entry, "0.1s");
        low = 100;
        high = 10000;
    }
    bool compact = !all && (high - low) / g_Params[param].step >= 24;
    int current = DraftNumber(client, param);
    for (int value = low; value <= high; value += g_Params[param].step)
    {
        if (compact && value != low && !(cvar == g_SecondAt && (value == 150 || value == 200 || value == 260 || value == 300)) && value != high && value != current && value != 400 && value != 500
            && !((cvar == g_WaveControl || cvar == g_WaveSlots || cvar == g_WaveClass || cvar == g_WaveWindow) && value <= 300)
            && value != 600 && value != 700 && value != 1400 && value != 800 && value != 1000 && value != 1500 && value != 2000 && value != 2500
            && value != 2800 && value != 3000 && value != 4500 && value != 6000 && value != 10000) continue;
        if (cvar == g_LocatorMode && value == 300) continue;
        if (!CanManage(client) && !PlayerValueAllowed(cvar, float(value) / 100.0)) continue;
        Format(entry, sizeof(entry), "%d|%d", param, value);
        FormatParam(param, value, label, sizeof(label));
        menu.AddItem(entry, label);
    }
    if (compact)
    {
        Format(entry, sizeof(entry), "all|%d", param);
        menu.AddItem(entry, "显示全部档位");
    }
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int ParamValueAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (InGame(client) && action == MenuAction_Cancel && item == MenuCancel_ExitBack)
        ShowGroup(client, g_Group[client]);
    else if (InGame(client) && action == MenuAction_Select)
    {
        if (!SameDraft(client))
        {
            ShowPanel(client);
            return 0;
        }
        char info[32], fields[2][16];
        menu.GetItem(item, info, sizeof(info));
        if (ExplodeString(info, "|", fields, 2, sizeof(fields[])) != 2) return 0;
        if (StrEqual(fields[0], "all"))
        {
            int more = StringToInt(fields[1]);
            if (more >= 0 && more < g_ParamCount && CanEditParam(client, more)) ShowParamValues(client, more, true);
            return 0;
        }
        int param = StringToInt(fields[0]);
        if (param < 0 || param >= g_ParamCount || !CanEditParam(client, param)) return 0;
        int value = StringToInt(fields[1]);
        if (!CanManage(client) && !PlayerValueAllowed(g_Params[param].cvar, float(value) / 100.0)) return 0;
        if (g_Params[param].cvar == g_QueueType)
        {
            StageNumber(client, PresetParam(g_QueueTypeRandom), value == 0 ? 100 : 0);
            if (!value)
            {
                g_DraftSet[client][param] = false;
                ShowGroup(client, g_Group[client]);
                return 0;
            }
        }
        g_DraftSet[client][param] = value != RoundToNearest(g_Params[param].cvar.FloatValue * 100.0);
        g_DraftValue[client][param] = value;
        ShowGroup(client, g_Group[client]);
    }
    return 0;
}

void ConfirmDraft(int client)
{
    int count;
    for (int i = 0; i < g_ParamCount; i++)
        if (g_DraftSet[client][i]) count++;
    if (!ValidateDraft(client)) { ShowGroup(client, Group_Review); return; }
    if (count == 0)
    {
        PrintToChat(client, "[立牌特感管理] 还没有改动，请先选择参数值。");
        ShowGroup(client, g_Group[client]);
        return;
    }

    char label[96];
    Format(label, sizeof(label), "%s的 %d 项修改", g_TipsDraft[client] ? "提示与诊断" : g_BehaviorDraft[client] ? "通用特感行为" : (g_DraftDirector[client] ? "导演刷特" : "插件刷特"), count);
    if (!StartProposal(client, Proposal_Parameters, count, "", label)) ShowGroup(client, g_Group[client]);
}

bool SafePresetName(const char[] name)
{
    int len = strlen(name);
    if (len < 5 || !StrEqual(name[len - 4], ".cfg", false)) return false;
    return StrContains(name, "/") == -1 && StrContains(name, "\\") == -1
        && StrContains(name, "\"") == -1 && StrContains(name, ";") == -1
        && StrContains(name, "\r") == -1 && StrContains(name, "\n") == -1
        && StrContains(name, "..") == -1;
}

bool PresetExists(bool director, const char[] name)
{
    if (!SafePresetName(name)) return false;
    char path[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, path, sizeof(path), "../../cfg/sourcemod/%s/%s", director ? CFG_DIRECTOR_PRESETS : CFG_QUEUE_PRESETS, name);
    return FileExists(path);
}

// Keep the radio menu's translated navigation and exit keys outside the text budget.
// SourceMod uses one page size for the entire menu. Check every possible starting
// row so moving backwards cannot expose a longer page than moving forwards.
#define PRESET_PAGE_BYTES 360
#define PRESET_TITLE_BYTES 110
#define PRESET_NOTE_BYTES 110

void FitPresetPages(Menu menu)
{
    char title[512], info[PLATFORM_MAX_PATH + 10], display[512];
    menu.GetTitle(title, sizeof(title));
    int count = menu.ItemCount, style;
    int width = 7, start, bytes = strlen(title);
    int rowBytes[7];
    for (int i = 0; i < count; i++)
    {
        if (i - start == width) bytes -= rowBytes[start++ % 7];
        menu.GetItem(i, info, sizeof(info), style, display, sizeof(display));
        rowBytes[i % 7] = strlen(display) + 10;  // Key, color markers and newline.
        bytes += rowBytes[i % 7];
        while (bytes > PRESET_PAGE_BYTES && width > 2)
        {
            width = i - start;
            bytes -= rowBytes[start++ % 7];
        }
    }
    menu.Pagination = width;
    menu.ExitBackButton = true;
}

// Split only read-only text. Keep the original preset key and the entire
// value used for voting, validation and application independent of display.
int PresetTextBreak(const char[] text, int limit)
{
    while (limit > 0 && (text[limit] & 0xC0) == 0x80) limit--;
    return limit;
}

void AddPresetNote(Menu menu, const char[] text)
{
    int pos, length = strlen(text);
    char part[PRESET_NOTE_BYTES + 1];
    while (length - pos > PRESET_NOTE_BYTES)
    {
        int size = PresetTextBreak(text[pos], PRESET_NOTE_BYTES);
        if (!size) size = PRESET_NOTE_BYTES;
        strcopy(part, size + 1, text[pos]);
        menu.AddItem("_", part, ITEMDRAW_DISABLED);
        pos += size;
    }
    menu.AddItem("_", text[pos], ITEMDRAW_DISABLED);
}

void ShowPresets(int client, bool director)
{
    Menu menu = new Menu(PresetAction);
    menu.SetTitle("%s刷特预设\ncfg/sourcemod/%s", director ? "导演" : "插件", director ? CFG_DIRECTOR_PRESETS : CFG_QUEUE_PRESETS);
    char folder[PLATFORM_MAX_PATH], name[PLATFORM_MAX_PATH], info[PLATFORM_MAX_PATH + 10];
    BuildPath(Path_SM, folder, sizeof(folder), "../../cfg/sourcemod/%s", director ? CFG_DIRECTOR_PRESETS : CFG_QUEUE_PRESETS);
    DirectoryListing directory = OpenDirectory(folder);
    ArrayList names = new ArrayList(ByteCountToCells(PLATFORM_MAX_PATH));
    if (directory != null)
    {
        FileType type;
        while (directory.GetNext(name, sizeof(name), type))
            if (type == FileType_File && SafePresetName(name)) names.PushString(name);
        delete directory;
    }
    SortADTArray(names, Sort_Ascending, Sort_String);
    for (int i = 0; i < names.Length; i++)
    {
        names.GetString(i, name, sizeof(name));
        Format(info, sizeof(info), "%d|%s", director ? 1 : 0, name);
        // Keep both ends of unusually long custom names. The preview shows
        // the complete path even when the label cannot fit two per page.
        int length = strlen(name);
        if (length <= 136) menu.AddItem(info, name);
        else
        {
            char shortName[137];
            int tail = length - 64;
            while ((name[tail] & 0xC0) == 0x80) tail++;
            strcopy(shortName, PresetTextBreak(name, 68) + 1, name);
            StrCat(shortName, sizeof(shortName), "...");
            StrCat(shortName, sizeof(shortName), name[tail]);
            menu.AddItem(info, shortName);
        }
    }
    if (names.Length == 0) menu.AddItem("_", "未找到 .cfg 预设文件", ITEMDRAW_DISABLED);
    delete names;
    FitPresetPages(menu);
    menu.Display(client, MENU_TIME_FOREVER);
}

public int PresetAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (InGame(client) && action == MenuAction_Cancel && item == MenuCancel_ExitBack)
        ShowGroup(client, g_Group[client]);
    else if (InGame(client) && action == MenuAction_Select && PanelReady())
    {
        char info[PLATFORM_MAX_PATH + 10];
        menu.GetItem(item, info, sizeof(info));
        if (info[1] != '|') return 0;
        bool director = info[0] == '1';
        ShowPresetPreview(client, director, info[2]);
    }
    return 0;
}

void ApplyPreset(bool director, const char[] name)
{
    if (!PresetExists(director, name))
    {
        BroadcastNotice("预设", "预设文件 %s 不可用，请重新打开预设列表。", name);
        return;
    }
    g_VoteRevision++;
    ServerCommand("exec \"sourcemod/%s/%s\"", director ? CFG_DIRECTOR_PRESETS : CFG_QUEUE_PRESETS, name);
    BroadcastNotice("预设", "正在执行预设 %s。", name);
}

bool StartProposal(int client, ProposalKind kind, int value, const char[] text, const char[] label)
{
    if (!VoteReady(kind)) return false;
    if ((!EligibleToVote(client) && !CanManage(client)) || !LibraryExists("l4d2_nativevote"))
    {
        PrintToChat(client, "[立牌特感管理] 需要存活真人生还者或管理员发起，请确认已加载 l4d2_nativevote。");
        return false;
    }
    if (g_VotePending || !L4D2NativeVote_IsAllowNewVote())
    {
        PrintToChat(client, "[立牌特感管理] 投票正在进行或仍在冷却，请稍后重试。");
        return false;
    }

    int voters[MAXPLAYERS], count;
    for (int i = 1; i <= MaxClients; i++) if (EligibleToVote(i)) voters[count++] = i;
    if (count < g_VoteMin.IntValue)
    {
        PrintToChat(client, "[立牌特感管理] 至少需要 %d 名有投票资格的玩家。", g_VoteMin.IntValue);
        return false;
    }

    g_Proposal = kind;
    g_ProposedRevision = g_VoteRevision;
    g_ProposedValue = value;
    strcopy(g_ProposedText, sizeof(g_ProposedText), text);
    g_RequiredVotes = (count * g_VotePercent.IntValue + 99) / 100;
    if (kind == Proposal_Parameters)
    {
        for (int i = 0; i < g_ParamCount; i++)
        {
            if (g_DraftSet[client][i] && !CanManage(client)
                && (!PlayerCategoryAllowed(i) || !PlayerValueAllowed(g_Params[i].cvar, float(g_DraftValue[client][i]) / 100.0)))
            {
                PrintToChat(client, "[立牌特感管理] %s 不在服务器允许的投票范围内，请调整后重试。", g_Params[i].name);
                return false;
            }
            g_VotedParam[i] = g_DraftSet[client][i];
            g_VotedValue[i] = g_DraftValue[client][i];
        }
    }

    g_ProposalAdmin = CanManage(client) ? GetClientUserId(client) : 0;
    if (kind == Proposal_DirectorPreset || kind == Proposal_QueuePreset)
    {
        delete g_VotePreset;
        g_VotePreset = g_Preview[client].Clone();
    }
    if (kind == Proposal_Defaults)
    {
        delete g_DefaultSnapshot;
        g_DefaultSnapshot = ReadMainFile();
        if (g_DefaultSnapshot == null)
        {
            PrintToChat(client, "[立牌特感管理] 无法读取 cfg/sourcemod/%s，请检查文件与读取权限。", CONFIG_FILE);
            return false;
        }
    }
    delete g_VoteViewers;
    g_VoteViewers = new ArrayList(sizeof(MenuRecipient));
    MarkVoter(client);
    L4D2NativeVote vote = L4D2NativeVote(NativeVoteEnded);
    g_VotePending = true;
    vote.Initiator = client;
    if (kind == Proposal_GameMode) vote.SetTitle("切换到 %s 并重载当前地图？", label);
    else vote.SetTitle("确认执行「%s」？", label);
    if (!vote.DisplayVote(voters, count, g_VoteSeconds.IntValue))
    {
        g_VotePending = false;
        PrintToChat(client, "[立牌特感管理] 投票启动失败，请检查原生投票库或稍后重试。");
    }
    else
    {
        if (g_VotePending) PrintToChatAll("[立牌特感管理] %s。输入 /si_voteinfo 查看改动。", label);
        return true;
    }
    return false;
}

public void NativeVoteEnded(L4D2NativeVote vote, VoteAction action, int param1, int param2)
{
    if (!g_VotePending) return;
    if (action == VoteAction_PlayerVoted) { MarkVoter(param1); return; }
    if (action != VoteAction_End) return;
    g_VotePending = false;
    if (!VoteReady(g_Proposal) || g_ProposedRevision != g_VoteRevision
        || vote.YesCount < g_RequiredVotes || !ProposalStillAllowed())
    {
        vote.SetFail();
        PrintToChatAll("[立牌特感管理] 投票未通过或提案已失效，设置未改变。");
        ReturnVoters(false);
        return;
    }
    vote.SetPass("特感设置投票通过");
    BeginNotices();
    BroadcastNotice("投票", "投票通过。");
    DescribeProposal(-1);
    ReturnVoters(VoteReloadsMap());

    switch (g_Proposal)
    {
        case Proposal_System: ToggleDebug(0);
        case Proposal_Defaults: ReloadMainWithReport();
        case Proposal_SpawnMode: ApplySpawnerMode(g_ProposedValue);
        case Proposal_GameMode: ApplyGameMode(g_ProposedText);
        case Proposal_DirectorPreset, Proposal_QueuePreset: ApplyTypedPreset(g_VotePreset, g_ProposedText, true);
        case Proposal_Parameters:
        {
            ArrayList snapshot = BeginSettings();
            for (int i = 0; i < g_ParamCount; i++)
                if (g_VotedParam[i]) g_Params[i].cvar.FloatValue = float(g_VotedValue[i]) / 100.0;
            CommitSettings(snapshot);
            PrintToChatAll("[参数修改] 已应用 %d 项修改。", g_ProposedValue);
        }
    }
    EndNotices();
}

public void OnLibraryRemoved(const char[] name)
{
    if (StrEqual(name, "l4d2_nativevote") && g_VotePending)
    {
        g_VotePending = false;
        ReturnVoters(false);
    }
}

bool SaveSettings()
{
    char target[PLATFORM_MAX_PATH], staging[PLATFORM_MAX_PATH], backup[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, target, sizeof(target), "../../cfg/sourcemod/" ... CONFIG_FILE);
    Format(staging, sizeof(staging), "%s.tmp", target);
    Format(backup, sizeof(backup), "%s" ... CONFIG_BACKUP_SUFFIX, target);
    File file = OpenFile(staging, "w");
    if (file == null)
    {
        LogError("[立牌特感管理] 无法写入 %s，请检查目录和写入权限。", staging);
        return false;
    }

    bool ok = WriteSettings(file);
    if (ok) ok = file.Flush();
    delete file;

    bool existing = FileExists(target);
    if (ok && existing)
    {
        if (FileExists(backup)) ok = DeleteFile(backup);
        if (ok) ok = RenameFile(backup, target);
    }
    if (ok && RenameFile(target, staging)) return true;
    if (existing && !FileExists(target) && FileExists(backup))
        RenameFile(target, backup);
    LogError("[立牌特感管理] 保存 %s 失败，请检查写入权限和 .previous 备份。", target);
    return false;
}

bool CanEditQueue(int client)
{
    if (!g_DebugPaused) return true;
    ReplyToCommand(client, "[立牌特感管理] 导演系统已关闭。请先用 sm_dc 恢复，再修改参数。");
    return false;
}

public Action CmdQueueToggle(int client, int args)
{
    if (!CanEditQueue(client)) return Plugin_Handled;
    if (DesiredMode() == Mode_Queue)
    {
        BeginNotices();
        g_QueueEnabled.BoolValue = !g_QueueEnabled.BoolValue;
        ReplyToCommand(client, "[%s] 插件队列已%s。", g_NoticeSent && client > 0 ? "当前模式" : "立牌特感管理", g_QueueEnabled.BoolValue ? "开启" : "关闭，使用原版刷特");
        EndNotices();
    }
    else ReplyToCommand(client, "请先在 /si 中选择插件刷特。");
    return Plugin_Handled;
}

public Action CmdQueueTimer(int client, int args)
{
    if (!CanEditQueue(client)) return Plugin_Handled;
    float low, high;
    if (args == 1 && GetCmdArgFloatEx(1, low)) high = low;
    else if (args != 2 || !GetCmdArgFloatEx(1, low) || !GetCmdArgFloatEx(2, high)) high = 0.0;

    if (g_QueueWay.IntValue == Refill_Individual)
    {
        if (!(low >= 1.0 && high <= 100.0 && low <= high))
            ReplyToCommand(client, "[立牌特感管理] 逐只补位延迟须在 1–100 秒内，下限不能高于上限。");
        else
        {
            g_DeathLow.FloatValue = low;
            g_DeathHigh.FloatValue = high;
            ReplyToCommand(client, "[立牌特感管理] 新空位的补位延迟已设为 %.1f–%.1fs。", low, high);
        }
    }
    else if (low >= 0.1 && high >= 1.0 && high <= 100.0 && low <= high)
    {
        g_TimeMin.FloatValue = low;
        g_TimeMax.FloatValue = high;
        ReplyToCommand(client, "[立牌特感管理] 常规刷新间隔已设为 %.1f–%.1fs。按难度计时优先。", low, high);
    }
    else ReplyToCommand(client, "[立牌特感管理] sm_timer <秒数 1–100> 或 sm_timer <下限> <上限>。下限至少 0.1，上限 1–100。");
    return Plugin_Handled;
}

public Action CmdQueueLimit(int client, int args)
{
    if (!CanEditQueue(client)) return Plugin_Handled;
    char key[24];
    GetCmdArg(1, key, sizeof(key));

    if (args == 3 && StrEqual(key, "range", false))
    {
        int low, high;
        if (!GetCmdArgIntEx(2, low) || !GetCmdArgIntEx(3, high) || low < 1 || high < low || high > 32)
            ReplyToCommand(client, "[立牌特感管理] sm_limit range <下限> <上限>，均为 1–32 的整数，下限不能高于上限。");
        else
        {
            g_QueueBase.IntValue = low;
            g_QueueUpper.IntValue = high;
            ReplyToCommand(client, "[立牌特感管理] 基础数量范围已设为 %d–%d 只。", low, high);
        }
        return Plugin_Handled;
    }
    if (args == 1 && StrEqual(key, "reset", false))
    {
        for (int i = 0; i < CLASS_COUNT; i++) g_QueueClass[i].RestoreDefault();
        ReplyToCommand(client, "[立牌特感管理] 六种职业的普通上限已恢复默认值。");
        return Plugin_Handled;
    }
    if (args == 2)
    {
        int base;
        float growth;
        if (StrEqual(key, "base", false) && GetCmdArgIntEx(2, base) && base >= 1 && base <= 32)
        {
            g_QueueUpper.IntValue = 0;
            g_QueueBase.IntValue = base;
        }
        else if (StrEqual(key, "increase", false) && GetCmdArgFloatEx(2, growth) && growth >= 0.0 && growth <= 32.0)
        {
            g_QueueIncrease.FloatValue = growth;
            if (growth > 0.0) g_QueueScale.BoolValue = true;
        }
        else if (GetCmdArgIntEx(1, base) && base >= 1 && base <= 32
            && GetCmdArgFloatEx(2, growth) && growth >= 0.0 && growth <= 32.0)
        {
            g_QueueUpper.IntValue = 0;
            g_QueueBase.IntValue = base;
            g_QueueIncrease.FloatValue = growth;
            if (growth > 0.0) g_QueueScale.BoolValue = true;
        }
        else if (ChangeClassSetting(key, g_QueueClass, 32))
        {
            ReplyToCommand(client, "[立牌特感管理] 普通职业上限已更新。");
            return Plugin_Handled;
        }
        else
        {
            ReplyToCommand(client, "[立牌特感管理] sm_limit <base|increase|all|职业> <值>，或 sm_limit <基数> <增量>。设置范围用 sm_limit range <下限> <上限>。");
            return Plugin_Handled;
        }

        ReplyToCommand(client, "[立牌特感管理] 当前在场上限为 %d 只。", QueueTarget());
    }
    else ReplyToCommand(client, "[立牌特感管理] sm_limit <base|increase|all|职业> <值>、sm_limit range <下限> <上限> 或 sm_limit reset。");
    return Plugin_Handled;
}

public Action CmdQueueWeight(int client, int args)
{
    if (!CanEditQueue(client)) return Plugin_Handled;
    char key[24];
    GetCmdArg(1, key, sizeof(key));
    if (args > 0 && StrEqual(key, "range", false))
    {
        ReplyToCommand(client, "[立牌特感管理] sm_weight 不支持 range，设置未变。调整基础数量请用 sm_limit range <下限> <上限>。");
        return Plugin_Handled;
    }
    if (args == 1 && StrEqual(key, "reset", false))
    {
        for (int i = 0; i < CLASS_COUNT; i++) g_QueueWeight[i].RestoreDefault();
        ReplyToCommand(client, "[立牌特感管理] 六种职业的普通权重已恢复默认值。");
    }
    else if (args == 2 && ChangeClassSetting(key, g_QueueWeight, 10000))
        ReplyToCommand(client, "[立牌特感管理] 普通职业权重已更新。");
    else ReplyToCommand(client, "[立牌特感管理] sm_weight <all|职业英文名> <0–10000>，恢复默认值用 sm_weight reset。");
    return Plugin_Handled;
}

bool ChangeClassSetting(const char[] key, ConVar values[CLASS_COUNT], int maximum)
{
    int value;
    if (!GetCmdArgIntEx(2, value) || value < 0 || value > maximum) return false;
    bool all = StrEqual(key, "all", false), changed;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        if (!all && !StrEqual(key, g_ClassNames[i], false)) continue;
        values[i].IntValue = value;
        changed = true;
    }
    return changed;
}

bool RequireQueueMode(int client)
{
    if (!CanEditQueue(client)) return false;
    if (g_MapLive && g_ConfigReady && !g_RoundOver && g_Active == Mode_Queue) return true;
    ReplyToCommand(client, "[立牌特感管理] 请启用插件刷特，并等到回合开始后重试。");
    return false;
}

public Action CmdResetSpawn(int client, int args)
{
    if (RequireQueueMode(client)) RunQueueReset(client);
    return Plugin_Handled;
}

void RunQueueReset(int client)
{
    BeginNotices();
    QueueResetSpawns();
    ReplyToCommand(client, "[%s] 已清理常规特感机器人并重新计时，保留坦克和真人感染者。", g_NoticeSent && client > 0 ? "队列操作" : "立牌特感管理");
    EndNotices();
}

public Action CmdForceTimer(int client, int args)
{
    if (!RequireQueueMode(client)) return Plugin_Handled;
    float delay = -1.0;
    if (args > 0 && (args != 1 || !GetCmdArgFloatEx(1, delay) || delay < 0.0 || delay > 100.0))
    {
        ReplyToCommand(client, "[立牌特感管理] 用法：sm_forcetimer [0–100 秒]");
        return Plugin_Handled;
    }
    RunForcedWave(client, delay);
    return Plugin_Handled;
}

void RunForcedWave(int client, float delay)
{
    BeginNotices();
    QueueForceWave(delay);
    ReplyToCommand(client, "[%s] 距下次尝试还有 %.1fs%s。", g_NoticeSent && client > 0 ? "队列操作" : "立牌特感管理", g_NextWave - QueueClock(), g_FrozenAt >= 0.0 ? "，保护解除后继续" : "");
    EndNotices();
}

public Action CmdQueueType(int client, int args)
{
    if (!RequireQueueMode(client)) return Plugin_Handled;
    char key[16];
    if (args == 1) GetCmdArg(1, key, sizeof(key));
    if (!ChooseQueueType(client, key))
        ReplyToCommand(client, "[立牌特感管理] 用法：sm_type off|random|smoker|boomer|hunter|spitter|jockey|charger");
    return Plugin_Handled;
}

bool ChooseQueueType(int client, const char[] key)
{
    if (StrEqual(key, "off", false)) QueueChangeType(-1, false);
    else if (StrEqual(key, "random", false)) QueueChangeType(-1, true);
    else
    {
        int type = -1;
        for (int i = 0; i < CLASS_COUNT; i++)
        {
            if (!StrEqual(key, g_ClassNames[i], false)) continue;
            type = i;
            break;
        }
        if (type < 0) return false;
        QueueChangeType(type, false);
    }
    char text[64];
    QueueTypeName(text, sizeof(text));
    ReplyToCommand(client, "[立牌特感管理] 职业组合：%s。", text);
    return true;
}

void ShowQueueTools(int client)
{
    Menu menu = new Menu(QueueToolsAction);
    char label[96], type[64];
    QueueTypeName(type, sizeof(type));
    Format(label, sizeof(label), "立即切换或重抽职业 [%s]", type);
    menu.SetTitle("管理 · 立即操作队列\n重新计时将取消所有待生成任务");
    menu.AddItem("type", label, CheckCommandAccess(client, "sm_type", ADMFLAG_ROOT) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    int timerAccess = CheckCommandAccess(client, "sm_forcetimer", ADMFLAG_RCON) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED;
    menu.AddItem("native_timer", "清空排队 · 按设置重计时", timerAccess);
    menu.AddItem("quick_spawn", "清空排队 · 立即尝试补位", timerAccess);
    menu.AddItem("wait10", "清空排队 · 10 秒后尝试", timerAccess);
    menu.AddItem("reset", "清常规特感机器人并重计时",
        CheckCommandAccess(client, "sm_resetspawn", ADMFLAG_RCON) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int QueueToolsAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && InGame(client)) ShowStatusMenu(client);
    else if (action == MenuAction_Select && InGame(client) && CanManage(client))
    {
        if (!RequireQueueMode(client))
        {
            ShowPanel(client);
            return 0;
        }
        char key[24];
        menu.GetItem(item, key, sizeof(key));
        if (StrEqual(key, "type"))
        {
            if (CheckCommandAccess(client, "sm_type", ADMFLAG_ROOT)) ShowQueueTypes(client);
            return 0;
        }
        if (StrEqual(key, "reset"))
        {
            if (CheckCommandAccess(client, "sm_resetspawn", ADMFLAG_RCON)) RunQueueReset(client);
        }
        else if (CheckCommandAccess(client, "sm_forcetimer", ADMFLAG_RCON))
            RunForcedWave(client, StrEqual(key, "quick_spawn") ? 0.0 : (StrEqual(key, "wait10") ? 10.0 : -1.0));
        ShowQueueTools(client);
    }
    return 0;
}

void ShowQueueTypes(int client)
{
    Menu menu = new Menu(QueueTypesAction);
    menu.SetTitle("插件职业组合");
    menu.AddItem("off", "混合刷特（按配额和权重）");
    menu.AddItem("random", "每回合随机单职业（已开启则立即重抽）");
    for (int i = 0; i < CLASS_COUNT; i++) menu.AddItem(g_ClassNames[i], g_ClassLabels[i]);
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int QueueTypesAction(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End) delete menu;
    else if (InGame(client) && CanManage(client))
    {
        if (action == MenuAction_Cancel && item == MenuCancel_ExitBack) ShowQueueTools(client);
        else if (action == MenuAction_Select && CheckCommandAccess(client, "sm_type", ADMFLAG_ROOT))
        {
            if (RequireQueueMode(client))
            {
                char key[16];
                menu.GetItem(item, key, sizeof(key));
                ChooseQueueType(client, key);
                ShowQueueTools(client);
            }
            else ShowPanel(client);
        }
    }
    return 0;
}

