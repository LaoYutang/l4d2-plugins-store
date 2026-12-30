#pragma semicolon 1
#pragma dynamic 32768
#pragma newdecls required
#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

/* 立牌的惊喜
 * 玩法参考 L4D2_Lucky_Drawv、Rick Yao 的 L4D2 Tank Draw、
 * 豆瓣酱な的 l4d2_saferoomdoor、Mart 的 l4d_explosion_announcer 1.0.7。
 * Explosion Announcer 来源：https://forums.alliedmods.net/showthread.php?t=328006
 * Tank Draw 来源：https://github.com/rick-yao/L4d2-plugin
 * 独立整合；不需要参考插件的 lib、colors、multicolors 或翻译文件。
 * 普通次数按 Steam2 ID 在内存保存；每次地图开始清空，失败重开保留。
 * 不验证配置名单格式、不去重、不做进服优先身份缓存。
 */
#define VERSION "1.3.1"
#define CHAT_TAG "[立牌的惊喜] "
#define MEMBER_CFG "cfg/sourcemod/draw_priority_memberlist.cfg"
#define MEMBER_BACKUP MEMBER_CFG ... ".edit.bak"
#define ENTITY_LIMIT 2049
#define P_COUNT 20
#define N_COUNT 42

public Plugin myinfo = {
    name = "立牌的惊喜", author = "Custom integration; see source references",
    description = "CFG Steam2 priority automatic draw and public manual draw",
    version = VERSION, url = ""
};

char g_PKeys[P_COUNT][32] = {
    "none",
    "drug",
    "freeze_bomb",
    "time_bomb",
    "tank",
    "witch",
    "moon",
    "heavy",
    "kill",
    "heal",
    "hurt",
    "disarm",
    "jerk",
    "temp_health_all",
    "normal_credits_all",
    "jerk_all",
    "kick",
    "black_white",
    "disable_self",
    "disable_all"
};
char g_PNames[P_COUNT][64] = {
    "空奖",
    "个人中毒",
    "冰冻炸弹",
    "定时炸弹",
    "生成Tank",
    "生成Witch",
    "个人低重力",
    "个人高重力",
    "个人处死",
    "个人加血",
    "个人扣血",
    "个人缴械",
    "打胶",
    "全员虚血",
    "全员加次数",
    "全员打胶",
    "踢出房间",
    "随机黑白",
    "禁用本人抽奖",
    "全员禁用抽奖"
};
char g_NKeys[N_COUNT][40] = {
    "heal_all",
    "clear_common",
    "kill_infected",
    "rifle",
    "rifle_ak47",
    "sniper_military",
    "hunting_rifle",
    "autoshotgun",
    "shotgun_spas",
    "shotgun_chrome",
    "pumpshotgun",
    "rifle_desert",
    "grenade_launcher",
    "smg",
    "smg_silenced",
    "sniper_scout",
    "sniper_awp",
    "first_aid_kit",
    "pain_pills",
    "adrenaline",
    "defibrillator",
    "pistol_magnum",
    "baseball_bat",
    "pipe_bomb",
    "molotov",
    "vomitjar",
    "upgradepack_incendiary",
    "upgradepack_explosive",
    "propanetank",
    "gascan",
    "oxygentank",
    "witch",
    "mob",
    "freeze",
    "jerk",
    "priority_draw",
    "moon",
    "heavy",
    "refill_ammo",
    "adrenaline_effect",
    "disable_self",
    "disable_all"
};
char g_NNames[N_COUNT][80] = {
    "全员满血",
    "清空小丧尸",
    "清空敌怪",
    "m16",
    "ak",
    "30连",
    "15连",
    "一代连喷",
    "二代连喷",
    "铁喷",
    "木喷",
    "三连发",
    "榴弹发射器",
    "uzi",
    "mac10",
    "Scout",
    "AWP",
    "医疗包",
    "止痛药",
    "肾上腺素",
    "电击器",
    "马格南",
    "棒球棒",
    "土制炸弹",
    "燃烧瓶",
    "胆汁",
    "燃烧弹升级包",
    "高爆弹升级包",
    "煤气罐",
    "汽油桶",
    "氧气罐",
    "召唤Witch",
    "连续两次尸潮",
    "个人冰冻",
    "打胶",
    "进行一次优先抽奖",
    "个人低重力",
    "个人高重力",
    "补齐子弹",
    "兴奋效果",
    "禁用本人抽奖",
    "全员禁用抽奖"
};

#define INFECTED_TEAM 3
#define TANK_CLASS 8
#define BOSS_TANK 0
#define BOSS_WITCH 1
#define WEAPON_GUN 1
#define WEAPON_MELEE 2

static const char g_BossKeys[][] = {"tank", "witch"};
ConVar g_BossPool[2], g_BossWeapon[2], g_BossTarget[2];
ConVar g_DisableSelf, g_DisableAll, g_DisableMode;
ConVar g_DisableAdmin, g_DisableBoss[2];
StringMap g_DisabledUntil;
float g_PersonalClockBase, g_PersonalResumeAt;
float g_AllDisabledUntil;
int g_WitchHookRef[ENTITY_LIMIT], g_BossHitTick[ENTITY_LIMIT], g_BossHitUser[ENTITY_LIMIT], g_BossHitKind[ENTITY_LIMIT];
float g_LastNormalTest[MAXPLAYERS+1];
bool g_ClearingInfected;
int g_TankTerminalUser[MAXPLAYERS+1];

ConVar g_AllTempHealth, g_AllNormalCredits;
ConVar g_JerkDelay, g_JerkDamage, g_JerkRadius, g_JerkKill, g_JerkBile, g_JerkCooldown;
float g_LastJerk[MAXPLAYERS+1];
ConVar g_Enable, g_DoorLimit, g_DoorEnable, g_ExplosionEnable, g_GrantPriority, g_GrantChapter;
ConVar g_NormalFreeze, g_PriorityFreeze, g_FreezeCountdown, g_FreezeRadius;
ConVar g_BombCountdown, g_BombRadius, g_BombDamage, g_DrugSeconds;
ConVar g_MoonGravity, g_MoonSeconds, g_HeavyGravity, g_HealMin, g_HealMax, g_HurtMin, g_HurtMax;
ConVar g_DoorCooldown, g_NormalCooldown, g_TestCooldown, g_Debug, g_DoorProgress;
float g_LastDoor[MAXPLAYERS+1], g_LastNormal[MAXPLAYERS+1], g_LastTest[MAXPLAYERS+1];
ConVar g_ExplosionCooldown, g_ExplosionType[8];
ConVar g_PWeight[P_COUNT], g_NWeight[N_COUNT];
ArrayList g_PriorityIDs;
StringMap g_InitialValues;
static const char g_NumericConfigs[][] = {
    "draw_settings", "draw_jerk", "draw_boss", "draw_others", "draw_priority", "draw_normal", "draw_notice"
};
StringMap g_Credits, g_Claimed, g_Doors;
StringMap g_DoorHintShown;
ArrayList g_DoorSignals;
bool g_DoorDispatchPending;
int g_DoorHookRef[ENTITY_LIMIT], g_DoorUser[ENTITY_LIMIT], g_DoorUseTick[ENTITY_LIMIT], g_DoorInitialState[ENTITY_LIMIT];
bool g_ConfigReady, g_ChapterClosing;
Handle g_FreezeTimer[MAXPLAYERS+1], g_GravityTimer[MAXPLAYERS+1], g_DrugTimer[MAXPLAYERS+1];
MoveType g_OldMove[MAXPLAYERS+1];
float g_OldGravity[MAXPLAYERS+1], g_DrugUntil[MAXPLAYERS+1];
bool g_HasGravity[MAXPLAYERS+1];
float g_LastExplosion[MAXPLAYERS+1][8];
int g_EntityType[ENTITY_LIMIT], g_LastAttacker[ENTITY_LIMIT];
bool g_EntityConsumed[ENTITY_LIMIT];
char g_Models[8][96] = {
    "models/props_junk/gascan001a.mdl", "models/props_industrial/barrel_fuel.mdl",
    "models/props_junk/propanecanister001a.mdl", "models/props_equipment/oxygentank01.mdl",
    "models/props_unique/wooden_barricade_gascans.mdl", "models/props_equipment/gas_pump_nodebris.mdl",
    "models/props_junk/explosive_box001.mdl", "models/props_c17/oildrum001_explosive.mdl"
};
char g_ExplosionKeys[8][32] = {"gascan", "fuelbarrel", "propane", "oxygen", "barricade", "gaspump", "fireworks", "oildrum"};
char g_ExplosionNames[8][48] = {"引燃汽油桶", "打爆白色大油桶", "打爆煤气罐", "打爆氧气瓶", "引燃路障油桶", "打爆汽油泵", "点燃烟花盒", "打爆爆炸大油桶"};

// CreateConVar requires an initial string. Read it from the same CFG that SourceMod executes.
void LoadInitialValues()
{
    g_InitialValues = new StringMap();
    char path[PLATFORM_MAX_PATH], line[2048], key[128], value[64];
    for (int i = 0; i < sizeof(g_NumericConfigs); i++)
    {
        Format(path, sizeof(path), "cfg/sourcemod/%s.cfg", g_NumericConfigs[i]);
        File file = OpenFile(path, "r");
        if (file == null) SetFailState("Cannot read %s", path);
        while (file.ReadLine(line, sizeof(line)))
        {
            CleanDrawCfgLine(line);
            if (!line[0] || StrContains(line, "//") == 0) continue;
            int offset = BreakString(line, key, sizeof(key));
            if (offset < 0) continue;
            ToLowerDrawKey(key);
            if (StrContains(key, "draw_") != 0) continue;
            value[0] = 0;
            BreakString(line[offset], value, sizeof(value));
            if (value[0]) g_InitialValues.SetString(key, value);
        }
        delete file;
    }
}

ConVar CV(const char[] key, const char[] description, float min = 0.0, float max = 1000000.0)
{
    char value[64];
    if (!g_InitialValues.GetString(key, value, sizeof(value)))
        SetFailState("Missing Cvar %s in cfg/sourcemod/draw_*.cfg", key);
    return CreateConVar(key, value, description, FCVAR_NONE, true, min, true, max);
}

// ===== Countdown and prize effects =====

// Countdown and area effects
enum DrawCountdown
{
    Countdown_Jerk,
    Countdown_Bomb,
    Countdown_Freeze,
    Countdown_Burst,
    Countdown_Count
};

char g_CountdownNames[][] = {"打胶", "定时炸弹", "冰冻炸弹", "炸膛扣血"};
Handle g_Countdown[MAXPLAYERS+1][Countdown_Count];
float g_CountdownEnd[MAXPLAYERS+1][Countdown_Count];
char g_JerkOwner[MAXPLAYERS+1][64];
StringMap g_JerkRoundCount;
StringMap g_LockOverrides;
ConVar g_LockEnable, g_LockAdmins, g_LockCount, g_LockChance, g_BurstDamage, g_BurstDuration;
ArrayList g_RoundLocks;
bool g_SyncLocks, g_LocksPicked;
int g_BurstTicks[MAXPLAYERS+1], g_BurstHP[MAXPLAYERS+1];
static const float JERK_BLAST_PUSH_SPEED = 250.0;
#include "draw/notice_core.inc"
#include "draw/notice_config.inc"
#include "draw/notice_messages.inc"
#include "draw/notice_output.inc"
#include "draw/notice_queue.inc"
#include "draw/notice_admin.inc"
#include "draw/disable_admin.inc"
ConVar g_JerkHealEnable, g_JerkHealRadius, g_JerkHealHP, g_JerkHealTempHP;
ConVar g_JerkHealBots, g_JerkHealIncapHP;
ConVar g_IncapMaxHealth;
ConVar g_BombEdge, g_BombCarrier, g_KeepCountdown, g_BileEnemies, g_ShoveSurvivors, g_ShoveEnemies;
ConVar g_JerkBileRadius, g_JerkEnemyPercent, g_JerkTempRatio, g_JerkIncapCount, g_JerkDeathCount;
ConVar g_TempBlackWhite, g_BlackWhiteCount, g_AdrenalineSeconds;

void RegisterEffectSettings()
{
    g_JerkRoundCount = new StringMap();
    g_RoundLocks = new ArrayList(ByteCountToCells(64));
    g_LockOverrides = new StringMap();
    g_LockEnable = CV("draw_lock_enable", "贞操锁总开关，关闭时停用佩戴、炸膛和相关公示", 0.0, 1.0);
    g_LockEnable.AddChangeHook(LockEnableChanged);
    g_LockAdmins = CV("draw_lock_admin_enable", "SourceMod 管理员自动佩戴贞操锁，0关闭自动佩戴", 0.0, 1.0);
    g_LockCount = CV("draw_lock_random_member_count", "贞操锁分发：-3同步临时优先名单，-2全体，-1随机人数，0不分发，正数为人数上限", -3.0, float(MAXPLAYERS));
    g_LockChance = CV("draw_lock_success_percent", "佩戴者打胶成功并炸膛的百分概率，0必失败，100必成功", 0.0, 100.0);
    g_BurstDamage = CV("draw_lock_burst_damage_hp", "炸膛每秒额外扣血，沿用打胶虚血倍率，0关闭持续伤害", 0.0, 1000000.0);
    g_BurstDuration = CV("draw_lock_burst_duration_seconds", "炸膛持续整数秒数，0关闭持续伤害，重复炸膛刷新", 0.0, 3600.0);
    g_IncapMaxHealth = FindConVar("survivor_incap_health");
    g_JerkHealEnable = CV("draw_jerk_team_heal_enable", "打胶完成时治疗周围队友，0关闭，1开启", 0.0, 1.0);
    g_JerkHealRadius = CV("draw_jerk_team_heal_radius", "队友治疗半径，独立于胆汁、击退和伤害", 0.0, 10000.0);
    g_JerkHealHP = CV("draw_jerk_team_heal_real_hp", "站立队友恢复实血，0关闭实血治疗");
    g_JerkHealTempHP = CV("draw_jerk_team_heal_temp_hp", "站立队友额外恢复虚血，0关闭虚血治疗");
    g_JerkHealBots = CV("draw_jerk_team_heal_bots_enable", "队友治疗包含BOT，0仅真人，1含BOT", 0.0, 1.0);
    g_JerkHealIncapHP = CV("draw_jerk_team_heal_incap_hp", "倒地队友恢复倒地血量，0关闭，不自动扶起");
    g_BombEdge = CV("draw_priority_time_bomb_edge_damage_percent", "定时炸弹边缘伤害，占最大实血的百分比，可超过100");
    g_BombCarrier = CV("draw_priority_time_bomb_carrier_mode", "携带者：0强制处死，1强制倒地，2按中心伤害自然结算", 0.0, 2.0);
    g_KeepCountdown = CV("draw_countdown_keep_on_idle", "闲置与接管交接：0取消，1跟随角色继续", 0.0, 1.0);
    g_JerkBileRadius = CV("draw_jerk_bile_stagger_radius", "打胶胆汁与击退半径，游戏距离单位", 0.0, 10000.0);
    g_BileEnemies = CV("draw_jerk_bile_infected_enable", "打胶胆汁作用于感染者", 0.0, 1.0);
    g_ShoveSurvivors = CV("draw_jerk_stagger_survivors_enable", "对周围生还者施加煤气罐爆炸式踉跄击退", 0.0, 1.0);
    g_ShoveEnemies = CV("draw_jerk_stagger_infected_enable", "对周围感染者施加煤气罐爆炸式踉跄击退", 0.0, 1.0);
    g_JerkEnemyPercent = CV("draw_jerk_infected_damage_percent", "打胶对特感、Tank、Witch的百分比伤害，普感固定秒杀");
    g_JerkTempRatio = CV("draw_jerk_temp_damage_ratio", "剩余扣血折算成虚血扣除量的倍率", 0.0, 100.0);
    g_JerkIncapCount = CV("draw_jerk_round_incap_count", "单局完成打胶达到此次数时强制倒地一次，0关闭");
    g_JerkDeathCount = CV("draw_jerk_round_death_count", "单局完成打胶达到此次数时处死，0关闭");
    g_TempBlackWhite = CV("draw_priority_all_temp_health_black_white_enable", "全员指定虚血附加强制黑白", 0.0, 1.0);
    g_BlackWhiteCount = CV("draw_priority_black_white_count", "随机黑白人数，-1随机人数，-2全体", -2.0, float(MAXPLAYERS));
    g_AdrenalineSeconds = CV("draw_normal_adrenaline_effect_seconds", "直接肾上腺素持续秒数，不增加虚血", 0.1, 300.0);
}

void ArmCountdown(int client, DrawCountdown kind)
{
    float remaining = g_CountdownEnd[client][kind] - GetGameTime();
    float delay = remaining > 1.0 ? 1.0 : (remaining < 0.01 ? 0.01 : remaining);
    g_Countdown[client][kind] = CreateTimer(delay, CountdownTick, GetClientUserId(client) * view_as<int>(Countdown_Count) + view_as<int>(kind), TIMER_FLAG_NO_MAPCHANGE);
}

void StartCountdown(int client, DrawCountdown kind, float seconds)
{
    delete g_Countdown[client][kind];
    g_CountdownEnd[client][kind] = GetGameTime() + seconds;
    ArmCountdown(client, kind);
    CountdownNotice(client, kind, seconds, true);
}

