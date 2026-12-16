#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define SIM_VERSION "1.0.0"
#define SMOKER 1
#define BOOMER 2
#define HUNTER 3
#define SPITTER 4
#define JOCKEY 5
#define CHARGER 6

public Plugin myinfo =
{
    name = "特感概率变异(提取自肉鸽)",
    author = "laoyutang",
    description = "六类特感出生时独立判定变异",
    version = SIM_VERSION,
    url = ""
};

enum struct Body
{
    int id;
    int boundAt;
    int serial;
    int kind;
    bool pending;
    bool arriving;
    bool leaving;
    bool dead;
    float deathUntil;
    bool mutant;
    bool tinted;
    int oldRGB;
    float chance;
    int limit;
    int saves;
    float seconds;
    int color;
    float roll;
    float scratch;
    int pounce;
    int shade;
    float damageTaken;
    bool stopped;
}

Body g_Body[MAXPLAYERS + 1];
int g_Live[7], g_Total, g_Generation;
bool g_Configured, g_RoundEnded;

ConVar g_Enable, g_Chance, g_MaxAlive, g_Allowed[7];
ConVar g_Saves, g_Seconds, g_Color, g_Roll, g_Scratch;
ConVar g_SpitSpeed, g_Shade, g_DamageTaken;

/** 全部注册后由 SourceMod 执行配置，已有服主配置不覆盖。 */
void SIM_Config()
{
    g_Enable = CreateConVar("sim_enable", "1",
        "总开关，0 只停止新变异，1 开启", FCVAR_NONE, true, 0.0, true, 1.0);
    g_Chance = CreateConVar("sim_chance", "5",
        "每只合格特感出生时的独立概率（百分比），0 永不，100 必定（仍受名额限制）", FCVAR_NONE, true, 0.0, true, 100.0);
    g_MaxAlive = CreateConVar("sim_max_alive", "0",
        "全服同时存活的变异特感上限（整数），0 不限制，满额不补抽", FCVAR_NONE, true, 0.0, true, 64.0);
    g_Allowed[SMOKER] = CreateConVar("sim_smoker_enable", "1",
        "舌头是否参与变异，0 关，1 开", FCVAR_NONE, true, 0.0, true, 1.0);
    g_Saves = CreateConVar("sim_smoker_saves", "1",
        "舌头每条生命可在控制期间抵挡致命伤的次数（整数），每次保留 1 点实血", FCVAR_NONE, true, 0.0, true, 3.0);
    g_Allowed[BOOMER] = CreateConVar("sim_boomer_enable", "1",
        "胖子是否参与变异，0 关，1 开", FCVAR_NONE, true, 0.0, true, 1.0);
    g_Seconds = CreateConVar("sim_boomer_duration", "3.0",
        "胖子喷吐或死亡爆炸附加的视觉干扰秒数，重复命中重新计时，0 关闭", FCVAR_NONE, true, 0.0, true, 10.0);
    g_Color = CreateConVar("sim_boomer_color", "128",
        "胖子随机色遮罩不透明度（整数），0 无变色，255 完全不透明", FCVAR_NONE, true, 0.0, true, 255.0);
    g_Roll = CreateConVar("sim_boomer_roll", "25.0",
        "胖子随机视角横滚的最大角度，0 无横滚", FCVAR_NONE, true, 0.0, true, 25.0);
    g_Allowed[HUNTER] = CreateConVar("sim_hunter_enable", "1",
        "猎人是否参与变异，0 关，1 开", FCVAR_NONE, true, 0.0, true, 1.0);
    g_Scratch = CreateConVar("sim_hunter_damage", "2.0",
        "猎人压制后持续挠击的伤害倍率，1 为原伤害，不改变扑击落地伤害", FCVAR_NONE, true, 1.0, true, 10.0);
    g_Allowed[SPITTER] = CreateConVar("sim_spitter_enable", "1",
        "口水是否参与变异，0 关，1 开", FCVAR_NONE, true, 0.0, true, 1.0);
    g_SpitSpeed = CreateConVar("sim_spitter_speed", "0.4",
        "主动酸和死亡酸中保留的移速倍率，重叠只乘一次，0 为零移速，1 无减速，热改即时复核", FCVAR_NONE, true, 0.0, true, 1.0);
    g_Allowed[JOCKEY] = CreateConVar("sim_jockey_enable", "1",
        "猴子是否参与变异，0 关，1 开", FCVAR_NONE, true, 0.0, true, 1.0);
    g_Shade = CreateConVar("sim_jockey_opacity", "100",
        "骑乘期间受害者黑色遮罩不透明度（整数百分比），0 关闭，100 全黑", FCVAR_NONE, true, 0.0, true, 100.0);
    g_Allowed[CHARGER] = CreateConVar("sim_charger_enable", "1",
        "牛是否参与变异，0 关，1 开", FCVAR_NONE, true, 0.0, true, 1.0);
    g_DamageTaken = CreateConVar("sim_charger_damage", "0.0",
        "牛实际冲刺移动时的承伤倍率，0 免伤，1 正常承伤，原地砸击不生效", FCVAR_NONE, true, 0.0, true, 1.0);
    AutoExecConfig(true, "l4d2_si_mutation");
}

/** 出生时锁定本种类的强度。酸池移动倍率独立支持实时调节。 */
void SIM_Snapshot(int client, int kind)
{
    switch (kind)
    {
        case SMOKER: g_Body[client].saves = g_Saves.IntValue;
        case BOOMER:
        {
            g_Body[client].seconds = g_Seconds.FloatValue;
            g_Body[client].color = g_Color.IntValue;
            g_Body[client].roll = g_Roll.FloatValue;
        }
        case HUNTER: g_Body[client].scratch = g_Scratch.FloatValue;
        case JOCKEY: g_Body[client].shade = g_Shade.IntValue;
        case CHARGER: g_Body[client].damageTaken = g_DamageTaken.FloatValue;
    }
}

