// SPDX-License-Identifier: GPL-3.0-or-later
// Only the presentation order is static. Defaults, bounds and values come
// from the registered ConVars. Preserve future ungrouped settings as well.
static const char s_Layout[][] =
{
    "@服务器 | 投票权限与直接应用",
    "l4d2_ms_vote_mode",
    "l4d2_ms_vote_gamemode",
    "l4d2_ms_vote_presets",
    "l4d2_ms_vote_number",
    "l4d2_ms_vote_time",
    "l4d2_ms_vote_advanced",
    "l4d2_ms_admin_direct",
    "@服务器 | 投票门槛和播报",
    "l4d2_ms_vote_percent",
    "l4d2_ms_vote_min_players",
    "l4d2_ms_vote_seconds",
    "l4d2_ms_vote_count_min",
    "l4d2_ms_vote_count_max",
    "l4d2_ms_vote_interval_min",
    "l4d2_ms_vote_interval_max",
    "l4d2_ms_depart_tips",
    "@导演 | 在场上限与人数调整",
    "l4d2_si_max",
    "l4d2_si_max_upper",
    "l4d2_si_player_scale",
    "l4d2_si_base_players",
    "l4d2_si_player_step",
    "l4d2_si_player_scale_count",
    "l4d2_si_count_bots",
    "l4d2_si_alive_scale",
    "l4d2_si_alive_scale_count",
    "@导演 | 复活、推进与出生范围",
    "l4d2_si_interval",
    "l4d2_si_quickregen",
    "l4d2_si_flow_travel",
    "l4d2_si_flow_override_mode",
    "l4d2_si_min_spawn_distance",
    "l4d2_si_spawn_range",
    "l4d2_si_obscured",
    "@导演 | 突变与特殊刷特规则",
    "l4d2_si_force_spawn",
    "l4d2_ms_active_challenge",
    "@导演 | 职业上限",
    "l4d2_ms_base_special_limit",
    "l4d2_si_dominator",
    "l4d2_si_limit_Smoker",
    "l4d2_si_limit_Boomer",
    "l4d2_si_limit_Hunter",
    "l4d2_si_limit_Spitter",
    "l4d2_si_limit_Jockey",
    "l4d2_si_limit_Charger",
    "@插件 | 在场上限、波量与人数调整",
    "ss_spawn_enabled",
    "ss_base_limit",
    "ss_base_limit_upper",
    "ss_first_wave_min",
    "ss_first_wave_max",
    "ss_wave_min",
    "ss_wave_max",
    "ss_wave_min_slots",
    "ss_player_scale",
    "ss_base_players",
    "ss_player_step",
    "ss_extra_limit",
    "ss_count_bots",
    "ss_count_dead",
    "ss_loss_per_death",
    "ss_count_spectators",
    "@插件 | 首波与补位节奏",
    "ss_first_time",
    "ss_spawn_way",
    "ss_wave_spawn_gap",
    "ss_wave_window",
    "ss_wave_recheck",
    "ss_wave_pattern",
    "ss_wave_second_at",
    "ss_wave_sync_wait",
    "ss_death_delay_min",
    "ss_death_delay_max",
    "ss_time_min",
    "ss_time_max",
    "ss_time_mode",
    "@插件 | 按游戏难度计时",
    "ss_time_by_difficulty",
    "ss_time_easy",
    "ss_time_normal",
    "ss_time_hard",
    "ss_time_expert",
    "@插件 | 出生点、路线进度与路径检查",
    "ss_locator_mode",
    "ss_path_check",
    "ss_repeat_stall_avoid",
    "ss_route_front",
    "ss_variable_pick",
    "ss_variable_close",
    "ss_variable_team",
    "ss_wave_separation",
    "ss_wave_spread_mode",
    "ss_locator_strict",
    "ss_locator_sparse",
    "ss_variable_visible",
    "ss_spawnrange_min",
    "ss_spawnrange_max",
    "ss_rush_distance",
    "@插件 | 分职业选点 · 围绕谁出生",
    "ss_catch_fast",
    "ss_catch_fast_distance",
    "ss_catch_slow",
    "ss_catch_slow_distance",
    "ss_catch_idle",
    "@通用特感行为 | 进攻、躲藏与追击",
    "l4d2_si_assault",
    "cm_AggressiveSpecials",
    "ss_attack_idle",
    "ss_attack_idle_seconds",
    "ss_attack_biled",
    "ss_attack_biled_window",
    "@通用特感行为 | 无威胁与卡住清理",
    "ss_clear_stuck",
    "ss_suicide_time",
    "@插件 | 服务器预留槽位与倒地保护",
    "ss_reserved_slots",
    "ss_pause_on_down",
    "ss_down_count",
    "@插件 | 坦克在场时的规则",
    "ss_spawn_tank_alive",
    "ss_tankstatus_action",
    "ss_tankstatus_limits",
    "ss_tankstatus_weights",
    "@插件 | 职业组合、配额与抽取策略",
    "ss_special_mode",
    "ss_random_type",
    "ss_scale_weights",
    "ss_repeat_penalty",
    "ss_control_limit",
    "ss_wave_class_limit",
    "ss_wave_control_limit",
    "ss_class_pick",
    "ss_wave_order",
    "ss_wave_pair_mode",
    "@插件 | 烟鬼 · smoker",
    "ss_smoker_limit",
    "ss_smoker_weight",
    "ss_smoker_mindist",
    "ss_smoker_maxdist",
    "ss_smoker_front",
    "ss_smoker_area",
    "@插件 | 胖子 · boomer",
    "ss_boomer_limit",
    "ss_boomer_weight",
    "ss_boomer_mindist",
    "ss_boomer_maxdist",
    "ss_boomer_front",
    "ss_boomer_area",
    "@插件 | 猎人 · hunter",
    "ss_hunter_limit",
    "ss_hunter_weight",
    "ss_hunter_mindist",
    "ss_hunter_maxdist",
    "ss_hunter_front",
    "ss_hunter_area",
    "@插件 | 口水 · spitter",
    "ss_spitter_limit",
    "ss_spitter_weight",
    "ss_spitter_mindist",
    "ss_spitter_maxdist",
    "ss_spitter_front",
    "ss_spitter_area",
    "@插件 | 猴子 · jockey",
    "ss_jockey_limit",
    "ss_jockey_weight",
    "ss_jockey_mindist",
    "ss_jockey_maxdist",
    "ss_jockey_front",
    "ss_jockey_area",
    "@插件 | 牛 · charger",
    "ss_charger_limit",
    "ss_charger_weight",
    "ss_charger_mindist",
    "ss_charger_maxdist",
    "ss_charger_front",
    "ss_charger_area",
    "@插件 | 提示与诊断",
    "ss_show_tips",
    "ss_queue_debug",
    "@启用模式 | 最后应用，先读取本文件的其他参数",
    "l4d2_ms_mode"
};