void ClearCountdowns(int client)
{
    for (DrawCountdown kind = Countdown_Jerk; kind < Countdown_Count; kind++)
        delete g_Countdown[client][kind];
}

public void EventCountdownReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    int from = StrEqual(name, "player_bot_replace") ? player : bot;
    int to = from == player ? bot : player;
    if (from <= 0) return;
    for (DrawCountdown kind = Countdown_Jerk; kind < Countdown_Count; kind++)
    {
        if (g_Countdown[from][kind] == null) continue;
        delete g_Countdown[from][kind];
        if (!g_KeepCountdown.BoolValue || to <= 0)
        {
            Notice(kind == Countdown_Jerk ? Ev_JerkCancel : (kind == Countdown_Burst ? Ev_LockBurstCancel : Ev_BombCancel), from, g_CountdownNames[kind]);
            continue;
        }
        delete g_Countdown[to][kind];
        g_CountdownEnd[to][kind] = g_CountdownEnd[from][kind];
        if (kind == Countdown_Jerk)
            strcopy(g_JerkOwner[to], sizeof(g_JerkOwner[]), g_JerkOwner[from]);
        if (kind == Countdown_Burst)
        {
            g_BurstTicks[to] = g_BurstTicks[from];
            g_BurstHP[to] = g_BurstHP[from];
        }
        ArmCountdown(to, kind);
    }
}

public Action CountdownTick(Handle timer, int payload)
{
    int client = GetClientOfUserId(payload / view_as<int>(Countdown_Count));
    DrawCountdown kind = view_as<DrawCountdown>(payload % view_as<int>(Countdown_Count));
    if (client <= 0 || g_Countdown[client][kind] != timer) return Plugin_Stop;
    g_Countdown[client][kind] = null;
    if (!AliveSurvivor(client) || !g_Enable.BoolValue || g_ChapterClosing) return Plugin_Stop;
    float remaining = g_CountdownEnd[client][kind] - GetGameTime();
    if (remaining > 0.01)
    {
        if (kind != Countdown_Burst)
            CountdownNotice(client, kind, remaining, false);
        ArmCountdown(client, kind);
        return Plugin_Stop;
    }
    switch (kind)
    {
        case Countdown_Jerk: CompleteJerk(client);
        case Countdown_Burst: BurstTick(client);
        case Countdown_Bomb: ExplodeDamageBomb(client);
        case Countdown_Freeze: ExplodeFreezeBomb(client);
    }
    return Plugin_Stop;
}

void ToggleBomb(int client, bool freeze)
{
    DrawCountdown kind = freeze ? Countdown_Freeze : Countdown_Bomb;
    if (g_Countdown[client][kind] != null)
    {
        delete g_Countdown[client][kind];
        Notice(Ev_BombCancel, client, g_CountdownNames[kind]);
        return;
    }
    StartCountdown(client, kind, freeze ? g_FreezeCountdown.FloatValue : g_BombCountdown.FloatValue);
    Cheat(client, "give", "adrenaline");
}

int JerkPlayer(int client)
{
    int owner = client;
    if (IsFakeClient(client) && HasEntProp(client, Prop_Send, "m_humanSpectatorUserID"))
        owner = GetClientOfUserId(GetEntProp(client, Prop_Send, "m_humanSpectatorUserID"));
    return owner;
}

bool StartJerk(int client)
{
    if (!AliveSurvivor(client)) return false;
    int owner = JerkPlayer(client);
    if (!Auth(owner, g_JerkOwner[client], sizeof(g_JerkOwner[])))
        Format(g_JerkOwner[client], sizeof(g_JerkOwner[]), "bot:%d", GetClientUserId(client));
    StartCountdown(client, Countdown_Jerk, g_JerkDelay.FloatValue);
    return true;
}

float HealthBasis(int entity)
{
    int maximum;
    if (HasEntProp(entity, Prop_Data, "m_iMaxHealth")) maximum = GetEntProp(entity, Prop_Data, "m_iMaxHealth");
    if (maximum <= 0 && HasEntProp(entity, Prop_Data, "m_iHealth")) maximum = GetEntProp(entity, Prop_Data, "m_iHealth");
    return maximum > 0 ? float(maximum) : 1.0;
}

float RadialPercent(float distance, float radius, float center, float edge)
{
    return center + (edge - center) * distance / radius;
}

void ApplyPercentDamage(int entity, float percent)
{
    if (percent <= 0.0) return;
    SDKHooks_TakeDamage(entity, 0, 0, HealthBasis(entity) * percent / 100.0, DMG_GENERIC);
}

bool ForceDrawIncap(int client, float remainingTemp)
{
    if (!Standing(client)) return AliveSurvivor(client) && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
    ConVar maxIncaps = FindConVar("survivor_max_incapacitated_count");
    if (maxIncaps != null && maxIncaps.IntValue <= 0) return false;
    int revives = GetEntProp(client, Prop_Send, "m_currentReviveCount");
    bool thirdStrike = GetEntProp(client, Prop_Send, "m_bIsOnThirdStrike") != 0;
    bool goingToDie = GetEntProp(client, Prop_Send, "m_isGoingToDie") != 0;
    if (maxIncaps != null && revives >= maxIncaps.IntValue)
        SetEntProp(client, Prop_Send, "m_currentReviveCount", maxIncaps.IntValue - 1);
    SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", 0);
    SetEntProp(client, Prop_Send, "m_isGoingToDie", 0);
    SDKHooks_TakeDamage(client, 0, 0, float(GetClientHealth(client)) + L4D_GetTempHealth(client) + 1.0, DMG_GENERIC);
    if (!AliveSurvivor(client)) return false;
    if (!GetEntProp(client, Prop_Send, "m_isIncapacitated"))
    {
        SetEntProp(client, Prop_Send, "m_currentReviveCount", revives);
        SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", thirdStrike);
        SetEntProp(client, Prop_Send, "m_isGoingToDie", goingToDie);
        return false;
    }
    if (remainingTemp >= 0.0)
        L4D2Direct_SetPreIncapHealthBuffer(client, RoundToFloor(remainingTemp));
    return true;
}

void ExplodeFreezeBomb(int client)
{
    float origin[3], position[3];
    GetClientAbsOrigin(client, origin);
    Notice(Ev_BombExplode, client, "冰冻炸弹");
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!AliveSurvivor(target)) continue;
        GetClientAbsOrigin(target, position);
        if (GetVectorDistance(origin, position) <= g_FreezeRadius.FloatValue) Freeze(target, g_PriorityFreeze.FloatValue);
    }
}

void ExplodeDamageBomb(int client)
{
    float origin[3], position[3];
    GetClientAbsOrigin(client, origin);
    float radius = g_BombRadius.FloatValue, center = g_BombDamage.FloatValue, edge = g_BombEdge.FloatValue;
    Notice(Ev_BombExplode, client, "定时炸弹");
    switch (g_BombCarrier.IntValue)
    {
        case 0: ForcePlayerSuicide(client);
        case 1: ForceDrawIncap(client, -1.0);
        case 2: ApplyPercentDamage(client, center);
    }
    for (int target = 1; target <= MaxClients; target++)
    {
        if (target == client || !IsClientInGame(target) || !IsPlayerAlive(target)) continue;
        int team = GetClientTeam(target);
        if (team != 2 && team != INFECTED_TEAM) continue;
        GetClientAbsOrigin(target, position);
        float distance = GetVectorDistance(origin, position);
        if (distance <= radius) ApplyPercentDamage(target, RadialPercent(distance, radius, center, edge));
    }
    AffectInfectedEntities("infected", origin, true, client);
    AffectInfectedEntities("witch", origin, true, client);
}

void JerkPenalty(int client)
{
    int count;
    g_JerkRoundCount.GetValue(g_JerkOwner[client], count);
    g_JerkRoundCount.SetValue(g_JerkOwner[client], ++count);
    int deathCount = g_JerkDeathCount.IntValue, incapCount = g_JerkIncapCount.IntValue;
    bool die = deathCount > 0 && count >= deathCount;
    ApplyJerkCost(client, g_JerkDamage.IntValue, die, incapCount > 0 && count == incapCount, false);
}

// Only the original successful action updates g_JerkRoundCount. Burst ticks use the same HP conversion.
void ApplyJerkCost(int client, int cost, bool die, bool forceIncap, bool burst)
{
    int real = GetClientHealth(client);
    bool wasStanding = Standing(client);
    bool incap = wasStanding && forceIncap;
    float temporary = wasStanding ? L4D_GetTempHealth(client) : 0.0;
    if (!die && cost > 0)
    {
        // The engine keeps one real HP when a standing survivor only has temporary health.
        int availableReal = wasStanding && real == 1 && temporary > 0.0 ? 0 : real;
        int realPaid = cost < availableReal ? cost : availableReal;
        int remainingReal = availableReal - realPaid;
        float remainingTemp = temporary - float(cost - realPaid) * g_JerkTempRatio.FloatValue;
        if (remainingReal == 0 && remainingTemp <= 0.0) die = true;
        else if (realPaid > 0 && remainingReal == 0) incap = true;
        if (!die && !incap)
        {
            SetEntityHealth(client, remainingReal > 0 ? remainingReal : 1);
            if (wasStanding) L4D_SetTempHealth(client, remainingTemp > 0.0 ? remainingTemp : 0.0);
        }
        temporary = remainingTemp > 0.0 ? remainingTemp : 0.0;
    }
    if (die) ForcePlayerSuicide(client);
    else if (incap) ForceDrawIncap(client, temporary);
    if (!IsPlayerAlive(client)) Notice(burst ? Ev_LockBurstDeath : Ev_JerkDeath, client);
    else if (wasStanding && GetEntProp(client, Prop_Send, "m_isIncapacitated"))
        Notice(burst ? Ev_LockBurstIncap : Ev_JerkIncap, client);
}

void StartBurst(int client)
{
    delete g_Countdown[client][Countdown_Burst];
    if (!LocksEnabled()) return;
    g_BurstHP[client] = g_BurstDamage.IntValue;
    g_BurstTicks[client] = g_BurstDuration.IntValue;
    if (!AliveSurvivor(client) || g_BurstHP[client] <= 0 || g_BurstTicks[client] <= 0) return;
    g_CountdownEnd[client][Countdown_Burst] = GetGameTime() + 1.0;
    ArmCountdown(client, Countdown_Burst);
}

void BurstTick(int client)
{
    if (!LocksEnabled()) return;
    ApplyJerkCost(client, g_BurstHP[client], false, false, true);
    g_BurstTicks[client]--;
    if (g_BurstTicks[client] <= 0 || !AliveSurvivor(client) || !LocksEnabled() || g_ChapterClosing) return;
    g_CountdownEnd[client][Countdown_Burst] += 1.0;
    ArmCountdown(client, Countdown_Burst);
}

int SurvivorHealthLimit(int client)
{
    if (GetEntProp(client, Prop_Send, "m_isIncapacitated") && g_IncapMaxHealth != null)
        return g_IncapMaxHealth.IntValue;
    return GetEntProp(client, Prop_Data, "m_iMaxHealth");
}

void HealJerkTeammate(int target)
{
    if (!CanDraw(target) || (IsFakeClient(target) && !g_JerkHealBots.BoolValue)) return;
    bool down = GetEntProp(target, Prop_Send, "m_isIncapacitated") != 0;
    int limit = SurvivorHealthLimit(target);
    int hp = GetClientHealth(target);
    if (hp <= 0 || hp >= limit) return;

    int amount = down ? g_JerkHealIncapHP.IntValue : g_JerkHealHP.IntValue;
    if (amount == 0 && (down || g_JerkHealTempHP.FloatValue == 0.0)) return;
    float temporary = down ? 0.0 : L4D_GetTempHealth(target);
    int healed = hp + amount;
    if (healed > limit) healed = limit;
    if (healed > hp) SetEntityHealth(target, healed);
    if (down) return;

    float updated = temporary + g_JerkHealTempHP.FloatValue;
    if (updated > float(limit - healed)) updated = float(limit - healed);
    // Preserve any overhealth that another plugin granted before this heal.
    float minimum = temporary - float(healed - hp);
    if (updated < minimum) updated = minimum;
    if (updated != temporary) L4D_SetTempHealth(target, updated);
}

void CompleteJerk(int client)
{
    float origin[3], position[3];
    float effectRadius = g_JerkBileRadius.FloatValue;
    GetClientAbsOrigin(client, origin);
    // A transferred countdown still belongs to the player who started it.
    int owner = FindOnlineMember(g_JerkOwner[client]);
    bool locked = LockById(owner, g_JerkOwner[client]);
    if (locked)
    {
        int chance = g_LockChance.IntValue;
        if (chance <= 0 || (chance < 100 && GetRandomInt(1, 100) > chance))
        {
            JerkNotice(Ev_LockFailure, client);
            return;
        }
        Notice(Ev_LockBurst, client);
    }
    else JerkNotice(Ev_JerkSuccess, client);
    JerkPenalty(client);
    if (locked) StartBurst(client);
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsClientInGame(target) || !IsPlayerAlive(target)) continue;
        int team = GetClientTeam(target);
        if (team != 2 && team != INFECTED_TEAM) continue;
        GetClientAbsOrigin(target, position);
        float distance = GetVectorDistance(origin, position);
        bool protectedTarget = team == 2 && target != client && WearsLock(target);
        if (team == 2 && target != client && !protectedTarget && g_JerkHealEnable.BoolValue && distance <= g_JerkHealRadius.FloatValue)
            HealJerkTeammate(target);
        if (distance <= effectRadius)
        {
            if (team == 2)
            {
                if (g_JerkBile.BoolValue) L4D_CTerrorPlayer_OnVomitedUpon(target, client);
                if (target != client && !protectedTarget && g_ShoveSurvivors.BoolValue)
                    ApplyJerkBlastToPlayer(target, client, origin, position, distance, effectRadius);
            }
            else
            {
                if (g_BileEnemies.BoolValue) L4D2_CTerrorPlayer_OnHitByVomitJar(target, client);
                if (g_ShoveEnemies.BoolValue)
                    ApplyJerkBlastToPlayer(target, client, origin, position, distance, effectRadius);
            }
        }
        if (team == INFECTED_TEAM && g_JerkKill.BoolValue && distance <= g_JerkRadius.FloatValue)
            ApplyPercentDamage(target, g_JerkEnemyPercent.FloatValue);
    }
    AffectInfectedEntities("infected", origin, false, client);
    AffectInfectedEntities("witch", origin, false, client);
}

void ApplyJerkBlastToPlayer(int target, int source, const float origin[3], const float position[3], float distance, float radius)
{
    if (GetEntityMoveType(target) != MOVETYPE_WALK) return;
    L4D_StaggerPlayer(target, source, origin);
    if (radius <= 0.0) return;

    float push[3], velocity[3];
    MakeVectorFromPoints(origin, position, push);
    push[2] = 0.0;
    if (NormalizeVector(push, push) == 0.0) return;

    float speed = JERK_BLAST_PUSH_SPEED * (1.0 - distance / radius);
    ScaleVector(push, speed);
    if (!(GetEntityFlags(target) & FL_ONGROUND)) push[2] = speed * 0.18;
    GetEntPropVector(target, Prop_Data, "m_vecAbsVelocity", velocity);
    AddVectors(velocity, push, velocity);
    TeleportEntity(target, NULL_VECTOR, NULL_VECTOR, velocity);
}

void AffectInfectedEntities(const char[] classname, const float origin[3], bool bomb, int source)
{
    int entity = -1;
    bool common = StrEqual(classname, "infected");
    float position[3];
    while ((entity = FindEntityByClassname(entity, classname)) != -1)
    {
        if (GetEntProp(entity, Prop_Data, "m_iHealth") <= 0) continue;
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", position);
        float distance = GetVectorDistance(origin, position);
        if (bomb)
        {
            float radius = g_BombRadius.FloatValue;
            if (distance <= radius)
                ApplyPercentDamage(entity, RadialPercent(distance, radius, g_BombDamage.FloatValue, g_BombEdge.FloatValue));
            continue;
        }
        if (distance <= g_JerkBileRadius.FloatValue)
        {
            // The common-infected bile native is not a Witch API.
            if (g_BileEnemies.BoolValue && common) L4D2_Infected_OnHitByVomitJar(entity, source);
            if (g_BileEnemies.BoolValue && !common) MarkWitchBile(entity);
            if (g_ShoveEnemies.BoolValue)
            {
                // L4D2 uses DMG_AIRBOAT as DMG_STUMBLE for commons. The Witch reacts to blast damage.
                int type = common ? DMG_AIRBOAT : DMG_BLAST;
                SDKHooks_TakeDamage(entity, source, source, 0.0, type, -1, NULL_VECTOR, origin);
            }
        }
        if (!g_JerkKill.BoolValue || distance > g_JerkRadius.FloatValue) continue;
        if (common)
        {
            int reference = EntIndexToEntRef(entity);
            SDKHooks_TakeDamage(entity, 0, 0, float(GetEntProp(entity, Prop_Data, "m_iHealth")) + 1.0, DMG_GENERIC);
            int remaining = EntRefToEntIndex(reference);
            if (remaining != INVALID_ENT_REFERENCE && GetEntProp(remaining, Prop_Data, "m_iHealth") > 0)
                RemoveEntity(remaining);
        }
        else ApplyPercentDamage(entity, g_JerkEnemyPercent.FloatValue);
    }
}