// 按 m_clrRender 的 RGB 字节排列，最高字节保留实体原有透明度。
#define SIM_RED 0x002D2DFF

/** 不把武器、世界或已断开的旧槽当成客户端。 */
bool SIM_Client(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client);
}

/** 生还者包含真人和 BOT，私人屏幕效果另行排除 BOT。 */
bool SIM_Survivor(int client)
{
    return SIM_Client(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

/** 仅在真实出鬼、存活且属于六类特感时返回种类。 */
int SIM_Kind(int client)
{
    if (!SIM_Client(client) || GetClientTeam(client) != 3 || !IsPlayerAlive(client)
        || GetEntProp(client, Prop_Send, "m_isGhost") != 0) return 0;
    int kind = GetEntProp(client, Prop_Send, "m_zombieClass");
    return kind >= SMOKER && kind <= CHARGER ? kind : 0;
}

/** 安全读取控制、压制及能力实体。 */
int SIM_Link(int client, const char[] prop)
{
    return SIM_Client(client) && HasEntProp(client, Prop_Send, prop)
        ? GetEntPropEnt(client, Prop_Send, prop) : -1;
}

/** 已死亡的来源只供死酸和死亡爆炸短时追溯，新生命、换队和断线会使其失效。 */
bool SIM_Source(int client, int kind, bool allowDead = false)
{
    if (!SIM_Client(client) || !g_Body[client].mutant || g_Body[client].kind != kind
        || g_Body[client].serial != GetClientSerial(client) || g_Body[client].leaving
        || g_Body[client].arriving || GetClientTeam(client) != 3) return false;
    if (g_Body[client].dead)
        return allowDead && GetTickedTime() <= g_Body[client].deathUntil && !IsPlayerAlive(client);
    if (!IsPlayerAlive(client)) return allowDead;
    return SIM_Kind(client) == kind;
}

/** 只替换低三字节，迁移时保留从原身体复制过来的原色记录。 */
void SIM_Tint(int client, bool apply, bool copied = false)
{
    if (!SIM_Client(client) || GetClientSerial(client) != g_Body[client].serial
        || !HasEntProp(client, Prop_Send, "m_clrRender")) return;
    int color = GetEntProp(client, Prop_Send, "m_clrRender");
    int rgb = color & 0xFFFFFF;
    if (apply)
    {
        if (g_Body[client].tinted) return;
        if (!copied || rgb != SIM_RED) g_Body[client].oldRGB = rgb;
        g_Body[client].tinted = true;
        SetEntProp(client, Prop_Send, "m_clrRender", (color & 0xFF000000) | SIM_RED);
    }
    else if (g_Body[client].tinted)
    {
        g_Body[client].tinted = false;
        if (rgb == SIM_RED)
            SetEntProp(client, Prop_Send, "m_clrRender", (color & 0xFF000000) | g_Body[client].oldRGB);
    }
}

/** 释放存活名额，死亡记录和残留效果均不占名额。 */
void SIM_Retire(int client)
{
    if (g_Body[client].mutant && !g_Body[client].dead && !g_Body[client].leaving)
    {
        g_Live[g_Body[client].kind]--;
        g_Total--;
        SIM_Tint(client, false);
    }
}

/** 删除普通、已变异或待判定的身体，后续旧令牌自动过期。 */
void SIM_Forget(int client)
{
    if (client < 1 || client > MaxClients || g_Body[client].id == 0) return;
    SIM_Retire(client);
    Body empty;
    g_Body[client] = empty;
}

/** 离队、接管的延迟清理仅属于本次绑定，换回原槽后旧清理也会失效。 */
int SIM_Ticket(int client)
{
    return (g_Body[client].boundAt << 8) | client;
}

/** 接管通知可能先于实际出鬼。只有真实生命与迁移的身体一致才能启用效果。 */
void SIM_Arrive(int client)
{
    if (!g_Body[client].arriving) return;
    if (SIM_Kind(client) != g_Body[client].kind || GetClientSerial(client) != g_Body[client].serial)
    {
        SIM_Forget(client);
        return;
    }
    g_Body[client].arriving = false;
    if (g_Body[client].mutant) SIM_Tint(client, true, true);
    if (g_Body[client].kind == JOCKEY) View_Handoff(0, client);
}

/** 同帧没有出鬼或出生通知时在下一帧复核，失效的接管不得长期占位。 */
public void SIM_ArriveFrame(any ticket)
{
    int client = ticket & 255;
    if (SIM_Ticket(client) == ticket) SIM_Arrive(client);
}

/** 同帧换控先认领身体，再依出生顺序占用名额。满额和未中都不会重抽。 */
public void SIM_Decide(any ticket)
{
    int client = ticket & 255;
    // 原身体换槽时沿用首次排队顺序。只有原槽失效才需要寻找迁移目的地。
    int key = ticket & ~255;
    if ((g_Body[client].id << 8) != key)
    {
        for (client = 1; client <= MaxClients; client++)
            if (g_Body[client].pending && (g_Body[client].id << 8) == key) break;
        if (client > MaxClients) return;
    }
    if (!g_Body[client].pending || g_Body[client].leaving) return;
    SIM_Arrive(client);
    if (!g_Body[client].pending) return;
    if (SIM_Kind(client) != g_Body[client].kind || GetClientSerial(client) != g_Body[client].serial)
    {
        SIM_Forget(client);
        return;
    }
    g_Body[client].pending = false;
    if (g_Body[client].limit > 0 && g_Total >= g_Body[client].limit) return;
    float chance = g_Body[client].chance;
    if (chance < 100.0 && GetRandomFloat(0.0, 100.0) >= chance) return;
    g_Body[client].mutant = true;
    g_Live[g_Body[client].kind]++;
    g_Total++;
    SIM_Tint(client, true);
}

/** 新身体只登记一次。开关关闭、零概率和名额已满同样留下普通结果。 */
void SIM_Birth(int client, bool draw = true)
{
    int kind = SIM_Kind(client);
    if (kind == 0 || g_RoundEnded) return;
    int serial = GetClientSerial(client);
    if (g_Body[client].serial == serial && g_Body[client].kind == kind
        && !g_Body[client].dead && !g_Body[client].leaving)
    {
        SIM_Arrive(client);
        return;
    }
    SIM_Forget(client);
    g_Body[client].id = ++g_Generation;
    g_Body[client].boundAt = g_Generation;
    g_Body[client].serial = serial;
    g_Body[client].kind = kind;
    if (!draw || !g_Configured || !g_Enable.BoolValue || !g_Allowed[kind].BoolValue) return;
    g_Body[client].limit = g_MaxAlive.IntValue;
    g_Body[client].chance = g_Chance.FloatValue;
    if (!(g_Body[client].chance > 0.0) || (g_Body[client].limit > 0 && g_Total >= g_Body[client].limit)) return;
    SIM_Snapshot(client, kind);
    g_Body[client].pending = true;
    RequestFrame(SIM_Decide, (g_Body[client].id << 8) | client);
}

/** 玩家或刷特插件的正常出生事件，虚体等实际出鬼。 */
public void SIM_Spawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!SIM_Client(client)) return;
    View_Forget(client);
    Acid_Forget(client);
    if (GetClientTeam(client) == 3 && GetEntProp(client, Prop_Send, "m_zombieClass") > CHARGER)
        SIM_Forget(client);
    else
        SIM_Birth(client);
}

