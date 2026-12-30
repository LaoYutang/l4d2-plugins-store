// SPDX-License-Identifier: GPL-3.0-or-later
enum PlacementPath { Place_Engine, Place_Nav, Place_NotReady, Place_NavMiss, Place_NoAnchor, Place_Count }
PlacementPath g_LastPlacement;
bool g_StrictRejected;
static int s_Attempts[Place_Count], s_Found[Place_Count], s_Spawned[Place_Count], s_Rejected;
static float s_Times[128];
static int s_Samples, s_NextSample;
static const char s_PathNames[][] = { "引擎寻位", "导航区采样", "缓存未就绪，改用引擎", "采样未命中，改用引擎", "目标导航区或路线进度不可用" };

void ResetPlacementStats()
{
    for (int i = 0; i < view_as<int>(Place_Count); i++)
        s_Attempts[i] = s_Found[i] = s_Spawned[i] = 0;
    ResetRouteStats();
    s_Rejected = s_Samples = s_NextSample = 0;
}

void RecordPlacement(int client, int type, const float pos[3], bool found, bool spawned, float ms)
{
    int path = view_as<int>(g_LastPlacement);
    s_Attempts[path]++;
    if (found) s_Found[path]++;
    if (spawned) s_Spawned[path]++;
    if (g_StrictRejected) s_Rejected++;
    s_Times[s_NextSample] = ms;
    s_NextSample = (s_NextSample + 1) % sizeof(s_Times);
    if (s_Samples < sizeof(s_Times)) s_Samples++;
    if (g_QueueDebug.IntValue == 2)
    {
        float origin[3];
        GetClientAbsOrigin(client, origin);
        char map[96];
        GetCurrentMap(map, sizeof(map));
        LogMessage("[MS seek] map=%s mode=%d class=%s target=%d path=%d found=%d spawned=%d strictReject=%d distance=%.1f ms=%.3f teamFlow=%.2f spawnFlow=%.2f",
            map, LocatorMode(), g_ClassNames[type], GetClientUserId(client), path, found, spawned, g_StrictRejected,
            found ? GetVectorDistance(origin, pos) : -1.0, ms, g_FrontFlow, found ? g_CandidateFlow : -1.0);
    }
}

void PrintPlacementStats(int client)
{
    int spawnFailures;
    for (int i = 0; i < view_as<int>(Place_Count); i++)
    {
        spawnFailures += s_Found[i] - s_Spawned[i];
        ReplyToCommand(client, "[寻位] %s｜尝试 %d｜找到 %d｜生成 %d", s_PathNames[i], s_Attempts[i], s_Found[i], s_Spawned[i]);
    }
    ReplyToCommand(client, "[寻位] 非前方 %d｜区域或空间受限 %d｜路径失败 %d｜卡点冷却 %d｜隔墙清理 %d",
        g_FlowRejects, g_SpaceRejects, g_PathRejects, g_BadRejects, g_StallClears);
    if (s_Samples == 0) return;
    float sorted[sizeof(s_Times)];
    for (int i = 0; i < s_Samples; i++) sorted[i] = s_Times[i];
    SortFloats(sorted, s_Samples, Sort_Ascending);
    ReplyToCommand(client, "[寻位] 引擎生成失败 %d｜回退复检失败 %d｜近 %d 次耗时中位数 %.3fms，P95 %.3fms",
        spawnFailures, s_Rejected, s_Samples, sorted[(s_Samples-1)/2], sorted[(s_Samples*95+99)/100-1]);
}