void MarkWitchBile(int entity)
{
    // Witch is not a CTerrorPlayer or an Infected. Use a visible, timed mark without calling an incompatible native.
    int red, green, blue, alpha;
    GetEntityRenderColor(entity, red, green, blue, alpha);
    if (red == 110 && green == 255 && blue == 75) return;
    DataPack pack;
    CreateDataTimer(10.0, RestoreWitchBileColor, pack, TIMER_FLAG_NO_MAPCHANGE);
    pack.WriteCell(EntIndexToEntRef(entity));
    pack.WriteCell(red); pack.WriteCell(green); pack.WriteCell(blue); pack.WriteCell(alpha);
    SetEntityRenderColor(entity, 110, 255, 75, alpha);
}

public Action RestoreWitchBileColor(Handle timer, DataPack pack)
{
    pack.Reset();
    int entity = EntRefToEntIndex(pack.ReadCell());
    if (entity == INVALID_ENT_REFERENCE) return Plugin_Stop;
    int red, green, blue, alpha;
    GetEntityRenderColor(entity, red, green, blue, alpha);
    if (red == 110 && green == 255 && blue == 75)
    {
        int originalRed = pack.ReadCell(), originalGreen = pack.ReadCell();
        int originalBlue = pack.ReadCell(), originalAlpha = pack.ReadCell();
        SetEntityRenderColor(entity, originalRed, originalGreen, originalBlue, originalAlpha);
    }
    return Plugin_Stop;
}

void SetDrawBlackWhite(int client)
{
    ConVar maximum = FindConVar("survivor_max_incapacitated_count");
    SetEntProp(client, Prop_Send, "m_currentReviveCount", maximum != null ? maximum.IntValue : 2);
    SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", 1);
    SetEntProp(client, Prop_Send, "m_isGoingToDie", 1);
}

bool RefillDrawAmmo(int client)
{
    bool refilled;
    for (int slot = 0; slot < 2; slot++)
    {
        int weapon = GetPlayerWeaponSlot(client, slot);
        if (weapon <= MaxClients || BossWeaponKind(L4D2_GetWeaponId(weapon)) != WEAPON_GUN) continue;
        if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
        {
            char classname[64]; GetEntityClassname(weapon, classname, sizeof(classname));
            int clip = L4D2_GetIntWeaponAttribute(classname, L4D2IWA_ClipSize);
            if (clip > 0) { SetEntProp(weapon, Prop_Send, "m_iClip1", clip); refilled = true; }
        }
    }
    if (GetPlayerWeaponSlot(client, 0) > MaxClients && Cheat(client, "give", "ammo")) refilled = true;
    return refilled;
}

// ===== Round priority and spawn scheduling =====

// Per-round priority and random survivor selection
ConVar g_RandomPriorityCount, g_SpawnInterval;
ArrayList g_RoundPriority;
bool g_RoundPriorityPicked;
ArrayList g_SpawnJobs;
Handle g_SpawnTimer;
Handle g_RoundPriorityTimer;

void RegisterRoundSettings()
{
    g_RoundPriority = new ArrayList(ByteCountToCells(64));
    g_SpawnJobs = new ArrayList(5);
    g_RandomPriorityCount = CV("draw_priority_random_member_count", "每局随机优先人数，-1随机人数，-2全体，0关闭", -2.0, float(MAXPLAYERS));
    g_SpawnInterval = CV("draw_special_spawn_interval_seconds", "抽奖生成Tank/Witch的最短间隔秒数", 0.1, 30.0);
}

int CollectPlayers(int players[MAXPLAYERS], bool survivorsOnly)
{
    int count;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!Human(client) || IsClientInKickQueue(client)) continue;
        if (survivorsOnly && !AliveSurvivor(client)) continue;
        char id[64];
        if (Auth(client, id, sizeof(id))) players[count++] = client;
    }
    return count;
}

int SelectionCount(int requested, int available)
{
    if (available == 0 || requested == 0) return 0;
    if (requested == -2) return available;
    if (requested == -1) return GetRandomInt(1, available);
    return requested < available ? requested : available;
}

int PickPlayer(int players[MAXPLAYERS], int index, int length)
{
    int other = GetRandomInt(index, length - 1);
    int selected = players[other];
    players[other] = players[index];
    players[index] = selected;
    return selected;
}

bool LocksEnabled()
{
    return g_ConfigReady && g_Enable.BoolValue && g_LockEnable.BoolValue;
}

public void LockEnableChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    if (convar.BoolValue)
    {
        if (LocksEnabled() && !g_ChapterClosing && g_RoundPriorityPicked && !g_LocksPicked)
            DistributeLocks(false);
        return;
    }

    for (int i = 1; i <= MaxClients; i++)
    {
        delete g_Countdown[i][Countdown_Burst];
        g_BurstTicks[i] = 0;
    }
    ClearDrawNotices(-2);
}

bool AutoLock(int owner)
{
    return g_LockAdmins.BoolValue && Human(owner) && GetUserAdmin(owner) != INVALID_ADMIN_ID;
}

bool LockById(int owner, const char[] id)
{
    if (!LocksEnabled()) return false;
    int state;
    if (g_LockOverrides.GetValue(id, state)) return state != 0;
    if (AutoLock(owner)) return true;
    return g_SyncLocks ? g_RoundPriority.FindString(id) != -1 : g_RoundLocks.FindString(id) != -1;
}

bool WearsLock(int client)
{
    if (!LocksEnabled()) return false;
    int owner = JerkPlayer(client);
    char id[64];
    if (!Auth(owner, id, sizeof(id))) return AutoLock(owner);
    return LockById(owner, id);
}

void DistributeLocks(bool manual)
{
    if (!LocksEnabled())
    {
        g_LocksPicked = false;
        return;
    }
    int mode = g_LockCount.IntValue;
    g_SyncLocks = mode == -3;
    g_LocksPicked = true;
    g_RoundLocks.Clear();
    int players[MAXPLAYERS], available = CollectPlayers(players, false);
    char id[64];
    if (!g_SyncLocks && mode != 0)
    {
        // Automatically locked admins never consume a random slot.
        int eligible;
        for (int i = 0; i < available; i++)
            if (!AutoLock(players[i])) players[eligible++] = players[i];
        int picks = SelectionCount(mode, eligible);
        for (int i = 0; i < picks; i++)
        {
            int player = PickPlayer(players, i, eligible);
            if (Auth(player, id, sizeof(id))) g_RoundLocks.PushString(id);
        }
    }
    // Chat keeps names. The screen receives a single per-viewer summary, even for an empty list.
    int total, grouped;
    bool personal = PersonalNotice(Ev_LockMembers);
    char names[160], name[MAX_NAME_LENGTH];
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!Human(client) || IsClientInKickQueue(client) || !WearsLock(client)) continue;
        total++;
        GetClientName(client, name, sizeof(name));
        if (personal)
        {
            Notice(Ev_LockMembers, client, name, "", 0, 1);
            continue;
        }
        if (grouped && (grouped >= 3 || strlen(names) + strlen(name) + 3 >= sizeof(names)))
        {
            Notice(Ev_LockMembers, 0, names, "", 0, 1);
            names[0] = 0;
            grouped = 0;
        }
        if (grouped) StrCat(names, sizeof(names), "、");
        StrCat(names, sizeof(names), name);
        grouped++;
    }
    if (grouped) Notice(Ev_LockMembers, 0, names, "", 0, 1);
    if (manual && !total) Notice(Ev_LockMembers, 0, "本局暂无佩戴者", "", 0, 1);
    QueueRosterSummary(Ev_LockMembers);
}

bool IsRosterMember(int ev, int client)
{
    if (ev == Ev_LockMembers) return WearsLock(client);
    char id[64];
    // Permanent priority alone does not mean the player was drawn for this round.
    return Auth(client, id, sizeof(id)) && g_RoundPriority.FindString(id) != -1;
}

int RosterSize(int ev)
{
    if (ev == Ev_PriorityMembers) return g_RoundPriority.Length;
    int total;
    for (int i = 1; i <= MaxClients; i++)
        if (Human(i) && !IsClientInKickQueue(i) && WearsLock(i)) total++;
    return total;
}

void AutoDistribute()
{
    if (!g_ConfigReady || !g_Enable.BoolValue || g_ChapterClosing) return;
    if (!g_RoundPriorityPicked) RollRoundPriority();
    else if (!g_LocksPicked) DistributeLocks(false);
}

int RollRoundPriority(bool manual = false)
{
    int players[MAXPLAYERS];
    int available = CollectPlayers(players, false);
    if (available == 0 && !manual) return 0;
    g_RoundPriorityPicked = true;
    g_RoundPriority.Clear();
    int count = SelectionCount(g_RandomPriorityCount.IntValue, available);
    char name[MAX_NAME_LENGTH], id[64];
    for (int i = 0; i < count; i++)
    {
        int player = PickPlayer(players, i, available);
        if (!Auth(player, id, sizeof(id))) continue;
        g_RoundPriority.PushString(id);
        GetClientName(player, name, sizeof(name));
        char entry[128];
        Format(entry, sizeof(entry), "%s (%s)", name, id);
        Notice(Ev_PriorityMembers, player, entry, "", 0, 1);
    }
    if (manual && !g_RoundPriority.Length) Notice(Ev_PriorityMembers, 0, "本次重抽名单为空", "", 0, 1);
    QueueRosterSummary(Ev_PriorityMembers);
    DistributeLocks(manual);
    return g_RoundPriority.Length;
}

public void EventRoundPriorityStart(Event event, const char[] name, bool dontBroadcast)
{
    AutoDistribute();
}

void ScheduleRoundPriority()
{
    if (!g_ConfigReady || g_ChapterClosing || (g_RoundPriorityPicked && g_LocksPicked) || g_RoundPriorityTimer != null) return;
    g_RoundPriorityTimer = CreateTimer(10.0, PickRoundPriority, _, TIMER_FLAG_NO_MAPCHANGE);
}

public Action PickRoundPriority(Handle timer)
{
    g_RoundPriorityTimer = null;
    AutoDistribute();
    return Plugin_Stop;
}

void ResetRoundPriority()
{
    delete g_RoundPriorityTimer;
    g_LocksPicked = false;
    g_SyncLocks = g_LockCount.IntValue == -3;
    g_RoundLocks.Clear();
    g_RoundPriorityPicked = false;
    g_RoundPriority.Clear();
    g_JerkRoundCount.Clear();
    g_LockOverrides.Clear();
    g_DisabledUntil.Clear();
    g_AllDisabledUntil = 0.0;
    g_PersonalClockBase = g_PersonalResumeAt = 0.0;
}

public Action CmdProAddRandom(int client, int args)
{
    int picked = RollRoundPriority(true);
    NoticeReply(client, "本局临时优先名单已重新抽选，人数 %d。", picked);
    return Plugin_Handled;
}

bool RandomBlackWhite(int actor)
{
    int players[MAXPLAYERS];
    int available = CollectPlayers(players, true);
    int count = SelectionCount(g_BlackWhiteCount.IntValue, available);
    for (int i = 0; i < count; i++) SetDrawBlackWhite(PickPlayer(players, i, available));
    Notice(Ev_BlackWhite, actor, "", "", count);
    return true;
}

bool SpawnSpecial(int client, bool tank)
{
    if (g_SpawnJobs.Length >= 32)
    {
        Notice(Ev_SpawnFail, client, "特殊感染者生成队列已满");
        return false;
    }
    float origin[3]; GetClientAbsOrigin(client, origin);
    int job[5];
    job[0] = tank;
    job[4] = GetClientUserId(client);
    for (int axis = 0; axis < 3; axis++) job[axis+1] = view_as<int>(origin[axis]);
    g_SpawnJobs.PushArray(job);
    if (g_SpawnTimer == null)
        g_SpawnTimer = CreateTimer(g_SpawnInterval.FloatValue, SpawnNextPrize, _, TIMER_FLAG_NO_MAPCHANGE);
    return true;
}

public Action SpawnNextPrize(Handle timer)
{
    g_SpawnTimer = null;
    if (!g_Enable.BoolValue || g_ChapterClosing || g_SpawnJobs.Length == 0) return Plugin_Stop;
    int job[5];
    g_SpawnJobs.GetArray(0, job);
    g_SpawnJobs.Erase(0);
    float origin[3];
    for (int axis = 0; axis < 3; axis++) origin[axis] = view_as<float>(job[axis+1]);
    int spawned = job[0] ? L4D2_SpawnTank(origin, NULL_VECTOR) : L4D2_SpawnWitch(origin, NULL_VECTOR);
    if (spawned <= 0) Notice(Ev_SpawnFail, GetClientOfUserId(job[4]), job[0] ? "Tank 位置或实体数量受限" : "Witch 位置或实体数量受限");
    if (g_SpawnJobs.Length > 0)
        g_SpawnTimer = CreateTimer(g_SpawnInterval.FloatValue, SpawnNextPrize, _, TIMER_FLAG_NO_MAPCHANGE);
    return Plugin_Stop;
}

void ResetSpawnQueue()
{
    delete g_SpawnTimer;
    g_SpawnJobs.Clear();
}

public void EventDrawTeamChange(Event event, const char[] name, bool dontBroadcast)
{
    RequestFrame(ClearEffectsAfterTeamChange, event.GetInt("userid"));
}

public void ClearEffectsAfterTeamChange(int userid)
{
    int client = GetClientOfUserId(userid);
    if (client > 0 && IsClientInGame(client) && GetClientTeam(client) != 2) ClearClientEffects(client);
}

// ===== Checkpoint doors =====

// Ported from saferoomdoor: checkpoint door_open + door_close, survivor filter,
// independent direction counters, strict > threshold. No death/kick/ban or hidden movement throttle.
public void EventDoor(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("checkpoint")) return;
    int entity = event.GetInt("entityid", -1);
    int reference = PropIndex(entity) && IsValidEntity(entity) ? EntIndexToEntRef(entity) : -1;
    if (reference == -1 || !PropIndex(entity) || g_DoorHookRef[entity] != reference) reference = -1;
    QueueDoorSignal(event.GetInt("userid"), StrEqual(name, "door_open"), reference);
}
// Left 4 DHooks supplies the door state API. Engine events and map outputs supplement Use state changes.
void HookCheckpointDoor(int entity)
{
    if (!PropIndex(entity) || !IsValidEntity(entity)) return;
    char classname[64]; GetEntityClassname(entity, classname, sizeof(classname));
    if (!StrEqual(classname, "prop_door_rotating_checkpoint")) return;
    int reference = EntIndexToEntRef(entity);
    if (g_DoorHookRef[entity] == reference) return;
    g_DoorHookRef[entity] = reference; g_DoorUser[entity] = 0;
    SDKHook(entity, SDKHook_Use, TrackDoorUse);
    SDKHook(entity, SDKHook_UsePost, TrackDoorStateAfterUse);
    // Class outputs are registered once; the per-door Use hook tracks attribution.
}
int ReadCheckpointDoorState(int entity)
{
    if (!PropIndex(entity) || !IsValidEntity(entity) || !HasEntProp(entity, Prop_Data, "m_eDoorState"))
        return -1;
    return L4D_GetDoorState(entity);
}

public Action TrackDoorUse(int entity, int activator, int caller, UseType type, float value)
{
    g_DoorUser[entity] = Human(activator) ? GetClientUserId(activator) : 0;
    g_DoorUseTick[entity] = GetGameTickCount();
    g_DoorInitialState[entity] = ReadCheckpointDoorState(entity);
    return Plugin_Continue; // never block or change another plugin's door policy
}
public void TrackDoorStateAfterUse(int entity, int activator, int caller, UseType type, float value)
{
    if (!Human(activator) || !PropIndex(entity) || g_DoorUseTick[entity] != GetGameTickCount()) return;
    int before = g_DoorInitialState[entity];
    int after = ReadCheckpointDoorState(entity);
    int direction = CheckpointDoorDirection(before, after);
    if (direction != 0)
        QueueDoorSignal(GetClientUserId(activator), direction > 0, EntIndexToEntRef(entity));
}

int CheckpointDoorDirection(int before, int after)
{
    // A door completing the same motion is not a new player action.
    bool wasOpening = before == DOOR_STATE_OPENING_IN_PROGRESS || before == DOOR_STATE_OPENED;
    bool wasClosing = before == DOOR_STATE_CLOSING_IN_PROGRESS || before == DOOR_STATE_CLOSED;
    if (wasClosing && (after == DOOR_STATE_OPENING_IN_PROGRESS || after == DOOR_STATE_OPENED)) return 1;
    if (wasOpening && (after == DOOR_STATE_CLOSING_IN_PROGRESS || after == DOOR_STATE_CLOSED)) return -1;
    return 0;
}