/** 出鬼与出生回调共用身份判定。 */
public void L4D_OnMaterializeFromGhost(int client)
{
    SIM_Birth(client);
}

/** 回到虚体时归还活体名额，刚死亡者的短期来源保留至下次出生。 */
public void L4D_OnEnterGhostState(int client)
{
    if (SIM_Client(client) && !g_Body[client].dead && !g_Body[client].arriving) SIM_Forget(client);
}

/** 从实际死亡到延迟的原生死亡效果之间，仅保留本次身体的来源。 */
public void SIM_Death(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!SIM_Client(client)) return;
    // 其他插件可能在更早的死亡回调里让同一连接复活。
    if (IsPlayerAlive(client) && GetEntProp(client, Prop_Data, "m_iHealth") > 0) return;
    View_Forget(client);
    Acid_Forget(client);
    if (g_Body[client].serial != GetClientSerial(client) || g_Body[client].dead) return;
    SIM_Retire(client);
    g_Body[client].dead = true;
    g_Body[client].arriving = false;
    g_Body[client].pending = false;
    g_Body[client].deathUntil = GetTickedTime() + 0.5;
}

/** 先给同帧接管事件留出迁移机会，再确认原身体已离队。 */
public void SIM_LeftFrame(any ticket)
{
    int client = ticket & 255;
    if (ticket == SIM_Ticket(client) && g_Body[client].leaving) SIM_Forget(client);
}

/** 离开感染者队伍后不继续产生技能效果。 */
public void SIM_Team(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!SIM_Client(client)) return;
    View_Forget(client);
    Acid_Forget(client);
    if (event.GetInt("team") == 3 || g_Body[client].id == 0 || g_Body[client].leaving) return;
    SIM_Retire(client);
    g_Body[client].leaving = true;
    RequestFrame(SIM_LeftFrame, SIM_Ticket(client));
}

/** 迁移同一具身体及消耗，普通结果和待判定快照也随接管移动。 */
void SIM_Handoff(int from, int to)
{
    if (!SIM_Client(from) || !SIM_Client(to) || from == to) return;
    Acid_Forget(from);
    Acid_Forget(to);
    int kind = SIM_Kind(to);
    if (g_Body[from].id != 0 && !g_Body[from].dead && g_Body[from].serial == GetClientSerial(from)
        && (kind == g_Body[from].kind || (kind == 0 && !SIM_Survivor(to))))
    {
        SIM_Forget(to);
        SIM_Tint(from, false);
        g_Body[to] = g_Body[from];
        Body empty;
        g_Body[from] = empty;
        g_Body[to].serial = GetClientSerial(to);
        g_Body[to].boundAt = ++g_Generation;
        if (g_Body[to].mutant && g_Body[to].leaving)
        {
            g_Total++;
            g_Live[g_Body[to].kind]++;
        }
        g_Body[to].leaving = false;
        g_Body[to].tinted = false;
        g_Body[to].arriving = kind == 0;
        if (g_Body[to].arriving) RequestFrame(SIM_ArriveFrame, SIM_Ticket(to));
        else if (g_Body[to].mutant) SIM_Tint(to, true, true);
    }
    View_Handoff(from, to);
}

/** 双向真人/BOT 接管都走同一条迁移路径。 */
public void SIM_Replace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    if (StrEqual(name, "player_bot_replace")) SIM_Handoff(player, bot);
    else SIM_Handoff(bot, player);
}

/** 冲刺开始和结束事件只作边界，实际能力位及速度决定保护是否生效。 */
public void SIM_ChargeEvent(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (SIM_Client(client) && g_Body[client].kind == CHARGER)
        g_Body[client].stopped = StrEqual(name, "charger_charge_end");
}

/** 排除原地砸击、能力已结束和水平静止的情况。 */
bool SIM_Charging(int client)
{
    if (!SIM_Source(client, CHARGER) || g_Body[client].stopped
        || SIM_Link(client, "m_pummelVictim") > 0) return false;
    int ability = SIM_Link(client, "m_customAbility");
    if (ability <= MaxClients || !IsValidEntity(ability) || !HasEntProp(ability, Prop_Send, "m_isCharging")
        || !GetEntProp(ability, Prop_Send, "m_isCharging") || !HasEntProp(client, Prop_Data, "m_vecVelocity"))
        return false;
    float speed[3];
    GetEntPropVector(client, Prop_Data, "m_vecVelocity", speed);
    return speed[0] * speed[0] + speed[1] * speed[1] > 1.0;
}

/** 新扑击在引擎结算落地伤害之前，先取消上一次压制的挠击资格。 */
public Action L4D_OnPouncedOnSurvivor(int victim, int attacker)
{
    if (SIM_Source(attacker, HUNTER)) g_Body[attacker].pounce = 0;
    return Plugin_Continue;
}