bool WriteConfigValue(File file, int index)
{
    ConVar cv = g_ConfigVars.Get(index);
    char key[64], value[192], note[384], initial[192], limits[80];
    cv.GetName(key, sizeof(key));
    cv.GetString(value, sizeof(value));
    cv.GetDefault(initial, sizeof(initial));
    g_ConfigNotes.GetString(index, note, sizeof(note));
    ReplaceString(value, sizeof(value), "\"", "");
    ReplaceString(value, sizeof(value), "\r", "");
    ReplaceString(value, sizeof(value), "\n", "");
    float lo, hi;
    if (cv == g_LocatorMode) strcopy(limits, sizeof(limits), "1、2、4");
    else if (cv == g_TankLimits || cv == g_TankWeights)
        Format(limits, sizeof(limits), "六个整数，各为 -1 至 %d", cv == g_TankLimits ? 32 : 10000);
    else if (cv.GetBounds(ConVarBound_Lower, lo) && cv.GetBounds(ConVarBound_Upper, hi))
    {
        if (lo == 0.0 && hi == 1.0) strcopy(limits, sizeof(limits), "0、1");
        else if (lo == float(RoundToFloor(lo))) Format(limits, sizeof(limits), "%.0f–%.0f", lo, hi);
        else Format(limits, sizeof(limits), "%.1f–%.0f", lo, hi);
    }
    else strcopy(limits, sizeof(limits), "见说明");
    return file.WriteLine("") && file.WriteLine("// %s", note)
        && file.WriteLine("// 默认值 %s  |  CFG 范围 %s", initial, limits)
        && file.WriteLine("%s \"%s\"", key, value);
}

bool WriteSettings(File file)
{
    if (!file.WriteLine("// 立牌特感管理 v%s | 全部 %d 项", VERSION, g_ConfigVars.Length)
        || !file.WriteLine("// 只改引号内的值。时间用秒，距离用游戏单位。0 和 -1 的含义按各项说明判断。")) return false;
    bool[] written = new bool[g_ConfigVars.Length];
    int heading;
    for (int i = 0; i < sizeof(s_Layout); i++)
    {
        if (s_Layout[i][0] == '@')
        {
            if (!file.WriteLine("") || !file.WriteLine("// ── %02d  %s ──", ++heading, s_Layout[i][1])) return false;
            continue;
        }
        int index = g_ConfigVars.FindValue(FindConVar(s_Layout[i]));
        if (index < 0 || written[index] || !WriteConfigValue(file, index)) return false;
        written[index] = true;
    }
    for (int i = 0; i < g_ConfigVars.Length; i++)
        if (!written[i] && !WriteConfigValue(file, i)) return false;
    return true;
}