public void DoorMovement(const char[] output, int caller, int activator, float delay)
{
    if (!PropIndex(caller) || !IsValidEntity(caller) || g_DoorHookRef[caller] != EntIndexToEntRef(caller)) return;
    int userid = Human(activator) ? GetClientUserId(activator) : 0;
    if (userid == 0 && GetGameTickCount() - g_DoorUseTick[caller] <= 1)
        userid = g_DoorUser[caller];
    g_DoorUser[caller] = 0; // do not attribute later automatic movement to a stale user
    if (userid > 0) QueueDoorSignal(userid, StrEqual(output, "OnOpen"), EntIndexToEntRef(caller));
}
void QueueDoorSignal(int userid, bool opening, int reference)
{
    if (userid <= 0 || !g_ConfigReady || g_ChapterClosing || !g_Enable.BoolValue || !g_DoorEnable.BoolValue) return;
    int signal[4]; signal[0] = userid; signal[1] = opening; signal[2] = GetGameTickCount(); signal[3] = reference;
    g_DoorSignals.PushArray(signal);
    if (!g_DoorDispatchPending) { g_DoorDispatchPending = true; RequestFrame(DispatchDoorSignals); }
}
public void DispatchDoorSignals(any unused)
{
    g_DoorDispatchPending = false;
    // Snapshot first: synchronous prize effects can produce further signals for the next frame.
    ArrayList batch = g_DoorSignals.Clone(); g_DoorSignals.Clear();
    StringMap outputs = new StringMap(), seen = new StringMap();
    int signal[4], ignored; char key[128];
    for (int i = 0; i < batch.Length; i++)
    {
        batch.GetArray(i, signal);
        if (signal[3] == -1) continue;
        Format(key, sizeof(key), "%d:%d:%d", signal[0], signal[1], signal[2]); outputs.SetValue(key, 1);
    }
    for (int i = 0; i < batch.Length; i++)
    {
        batch.GetArray(i, signal);
        Format(key, sizeof(key), "%d:%d:%d", signal[0], signal[1], signal[2]);
        if (signal[3] == -1 && outputs.GetValue(key, ignored)) continue;
        Format(key, sizeof(key), "%d:%d:%d:%d", signal[0], signal[1], signal[2], signal[3]);
        if (seen.GetValue(key, ignored)) continue;
        seen.SetValue(key, 1);
        ProcessDoorMovement(signal[0], view_as<bool>(signal[1]));
    }
    delete outputs; delete seen; delete batch;
}
void ProcessDoorMovement(int userid, bool opening)
{
    int client = GetClientOfUserId(userid);
    char name[16]; strcopy(name, sizeof(name), opening ? "door_open" : "door_close");
    if (!Human(client)) return;
    if (g_Debug.BoolValue) LogMessage("[Door] client=%N event=%s checkpoint=%d team=%d ready=%d closing=%d priority=%d", client, name, true, GetClientTeam(client), g_ConfigReady, g_ChapterClosing, Priority(client));
    if (!g_Enable.BoolValue || !g_DoorEnable.BoolValue || !g_ConfigReady || g_ChapterClosing) return;
    if (GetClientTeam(client) != 2 || !Priority(client)) return;
    char id[64], key[80]; if (!Auth(client, id, sizeof(id))) return;
    
    Format(key, sizeof(key), "%s:%s", id, opening ? "open" : "close");
    int count; g_Doors.GetValue(key, count);
    int shown;
    if (!g_DoorHintShown.GetValue(id, shown))
    {
        g_DoorHintShown.SetValue(id, 1);
        if (g_DoorProgress.BoolValue) Notice(Ev_DoorHint, client, "", "", g_DoorLimit.IntValue);
    }
    if (count <= g_DoorLimit.IntValue) count++;
    if (count > g_DoorLimit.IntValue)
    {
        if (!Cooling(client, g_DoorCooldown, g_LastDoor[client], "玩门抽奖", false))
        {
            // Commit/reset before applying effects, which may synchronously trigger other game events.
            g_Doors.SetValue(key, 0);
            if (PriorityDraw(client, opening ? "开安全门超过次数" : "关安全门超过次数")) { count = 0; g_LastDoor[client] = GetGameTime(); }
            else if (g_Debug.BoolValue) LogMessage("[Door] prize not drawn; retaining count for %N", client);
        }
    }
    g_Doors.SetValue(key, count);

}

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2) SetFailState("Only Left 4 Dead 2 is supported.");
    if (!MigrateDrawSettings("cfg/sourcemod/draw_settings.cfg"))
        SetFailState("Cannot read or migrate draw_settings.cfg");
    LoadInitialValues();
    g_DisabledUntil = new StringMap();
    g_DisableSelf = CV("draw_disable_self_seconds", "两池禁用本人抽奖持续秒数，0持续至回合结束", 0.0, 3600.0);
    g_DisableAll = CV("draw_disable_all_seconds", "两池全员禁用抽奖持续秒数，0持续至回合结束", 0.0, 3600.0);
    g_DisableMode = CV("draw_disable_mode", "全员禁抽遇到个人禁抽时，1叠加，2取长覆盖，3替换", 1.0, 3.0);
    g_DisableAdmin = CV("draw_disable_admin", "管理员面板直选是否受禁抽限制，0不受，1受限", 0.0, 1.0);
    g_DisableBoss[BOSS_TANK] = CV("draw_disable_tank", "Tank 击杀奖励抽奖是否受禁抽限制，0不受，1受限", 0.0, 1.0);
    g_DisableBoss[BOSS_WITCH] = CV("draw_disable_witch", "Witch 击杀奖励抽奖是否受禁抽限制，0不受，1受限", 0.0, 1.0);
    g_PriorityIDs = new ArrayList(ByteCountToCells(64));
    g_DoorHintShown = new StringMap(); g_DoorSignals = new ArrayList(4);
    g_Credits = new StringMap(); g_Claimed = new StringMap(); g_Doors = new StringMap();
    RegisterEffectSettings();
    RegisterRoundSettings();
    g_Enable = CV("draw_enable", "总开关 0=关闭 1=开启", 0.0, 1.0);
    g_Enable.AddChangeHook(EnableChanged);
    g_DoorEnable = CV("draw_door_enable", "优先玩家开关安全门触发开关", 0.0, 1.0);
    g_ExplosionEnable = CV("draw_explosion_enable", "优先玩家引燃/引爆触发开关", 0.0, 1.0);
    g_DoorLimit = CV("draw_door_trigger_threshold", "开门与关门分别累计，分别超过此次数抽奖，仅清对应计数", 0.0);
    g_GrantPriority = CV("draw_normal_credits_per_priority_draw", "每次优先抽奖给每位在线真人增加普通次数");
    g_GrantChapter = CV("draw_normal_chapter_credits", "每章节每位真人初始普通次数，中途首次加入补领一次");
    g_NormalFreeze = CV("draw_normal_freeze_duration_seconds", "普通个人冰冻秒数", 0.1, 3600.0);
    g_PriorityFreeze = CV("draw_priority_freeze_bomb_duration_seconds", "优先冰冻炸弹造成的冰冻秒数", 0.1, 3600.0);
    g_FreezeCountdown = CV("draw_priority_freeze_bomb_countdown_seconds", "优先冰冻炸弹引爆倒计时秒数", 1.0, 3600.0);
    g_FreezeRadius = CV("draw_priority_freeze_bomb_radius", "冰冻炸弹半径", 1.0, 10000.0);
    g_BombCountdown = CV("draw_priority_time_bomb_countdown_seconds", "定时炸弹倒计时秒数", 1.0, 3600.0);
    g_BombRadius = CV("draw_priority_time_bomb_radius", "定时炸弹半径", 1.0, 10000.0);
    g_BombDamage = CV("draw_priority_time_bomb_center_damage_percent", "定时炸弹中心伤害，占最大实血百分比，可超过100");
    g_DrugSeconds = CV("draw_priority_drug_duration_seconds", "个人中毒持续秒数", 0.1, 3600.0);
    g_MoonGravity = CV("draw_gravity_low_multiplier", "个人低重力倍率", 0.01, 8.0);
    g_MoonSeconds = CV("draw_gravity_low_duration_seconds", "个人低重力秒数", 0.1, 3600.0);
    g_HeavyGravity = CV("draw_gravity_high_multiplier", "个人高重力倍率，死亡或回合结束解除", 0.01, 8.0);
    g_HealMin = CV("draw_priority_heal_min_hp", "加血最小值");
    g_HealMax = CV("draw_priority_heal_max_hp", "加血最大值");
    g_HurtMin = CV("draw_priority_hurt_min_hp", "扣血最小值");
    g_HurtMax = CV("draw_priority_hurt_max_hp", "扣血最大值");
    g_ExplosionCooldown = CV("draw_explosion_cooldown_seconds", "同一玩家同一物品类型触发间隔秒数，0=关闭", 0.0, 3600.0);
    g_DoorCooldown = CV("draw_door_cooldown_seconds", "每人玩门抽奖冷却秒数，0无冷却，支持小数", 0.0, 3600.0);
    g_NormalCooldown = CV("draw_normal_cooldown_seconds", "每人普通抽奖冷却秒数，0无冷却，支持小数", 0.0, 3600.0);
    g_TestCooldown = CV("draw_test_cooldown_seconds", "每人drawpro/drawnrm测试冷却秒数（分别计时），0无冷却，支持小数", 0.0, 3600.0);
    g_Debug = CV("draw_debug_enable", "触发诊断输出服务器日志，0关闭1开启", 0.0, 1.0);
    g_DoorProgress = CV("draw_door_progress_hint_enable", "每人每章节仅首次有效开关门提示一次；0关闭提示", 0.0, 1.0);
    g_JerkDelay = CV("draw_jerk_countdown_seconds", "打胶倒计时秒数，两奖池共用，支持小数", 0.1, 3600.0);
    g_JerkDamage = CV("draw_jerk_self_damage_hp", "打胶自身扣血，先实血后按倍率扣虚血；0不扣");
    g_JerkRadius = CV("draw_jerk_infected_damage_radius", "打胶伤害半径，游戏距离单位", 0.0, 10000.0);
    g_JerkKill = CV("draw_jerk_infected_damage_enable", "是否对范围内感染者结算打胶伤害，0否1是", 0.0, 1.0);
    g_JerkBile = CV("draw_jerk_bile_survivors_enable", "打胶胆汁作用于生还者", 0.0, 1.0);
    g_JerkCooldown = CV("draw_jerk_test_cooldown_seconds", "游客jerk off测试冷却秒数，0无冷却，支持小数", 0.0, 3600.0);
    g_AllTempHealth = CV("draw_priority_all_temp_health_total_hp", "全员指定虚血总量，保留1实血，其余为虚血；存活站立生还者含BOT", 1.0, 10000.0);
    g_AllNormalCredits = CV("draw_priority_bonus_normal_credits", "全员普通次数奖项额外赠送次数，与每次优先固定赠送叠加");
    char key[128], desc[160];
    for (int boss = 0; boss < sizeof(g_BossKeys); boss++)
    {
        Format(key, sizeof(key), "draw_%s_kill_pool", g_BossKeys[boss]);
        g_BossPool[boss] = CV(key, "击杀奖池：0关闭，1普通，2优先", 0.0, 2.0);
        Format(key, sizeof(key), "draw_%s_kill_weapon_mode", g_BossKeys[boss]);
        g_BossWeapon[boss] = CV(key, "最后一击：1枪杀，2近战，3两者", 1.0, 3.0);
        Format(key, sizeof(key), "draw_%s_kill_recipients", g_BossKeys[boss]);
        g_BossTarget[boss] = CV(key, "发奖人数：-3击杀者，-2全体，-1随机人数，0关闭，正数为随机人数上限", -3.0, float(MAXPLAYERS));
    }
    for (int i = 0; i < P_COUNT; i++)
    {
        Format(key, sizeof(key), "draw_priority_weight_%s", g_PKeys[i]);
        Format(desc, sizeof(desc), "优先奖池：%s，整数权重，0=不参与", g_PNames[i]);
        g_PWeight[i] = CV(key, desc);
    }
    for (int i = 0; i < N_COUNT; i++)
    {
        Format(key, sizeof(key), "draw_normal_weight_%s", g_NKeys[i]);
        Format(desc, sizeof(desc), "普通奖池：%s，整数权重，0=不参与", g_NNames[i]);
        g_NWeight[i] = CV(key, desc);
    }
    for (int i = 0; i < 8; i++)
    {
        Format(key, sizeof(key), "draw_explosion_%s_enable", g_ExplosionKeys[i]);
        Format(desc, sizeof(desc), "%s提示与优先抽奖开关", g_ExplosionNames[i]);
        g_ExplosionType[i] = CV(key, desc, 0.0, 1.0);
    }
    RegisterNoticeSettings();
    delete g_InitialValues;
    RegServerCmd("draw_priority_clear", CmdPriorityClear, "清空优先名单，仅服务器控制台");
    RegServerCmd("draw_priority_add", CmdPriorityAdd, "添加一个固定格式Steam2 ID，仅服务器控制台");
    RegConsoleCmd("sm_draw", CmdDraw, "直接消费一次普通机会");
    RegConsoleCmd("sm_ldw", CmdDrawMenu, "打开可连续操作的普通抽奖菜单");
    RegAdminCmd("sm_drawadm", CmdDrawAdmin, ADMFLAG_GENERIC, "打开抽奖管理菜单");
    RegAdminCmd("sm_proaddrnd", CmdProAddRandom, ADMFLAG_GENERIC, "重抽本局临时优先名单");
    RegAdminCmd("sm_proadd", CmdProAdd, ADMFLAG_GENERIC, "sm_proadd <Steam2 ID>：添加本次运行的优先名单");
    RegAdminCmd("sm_drawnrm", CmdDrawNormalTest, ADMFLAG_GENERIC, "管理员免费测试普通抽奖");
    RegAdminCmd("sm_drawpro", CmdDrawPro, ADMFLAG_GENERIC, "管理员测试优先抽奖，实际发奖并赠送次数");
    RegConsoleCmd("sm_lock", CmdLock, "切换自己的贞操锁佩戴状态");
    RegConsoleCmd("sm_jerk", CmdJerk, "游客测试：聊天输入 !jerk off，启动打胶倒计时");
    HookEvent("door_open", EventDoor, EventHookMode_Pre);
    HookEvent("door_close", EventDoor, EventHookMode_Pre);
    HookEntityOutput("prop_door_rotating_checkpoint", "OnOpen", DoorMovement);
    HookEntityOutput("prop_door_rotating_checkpoint", "OnClose", DoorMovement);
    HookEvent("break_prop", EventBreakProp);
    HookEvent("round_start", EventRoundStart);
    HookEvent("mission_lost", EventRoundEnd); HookEvent("round_end", EventRoundEnd);
    HookEvent("map_transition", EventTransition); HookEvent("finale_win", EventTransition);
    HookEvent("player_death", EventDeath);
    HookEvent("player_incapacitated", EventTankDefeated, EventHookMode_Pre);
    HookEvent("player_death", EventTankDefeated, EventHookMode_Pre);
    HookEvent("tank_spawn", EventTankSpawn);
    HookEvent("witch_killed", EventWitchDeath);
    for (int client = 1; client <= MaxClients; client++)
        if (IsClientInGame(client)) OnClientPutInServer(client);
    HookEvent("player_team", EventDrawTeamChange);
    HookEvent("player_bot_replace", EventCountdownReplace);
    HookEvent("bot_player_replace", EventCountdownReplace);
    HookEvent("player_left_start_area", EventRoundPriorityStart);
    HookEvent("player_left_safe_area", EventRoundPriorityStart);
    HookEventEx("survival_round_start", EventRoundPriorityStart);
    // An interrupted file swap must not be mistaken for a fresh installation.
    if (!FileExists(MEMBER_CFG) && FileExists(MEMBER_BACKUP) && !RenameFile(MEMBER_CFG, MEMBER_BACKUP))
    {
        SetFailState("Restore the priority member list from %s", MEMBER_BACKUP);
        return;
    }
    EnsureMemberConfig();
    for (int i = 0; i < sizeof(g_NumericConfigs); i++)
        AutoExecConfig(false, g_NumericConfigs[i]);
    AutoExecConfig(false, "draw_priority_memberlist");
}