/** 记录成功扑中时刻，把落地当帧与后续持续挠击分开。 */
public void L4D_OnPouncedOnSurvivor_Post(int victim, int attacker)
{
    // 多特服可在出生当帧立即触发扑击。此处仅记时，伤害入口仍要求已判定为变异。
    if (SIM_Kind(attacker) == HUNTER && g_Body[attacker].kind == HUNTER
        && g_Body[attacker].serial == GetClientSerial(attacker) && SIM_Survivor(victim))
        g_Body[attacker].pounce = GetGameTickCount() + 1;
}

/** 仅在双向压制关系完整时放大原生爪击，排除其他伤害来源。 */
bool SIM_Scratch(int victim, int attacker, int inflictor, int weapon, int type)
{
    if (!SIM_Source(attacker, HUNTER) || !SIM_Survivor(victim)
        || g_Body[attacker].pounce == 0 || GetGameTickCount() < g_Body[attacker].pounce
        || SIM_Link(attacker, "m_pounceVictim") != victim
        || SIM_Link(victim, "m_pounceAttacker") != attacker) return false;
    if (weapon > MaxClients && IsValidEntity(weapon))
    {
        char classname[32];
        GetEntityClassname(weapon, classname, sizeof(classname));
        return StrEqual(classname, "weapon_hunter_claw") && (type & (DMG_SLASH | DMG_CLUB)) != 0;
    }
    return inflictor == attacker && (type == DMG_GENERIC || type == DMG_SLASH || type == DMG_CLUB);
}

/** 原生酸伤仅确认接触。对冲刺与压制只修改原始回调，不创建额外伤害。 */
public Action SIM_Damage(int victim, int &attacker, int &inflictor, float &damage, int &type,
                         int &weapon, float force[3], float position[3])
{
    if ((type & (DMG_RADIATION | DMG_ENERGYBEAM)) != 0) Acid_Contact(victim, inflictor);
    if (!(damage > 0.0)) return Plugin_Continue;
    if (g_Live[CHARGER] > 0 && SIM_Charging(victim))
    {
        float multiplier = g_Body[victim].damageTaken;
        if (multiplier >= 1.0) return Plugin_Continue;
        damage *= multiplier;
        return multiplier == 0.0 ? Plugin_Handled : Plugin_Changed;
    }
    if (g_Live[HUNTER] > 0 && SIM_Scratch(victim, attacker, inflictor, weapon, type)
        && g_Body[attacker].scratch > 1.0)
    {
        damage *= g_Body[attacker].scratch;
        return Plugin_Changed;
    }
    return Plugin_Continue;
}

/** 扣血前按实际剩余实血判断致命伤。只有双向控制尚在时才消耗一次。 */
public Action SIM_Alive(int victim, int &attacker, int &inflictor, float &damage, int &type,
                        int &weapon, float force[3], float position[3])
{
    if (g_Live[SMOKER] == 0 || !SIM_Source(victim, SMOKER) || g_Body[victim].saves <= 0)
        return Plugin_Continue;
    int target = SIM_Link(victim, "m_tongueVictim");
    if (!SIM_Survivor(target) || SIM_Link(target, "m_tongueOwner") != victim) return Plugin_Continue;
    int health = GetEntProp(victim, Prop_Data, "m_iHealth");
    if (health <= 0 || !(damage >= float(health))) return Plugin_Continue;
    g_Body[victim].saves--;
    damage = float(health - 1);
    return Plugin_Changed;
}

// 实体来源独立于存活名额。只记录原生酸弹和池，不创建实体或更改伤害。
#define ACID_CONTACT_WINDOW 0.35

enum struct AcidSource
{
    int entity;
    int ref;
    int generation;
    bool projectile;
    int thrower;
    int origin;         // 0 尚未取得所有者，1 变异，-1 普通
}

enum struct AcidTouch
{
    int ref;
    float expires;
}

enum struct AcidMovement
{
    int serial;
    ArrayList pools;
    float baseline;
    float written;
    int position;
}

ArrayList g_AcidSources;
AcidMovement g_AcidMove[MAXPLAYERS + 1];
int g_AcidClients[MAXPLAYERS + 1];
int g_AcidCount;

/** 创建来源表。每名生还者的接触表只在第一次受到变异酸伤时建立。 */
void Acid_Init()
{
    g_AcidSources = new ArrayList(sizeof(AcidSource));
}

/** 从活跃列表常数时间移除。仅恢复同一连接上仍为本插件所写的速度。 */
void Acid_Forget(int client)
{
    if (client < 1 || client > MAXPLAYERS || g_AcidMove[client].pools == null) return;
    int position = g_AcidMove[client].position;
    int last = g_AcidClients[--g_AcidCount];
    g_AcidClients[position] = last;
    g_AcidMove[last].position = position;
    delete g_AcidMove[client].pools;

    if (SIM_Client(client) && GetClientSerial(client) == g_AcidMove[client].serial
        && g_AcidMove[client].written != g_AcidMove[client].baseline
        && GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue") == g_AcidMove[client].written)
        SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_AcidMove[client].baseline);
}

/** 换图、回合结束或卸载时撤销全部接触，旧帧只能凭已登记的引用写入。 */
void Acid_Clear()
{
    while (g_AcidCount > 0) Acid_Forget(g_AcidClients[g_AcidCount - 1]);
    if (g_AcidSources != null) g_AcidSources.Clear();
}

