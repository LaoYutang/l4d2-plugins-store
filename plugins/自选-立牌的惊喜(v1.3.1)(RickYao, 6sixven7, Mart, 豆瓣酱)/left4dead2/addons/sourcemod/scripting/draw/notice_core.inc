// Public event identity. Per-event formatting and recipients live in the KeyValues file.
enum
{
    Ev_Normal,
    Ev_Priority,
    Ev_PriorityGrant,
    Ev_PriorityFail,
    Ev_DisableSelf,
    Ev_DisableAll,
    Ev_BlackWhite,
    Ev_BossReward,
    Ev_SpawnFail,
    Ev_Explosion,
    Ev_PriorityMembers,
    Ev_BombStart,
    Ev_BombCountdown,
    Ev_BombExplode,
    Ev_BombCancel,
    Ev_JerkStart,
    Ev_JerkCountdown,
    Ev_JerkCancel,
    Ev_JerkSuccess,
    Ev_JerkIncap,
    Ev_JerkDeath,
    Ev_LockMembers,
    Ev_LockToggle,
    Ev_LockAdmin,
    Ev_LockFailure,
    Ev_LockBurst,
    Ev_LockBurstIncap,
    Ev_LockBurstDeath,
    Ev_LockBurstCancel,
    Ev_Chapter,
    Ev_NoCredit,
    Ev_Cooldown,
    Ev_Refund,
    Ev_DoorHint,
    Ev_Count
};
char g_EventKeys[][] = {
    "normal",
    "priority",
    "priority_grant",
    "priority_fail",
    "disable_self",
    "disable_all",
    "black_white",
    "boss_reward",
    "spawn_fail",
    "explosion",
    "priority_members",
    "bomb_start",
    "bomb_countdown",
    "bomb_explode",
    "bomb_cancel",
    "jerk_start",
    "jerk_countdown",
    "jerk_cancel",
    "jerk_success",
    "jerk_incap",
    "jerk_death",
    "lock_members",
    "lock_toggle",
    "lock_admin",
    "lock_failure",
    "lock_burst",
    "lock_burst_incap",
    "lock_burst_death",
    "lock_burst_cancel",
    "chapter",
    "no_credit",
    "cooldown",
    "refund",
    "door_hint"
};
char g_EventTitles[][] = {
    "普通抽奖",
    "优先抽奖",
    "优先奖励次数",
    "优先奖未生效",
    "禁用本人抽奖",
    "全员禁用抽奖",
    "随机黑白",
    "击杀奖励汇总",
    "生成失败或队列满",
    "引燃和引爆",
    "临时优先名单",
    "炸弹启动",
    "炸弹倒计时",
    "炸弹引爆",
    "炸弹取消",
    "打胶开始",
    "打胶倒计时",
    "打胶取消",
    "打胶成功",
    "打胶倒地",
    "打胶死亡",
    "贞操锁分发",
    "本人切换贞操锁",
    "管理员切换佩戴",
    "佩戴后打胶失败",
    "炸膛",
    "炸膛倒地",
    "炸膛死亡",
    "炸膛扣血取消",
    "章节初始次数",
    "抽奖次数不足",
    "冷却提示",
    "普通奖失败退款",
    "安全门首次提示"
};
enum struct NoticeItem
{
    int eventId;
    int mask;
    int level;
    float expires;
    char hint[256];
    char center[256];
}
ConVar g_EventMask[Ev_Count];
ConVar g_NoticeEnable, g_ChatOn, g_HintOn, g_CenterOn, g_QueueLimit, g_QueueAge;
ConVar g_NormalTime, g_ImportantTime, g_LastSeconds, g_Merge, g_Color;
KeyValues g_Templates;
ArrayList g_Waiting[MAXPLAYERS+1];
NoticeItem g_Current[MAXPLAYERS+1];
float g_NextRefresh[MAXPLAYERS+1];
bool IsLockEvent(int ev) { return ev >= Ev_LockMembers && ev < Ev_Chapter; }
bool IsLiveTick(int ev) { return ev == Ev_JerkCountdown || ev == Ev_BombCountdown; }

bool NoticeAllowed(int ev)
{
    return g_ConfigReady && g_Enable.BoolValue && !g_ChapterClosing && (ev >= Ev_Chapter || g_NoticeEnable.BoolValue)
        && (!IsLockEvent(ev) || LocksEnabled());
}

int NoticeChannels(int ev)
{
    if (ev >= Ev_Chapter) return g_EventMask[ev].IntValue;
    int enabled = (g_ChatOn.BoolValue ? 1 : 0) | (g_HintOn.BoolValue ? 2 : 0) | (g_CenterOn.BoolValue ? 4 : 0);
    return enabled & g_EventMask[ev].IntValue;
}

void NoticePrivate(int client, const char[] pattern, any ...)
{
    char text[256];
    VFormat(text, sizeof(text), pattern, 3);
    PrintToChat(client, CHAT_TAG ... "%s", text);
}

void NoticeReply(int client, const char[] pattern, any ...)
{
    char text[256];
    VFormat(text, sizeof(text), pattern, 3);
    ReplyToCommand(client, CHAT_TAG ... "%s", text);
}