bool Human(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client);
}
bool AliveSurvivor(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}
bool CanDraw(int client)
{
    return AliveSurvivor(client) && !GetEntProp(client, Prop_Send, "m_isHangingFromLedge");
}
bool Standing(int client)
{
    return CanDraw(client) && !GetEntProp(client, Prop_Send, "m_isIncapacitated");
}
bool Auth(int client, char[] id, int size)
{
    return Human(client) && GetClientAuthId(client, AuthId_Steam2, id, size);
}
bool Priority(int client)
{
    char id[64];
    if (!Auth(client, id, sizeof(id))) return false;
    return g_RoundPriority.FindString(id) != -1 || g_PriorityIDs.FindString(id) != -1;
}
public Action CmdPriorityClear(int args)
{
    g_PriorityIDs.Clear();
    return Plugin_Handled;
}
public Action CmdPriorityAdd(int args)
{
    if (args != 1) { PrintToServer("Usage: draw_priority_add STEAM_x:x:xxx"); return Plugin_Handled; }
    char id[64]; GetCmdArg(1, id, sizeof(id)); AddPriorityMember(id);
    return Plugin_Handled;
}
int Balance(const char[] id)
{
    int value; g_Credits.GetValue(id, value); return value;
}
void AddCredit(const char[] id, int amount)
{
    int old = Balance(id);
    // Saturation prevents integer overflow without imposing a gameplay cap.
    g_Credits.SetValue(id, amount > 2147483647 - old ? 2147483647 : old + amount);
}
void ClaimChapter(int client)
{
    if (!g_ConfigReady || g_ChapterClosing || !g_Enable.BoolValue) return;
    char id[64]; if (!Auth(client, id, sizeof(id))) return;
    int claimed;
    if (g_Claimed.GetValue(id, claimed)) return;
    g_Claimed.SetValue(id, 1);
    AddCredit(id, g_GrantChapter.IntValue);
    char credits[16];
    IntToString(Balance(id), credits, sizeof(credits));
    Notice(Ev_Chapter, client, credits, "", g_GrantChapter.IntValue);
}
public void OnClientPostAdminCheck(int client)
{
    ClaimChapter(client);
    ScheduleRoundPriority();
}
public void OnConfigsExecuted()
{
    g_ConfigReady = true;
    if (!g_LocksPicked) g_SyncLocks = g_LockCount.IntValue == -3;
    int priorityTotal, normalTotal;
    for (int i = 0; i < P_COUNT; i++) priorityTotal += g_PWeight[i].IntValue;
    for (int i = 0; i < N_COUNT; i++) normalTotal += g_NWeight[i].IntValue;
    PrintToServer("[立牌的惊喜] CFG loaded: enable=%d, chapter=%d, grant=%d, priority total=%d, normal total=%d, IDs=%d",
        g_Enable.IntValue, g_GrantChapter.IntValue, g_GrantPriority.IntValue, priorityTotal, normalTotal, g_PriorityIDs.Length);
    for (int i = 1; i <= MaxClients; i++) ClaimChapter(i);
    ScanProps();
    ScheduleRoundPriority();
}
public void OnMapStart()
{
    PrecacheModel("models/infected/hulk.mdl", true);
    PrecacheModel("models/infected/witch.mdl", true);
    ResetEffects();
    ResetRoundPriority();
    g_Credits.Clear(); g_Claimed.Clear(); g_Doors.Clear(); g_DoorHintShown.Clear(); g_DoorSignals.Clear();
    g_ConfigReady = false; g_ChapterClosing = false;
    for (int e = 0; e < ENTITY_LIMIT; e++) { g_EntityType[e] = 0; g_LastAttacker[e] = 0; g_EntityConsumed[e] = false; }
    for (int i = 1; i <= MaxClients; i++)
    {
        g_TankTerminalUser[i] = 0;
        ForgetBossHit(i);
        g_LastNormalTest[i] = g_LastJerk[i] = g_LastDoor[i] = g_LastNormal[i] = g_LastTest[i] = -99999.0;
    }
    for (int i = 1; i <= MaxClients; i++)
        for (int t = 0; t < 8; t++) g_LastExplosion[i][t] = -99999.0;
}
public void OnMapEnd()
{
    ClearDrawNotices();
    ResetEffects();
    ResetRoundPriority();
    g_ConfigReady = false;
}

public void OnPluginEnd()
{
    ClearDrawNotices();
    if (g_SpawnJobs != null) ResetEffects();
}
public void OnClientDisconnect(int client)
{
    g_Current[client].mask = 0;
    delete g_Waiting[client];
    ClearClientEffects(client);
    g_LastNormalTest[client] = g_LastJerk[client] = g_LastDoor[client] = g_LastNormal[client] = g_LastTest[client] = -99999.0;
    for (int t = 0; t < 8; t++) g_LastExplosion[client][t] = -99999.0;
    // SteamID balances and claim flags intentionally survive disconnects.
}
public void EventRoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ClearDrawNotices();
    ResetEffects();
    ResetRoundPriority();
    g_ChapterClosing = false;
    ScheduleRoundPriority();
    for (int i = 1; i <= MaxClients; i++) ClaimChapter(i);
    ScanProps();
}
public void EventRoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    g_ChapterClosing = true;
    ClearDrawNotices();
    delete g_RoundPriorityTimer;
    g_DoorSignals.Clear();
    ResetEffects();
}
public void EventTransition(Event event, const char[] name, bool dontBroadcast)
{
    g_ChapterClosing = true;
    ClearDrawNotices();
    ResetEffects();
    g_Credits.Clear(); g_Claimed.Clear(); g_Doors.Clear(); g_DoorHintShown.Clear(); g_DoorSignals.Clear();
}
public void EventDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0) ClearClientEffects(client);
}
public void EnableChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    if (!convar.BoolValue) { ResetEffects(); ClearDrawNotices(); }
    else
    {
        for (int i = 1; i <= MaxClients; i++) ClaimChapter(i);
        ScheduleRoundPriority();
    }
}

public Action CmdDraw(int client, int args)
{
    DrawUsingCredit(client);
    return Plugin_Handled;
}

public Action CmdDrawMenu(int client, int args)
{
    DisplayDrawMenu(client);
    return Plugin_Handled;
}

void DisplayDrawMenu(int client)
{
    if (!Human(client) || IsClientInKickQueue(client)) return;
    ClaimChapter(client);
    char id[64];
    if (!Auth(client, id, sizeof(id))) return;
    Menu menu = new Menu(DrawMenu);
    char estimate[128];
    float left = EffectiveBlockRemaining(id);
    if (left < 0.0) strcopy(estimate, sizeof(estimate), "\n预计解除禁抽：本回合结束");
    else if (left > 0.0)
    {
        int seconds = RoundToCeil(left);
        char time[16];
        FormatTime(time, sizeof(time), "%H:%M:%S", GetTime() + seconds);
        Format(estimate, sizeof(estimate), "\n预计解除禁抽：%s（约 %d 秒后）", time, seconds);
    }
    if (LocksEnabled())
        menu.SetTitle("立牌的惊喜 · 普通抽奖\n剩余次数：%d  贞操锁：%s%s", Balance(id), WearsLock(client) ? "已佩戴" : "未佩戴", estimate);
    else menu.SetTitle("立牌的惊喜 · 普通抽奖\n剩余次数：%d%s", Balance(id), estimate);
    menu.AddItem("draw", left != 0.0 ? "普通抽奖 · 禁抽中（查看剩余时间）" : "普通抽奖 · 抽一次");
    if (LocksEnabled()) menu.AddItem("lock", WearsLock(client) ? "贞操锁 · 摘下" : "贞操锁 · 戴上");
    else menu.AddItem("lock", "贞操锁 · 模块已关闭", ITEMDRAW_DISABLED);
    menu.AddItem("admin", "管理员面板");
    menu.Display(client, MENU_TIME_FOREVER);
}

public int DrawMenu(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Select)
    {
        char choice[12];
        menu.GetItem(selection, choice, sizeof(choice));
        if (StrEqual(choice, "admin"))
        {
            DisplayDrawAdmin(client);
            return 0; // 无权限时直接退出，不再显示抽奖菜单。
        }
        if (StrEqual(choice, "lock")) CmdLock(client, 0);
        else if (StrEqual(choice, "draw")) DrawUsingCredit(client);
        DisplayDrawMenu(client);
    }
    return 0;
}

// 禁抽剩余时间：0 未禁抽，-1 至回合结束。个人记录以 Steam2 ID 保存。
// 模式 1 下个人时钟停在全员禁抽开始时，解除后继续走，离线玩家同样生效。
float PersonalBlockClock()
{
    float now = GetGameTime();
    if (g_PersonalResumeAt < 0.0 || now <= g_PersonalResumeAt) return g_PersonalClockBase;
    return g_PersonalClockBase + (now - g_PersonalResumeAt);
}

void SetGlobalBlockUntil(float until)
{
    // 先结算旧时钟。提前解除或重设全员禁抽时，个人只保留真正剩余的秒数。
    g_PersonalClockBase = PersonalBlockClock();
    int mode = g_DisableMode.IntValue;
    g_PersonalResumeAt = (until != 0.0 && mode == 1) ? until : GetGameTime();
    if (until != 0.0 && mode == 3) g_DisabledUntil.Clear();
    g_AllDisabledUntil = until;
}

float GlobalBlockRemaining()
{
    if (g_AllDisabledUntil < 0.0) return -1.0;
    float left = g_AllDisabledUntil - GetGameTime();
    return left > 0.0 ? left : 0.0;
}

float PersonalBlockRemaining(const char[] id)
{
    float until;
    if (!g_DisabledUntil.GetValue(id, until)) return 0.0;
    if (until < 0.0) return -1.0;
    float left = until - PersonalBlockClock();
    return left > 0.0 ? left : 0.0;
}

void SetPersonalBlock(const char[] id, float seconds)
{
    if (seconds == 0.0) g_DisabledUntil.Remove(id);
    else g_DisabledUntil.SetValue(id, seconds < 0.0 ? -1.0 : PersonalBlockClock() + seconds);
}

float EffectiveBlockRemaining(const char[] id)
{
    float personal = PersonalBlockRemaining(id);
    float everyone = GlobalBlockRemaining();
    if (personal < 0.0 || everyone < 0.0) return -1.0;
    if (g_PersonalResumeAt > GetGameTime()) return personal + everyone;
    return personal > everyone ? personal : everyone;
}

void FormatBlockTime(float left, char[] text, int size)
{
    if (left < 0.0) strcopy(text, size, "至回合结束");
    else if (left == 0.0) strcopy(text, size, "无");
    else Format(text, size, "%d 秒", RoundToCeil(left));
}

bool DrawBlocked(int client, bool notify = false)
{
    char id[64];
    float left = Auth(client, id, sizeof(id)) ? EffectiveBlockRemaining(id) : GlobalBlockRemaining();
    if (left == 0.0) return false;
    if (notify)
    {
        if (left < 0.0) NoticePrivate(client, "本回合已禁用抽奖，次数保留。");
        else NoticePrivate(client, "抽奖已禁用，剩余 %d 秒，次数保留。", RoundToCeil(left));
    }
    return true;
}

bool DisableDraw(int client, bool everyone)
{
    float seconds = everyone ? g_DisableAll.FloatValue : g_DisableSelf.FloatValue;
    if (everyone) SetGlobalBlockUntil(seconds > 0.0 ? GetGameTime() + seconds : -1.0);
    else
    {
        char id[64];
        if (!Auth(client, id, sizeof(id))) return false;
        SetPersonalBlock(id, seconds > 0.0 ? seconds : -1.0);
    }
    char duration[48];
    if (seconds > 0.0) Format(duration, sizeof(duration), "%.1f 秒", seconds);
    else strcopy(duration, sizeof(duration), "至本回合结束");
    Notice(everyone ? Ev_DisableAll : Ev_DisableSelf, client, duration);
    return true;
}

void DrawUsingCredit(int client)
{
    if (Human(client)) ClaimChapter(client);
    if (!Human(client)) return;
    if (!g_Enable.BoolValue || !g_ConfigReady || g_ChapterClosing) { NoticePrivate(client, "当前不可抽奖。"); return; }
    if (!CanDraw(client)) { NoticePrivate(client, "次数保留，请在存活且未挂边的生还者状态抽取。"); return; }
    char id[64]; if (!Auth(client, id, sizeof(id))) return;
    if (DrawBlocked(client, true)) return;
    int count = Balance(id);
    if (count <= 0) { Notice(Ev_NoCredit, client); return; }
    if (Cooling(client, g_NormalCooldown, g_LastNormal[client], "普通抽奖", true)) return;
    int prize = Roll(false);
    if (prize < 0) { NoticePrivate(client, "普通奖池权重全部为0，未扣次数。"); return; }
    g_Credits.SetValue(id, count - 1);
    bool success = ApplyNormal(client, prize);
    if (!success) { AddCredit(id, 1); Notice(Ev_Refund, client); }
    else { g_LastNormal[client] = GetGameTime(); Notice(Ev_Normal, client, g_NNames[prize]); }
}

int Roll(bool priority)
{
    int total, count = priority ? P_COUNT : N_COUNT;
    for (int i = 0; i < count; i++) total += priority ? g_PWeight[i].IntValue : g_NWeight[i].IntValue;
    if (total <= 0) return -1;
    int pick = GetRandomInt(1, total), cumulative;
    for (int i = 0; i < count; i++)
    {
        cumulative += priority ? g_PWeight[i].IntValue : g_NWeight[i].IntValue;
        if (pick <= cumulative) return i;
    }
    return -1;
}
public Action CmdDrawPro(int client, int args)
{
    if (!Human(client)) { NoticeReply(client, "请由游戏内真人玩家执行 !drawpro。"); return Plugin_Handled; }
    if (!g_ConfigReady || !g_Enable.BoolValue || g_ChapterClosing)
    {
        NoticeReply(client, "配置未就绪、插件关闭或章节已结束，无法测试。");
        return Plugin_Handled;
    }
    if (!CanDraw(client))
    {
        NoticeReply(client, "请在存活且未挂边的生还者状态测试优先奖池。");
        return Plugin_Handled;
    }
    if (DrawBlocked(client, true)) return Plugin_Handled;
    if (RollTotal(true) <= 0)
    {
        NoticeReply(client, "优先奖池总权重为0，未抽奖、未发赠送次数。");
        return Plugin_Handled;
    }
    if (Cooling(client, g_TestCooldown, g_LastTest[client], "测试抽奖", true)) return Plugin_Handled;
    if (PriorityDraw(client, "使用 !drawpro 测试", true)) g_LastTest[client] = GetGameTime();
    return Plugin_Handled;
}
int RollTotal(bool priority)
{
    int total, count = priority ? P_COUNT : N_COUNT;
    for (int i = 0; i < count; i++) total += priority ? g_PWeight[i].IntValue : g_NWeight[i].IntValue;
    return total;
}
bool PriorityDraw(int client, const char[] reason, bool test = false, bool ignoreBlock = false)
{
    if (!g_Enable.BoolValue || !g_ConfigReady || g_ChapterClosing || !Human(client) || (!test && !Priority(client))) return false;
    if (!ignoreBlock && DrawBlocked(client)) return false;
    int prize = Roll(true); if (prize < 0) return false;
    AwardPriorityPrize(client, prize, reason);
    return true;
}

void AwardPriorityPrize(int client, int prize, const char[] reason)
{
    // Grant before applying a lethal result; all currently connected humans get the grant.
    int amount = g_GrantPriority.IntValue;
    for (int i = 1; i <= MaxClients; i++)
    {
        ClaimChapter(i);
        char id[64]; if (!Auth(i, id, sizeof(id))) continue;
        AddCredit(id, amount);
    }
    Notice(Ev_Priority, client, g_PNames[prize], reason);
    bool applied = ApplyPriority(client, prize);
    if (applied && prize == 14) amount += g_AllNormalCredits.IntValue;
    if (amount > 0) Notice(Ev_PriorityGrant, client, "", "", amount);
    if (!applied) Notice(Ev_PriorityFail, client, g_PNames[prize]);
}

// Explosion recognition follows the supplied announcer's model/attacker attribution.
// It is self-contained: no parsing chat text and no dependency on another plugin's CVars.
bool PropIndex(int entity) { return entity > MaxClients && entity < ENTITY_LIMIT; }
public void OnEntityCreated(int entity, const char[] classname)
{
    if (!PropIndex(entity)) return;
    ForgetBossHit(entity);
    if (StrEqual(classname, "witch")) SDKHook(entity, SDKHook_SpawnPost, HookBossWitch);
    g_DoorHookRef[entity] = 0;
    g_DoorUser[entity] = 0;
    g_EntityType[entity] = 0; g_LastAttacker[entity] = 0; g_EntityConsumed[entity] = false;
    if (StrEqual(classname, "weapon_gascan") || StrContains(classname, "prop_") == 0 || StrEqual(classname, "physics_prop"))
        { SDKHook(entity, SDKHook_SpawnPost, PropSpawned); RequestFrame(InspectProp, EntIndexToEntRef(entity)); }
}
public void OnEntityDestroyed(int entity)
{
    // Snapshot remains readable by late break_prop; OnEntityCreated clears reused slots.
}
void ScanProps()
{
    for (int entity = MaxClients + 1; entity < GetMaxEntities() && entity < ENTITY_LIMIT; entity++)
        if (IsValidEntity(entity)) RequestFrame(InspectProp, EntIndexToEntRef(entity));
}
public void InspectProp(any reference)
{
    int entity = EntRefToEntIndex(reference);
    HookCheckpointDoor(entity);
    HookBossWitch(entity);
    if (!PropIndex(entity) || !IsValidEntity(entity) || g_EntityType[entity] != 0) return;
    char classname[64]; GetEntityClassname(entity, classname, sizeof(classname));
    if (!StrEqual(classname, "weapon_gascan") && StrContains(classname, "prop_") != 0 && !StrEqual(classname, "physics_prop")) return;
    // Also recognize plugin-created visible props; HammerID -1 is not a cooldown.
    int rgba[4]; GetEntityRenderColor(entity, rgba[0], rgba[1], rgba[2], rgba[3]);
    RenderMode mode = GetEntityRenderMode(entity);
    if (mode == RENDER_NONE || (mode == RENDER_TRANSCOLOR && rgba[3] == 0)) return;
    char model[PLATFORM_MAX_PATH]; GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));
    for (int type = 0; type < 8; type++)
    {
        if (!StrEqual(model, g_Models[type], false)) continue;
        g_EntityType[entity] = type + 1;
        SDKHook(entity, SDKHook_OnTakeDamage, PropDamage);
        if (StrEqual(classname, "weapon_gascan")) HookSingleEntityOutput(entity, "OnKilled", PropKilled, true);
        break;
    }
}
public Action PropDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
    if (Human(attacker)) g_LastAttacker[victim] = GetClientUserId(attacker);
    return Plugin_Continue;
}
public void PropKilled(const char[] output, int caller, int activator, float delay)
{
    if (!PropIndex(caller)) return;
    if (Human(activator)) g_LastAttacker[caller] = GetClientUserId(activator);
    ExplosionNotice(caller, GetClientOfUserId(g_LastAttacker[caller]));
}
public void EventBreakProp(Event event, const char[] name, bool dontBroadcast)
{
    int entity = event.GetInt("entindex"); if (!PropIndex(entity)) return;
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!Human(client)) client = GetClientOfUserId(g_LastAttacker[entity]);
    ExplosionNotice(entity, client);
}
void ExplosionNotice(int entity, int client)
{
    int type = g_EntityType[entity] - 1;
    if (type < 0 || g_EntityConsumed[entity] || !Human(client)) return;
    g_EntityConsumed[entity] = true; // one object, one event even when OnKilled + break_prop both fire
    if (g_Debug.BoolValue) LogMessage("[Explosion] client=%N entity=%d type=%d priority=%d", client, entity, type, Priority(client));
    if (!g_Enable.BoolValue || !g_ExplosionEnable.BoolValue || !g_ExplosionType[type].BoolValue || !g_ConfigReady || g_ChapterClosing) return;
    Notice(Ev_Explosion, client, g_ExplosionNames[type]);
    if (!Priority(client)) return;
    if (Cooling(client, g_ExplosionCooldown, g_LastExplosion[client][type], "物品抽奖", true)) return;
    if (PriorityDraw(client, g_ExplosionNames[type])) g_LastExplosion[client][type] = GetGameTime();
}