/** 仅处理此人近期实际接触的池。任意一个有效池即可维持同一份倍率。 */
void Acid_Update(int client, float now, int removed = INVALID_ENT_REFERENCE)
{
    if (!SIM_Survivor(client) || g_AcidMove[client].serial != GetClientSerial(client))
    {
        Acid_Forget(client);
        return;
    }
    ArrayList pools = g_AcidMove[client].pools;
    AcidTouch touch;
    for (int i = pools.Length - 1; i >= 0; i--)
    {
        pools.GetArray(i, touch, sizeof(touch));
        if (touch.ref == removed || touch.expires <= now || EntRefToEntIndex(touch.ref) <= MaxClients)
            pools.Erase(i);
    }
    if (pools.Length == 0)
    {
        Acid_Forget(client);
        return;
    }

    // 外部改写视为新的移速基线。热改直接重算，倍率为零时也无需做除法。
    float current = GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue");
    if (current != g_AcidMove[client].written) g_AcidMove[client].baseline = current;
    float factor = g_SpitSpeed.FloatValue;
    float speed = g_AcidMove[client].baseline;
    if (factor >= 0.0 && factor <= 1.0) speed *= factor;
    g_AcidMove[client].written = speed;
    if (current != speed) SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", speed);
}

/** 没有接触时不遍历玩家或实体。倒序访问允许当前项被末项替换。 */
void Acid_Frame()
{
    if (g_AcidCount == 0) return;
    float now = GetTickedTime();
    for (int i = g_AcidCount - 1; i >= 0; i--)
        Acid_Update(g_AcidClients[i], now);
}

/** SDKHooks 可能传入实体索引或引用。毁池立即撤销对应接触，其余池仍有效。 */
void Acid_Destroyed(int entity)
{
    if (g_AcidSources == null || g_AcidSources.Length == 0) return;
    int index = g_AcidSources.FindValue(entity, AcidSource::entity);
    if (index < 0) index = g_AcidSources.FindValue(entity, AcidSource::ref);
    if (index < 0) return;
    AcidSource source;
    g_AcidSources.GetArray(index, source, sizeof(source));
    g_AcidSources.Erase(index);
    if (source.projectile || source.origin != 1 || g_AcidCount == 0) return;
    float now = GetTickedTime();
    for (int i = g_AcidCount - 1; i >= 0; i--)
        Acid_Update(g_AcidClients[i], now, source.ref);
}

/** 兼容投射物与酸池不同的属性表，不按距离猜测来源。 */
int Acid_Owner(int entity, const char[] property)
{
    if (HasEntProp(entity, Prop_Send, property)) return GetEntPropEnt(entity, Prop_Send, property);
    if (HasEntProp(entity, Prop_Data, property)) return GetEntPropEnt(entity, Prop_Data, property);
    return -1;
}

/** 迟到的所有者不能指向实体创建后的新生命或接管者。同一绑定尚待判定时留给延迟帧。 */
int Acid_FromBody(int owner, int generation)
{
    if (!SIM_Client(owner) || g_Body[owner].id <= 0 || g_Body[owner].boundAt > generation) return -1;
    if (g_Body[owner].pending || g_Body[owner].arriving) return 0;
    return SIM_Source(owner, SPITTER, true) ? 1 : -1;
}

/** 池只提供客户端时，旧生命尚在飞行的普通酸弹可能借用新生命身份，歧义时不减速。 */
bool Acid_Ambiguous(int owner)
{
    for (int i = g_AcidSources.Length - 1; i >= 0; i--)
    {
        if (g_AcidSources.Get(i, AcidSource::thrower) == owner
            && g_AcidSources.Get(i, AcidSource::generation) < g_Body[owner].boundAt
            && g_AcidSources.Get(i, AcidSource::origin) != 1)
            return true;
    }
    return false;
}

/** 在首次取得明确归属时锁定。投射物飞行期间换控、死亡不改变已认领的来源。 */
bool Acid_Resolve(int index, int owner = -1)
{
    AcidSource source;
    g_AcidSources.GetArray(index, source, sizeof(source));
    if (source.origin != 0) return source.origin == 1;
    if (owner <= 0 && source.projectile) owner = Acid_Owner(source.entity, "m_hThrower");
    if (owner <= MaxClients)
    {
        int linked = Acid_Owner(source.entity, "m_hOwnerEntity");
        if (owner <= 0 || (!source.projectile && linked > MaxClients && IsValidEntity(linked)
            && g_AcidSources.FindValue(EntIndexToEntRef(linked), AcidSource::ref) >= 0)) owner = linked;
    }
    if (owner <= 0) return false;

    if (owner <= MaxClients)
    {
        source.origin = Acid_FromBody(owner, source.generation);
        if (source.projectile) g_AcidSources.Set(index, owner, AcidSource::thrower);
        else if (source.origin == 1 && Acid_Ambiguous(owner)) source.origin = -1;
    }
    else
    {
        if (source.projectile || !IsValidEntity(owner)) return false;
        int parent = g_AcidSources.FindValue(EntIndexToEntRef(owner), AcidSource::ref);
        if (parent < 0 || !g_AcidSources.Get(parent, AcidSource::projectile)) return false;
        // 酸池生成时可能早于酸弹的延迟复核。只沿着池到酸弹这一级追溯。
        Acid_Resolve(parent);
        source.origin = g_AcidSources.Get(parent, AcidSource::origin);
    }
    g_AcidSources.Set(index, source.origin, AcidSource::origin);
    return source.origin == 1;
}

/** 实体可能在 SpawnPost 之后才写入所有者，延迟帧只接受同一个有效引用。 */
public void Acid_Deferred(any ref)
{
    if (g_AcidSources == null || EntRefToEntIndex(ref) <= MaxClients) return;
    int index = g_AcidSources.FindValue(ref, AcidSource::ref);
    if (index >= 0) Acid_Resolve(index);
}

/** 优先在生成时确定来源，不依赖首次酸伤时原特感仍然存在。 */
public void Acid_Spawn(int entity)
{
    int ref = EntIndexToEntRef(entity);
    int index = g_AcidSources.FindValue(ref, AcidSource::ref);
    if (index < 0) return;
    Acid_Resolve(index);
    if (g_AcidSources.Get(index, AcidSource::origin) == 0) RequestFrame(Acid_Deferred, ref);
}

