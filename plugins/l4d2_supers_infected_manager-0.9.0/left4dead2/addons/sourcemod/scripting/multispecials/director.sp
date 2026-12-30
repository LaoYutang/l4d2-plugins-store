// SPDX-License-Identifier: GPL-3.0-or-later

ConVar g_DirChallenge, g_DirBaseClass, g_DirForce, g_DirQuick, g_DirVisible;
ConVar g_DirPlayerScale, g_DirPlayerStep, g_DirAliveScale, g_DirAliveStep;
int g_DirActiveMax, g_DirClassLimit[CLASS_COUNT];
int g_DirGrowth, g_DirLoss;
ConVar g_DirUpper, g_DirBots, g_DirThreshold, g_DirStride;
BaseRange g_DirectorRange;
TeamPopulation g_DirectorTeam;

DeathPolicy DirectorDeathPolicy()
{
    // Preserve the legacy value 1 (deduct per death).
    switch (g_DirAliveScale.IntValue)
    {
        case 1: return DeductDead;
        case 2: return CountLiving;
    }
    return CountDead;
}
int g_DirChangedTime;
Handle g_DirTimer;
ArrayList g_ObscuredAdded;

void DirectorInit()
{
    g_DirChallenge = Setting("l4d2_ms_active_challenge", "1", "导演模式启用突变挑战规则。0 关闭，1 开启。部分终章会等到救援事件开始后再刷特。", 0.0, 1.0);
    g_DirBaseClass = Setting("l4d2_ms_base_special_limit", "2", "突变挑战使用的基础职业上限，对应游戏规则 cm_BaseSpecialLimit。", 0.0, 28.0);
    g_DirForce = Setting("l4d2_si_force_spawn", "0", "导演刷特策略。0 常规，1 锁定导演节奏，2 允许坦克在场时刷特。", 0.0, 2.0);
    g_DirQuick = Setting("l4d2_si_quickregen", "0", "导演模式加快补位。1 在常规特感机器人死亡后重置导演计时，口水除外，最多每 2 秒触发一次。0 关闭。", 0.0, 1.0);
    g_DirVisible = Setting("l4d2_si_obscured", "0", "导演模式放宽出生区域限制。1 将导航区标为可遮蔽，可能出现视野内出生。0 关闭。", 0.0, 1.0);
    g_DirPlayerScale = Setting("l4d2_si_player_scale", "0", "导演模式是否按生还者人数调整在场上限。0 固定使用基础值，1 按人数调整。旁观者始终不计。", 0.0, 1.0);
    g_DirPlayerStep = Setting("l4d2_si_player_scale_count", "2", "导演模式每满一档，额外增加的特感上限。", 0.0, 10.0);
    g_DirAliveScale = Setting("l4d2_si_alive_scale", "0", "导演模式的阵亡规则。0 阵亡者仍计入，1 计入后按阵亡人数扣减，2 只计存活者。", 0.0, 2.0);
    g_DirAliveStep = Setting("l4d2_si_alive_scale_count", "2", "导演阵亡规则为 1 时，每名阵亡者扣减的上限。仅人数超过基准且上限大于 4 时扣减，最低扣至 4。", 0.0, 10.0);
    g_DirAliveScale.SetBounds(ConVarBound_Upper, true, 2.0);
    g_DirUpper = Setting("l4d2_si_max_upper", "0", "导演模式的基础上限随机范围终点。0 或不高于起点时固定用起点，否则每回合随机一次。", 0.0, 28.0);
    g_DirBots = Setting("l4d2_si_count_bots", "0", "导演按人数调整时是否计入生还者机器人。0 不计，1 计入。", 0.0, 1.0);
    g_DirThreshold = Setting("l4d2_si_base_players", "4", "导演人数调整的基准人数。只有超过基准的部分才计算增量。", 1.0, 32.0);
    g_DirStride = Setting("l4d2_si_player_step", "1", "导演模式下，超过基准后每多几人算一档。未满一档不增加。", 1.0, 32.0);
    g_ObscuredAdded = new ArrayList();
}