bool Cheat(int client, const char[] command, const char[] argument)
{
    int flags = GetCommandFlags(command); if (flags == INVALID_FCVAR_FLAGS) return false;
    SetCommandFlags(command, flags & ~FCVAR_CHEAT);
    FakeClientCommand(client, "%s %s", command, argument);
    SetCommandFlags(command, flags);
    return true;
}
int RandomRange(ConVar low, ConVar high)
{
    int a = low.IntValue, b = high.IntValue;
    return GetRandomInt(a < b ? a : b, a < b ? b : a);
}
bool ApplyPriority(int client, int prize)
{
    if (prize == 18 || prize == 19) return DisableDraw(client, prize == 19);
    if (prize == 17) return RandomBlackWhite(client);
    if (prize == 13)
    {
        for (int i = 1; i <= MaxClients; i++)
            if (Standing(i))
            {
                float total = g_AllTempHealth.FloatValue;
                if (total < 1.0) total = 1.0;
                SetEntityHealth(i, 1);
                SetEntPropFloat(i, Prop_Send, "m_healthBuffer", total - 1.0);
                SetEntPropFloat(i, Prop_Send, "m_healthBufferTime", GetGameTime());
                if (g_TempBlackWhite.BoolValue) SetDrawBlackWhite(i);
            }
        return true;
    }
    if (prize == 14)
    {
        for (int i = 1; i <= MaxClients; i++)
        {
            char id[64]; if (Auth(i, id, sizeof(id))) AddCredit(id, g_AllNormalCredits.IntValue);
        }
        return true;
    }
    if (prize == 15)
    {
        bool started;
        for (int i = 1; i <= MaxClients; i++)
            if (StartJerk(i)) started = true;
        return started;
    }
    if (prize == 16)
    {
        if (!Human(client) || IsClientInKickQueue(client)) return false;
        KickClient(client, "你抽中了踢出房间，可以重新加入。");
        return true;
    }
    if (prize == 12) return CanDraw(client) && StartJerk(client);
    if (prize != 0 && !CanDraw(client)) return false;
    switch (prize)
    {
        case 0: return true;
        case 1:
        {
            delete g_DrugTimer[client];
            g_DrugUntil[client] = GetGameTime() + g_DrugSeconds.FloatValue;
            g_DrugTimer[client] = CreateTimer(0.2, DrugTick, GetClientUserId(client), TIMER_REPEAT);
        }
        case 2: { ToggleBomb(client, true); }
        case 3: { ToggleBomb(client, false); }
        case 4: return SpawnSpecial(client, true);
        case 5: return SpawnSpecial(client, false);
        case 6: ApplyGravityPrize(client, true);
        case 7: ApplyGravityPrize(client, false);
        case 8: ForcePlayerSuicide(client);
        case 9:
        {
            int hp = GetClientHealth(client), maxhp = SurvivorHealthLimit(client);
            int value = hp + RandomRange(g_HealMin, g_HealMax);
            if (value > maxhp) value = maxhp;
            if (value < hp) value = hp;
            SetEntityHealth(client, value);
        }
        case 10:
        {
            int hp = GetClientHealth(client) - RandomRange(g_HurtMin, g_HurtMax);
            SetEntityHealth(client, hp < 1 ? 1 : hp);
        }
        case 11:
        {
            for (int slot = 0; slot < 5; slot++)
            {
                int weapon;
                while ((weapon = GetPlayerWeaponSlot(client, slot)) > MaxClients)
                {
                    if (!RemovePlayerItem(client, weapon)) break;
                    RemoveEntity(weapon);
                }
            }
        }
    }
    return true;
}
bool ApplyNormal(int client, int prize, bool ignoreBlock = false)
{
    if (prize == 40 || prize == 41) return DisableDraw(client, prize == 41);
    if (prize == 38) return RefillDrawAmmo(client);
    if (prize == 39)
    {
        L4D2_UseAdrenaline(client, g_AdrenalineSeconds.FloatValue, false, true);
        return true;
    }
    if (prize == 35) return PriorityDraw(client, "普通奖池获得优先抽奖", true, ignoreBlock);
    if (prize == 34) return StartJerk(client);
    if (prize >= 3 && prize <= 30) return Cheat(client, "give", g_NKeys[prize]);
    switch (prize)
    {
        case 0:
        {
            for (int i = 1; i <= MaxClients; i++)
                if (Standing(i)) SetEntityHealth(i, GetEntProp(i, Prop_Data, "m_iMaxHealth"));
        }
        case 1: ClearCommonInfected();
        case 2: ClearAllInfected();
        case 36: ApplyGravityPrize(client, true);
        case 37: ApplyGravityPrize(client, false);
        case 31: return SpawnSpecial(client, false);
        case 32: { Cheat(client, "z_spawn", "mob"); return Cheat(client, "z_spawn", "mob"); }
        case 33: Freeze(client, g_NormalFreeze.FloatValue);
    }
    return true;
}

void Freeze(int client, float seconds)
{
    if (!AliveSurvivor(client)) return;
    if (g_FreezeTimer[client] == null) g_OldMove[client] = GetEntityMoveType(client);
    delete g_FreezeTimer[client];
    SetEntityMoveType(client, MOVETYPE_NONE);
    g_FreezeTimer[client] = CreateTimer(seconds, Unfreeze, GetClientUserId(client));
}
public Action Unfreeze(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (client > 0)
    {
        g_FreezeTimer[client] = null;
        if (IsPlayerAlive(client) && GetEntityMoveType(client) == MOVETYPE_NONE) SetEntityMoveType(client, g_OldMove[client]);
    }
    return Plugin_Stop;
}
void SetGravityEffect(int client, float gravity, float seconds)
{
    if (!g_HasGravity[client]) { g_OldGravity[client] = GetEntityGravity(client); g_HasGravity[client] = true; }
    delete g_GravityTimer[client]; SetEntityGravity(client, gravity);
    if (seconds > 0.0) g_GravityTimer[client] = CreateTimer(seconds, GravityBack, GetClientUserId(client));
}
public Action GravityBack(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (client > 0)
    {
        g_GravityTimer[client] = null;
        if (g_HasGravity[client]) SetEntityGravity(client, g_OldGravity[client]);
        g_HasGravity[client] = false;
    }
    return Plugin_Stop;
}
void ResetRoll(int client)
{
    float angles[3]; GetClientEyeAngles(client, angles); angles[2] = 0.0;
    TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
}
public Action DrugTick(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (client <= 0) return Plugin_Stop;
    if (!AliveSurvivor(client) || GetGameTime() >= g_DrugUntil[client])
    {
        g_DrugTimer[client] = null; ResetRoll(client); return Plugin_Stop;
    }
    float angles[3]; GetClientEyeAngles(client, angles);
    angles[2] = Sine(GetGameTime() * 4.0) * 20.0;
    TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
    return Plugin_Continue;
}
void ClearClientEffects(int client)
{
    if (IsClientInGame(client))
    {
        if (g_FreezeTimer[client] != null && IsPlayerAlive(client) && GetEntityMoveType(client) == MOVETYPE_NONE)
            SetEntityMoveType(client, g_OldMove[client]);
        if (g_HasGravity[client]) SetEntityGravity(client, g_OldGravity[client]);
        if (g_DrugTimer[client] != null) ResetRoll(client);
    }
    ClearCountdowns(client);
    delete g_FreezeTimer[client]; delete g_GravityTimer[client]; delete g_DrugTimer[client];
    g_HasGravity[client] = false;
}
void ResetEffects()
{
    ResetSpawnQueue();
    for (int i = 1; i <= MaxClients; i++) ClearClientEffects(i);
}

void EnsureMemberConfig()
{
    if (FileExists(MEMBER_CFG)) return;
    File file = OpenFile(MEMBER_CFG, "w");
    if (file == null) SetFailState("Cannot create %s", MEMBER_CFG);
    file.WriteLine("// Steam2 priority members, one draw_priority_add command per line.");
    file.WriteLine("draw_priority_clear");
    delete file;
}

public void PropSpawned(int entity) { RequestFrame(InspectProp, EntIndexToEntRef(entity)); }

bool Cooling(int client, ConVar cvar, float last, const char[] label, bool notify)
{
    float seconds = cvar.FloatValue;
    if (seconds <= 0.0) return false;
    float remaining = seconds - (GetGameTime() - last);
    if (remaining <= 0.0) return false;
    if (notify)
    {
        char left[24];
        Format(left, sizeof(left), "%.2f", remaining);
        Notice(Ev_Cooldown, client, label, left);
    }
    if (g_Debug.BoolValue) LogMessage("[Cooldown] %N %s remaining=%.3f configured=%.3f", client, label, remaining, seconds);
    return true;
}

public Action CmdJerk(int client, int args)
{
    char argument[32]; GetCmdArgString(argument, sizeof(argument)); TrimString(argument);
    if (!StrEqual(argument, "off", false)) { NoticeReply(client, "用法：聊天 !jerk off，控制台 sm_jerk off。"); return Plugin_Handled; }
    if (!Human(client) || !CanDraw(client)) { NoticeReply(client, "仅游戏内存活且未挂边的真人生还者可测试。"); return Plugin_Handled; }
    if (!g_Enable.BoolValue || !g_ConfigReady || g_ChapterClosing) { NoticeReply(client, "插件未开启、配置未就绪或章节已结束。"); return Plugin_Handled; }
    if (Cooling(client, g_JerkCooldown, g_LastJerk[client], "打胶测试", true)) return Plugin_Handled;
    if (StartJerk(client)) g_LastJerk[client] = GetGameTime();
    return Plugin_Handled;
}
void AddPriorityMember(const char[] id)
{
    g_PriorityIDs.PushString(id);
}

public Action CmdProAdd(int client, int args)
{
    if (args != 1)
    {
        NoticeReply(client, "用法：sm_proadd <Steam2 ID>");
        return Plugin_Handled;
    }
    char id[64];
    GetCmdArg(1, id, sizeof(id));
    AddPriorityMember(id);
    NoticeReply(client, "已加入运行名单：%s。永久保留请写入名单 CFG。", id);
    return Plugin_Handled;
}

bool FreeNormalDraw(int client, const char[] reason, bool ignoreBlock = false)
{
    if (!Human(client) || !CanDraw(client) || IsClientInKickQueue(client)) return false;
    if (!ignoreBlock && DrawBlocked(client)) return false;
    int prize = Roll(false);
    if (prize < 0) return false;
    if (!ApplyNormal(client, prize, ignoreBlock))
    {
        NoticePrivate(client, "普通抽奖 · 奖项执行失败。");
        return false;
    }
    char source[96];
    Format(source, sizeof(source), "（%s）", reason);
    Notice(Ev_Normal, client, g_NNames[prize], source);
    return true;
}

public Action CmdDrawNormalTest(int client, int args)
{
    if (!Human(client) || !CanDraw(client) || !g_ConfigReady || !g_Enable.BoolValue || g_ChapterClosing)
    {
        NoticeReply(client, "当前无法测试，请由存活且未挂边的真人生还者在章节进行中使用。");
        return Plugin_Handled;
    }
    if (DrawBlocked(client, true)) return Plugin_Handled;
    if (RollTotal(false) <= 0)
    {
        NoticeReply(client, "普通奖池总权重为0。");
        return Plugin_Handled;
    }
    if (!Cooling(client, g_TestCooldown, g_LastNormalTest[client], "普通测试抽奖", true)
        && FreeNormalDraw(client, "使用 !drawnrm 测试"))
    {
        g_LastNormalTest[client] = GetGameTime();
    }
    return Plugin_Handled;
}

void ApplyGravityPrize(int client, bool low)
{
    SetGravityEffect(client, low ? g_MoonGravity.FloatValue : g_HeavyGravity.FloatValue,
        low ? g_MoonSeconds.FloatValue : 0.0);
}

void ClearCommonInfected()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "infected")) != -1) RemoveEntity(entity);
}

void ClearAllInfected()
{
    g_ClearingInfected = true;
    ClearCommonInfected();
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || GetClientTeam(client) != INFECTED_TEAM) continue;
        if (GetEntProp(client, Prop_Send, "m_zombieClass") == TANK_CLASS)
        {
            if (IsPlayerAlive(client)) ForcePlayerSuicide(client);
        }
        else if (IsFakeClient(client) && !IsClientInKickQueue(client))
        {
            KickClient(client, "抽奖清除特感BOT");
        }
    }
    int witch = -1;
    while ((witch = FindEntityByClassname(witch, "witch")) != -1)
    {
        int hp = GetEntProp(witch, Prop_Data, "m_iHealth");
        if (hp > 0) SDKHooks_TakeDamage(witch, 0, 0, float(hp) + 1.0, DMG_GENERIC);
    }
    g_ClearingInfected = false;
}

void ForgetBossHit(int entity)
{
    g_BossHitUser[entity] = 0;
    g_BossHitKind[entity] = 0;
    g_BossHitTick[entity] = -1;
}

public void OnClientPutInServer(int client)
{
    g_TankTerminalUser[client] = 0;
    ForgetBossHit(client);
    g_LastNormalTest[client] = -99999.0;
    SDKHook(client, SDKHook_OnTakeDamageAlive, TrackBossDamage);
}

void HookBossWitch(int entity)
{
    if (!PropIndex(entity) || !IsValidEntity(entity)) return;
    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    if (!StrEqual(classname, "witch")) return;
    int reference = EntIndexToEntRef(entity);
    if (g_WitchHookRef[entity] == reference) return;
    g_WitchHookRef[entity] = reference;
    SDKHook(entity, SDKHook_OnTakeDamage, TrackBossDamage);
}

int BossWeaponKind(L4D2WeaponId weaponId)
{
    switch (weaponId)
    {
        case L4D2WeaponId_Melee, L4D2WeaponId_Chainsaw: return WEAPON_MELEE;
        case L4D2WeaponId_Pistol, L4D2WeaponId_Smg, L4D2WeaponId_Pumpshotgun,
             L4D2WeaponId_Autoshotgun, L4D2WeaponId_Rifle, L4D2WeaponId_HuntingRifle,
             L4D2WeaponId_SmgSilenced, L4D2WeaponId_ShotgunChrome, L4D2WeaponId_RifleDesert,
             L4D2WeaponId_SniperMilitary, L4D2WeaponId_ShotgunSpas, L4D2WeaponId_GrenadeLauncher,
             L4D2WeaponId_RifleAK47, L4D2WeaponId_PistolMagnum, L4D2WeaponId_SmgMP5,
             L4D2WeaponId_RifleSG552, L4D2WeaponId_SniperAWP, L4D2WeaponId_SniperScout,
             L4D2WeaponId_RifleM60, L4D2WeaponId_Machinegun: return WEAPON_GUN;
    }
    return 0;
}