/** 有离开触碰通知时立即复核，未提供通知的构建仍按酸伤脉冲到期。 */
public void Acid_EndTouch(int entity, int client)
{
    if (client < 1 || client > MaxClients || g_AcidMove[client].pools == null) return;
    Acid_Update(client, GetTickedTime(), EntIndexToEntRef(entity));
}

/** 死亡酸可能在最后一只变异特感死亡后生成，不能按当前活体数跳过。 */
void Acid_Created(int entity, const char[] classname)
{
    if (entity <= MaxClients || g_AcidSources == null) return;
    if (classname[0] != 's' && classname[0] != 'i') return;
    AcidSource source;
    source.projectile = StrEqual(classname, "spitter_projectile");
    if (!source.projectile && !StrEqual(classname, "insect_swarm")) return;
    source.entity = entity;
    source.ref = EntIndexToEntRef(entity);
    if (source.ref == INVALID_ENT_REFERENCE) return;
    int old = g_AcidSources.FindValue(entity, AcidSource::entity);
    if (old >= 0)
    {
        if (g_AcidSources.Get(old, AcidSource::ref) == source.ref) return;
        Acid_Destroyed(entity);
    }
    source.generation = g_Generation;
    g_AcidSources.PushArray(source, sizeof(source));
    SDKHook(entity, SDKHook_SpawnPost, Acid_Spawn);
    if (!source.projectile) SDKHookEx(entity, SDKHook_EndTouchPost, Acid_EndTouch);
}

/** Spread 的第二个参数是正在扩散的实体。只读取已登记的酸池，不接管扩散。 */
public Action L4D2_OnSpitSpread(int owner, int pool, float &x, float &y, float &z)
{
    if (g_AcidSources == null || pool <= MaxClients || !IsValidEntity(pool)) return Plugin_Continue;
    int index = g_AcidSources.FindValue(EntIndexToEntRef(pool), AcidSource::ref);
    if (index >= 0 && !g_AcidSources.Get(index, AcidSource::projectile)) Acid_Resolve(index, owner);
    return Plugin_Continue;
}

/** 以伤害实体确认接触，每人每池只续期一条记录，不改变原生伤害。 */
void Acid_Contact(int victim, int inflictor)
{
    if (g_AcidSources == null || inflictor <= MaxClients || !IsValidEntity(inflictor)
        || !SIM_Survivor(victim)) return;
    int ref = EntIndexToEntRef(inflictor);
    int index = g_AcidSources.FindValue(ref, AcidSource::ref);
    if (index < 0 || g_AcidSources.Get(index, AcidSource::projectile) || !Acid_Resolve(index)) return;
    int serial = GetClientSerial(victim);
    if (g_AcidMove[victim].serial != serial) Acid_Forget(victim);
    if (g_AcidMove[victim].pools == null)
    {
        g_AcidMove[victim].pools = new ArrayList(sizeof(AcidTouch));
        g_AcidMove[victim].serial = serial;
        g_AcidMove[victim].position = g_AcidCount;
        g_AcidClients[g_AcidCount++] = victim;
        g_AcidMove[victim].baseline = GetEntPropFloat(victim, Prop_Send, "m_flLaggedMovementValue");
        g_AcidMove[victim].written = g_AcidMove[victim].baseline;
    }
    ArrayList pools = g_AcidMove[victim].pools;
    float now = GetTickedTime();
    AcidTouch touch;
    touch.ref = ref;
    touch.expires = now + ACID_CONTACT_WINDOW;
    int contact = pools.FindValue(ref, AcidTouch::ref);
    if (contact < 0) pools.PushArray(touch, sizeof(touch));
    else pools.SetArray(contact, touch, sizeof(touch));
    Acid_Update(victim, now);
}

// Fade 的时间单位为 1/512 秒。使用短时遮罩，绝不向玩家发送全局清屏标志。
#define VIEW_HOLD_TICKS 101
#define VIEW_REFRESH 0.125

enum struct SIM_View
{
    int serial;
    int slot;
    int rider;
    int riderSerial;
    int riderLife;
    int probes;
    bool masked;
    float nextFade;
    float expires;
    float nextPaint;
    int color[4];
    float roll;
    bool ownsRoll;
    float originalRoll;
    float appliedRoll;
}

SIM_View g_View[MAXPLAYERS + 1];
int g_ViewClients[MAXPLAYERS + 1];
int g_ViewCount;

/** 仅发送给当前受害者。短时续发让卸载、换控和解除骑乘都无需清除其他 Fade。 */
void View_Fade(int client, const int color[4], int hold)
{
    Handle message = StartMessageOne("Fade", client, USERMSG_RELIABLE);
    if (message == null) return;
    if (GetUserMessageType() == UM_Protobuf)
    {
        Protobuf data = UserMessageToProtobuf(message);
        data.SetInt("duration", 1);
        data.SetInt("hold_time", hold);
        data.SetInt("flags", 0x0002);
        data.SetColor("clr", color);
    }
    else
    {
        BfWriteShort(message, 1);
        BfWriteShort(message, hold);
        BfWriteShort(message, 0x0002);
        for (int i = 0; i < 4; i++) BfWriteByte(message, color[i]);
    }
    EndMessage();
}

/** 仅归还最后一次写入的横滚，保留原横滚及玩家此刻的水平、俯仰视角。 */
void View_Roll(int client, bool restore)
{
    if (!g_View[client].ownsRoll && restore) return;
    float eyes[3];
    if (!GetClientEyeAngles(client, eyes)) return;
    if (g_View[client].ownsRoll)
    {
        float delta = FloatAbs(eyes[2] - g_View[client].appliedRoll);
        if (delta > 0.25 && FloatAbs(delta - 360.0) > 0.25)
        {
            // 其他来源已接手横滚，本次胆汁不再争写。
            g_View[client].ownsRoll = false;
            g_View[client].roll = 0.0;
            return;
        }
    }
    else g_View[client].originalRoll = eyes[2];

    g_View[client].ownsRoll = !restore;
    if (restore) eyes[2] = g_View[client].originalRoll;
    else
    {
        int draw = GetURandomInt() % 10;
        float amount = g_View[client].roll * float(draw % 5 + 1) / 5.0;
        eyes[2] = draw < 5 ? amount : -amount;
        g_View[client].appliedRoll = eyes[2];
    }
    TeleportEntity(client, NULL_VECTOR, eyes, NULL_VECTOR);
}