void DirectorCounts()
{
    g_DirectorTeam.Read(g_DirBots.BoolValue);
    g_DirectorRange.Update(g_DirectorMax, g_DirUpper);
    int total = ScaledQuantity(g_DirectorTeam, g_DirectorRange.value, g_DirPlayerScale.BoolValue, DirectorDeathPolicy(),
        g_DirThreshold.IntValue, g_DirStride.IntValue, g_DirPlayerStep.FloatValue, g_DirAliveStep.IntValue, 28, g_DirGrowth, g_DirLoss);
    bool scaling = g_DirPlayerScale.BoolValue && (g_DirectorTeam.Count(DirectorDeathPolicy()) > g_DirThreshold.IntValue);
    g_DirActiveMax = total;
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        int scaled = (total - 1) / 6 + 1;
        g_DirClassLimit[i] = scaling ? scaled : g_DirectorClass[i].IntValue;
        if (scaling && scaled == 5 && (i == 1 || i == 3)) g_DirClassLimit[i] = 4;
    }

    // Hard Eight's bridge and Passing finales initialize with zero specials.
    char mode[32], map[64];
    g_GameMode.GetString(mode, sizeof(mode));
    if (g_DirChallenge.BoolValue && !g_FinaleLive && StrEqual(mode, "mutation4", false))
    {
        GetCurrentMap(map, sizeof(map));
        if (StrEqual(map, "c5m5_bridge") || StrEqual(map, "c6m3_port")) g_DirActiveMax = 0;
    }
}

void DirectorRefresh()
{
    DirectorCounts();
    DirectorSetVisibility(g_DirVisible.BoolValue);
    if (g_DirTimer == null)
        g_DirTimer = CreateTimer(1.5, TimerDirectorScale, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

public Action TimerDirectorScale(Handle timer)
{
    if (g_Active != Mode_Director)
    {
        g_DirTimer = null;
        return Plugin_Stop;
    }
    int old = g_DirActiveMax, oldQuota[CLASS_COUNT];
    for (int i = 0; i < CLASS_COUNT; i++) oldQuota[i] = g_DirClassLimit[i];
    DirectorCounts();
    bool changed = old != g_DirActiveMax;
    for (int i = 0; i < CLASS_COUNT && !changed; i++) changed = oldQuota[i] != g_DirClassLimit[i];
    if (changed) ApplyEngineRules();
    return Plugin_Continue;
}

void DirectorStop(bool mapStillLive)
{
    delete g_DirTimer;
    g_DirChangedTime = 0;
    if (mapStillLive) DirectorSetVisibility(false);
    else if (g_ObscuredAdded != null) g_ObscuredAdded.Clear();
}

void DirectorSetVisibility(bool enabled)
{
    if (g_ObscuredAdded == null) return;
    if (!enabled)
    {
        for (int i = 0; i < g_ObscuredAdded.Length; i++)
        {
            Address area = g_ObscuredAdded.Get(i);
            int flags = L4D_GetNavArea_SpawnAttributes(area);
            if (flags & NAV_SPAWN_OBSCURED) L4D_SetNavArea_SpawnAttributes(area, flags & ~NAV_SPAWN_OBSCURED);
        }
        g_ObscuredAdded.Clear();
        return;
    }
    if (g_ObscuredAdded.Length > 0) return;

    ArrayList areas = new ArrayList();
    L4D_GetAllNavAreas(areas);
    for (int i = 0; i < areas.Length; i++)
    {
        Address area = areas.Get(i);
        if (area == Address_Null) continue;
        int flags = L4D_GetNavArea_SpawnAttributes(area);
        if (flags & NAV_SPAWN_OBSCURED) continue;
        L4D_SetNavArea_SpawnAttributes(area, flags | NAV_SPAWN_OBSCURED);
        g_ObscuredAdded.Push(area);
    }
    delete areas;
}

void DirectorQuickRefill(int client)
{
    if (!g_DirQuick.BoolValue || !IsFakeClient(client) || GetClientTeam(client) != 3) return;
    int role = GetEntProp(client, Prop_Send, "m_zombieClass");
    if (role < 1 || role > CLASS_COUNT || role == 4) return;
    int now = RoundToFloor(GetGameTime());
    if (g_DirChangedTime > now) return;
    g_DirChangedTime = now + 2;
    L4D2_ExecVScriptCode("Director.ResetSpecialTimers();");
}