public Action TrackBossDamage(int victim, int &attacker, int &inflictor, float &damage, int &damageType, int &weapon,
    float damageForce[3], float damagePosition[3])
{
    int boss = victim <= MaxClients ? BOSS_TANK : BOSS_WITCH;
    if (g_BossPool[boss].IntValue == 0) return Plugin_Continue;
    if (boss == BOSS_TANK && (GetClientTeam(victim) != INFECTED_TEAM
        || GetEntProp(victim, Prop_Send, "m_zombieClass") != TANK_CLASS)) return Plugin_Continue;
    ForgetBossHit(victim);
    if (damage <= 0.0 || !Human(attacker) || GetClientTeam(attacker) != 2) return Plugin_Continue;

    int kind;
    if (weapon > MaxClients && IsValidEntity(weapon) && (damageType & (DMG_BURN | DMG_DIRECT)) == 0)
        kind = BossWeaponKind(L4D2_GetWeaponId(weapon));
    if (kind == 0 && (damageType & DMG_BULLET) != 0) kind = WEAPON_GUN;
    if (kind == 0 && (damageType & DMG_SLASH) != 0 && attacker == inflictor) kind = WEAPON_MELEE;
    if (kind == 0 && inflictor > MaxClients && IsValidEntity(inflictor))
    {
        char classname[40]; GetEntityClassname(inflictor, classname, sizeof(classname));
        if (StrEqual(classname, "grenade_launcher_projectile")) kind = WEAPON_GUN;
    }
    g_BossHitTick[victim] = GetGameTickCount();
    g_BossHitUser[victim] = GetClientUserId(attacker);
    g_BossHitKind[victim] = kind;
    return Plugin_Continue;
}

public void EventTankSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int tank = GetClientOfUserId(event.GetInt("userid"));
    if (tank <= 0) return;
    g_TankTerminalUser[tank] = 0;
    ForgetBossHit(tank);
}

int TankFinisherKind(Event event, int tank, int killerUserId)
{
    char weapon[48], classname[56];
    event.GetString("weapon", weapon, sizeof(weapon));
    if (StrContains(weapon, "weapon_") == 0) strcopy(classname, sizeof(classname), weapon);
    else Format(classname, sizeof(classname), "weapon_%s", weapon);
    L4D2WeaponId weaponId = L4D2_GetWeaponIdByWeaponName(classname);
    int kind = BossWeaponKind(weaponId);
    if (kind != 0) return kind;
    if (weaponId != L4D2WeaponId_None) return 0;

    // Some event variants report only damage flags or omit the weapon name.
    int damageType = event.GetInt("type", event.GetInt("damagetype"));
    if ((damageType & DMG_BULLET) != 0) return WEAPON_GUN;
    if ((damageType & DMG_SLASH) != 0) return WEAPON_MELEE;
    if (g_BossHitUser[tank] == killerUserId && g_BossHitTick[tank] == GetGameTickCount())
        return g_BossHitKind[tank];
    return 0;
}

public void EventTankDefeated(Event event, const char[] name, bool dontBroadcast)
{
    if (g_BossPool[BOSS_TANK].IntValue == 0 || g_ClearingInfected || !g_Enable.BoolValue
        || !g_ConfigReady || g_ChapterClosing) return;
    int tankUserId = event.GetInt("userid");
    int tank = GetClientOfUserId(tankUserId);
    if (tank <= 0 || !IsClientInGame(tank) || GetClientTeam(tank) != INFECTED_TEAM
        || GetEntProp(tank, Prop_Send, "m_zombieClass") != TANK_CLASS) return;
    if (g_TankTerminalUser[tank] == tankUserId) return;

    int killerUserId = event.GetInt("attacker");
    int killer = GetClientOfUserId(killerUserId);
    if (!Human(killer) || GetClientTeam(killer) != 2) return;
    int kind = TankFinisherKind(event, tank, killerUserId);
    int allowed = g_BossWeapon[BOSS_TANK].IntValue;
    if (g_Debug.BoolValue)
        LogMessage("[TankDraw] event=%s tank=%d killer=%N finisher=%d weapon_mode=%d", name, tankUserId, killer, kind, allowed);
    if (kind == 0) return;

    // Record the first recognized finishing blow, even if the selected weapon filter rejects it.
    g_TankTerminalUser[tank] = tankUserId;
    ForgetBossHit(tank);
    if ((allowed & kind) != 0) ScheduleBossDraw(BOSS_TANK, killerUserId);
}

public void EventWitchDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = event.GetInt("witchid");
    if (PropIndex(victim)) QueueBossDraw(BOSS_WITCH, victim, event.GetInt("userid"));
}

void QueueBossDraw(int boss, int victim, int killerUserId)
{
    int pool = g_BossPool[boss].IntValue;
    if (pool == 0 || g_ClearingInfected || !g_Enable.BoolValue || !g_ConfigReady || g_ChapterClosing) return;
    if (killerUserId <= 0 || g_BossHitUser[victim] != killerUserId || g_BossHitTick[victim] != GetGameTickCount()) return;
    int kind = g_BossHitKind[victim];
    ForgetBossHit(victim);
    if ((g_BossWeapon[boss].IntValue & kind) == 0) return;
    ScheduleBossDraw(boss, killerUserId);
}

void ScheduleBossDraw(int boss, int killerUserId)
{
    DataPack pack = new DataPack();
    pack.WriteCell(boss);
    pack.WriteCell(g_BossPool[boss].IntValue);
    pack.WriteCell(killerUserId);
    RequestFrame(DispatchBossDraw, pack);
}

public void DispatchBossDraw(DataPack pack)
{
    pack.Reset();
    int boss = pack.ReadCell();
    int pool = pack.ReadCell();
    int killer = GetClientOfUserId(pack.ReadCell());
    delete pack;
    if (!g_Enable.BoolValue || !g_ConfigReady || g_ChapterClosing || g_BossPool[boss].IntValue != pool) return;

    bool ignoreBlock = !g_DisableBoss[boss].BoolValue;
    int target = g_BossTarget[boss].IntValue;
    if (target == 0) return;
    int users[MAXPLAYERS], count;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (target == -3 && client != killer) continue;
        if (Human(client) && CanDraw(client) && !IsClientInKickQueue(client) && (ignoreBlock || !DrawBlocked(client))) users[count++] = GetClientUserId(client);
    }
    int draws = target == -3 ? count : SelectionCount(target, count);
    int awarded;
    char reason[32];
    strcopy(reason, sizeof(reason), boss == BOSS_TANK ? "击杀 Tank" : "击杀 Witch");
    for (int i = 0; i < draws; i++)
    {
        int pick = (target > 0 || target == -1) ? GetRandomInt(i, count - 1) : i;
        int userid = users[pick];
        users[pick] = users[i];
        int client = GetClientOfUserId(userid);
        if (!Human(client) || !CanDraw(client) || IsClientInKickQueue(client)) continue;
        // 每次发奖时由对应奖池复查禁抽，包含本批次刚触发的全员禁抽。
        bool success = pool == 2 ? PriorityDraw(client, reason, true, ignoreBlock) : FreeNormalDraw(client, reason, ignoreBlock);
        if (success) awarded++;
    }
    if (awarded > 0) Notice(Ev_BossReward, killer, boss == BOSS_TANK ? "Tank" : "Witch", "", awarded);
}


static const char g_OldDrawCvars[][] = {
    "draw_door_limit",
    "draw_door_cooldown",
    "draw_door_progress",
    "draw_explosion_cooldown",
    "draw_normal_grant_on_priority",
    "draw_normal_grant_on_chapter",
    "draw_normal_cooldown",
    "draw_test_cooldown",
    "draw_debug",
    "draw_priority_random_count",
    "draw_priority_freeze_duration",
    "draw_priority_freeze_bomb_countdown",
    "draw_priority_time_bomb_countdown",
    "draw_priority_time_bomb_damage",
    "draw_priority_time_bomb_edge_percent",
    "draw_jerk_countdown",
    "draw_jerk_damage",
    "draw_jerk_radius",
    "draw_jerk_kill_infected",
    "draw_jerk_bile_enable",
    "draw_jerk_bile_infected",
    "draw_jerk_stagger_survivors",
    "draw_jerk_stagger_infected",
    "draw_jerk_bile_radius",
    "draw_jerk_test_cooldown",
    "draw_priority_all_temp_health",
    "draw_priority_all_normal_credits",
    "draw_priority_temp_health_black_white",
    "draw_normal_freeze_duration",
    "draw_priority_drug_duration",
    "draw_priority_moon_gravity",
    "draw_priority_moon_duration",
    "draw_priority_heavy_gravity",
    "draw_priority_heal_min",
    "draw_priority_heal_max",
    "draw_priority_hurt_min",
    "draw_priority_hurt_max",
    "draw_special_spawn_interval",
    "draw_tank_kill_weapon",
    "draw_witch_kill_weapon",
    "draw_trigger_gascan",
    "draw_trigger_fuelbarrel",
    "draw_trigger_propane",
    "draw_trigger_oxygen",
    "draw_trigger_barricade",
    "draw_trigger_gaspump",
    "draw_trigger_fireworks",
    "draw_trigger_oildrum"
};
static const char g_NewDrawCvars[][] = {
    "draw_door_trigger_threshold",
    "draw_door_cooldown_seconds",
    "draw_door_progress_hint_enable",
    "draw_explosion_cooldown_seconds",
    "draw_normal_credits_per_priority_draw",
    "draw_normal_chapter_credits",
    "draw_normal_cooldown_seconds",
    "draw_test_cooldown_seconds",
    "draw_debug_enable",
    "draw_priority_random_member_count",
    "draw_priority_freeze_bomb_duration_seconds",
    "draw_priority_freeze_bomb_countdown_seconds",
    "draw_priority_time_bomb_countdown_seconds",
    "draw_priority_time_bomb_center_damage_percent",
    "draw_priority_time_bomb_edge_damage_percent",
    "draw_jerk_countdown_seconds",
    "draw_jerk_self_damage_hp",
    "draw_jerk_infected_damage_radius",
    "draw_jerk_infected_damage_enable",
    "draw_jerk_bile_survivors_enable",
    "draw_jerk_bile_infected_enable",
    "draw_jerk_stagger_survivors_enable",
    "draw_jerk_stagger_infected_enable",
    "draw_jerk_bile_stagger_radius",
    "draw_jerk_test_cooldown_seconds",
    "draw_priority_all_temp_health_total_hp",
    "draw_priority_bonus_normal_credits",
    "draw_priority_all_temp_health_black_white_enable",
    "draw_normal_freeze_duration_seconds",
    "draw_priority_drug_duration_seconds",
    "draw_gravity_low_multiplier",
    "draw_gravity_low_duration_seconds",
    "draw_gravity_high_multiplier",
    "draw_priority_heal_min_hp",
    "draw_priority_heal_max_hp",
    "draw_priority_hurt_min_hp",
    "draw_priority_hurt_max_hp",
    "draw_special_spawn_interval_seconds",
    "draw_tank_kill_weapon_mode",
    "draw_witch_kill_weapon_mode",
    "draw_explosion_gascan_enable",
    "draw_explosion_fuelbarrel_enable",
    "draw_explosion_propane_enable",
    "draw_explosion_oxygen_enable",
    "draw_explosion_barricade_enable",
    "draw_explosion_gaspump_enable",
    "draw_explosion_fireworks_enable",
    "draw_explosion_oildrum_enable"
};
// Migrate direct Cvar assignments in an existing settings CFG before AutoExecConfig.
void CleanDrawCfgLine(char[] line)
{
    if ((line[0] & 0xff) == 0xef && (line[1] & 0xff) == 0xbb && (line[2] & 0xff) == 0xbf)
    {
        int position;
        do { line[position] = line[position + 3]; } while (line[position++]);
    }
    TrimString(line);
}

bool MigrateDrawSettings(const char[] path)
{
    if (!FileExists(path)) return true;
    File file = OpenFile(path, "r");
    if (file == null) return false;
    StringMap active = new StringMap(), renames = new StringMap();
    ArrayList lines = new ArrayList(ByteCountToCells(2048));
    for (int index = 0; index < sizeof(g_OldDrawCvars); index++)
        renames.SetValue(g_OldDrawCvars[index], index);

    char line[2048], key[128];
    bool needsMigration, valid = true;
    while (file.ReadLine(line, sizeof(line)))
    {
        int length = strlen(line);
        if (length == sizeof(line) - 1 && line[length - 1] != '\n')
        {
            valid = false; // Preserve the original rather than rewrite a truncated line.
            break;
        }
        while (length > 0 && (line[length - 1] == '\n' || line[length - 1] == '\r'))
            line[--length] = 0;
        lines.PushString(line);
        CleanDrawCfgLine(line);
        if (!line[0] || StrContains(line, "//") == 0) continue;
        BreakString(line, key, sizeof(key));
        ToLowerDrawKey(key);
        active.SetValue(key, 1);
        int index;
        if (renames.GetValue(key, index) || StrEqual(key, "draw_hud_seconds")) needsMigration = true;
    }
    if (!file.EndOfFile()) valid = false;
    delete file;
    if (valid && needsMigration) valid = WriteMigratedDrawSettings(path, lines, active, renames);
    delete lines;
    delete active;
    delete renames;
    return valid;
}

void ToLowerDrawKey(char[] key)
{
    for (int i = 0; key[i] != 0; i++) key[i] = CharToLower(key[i]);
}

bool WriteMigratedDrawSettings(const char[] path, ArrayList lines, StringMap active, StringMap renames)
{
    char backup[PLATFORM_MAX_PATH], temporary[PLATFORM_MAX_PATH];
    Format(backup, sizeof(backup), "%s.pre-0.9.3.bak", path);
    for (int suffix = 1; FileExists(backup); suffix++)
        Format(backup, sizeof(backup), "%s.pre-0.9.3.%d.bak", path, suffix);
    Format(temporary, sizeof(temporary), "%s.migrate.tmp", backup);
    File file = OpenFile(temporary, "w");
    if (file == null) return false;
    char original[2048], line[2048], key[128];
    bool written = true;
    for (int i = 0; i < lines.Length && written; i++)
    {
        lines.GetString(i, original, sizeof(original));
        strcopy(line, sizeof(line), original);
        CleanDrawCfgLine(line);
        if (!line[0] || StrContains(line, "//") == 0)
        {
            written = file.WriteLine("%s", original);
            continue;
        }
        int offset = BreakString(line, key, sizeof(key));
        ToLowerDrawKey(key);
        if (StrEqual(key, "draw_hud_seconds")) continue;
        int index, ignored;
        if (renames.GetValue(key, index))
        {
            if (offset >= 0 && !active.GetValue(g_NewDrawCvars[index], ignored))
                written = file.WriteLine("%s %s", g_NewDrawCvars[index], line[offset]);
            continue;
        }
        written = file.WriteLine("%s", original);
    }
    if (!file.Flush()) written = false;
    delete file;
    if (!written || !RenameFile(backup, path))
    {
        DeleteFile(temporary);
        return false;
    }
    if (!RenameFile(path, temporary))
    {
        if (!RenameFile(path, backup)) LogError("[立牌的惊喜] Restore the original settings from %s", backup);
        DeleteFile(temporary);
        return false;
    }
    LogMessage("[立牌的惊喜] Updated settings names. Original CFG saved at %s", backup);
    return true;
}

// Admin-only prize selection and in-memory weight tools.
enum DrawAdminMode
{
    Admin_NormalPrize,
    Admin_PriorityPrize,
    Admin_NormalZero,
    Admin_PriorityZero,
    Admin_ReloadWeights,
    Admin_RoundList,
    Admin_GeneralList,
    Admin_LockManagement,
    Admin_NoticeManagement,
    Admin_DisableManagement
};

public Action CmdDrawAdmin(int client, int args)
{
    if (!Human(client))
    {
        NoticeReply(client, "请在游戏内使用此菜单。");
        return Plugin_Handled;
    }
    DisplayDrawAdmin(client);
    return Plugin_Handled;
}

void DisplayDrawAdmin(int client)
{
    if (!Human(client) || IsClientInKickQueue(client) || !CheckCommandAccess(client, "sm_drawadm", ADMFLAG_GENERIC)) return;
    Menu menu = new Menu(DrawAdminMenu);
    menu.SetTitle("立牌的惊喜 · 抽奖管理");
    menu.AddItem("0", "普通奖池");
    menu.AddItem("1", "优先奖池");
    menu.AddItem("2", "普通权重");
    menu.AddItem("3", "优先权重");
    menu.AddItem("4", "读取默认cfg权重");
    menu.AddItem("5", "临时优先名单管理");
    menu.AddItem("6", "一般优先名单管理");
    menu.AddItem("7", "贞操锁管理");
    menu.AddItem("8", "播报管理");
    menu.AddItem("9", "禁抽管理");
    menu.Display(client, MENU_TIME_FOREVER);
}

public int DrawAdminMenu(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }
    if (action != MenuAction_Select || !Human(client) || !CheckCommandAccess(client, "sm_drawadm", ADMFLAG_GENERIC)) return 0;
    char item[8];
    menu.GetItem(selection, item, sizeof(item));
    DrawAdminMode mode = view_as<DrawAdminMode>(StringToInt(item));
    if (mode == Admin_ReloadWeights)
    {
        if (ReloadDrawWeights())
            NoticePrivate(client, "已从服务器的两份奖池 CFG 重新读取权重。");
        else
            NoticePrivate(client, "CFG 权重读取失败，当前权重已保留。请查看服务器日志。");
        DisplayDrawAdmin(client);
    }
    else if (mode == Admin_NoticeManagement) ShowNoticeAdmin(client);
    else if (mode == Admin_DisableManagement) ShowBlockAdmin(client);
    else if (mode == Admin_LockManagement) ShowLockMenu(client);
    else if (mode == Admin_RoundList || mode == Admin_GeneralList)
        ShowMemberActions(client, mode == Admin_RoundList);
    else DisplayAdminPrizes(client, mode);
    return 0;
}