/** 用末项补位移出活跃列表，旧连接不会把视角写到复用槽位的新玩家。 */
void View_Forget(int client)
{
    if (client < 1 || client > MAXPLAYERS || g_View[client].slot == 0) return;
    int slot = g_View[client].slot;
    int last = g_ViewClients[g_ViewCount--];
    g_ViewClients[slot] = last;
    g_View[last].slot = slot;
    g_View[client].slot = 0;
    if (SIM_Client(client) && GetClientSerial(client) == g_View[client].serial && !IsFakeClient(client))
        View_Roll(client, true);
    SIM_View empty;
    if (g_View[client].slot == 0) g_View[client] = empty;
}

/** 回合结束、换图或卸载时仅撤销活跃玩家的自有效果。 */
void View_Clear()
{
    while (g_ViewCount > 0) View_Forget(g_ViewClients[g_ViewCount]);
}

/** 同一真人仅保留一份屏幕效果，重复命中刷新同一条目。 */
void View_Bind(int client)
{
    int serial = GetClientSerial(client);
    if (g_View[client].slot != 0 && g_View[client].serial == serial) return;
    View_Forget(client);
    g_View[client].serial = serial;
    g_View[client].slot = ++g_ViewCount;
    g_ViewClients[g_ViewCount] = client;
}

/** 骑乘解除后只恢复尚未到期的胆汁，黑屏期间不暂停计时。 */
void View_ReleaseRide(int client)
{
    g_View[client].rider = 0;
    g_View[client].riderSerial = 0;
    g_View[client].riderLife = 0;
    g_View[client].probes = 0;
    if (!g_View[client].masked) return;
    g_View[client].masked = false;
    g_View[client].nextFade = 0.0;
    g_View[client].nextPaint = 0.0;
}

/** 确认骑乘双方。首次回调和换控后允许引擎再用两帧写完关联属性。 */
bool View_Masked(int client, bool frame)
{
    int rider = g_View[client].rider;
    if (rider == 0)
    {
        // 真人接回正被骑乘的 BOT 时，原观众没有私人效果可迁移。
        if (g_View[client].probes == 0) return false;
        rider = SIM_Link(client, "m_jockeyAttacker");
        if (!SIM_Source(rider, JOCKEY) || g_Body[rider].shade <= 0)
        {
            if (frame) g_View[client].probes--;
            return false;
        }
        g_View[client].rider = rider;
        g_View[client].riderSerial = GetClientSerial(rider);
        g_View[client].riderLife = g_Body[rider].id;
    }
    if (SIM_Source(rider, JOCKEY) && GetClientSerial(rider) == g_View[client].riderSerial
        && g_Body[rider].id == g_View[client].riderLife
        && SIM_Link(client, "m_jockeyAttacker") == rider && SIM_Link(rider, "m_jockeyVictim") == client)
    {
        g_View[client].probes = 0;
        if (!g_View[client].masked)
        {
            g_View[client].masked = true;
            g_View[client].nextFade = 0.0;
            View_Roll(client, true);
        }
        return true;
    }
    if (g_View[client].probes == 0 || (frame && --g_View[client].probes == 0))
        View_ReleaseRide(client);
    return false;
}

/** 合并骑乘和胆汁，颜色、横滚每秒重选一次，续发遮罩不重复改变视角。 */
void View_Update(int client, float now, bool frame = false)
{
    if (!SIM_Survivor(client) || IsFakeClient(client) || GetClientSerial(client) != g_View[client].serial)
    {
        View_Forget(client);
        return;
    }
    if (View_Masked(client, frame))
    {
        if (now < g_View[client].nextFade) return;
        int black[4];
        black[3] = (g_Body[g_View[client].rider].shade * 255 + 50) / 100;
        g_View[client].nextFade = now + VIEW_REFRESH;
        View_Fade(client, black, VIEW_HOLD_TICKS);
        return;
    }
    // 已确认过的骑乘换控时，双向关系重建前不短暂插入胆汁画面。
    if (g_View[client].masked) return;
    if (now >= g_View[client].expires)
    {
        if (g_View[client].probes == 0) View_Forget(client);
        else View_Roll(client, true);
        return;
    }
    if (now >= g_View[client].nextPaint)
    {
        g_View[client].nextPaint = now + 1.0;
        g_View[client].nextFade = now;
        if (g_View[client].color[3] > 0)
            for (int i = 0; i < 3; i++) g_View[client].color[i] = GetURandomInt() & 255;
        View_Roll(client, g_View[client].roll <= 0.0);
    }
    if (g_View[client].color[3] == 0 || now < g_View[client].nextFade) return;
    int hold = RoundToCeil((g_View[client].expires - now) * 512.0) - 1;
    if (hold > VIEW_HOLD_TICKS) hold = VIEW_HOLD_TICKS;
    g_View[client].nextFade = now + VIEW_REFRESH;
    View_Fade(client, g_View[client].color, hold);
}

/** 只检查活跃受害者和短期候选，倒序遍历允许当前项被移除。 */
void View_Frame()
{
    if (g_ViewCount == 0) return;
    float now = GetTickedTime();
    for (int i = g_ViewCount; i > 0; i--)
        if (i <= g_ViewCount) View_Update(g_ViewClients[i], now, true);
}