void DisplayAdminPrizes(int client, DrawAdminMode mode, int position = 0)
{
    if (!Human(client) || IsClientInKickQueue(client) || !CheckCommandAccess(client, "sm_drawadm", ADMFLAG_GENERIC)) return;
    bool priority = mode == Admin_PriorityPrize || mode == Admin_PriorityZero;
    bool zero = mode == Admin_NormalZero || mode == Admin_PriorityZero;
    Menu menu = new Menu(DrawAdminPrizeMenu);
    menu.SetTitle("%s奖池%s", priority ? "优先" : "普通", zero ? " · 选择权重归零" : " · 直接选择");
    int count = priority ? P_COUNT : N_COUNT;
    char item[20], name[96], label[128];
    for (int prize = 0; prize < count; prize++)
    {
        Format(item, sizeof(item), "%d:%d", mode, prize);
        if (priority) strcopy(name, sizeof(name), g_PNames[prize]);
        else strcopy(name, sizeof(name), g_NNames[prize]);
        if (zero)
        {
            ConVar weight = priority ? g_PWeight[prize] : g_NWeight[prize];
            Format(label, sizeof(label), "%s%02d %s [权重 %d]", priority ? "P" : "N", prize + 1, name, weight.IntValue);
        }
        else Format(label, sizeof(label), "%s%02d %s", priority ? "P" : "N", prize + 1, name);
        menu.AddItem(item, label);
    }
    menu.ExitBackButton = true;
    menu.DisplayAt(client, position, MENU_TIME_FOREVER);
}

public int DrawAdminPrizeMenu(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }
    if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack)
    {
        DisplayDrawAdmin(client);
        return 0;
    }
    if (action != MenuAction_Select || !Human(client) || !CheckCommandAccess(client, "sm_drawadm", ADMFLAG_GENERIC)) return 0;
    char item[20], fields[2][8];
    menu.GetItem(selection, item, sizeof(item));
    if (ExplodeString(item, ":", fields, sizeof(fields), sizeof(fields[])) != 2) return 0;
    DrawAdminMode mode = view_as<DrawAdminMode>(StringToInt(fields[0]));
    bool priority = mode == Admin_PriorityPrize || mode == Admin_PriorityZero;
    int prize = StringToInt(fields[1]);
    if (mode < Admin_NormalPrize || mode > Admin_PriorityZero || prize < 0 || prize >= (priority ? P_COUNT : N_COUNT)) return 0;

    if (mode == Admin_NormalZero || mode == Admin_PriorityZero)
    {
        ConVar weight = priority ? g_PWeight[prize] : g_NWeight[prize];
        weight.IntValue = 0;
        NoticePrivate(client, "%s%02d 的运行权重已归零。", priority ? "P" : "N", prize + 1);
    }
    else if (!g_Enable.BoolValue || !g_ConfigReady || g_ChapterClosing || !CanDraw(client) || IsClientInKickQueue(client))
        NoticePrivate(client, "请在章节进行中，以存活且未挂边的生还者身份领取奖项。");
    else if (g_DisableAdmin.BoolValue && DrawBlocked(client, true)) { /* Leave management controls available. */ }
    else if (priority)
        AwardPriorityPrize(client, prize, "管理员直接选择");
    else if (ApplyNormal(client, prize, !g_DisableAdmin.BoolValue))
        Notice(Ev_Normal, client, g_NNames[prize], "（管理员指定）");
    else
        NoticePrivate(client, "该普通奖项执行失败。");

    DisplayAdminPrizes(client, mode, GetMenuSelectionPosition());
    return 0;
}

bool ReloadDrawWeights()
{
    int normal[N_COUNT], priority[P_COUNT];
    if (!ReadDrawWeightFile("cfg/sourcemod/draw_normal.cfg", false, normal)
        || !ReadDrawWeightFile("cfg/sourcemod/draw_priority.cfg", true, priority)) return false;
    for (int i = 0; i < N_COUNT; i++) g_NWeight[i].IntValue = normal[i];
    for (int i = 0; i < P_COUNT; i++) g_PWeight[i].IntValue = priority[i];
    return true;
}

bool ReadDrawWeightFile(const char[] path, bool priority, int[] weights)
{
    File file = OpenFile(path, "r");
    if (file == null)
    {
        LogError("[Draw Admin] Cannot open %s", path);
        return false;
    }
    int count = priority ? P_COUNT : N_COUNT;
    StringMap indices = new StringMap();
    char key[128], value[64], line[2048];
    for (int i = 0; i < count; i++)
    {
        ConVar weight = priority ? g_PWeight[i] : g_NWeight[i];
        weight.GetName(key, sizeof(key));
        indices.SetValue(key, i);
        weights[i] = -1;
    }
    bool valid = true;
    int lineNumber;
    while (file.ReadLine(line, sizeof(line)))
    {
        lineNumber++;
        int length = strlen(line);
        if (length == sizeof(line) - 1 && line[length - 1] != '\n')
        {
            valid = false;
            break;
        }
        CleanDrawCfgLine(line);
        if (!line[0] || StrContains(line, "//") == 0) continue;
        key[0] = 0;
        int offset = BreakString(line, key, sizeof(key));
        ToLowerDrawKey(key);
        int prize;
        if (!indices.GetValue(key, prize)) continue;
        value[0] = 0;
        if (offset >= 0) BreakString(line[offset], value, sizeof(value));
        int weight;
        if (!value[0] || StringToIntEx(value, weight) != strlen(value) || weight < 0 || weight > 1000000)
        {
            LogError("[Draw Admin] Invalid weight in %s at line %d", path, lineNumber);
            valid = false;
            break;
        }
        weights[prize] = weight;
    }
    if (valid && !file.EndOfFile()) valid = false;
    delete file;
    delete indices;
    for (int i = 0; i < count; i++)
    {
        if (weights[i] >= 0) continue;
        LogError("[Draw Admin] Missing weight in %s for prize %d", path, i + 1);
        return false;
    }
    return valid;
}

// Membership controls. General edits update only the selected Steam2 ID on disk.
static const char g_MemberActions[][] = {"查看", "添加", "删除"};

bool CanManageMembers(int client)
{
    return Human(client) && !IsClientInKickQueue(client) && CheckCommandAccess(client, "sm_drawadm", ADMFLAG_GENERIC);
}

// Explicit choices are keyed by Steam2 and take precedence until the next round.
bool TogglePlayerLock(int actor, int target)
{
    char id[64];
    if (!LocksEnabled() || !Auth(target, id, sizeof(id)) || IsClientInKickQueue(target)) return false;
    bool wear = !LockById(target, id);
    g_LockOverrides.SetValue(id, wear);
    if (actor == target) Notice(Ev_LockToggle, target, wear ? "戴上" : "摘下");
    else
    {
        char name[MAX_NAME_LENGTH];
        GetClientName(target, name, sizeof(name));
        Notice(Ev_LockAdmin, actor, wear ? "戴上" : "摘下", name);
    }
    return true;
}

public Action CmdLock(int client, int args)
{
    if (!Human(client))
        NoticeReply(client, "请由游戏内真人玩家使用 !lock。");
    else if (!LocksEnabled())
        NoticeReply(client, "贞操锁模块当前未开启。");
    else if (!TogglePlayerLock(client, client))
        NoticeReply(client, "无法读取身份，请稍后再试。");
    return Plugin_Handled;
}

void ShowLockMenu(int client, int page = 0)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(LockMenuHandler);
    menu.SetTitle("贞操锁管理 · 选择玩家切换佩戴");
    menu.AddItem("switch", g_LockEnable.BoolValue ? "总开关：已开启（点击关闭）" : "总开关：已关闭（点击开启）");
    if (LocksEnabled())
    {
        menu.AddItem("wear", "全体在线玩家戴上");
        menu.AddItem("remove", "全体在线玩家摘下");
        char id[64], info[24], label[128];
        for (int i = 1; i <= MaxClients; i++)
        {
            if (!Auth(i, id, sizeof(id)) || IsClientInKickQueue(i)) continue;
            IntToString(GetClientUserId(i), info, sizeof(info));
            Format(label, sizeof(label), "[%s] %N", LockById(i, id) ? "已佩戴" : "未佩戴", i);
            menu.AddItem(info, label);
        }
    }
    else if (!g_Enable.BoolValue)
        menu.AddItem("disabled", "抽奖插件总开关已关闭", ITEMDRAW_DISABLED);
    menu.ExitBackButton = true;
    menu.DisplayAt(client, page < menu.ItemCount ? page : 0, MENU_TIME_FOREVER);
}

public int LockMenuHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }
    if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack)
    {
        DisplayDrawAdmin(client);
        return 0;
    }
    if (action != MenuAction_Select || !CanManageMembers(client)) return 0;
    char info[24];
    menu.GetItem(selection, info, sizeof(info));
    int page = GetMenuSelectionPosition();
    if (StrEqual(info, "switch"))
    {
        g_LockEnable.BoolValue = !g_LockEnable.BoolValue;
        NoticePrivate(client, "贞操锁总开关已%s。", g_LockEnable.BoolValue ? "开启" : "关闭");
        page = 0;
    }
    else if (!LocksEnabled())
        NoticePrivate(client, "贞操锁模块当前未开启。");
    else if (StrEqual(info, "wear") || StrEqual(info, "remove"))
    {
        bool wear = StrEqual(info, "wear");
        char id[64];
        int count;
        for (int i = 1; i <= MaxClients; i++)
        {
            if (!Auth(i, id, sizeof(id)) || IsClientInKickQueue(i)) continue;
            g_LockOverrides.SetValue(id, wear);
            count++;
        }
        char group[64];
        Format(group, sizeof(group), "全体在线玩家（%d 人）", count);
        Notice(Ev_LockAdmin, client, wear ? "戴上" : "摘下", group, count);
    }
    else if (!TogglePlayerLock(client, GetClientOfUserId(StringToInt(info))))
        NoticePrivate(client, "玩家已离线或身份暂不可用。");
    ShowLockMenu(client, page);
    return 0;
}

void ShowMemberActions(int client, bool temporary)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(MemberActionMenu);
    menu.SetTitle("%s优先名单管理", temporary ? "临时" : "一般");
    for (int i = 0; i < sizeof(g_MemberActions); i++)
    {
        char key[8];
        Format(key, sizeof(key), "%d%d", temporary, i);
        menu.AddItem(key, g_MemberActions[i]);
    }
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int MemberActionMenu(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) DisplayDrawAdmin(client);
    else if (action == MenuAction_Select && CanManageMembers(client))
    {
        char key[8];
        menu.GetItem(selection, key, sizeof(key));
        ShowMemberChoices(client, key[0] == '1', key[1] - '0');
    }
    return 0;
}

int FindOnlineMember(const char[] id)
{
    char current[64];
    for (int i = 1; i <= MaxClients; i++)
        if (Auth(i, current, sizeof(current)) && !IsClientInKickQueue(i) && StrEqual(id, current)) return i;
    return 0;
}

void AddMemberChoice(Menu menu, bool temporary, int operation, int player, const char[] id)
{
    char info[80], label[160], name[MAX_NAME_LENGTH];
    if (player) GetClientName(player, name, sizeof(name));
    else strcopy(name, sizeof(name), "离线");
    Format(label, sizeof(label), "%s (%s)", name, id);
    // The first two digits encode list and action. Never split Steam2 IDs on ':'.
    Format(info, sizeof(info), "%d%d%s", temporary, operation, id);
    menu.AddItem(info, label, operation == 0 ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
}

void ShowMemberChoices(int client, bool temporary, int operation, int page = 0)
{
    if (!CanManageMembers(client)) return;
    ArrayList members = temporary ? g_RoundPriority : g_PriorityIDs;
    Menu menu = new Menu(MemberChoiceMenu);
    menu.SetTitle("%s优先名单 · %s", temporary ? "临时" : "一般", g_MemberActions[operation]);
    char id[64];
    if (operation == 1)
    {
        for (int i = 1; i <= MaxClients; i++)
        {
            if (!Auth(i, id, sizeof(id)) || IsClientInKickQueue(i) || members.FindString(id) != -1) continue;
            AddMemberChoice(menu, temporary, operation, i, id);
        }
    }
    else
    {
        for (int i = 0; i < members.Length; i++)
        {
            members.GetString(i, id, sizeof(id));
            AddMemberChoice(menu, temporary, operation, FindOnlineMember(id), id);
        }
    }
    if (!menu.ItemCount)
        menu.AddItem(temporary ? "10" : "00", operation == 1 ? "暂无可添加的在线玩家" : "名单为空", ITEMDRAW_DISABLED);
    menu.ExitBackButton = true;
    menu.DisplayAt(client, page < menu.ItemCount ? page : 0, MENU_TIME_FOREVER);
}

public int MemberChoiceMenu(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }
    if (action != MenuAction_Select && !(action == MenuAction_Cancel && selection == MenuCancel_ExitBack)) return 0;
    if (!CanManageMembers(client)) return 0;

    char info[80];
    menu.GetItem(action == MenuAction_Select ? selection : 0, info, sizeof(info));
    bool temporary = info[0] == '1';
    if (action == MenuAction_Cancel)
    {
        ShowMemberActions(client, temporary);
        return 0;
    }
    int operation = info[1] - '0';
    if (operation != 1 && operation != 2) return 0;
    ChangeMember(client, temporary, operation == 1, info[2]);
    ShowMemberChoices(client, temporary, operation, GetMenuSelectionPosition());
    return 0;
}

void ChangeMember(int client, bool temporary, bool add, const char[] id)
{
    ArrayList members = temporary ? g_RoundPriority : g_PriorityIDs;
    bool present = members.FindString(id) != -1;
    if (!g_ConfigReady || add == present || (add && !FindOnlineMember(id)))
    {
        NoticePrivate(client, "名单或玩家状态已变化，请重新选择。");
        return;
    }
    if (!temporary && !SaveGeneralMember(id, add))
    {
        NoticePrivate(client, "名单保存失败，请检查名单 CFG 的格式及写入权限。");
        return;
    }
    if (temporary) g_RoundPriorityPicked = true;
    if (add) members.PushString(id);
    else
    {
        // A legacy CFG can contain repeated commands for the same account.
        int index;
        while ((index = members.FindString(id)) != -1) members.Erase(index);
    }
    NoticePrivate(client, "%s优先名单已%s %s。", temporary ? "临时" : "一般", add ? "添加" : "删除", id);
}

bool SaveGeneralMember(const char[] id, bool add)
{
    char stage[PLATFORM_MAX_PATH];
    Format(stage, sizeof(stage), "%s.edit.tmp", MEMBER_CFG);
    if (FileExists(MEMBER_BACKUP))
    {
        LogError("Check the previous priority list backup: %s", MEMBER_BACKUP);
        return false;
    }
    File original = OpenFile(MEMBER_CFG, "r");
    if (original == null) return false;
    File edited = OpenFile(stage, "w");
    if (edited == null)
    {
        delete original;
        return false;
    }

    char raw[2048], line[2048], command[64], entry[64];
    bool valid = true, listed = false;
    while (original.ReadLine(raw, sizeof(raw)))
    {
        int length = strlen(raw);
        if (length == sizeof(raw) - 1 && raw[length - 1] != '\n')
        {
            valid = false;
            break;
        }
        while (length && (raw[length - 1] == '\r' || raw[length - 1] == '\n')) raw[--length] = 0;
        strcopy(line, sizeof(line), raw);
        CleanDrawCfgLine(line);
        int comment = StrContains(line, "//");
        if (comment >= 0) line[comment] = 0;
        TrimString(line);
        if (StrContains(line, ";") != -1)
        {
            valid = false;
            break;
        }
        if (line[0])
        {
            int offset = BreakString(line, command, sizeof(command));
            if (StrEqual(command, "draw_priority_clear", false)) listed = false;
            if (offset >= 0 && StrEqual(command, "draw_priority_add", false))
            {
                BreakString(line[offset], entry, sizeof(entry));
                if (StrEqual(entry, id))
                {
                    listed = true;
                    if (!add) continue;
                }
            }
        }
        if (!edited.WriteLine("%s", raw))
        {
            valid = false;
            break;
        }
    }
    valid = valid && original.EndOfFile();
    delete original;
    if (valid && add && !listed) valid = edited.WriteLine("draw_priority_add \"%s\"", id);
    valid = valid && edited.Flush();
    delete edited;

    if (!valid || !RenameFile(MEMBER_BACKUP, MEMBER_CFG))
    {
        DeleteFile(stage);
        return false;
    }
    if (!RenameFile(MEMBER_CFG, stage))
    {
        if (!RenameFile(MEMBER_CFG, MEMBER_BACKUP)) LogError("Restore the priority member list from %s", MEMBER_BACKUP);
        DeleteFile(stage);
        return false;
    }
    if (!DeleteFile(MEMBER_BACKUP)) LogError("Remove the old priority list backup before editing again: %s", MEMBER_BACKUP);
    return true;
}