/** 只接收确实命中的变异胆汁，包括爆炸；每次从本次命中重新计时。 */
public void L4D_OnVomitedUpon_Post(int victim, int attacker, bool boomerExplosion)
{
    if (!SIM_Source(attacker, BOOMER, boomerExplosion) || !SIM_Survivor(victim) || IsFakeClient(victim)
        || g_Body[attacker].seconds <= 0.0 || (g_Body[attacker].color == 0 && g_Body[attacker].roll <= 0.0))
        return;
    View_Bind(victim);
    float now = GetTickedTime();
    g_View[victim].expires = now + g_Body[attacker].seconds;
    g_View[victim].color[3] = g_Body[attacker].color;
    g_View[victim].roll = g_Body[attacker].roll;
    g_View[victim].nextPaint = now;
    View_Update(victim, now);
}

/** 骑乘开始仅登记受害真人，遮挡为零时不打断胆汁。 */
void View_StartRide(int victim, int attacker)
{
    // 刚出生即骑乘时先登记待查对象，只有确认变异和双向关系后才会发送遮罩。
    bool pending = SIM_Client(attacker) && g_Body[attacker].pending && g_Body[attacker].kind == JOCKEY;
    if ((!pending && !SIM_Source(attacker, JOCKEY)) || g_Body[attacker].shade <= 0
        || !SIM_Survivor(victim) || IsFakeClient(victim)) return;
    View_Bind(victim);
    g_View[victim].rider = attacker;
    g_View[victim].riderSerial = GetClientSerial(attacker);
    g_View[victim].riderLife = g_Body[attacker].id;
    g_View[victim].probes = 2;
    View_Update(victim, GetTickedTime());
}

/** 只有未被拦截的实际骑乘回调可以创建新遮挡。 */
public void L4D2_OnJockeyRide_Post(int victim, int attacker)
{
    View_StartRide(victim, attacker);
}

/** 只响应与当前双方匹配的结束事件，缺失事件时由双向关系复核兜底。 */
public void View_RideEnd(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    int rider = GetClientOfUserId(event.GetInt("userid"));
    if (!SIM_Client(victim) || !SIM_Client(rider) || rider != g_View[victim].rider
        || g_View[victim].riderSerial != GetClientSerial(rider)) return;
    View_ReleaseRide(victim);
    View_Update(victim, GetTickedTime());
}

/** 切换控制者不转交个人胆汁。感染者换控仅重认现有骑乘关系。 */
void View_Handoff(int from, int to)
{
    View_Forget(from);
    View_Forget(to);
    if (SIM_Source(to, JOCKEY))
    {
        int victim = SIM_Link(to, "m_jockeyVictim");
        if (SIM_Survivor(victim)) View_StartRide(victim, to);
        for (int i = g_ViewCount; i > 0; i--)
        {
            int other = g_ViewClients[i];
            if (from > 0 && g_View[other].rider == from && g_View[other].riderLife == g_Body[to].id)
                View_StartRide(other, to);
        }
    }
    else if (g_Live[JOCKEY] > 0 && SIM_Survivor(to) && !IsFakeClient(to))
    {
        View_Bind(to);
        g_View[to].probes = 2;
        View_Update(to, GetTickedTime());
    }
}


/** 只允许在 L4D2 服务器加载。 */
public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int maxlength)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, maxlength, "特感概率变异仅支持 L4D2。");
        return APLRes_SilentFailure;
    }
    return APLRes_Success;
}

/** 注册出生、实际接管、伤害和视角入口，热加载时不给已存在的身体补抽。 */
public void OnPluginStart()
{
    SIM_Config();
    Acid_Init();
    HookEvent("round_start", SIM_Round);
    HookEvent("round_end", SIM_Round);
    HookEvent("player_spawn", SIM_Spawn);
    HookEvent("player_death", SIM_Death, EventHookMode_Pre);
    HookEvent("player_team", SIM_Team);
    HookEvent("player_bot_replace", SIM_Replace);
    HookEvent("bot_player_replace", SIM_Replace);
    HookEvent("charger_charge_start", SIM_ChargeEvent);
    HookEvent("charger_charge_end", SIM_ChargeEvent);
    HookEvent("jockey_ride_end", View_RideEnd);
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!SIM_Client(client)) continue;
        OnClientPutInServer(client);
        SIM_Birth(client, false);
    }
}

/** 配置首次执行前出现的身体保持普通。 */
public void OnConfigsExecuted()
{
    g_Configured = true;
}

/** 同一连接只装一组伤害回调，SDKHooks 在断开时自动解绑。 */
public void OnClientPutInServer(int client)
{
    SIM_Forget(client);
    SDKHook(client, SDKHook_OnTakeDamage, SIM_Damage);
    SDKHook(client, SDKHook_OnTakeDamageAlive, SIM_Alive);
}

/** 先撤销本连接持有的视觉及移动倍率，再清理身体。 */
public void OnClientDisconnect(int client)
{
    View_Forget(client);
    Acid_Forget(client);
    SIM_Forget(client);
}

/** 只有确认是原生酸液实体后才进入追踪。 */
public void OnEntityCreated(int entity, const char[] classname)
{
    Acid_Created(entity, classname);
}

/** 池销毁时立即重新核对接触者。 */
public void OnEntityDestroyed(int entity)
{
    Acid_Destroyed(entity);
}

/** 没有受影响玩家时两个更新器都直接返回。 */
public void OnGameFrame()
{
    View_Frame();
    Acid_Frame();
}

/** 清洗全部自有效果，旧帧令牌不能认领新回合。 */
void SIM_Clear()
{
    View_Clear();
    Acid_Clear();
    for (int client = 1; client <= MaxClients; client++)
        SIM_Forget(client);
}

/** 重开与回合结束都不让效果跨回合结转。 */
public void SIM_Round(Event event, const char[] name, bool dontBroadcast)
{
    g_RoundEnded = StrEqual(name, "round_end");
    SIM_Clear();
}

/** 地图初始时等待本图配置。 */
public void OnMapStart()
{
    g_RoundEnded = false;
}

/** 地图退出后拒绝旧地图的延迟登记。 */
public void OnMapEnd()
{
    g_Configured = false;
    g_RoundEnded = true;
    SIM_Clear();
}

/** 卸载时恢复仍属于本插件的染色、移动及横滚。 */
public void OnPluginEnd()
{
    SIM_Clear();
}
