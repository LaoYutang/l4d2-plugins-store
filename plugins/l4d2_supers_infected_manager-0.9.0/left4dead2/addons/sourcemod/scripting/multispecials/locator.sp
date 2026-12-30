// SPDX-License-Identifier: GPL-3.0-or-later
// Ordinary engine placement plus bounded NAV placement inspired by Neko modes.
#define NAV_CELL 512.0
#define NAV_BUILD_BATCH 192
#define NAV_TRIES 14

enum struct SpawnSpot
{
    float pos[3];
    Address area;
}

ConVar g_LocatorMode, g_VariableVisible, g_CatchFast, g_CatchSlow, g_CatchFastDist, g_CatchSlowDist;
ConVar g_StrictSpot, g_SparseScan;
ArrayList g_LocalBuckets;
int g_LocalBounds[4], g_LocalCursor, g_LocalRemaining;
ConVar g_CatchIdle, g_AttackIdle, g_IdleTargetTime, g_AttackBiled, g_BiledWindow;
ConVar g_RoleMin[CLASS_COUNT], g_RoleMax[CLASS_COUNT], g_RoleFront[CLASS_COUNT], g_RoleArea[CLASS_COUNT];
StringMap g_NavIndex;
ArrayList g_NavToRead, g_NavBuckets;
Handle g_NavTimer;
int g_NavReadAt;
bool g_NavReady;

char g_LocatorLabels[][] = {"引擎选点", "通用距离采样", "分职业选点"};

void LocatorInit()
{
    g_LocatorMode = Setting("ss_locator_mode", "1", "插件寻位方式。1 普通，2 噩梦，4 可变。3 为保留编号，请勿使用。", 1.0, 4.0);
    g_PathCheck = Setting("ss_path_check", "1", "所有插件寻位均可用。1 检查出生空间、地面、出口及通往目标的路径，0 关闭。严格前方仍单独判断。", 0.0, 1.0);
    g_RouteFront = Setting("ss_route_front", "0", "仅可变寻位。1 只在全体存活生还者的路线进度前方出生，含倒地者和机器人。无合格点则重试。0 使用职业视角偏好。", 0.0, 1.0);
    g_StrictSpot = Setting("ss_locator_strict", "0", "噩梦和可变寻位的最终落点复检。1 复查距离、空间和视线，0 关闭。严格前方开启时仍强制复检。", 0.0, 1.0);
    g_SparseScan = Setting("ss_locator_sparse", "0", "噩梦和可变寻位的采样优化。1 优先从非空导航网格采样，0 使用常规采样。", 0.0, 1.0);
    g_VariableVisible = Setting("ss_variable_visible", "0", "可变寻位是否允许在生还者视野内出生。0 禁止，1 允许。近距突袭不会自动打开此项。", 0.0, 1.0);
    g_CatchFast = Setting("ss_catch_fast", "1", "可变寻位优先以领跑者为参照。0 关闭，1 开启。严格前方开启时固定参考最靠前的可行动者。", 0.0, 1.0);
    g_CatchFastDist = Setting("ss_catch_fast_distance", "200", "领跑者至少领先队伍平均路线进度多少游戏单位，需开启领跑者选点。", 100.0, 10000.0);
    g_CatchSlow = Setting("ss_catch_slow", "0", "可变寻位优先以掉队者为参照。0 关闭，1 开启。严格前方开启时固定参考最靠前的可行动者。", 0.0, 1.0);
    g_CatchSlowDist = Setting("ss_catch_slow_distance", "400", "掉队者至少落后队伍平均路线进度多少游戏单位，需开启掉队者选点。", 100.0, 10000.0);
    g_CatchIdle = Setting("ss_catch_idle", "0", "可变寻位优先以近期未交战者为参照。0 关闭，1 开启。严格前方开启时忽略。", 0.0, 1.0);
    g_AttackIdle = Setting("ss_attack_idle", "0", "特感出生后优先追击附近未交战的生还者。0 关闭，1 开启。与出生选点分开设置。", 0.0, 1.0);
    g_IdleTargetTime = Setting("ss_attack_idle_seconds", "6", "生还者连续多少秒未造成或受到伤害时视为未交战。出生选点和追击共用。", 3.0, 15.0);
    g_AttackBiled = Setting("ss_attack_biled", "0", "优先追击附近沾到胆汁的生还者。0 关闭，1 开启。优先级高于未交战者。", 0.0, 1.0);
    g_BiledWindow = Setting("ss_attack_biled_window", "10", "沾到胆汁后保留追击优先级的秒数，需开启胆汁追击。", 1.0, 30.0);

    char name[64], classNote[192];
    for (int i = 0; i < CLASS_COUNT; i++)
    {
        Format(name, sizeof(name), "ss_%s_mindist", g_ClassNames[i]);
        Format(classNote, sizeof(classNote), "%s的可变寻位最近距离。以选点参照者为准，应低于最远距离。", g_ClassLabels[i]);
        g_RoleMin[i] = Setting(name, "500", classNote, 1.0, 5000.0);
        Format(name, sizeof(name), "ss_%s_maxdist", g_ClassNames[i]);
        Format(classNote, sizeof(classNote), "%s的可变寻位最远距离。以选点参照者为准，应高于最近距离。", g_ClassLabels[i]);
        g_RoleMax[i] = Setting(name, "2000", classNote, 1.0, 5000.0);
        Format(name, sizeof(name), "ss_%s_front", g_ClassNames[i]);
        Format(classNote, sizeof(classNote), "%s优先在参照者视角前方选点的概率。仅影响部分采样，严格路线前方开启时忽略。", g_ClassLabels[i]);
        g_RoleFront[i] = Setting(name, "50", classNote, 0.0, 100.0);
        Format(name, sizeof(name), "ss_%s_area", g_ClassNames[i]);
        Format(classNote, sizeof(classNote), "%s可用的导航区。0 仅限带遮蔽、威胁或战斗位置标记的区域，1 也可使用普通区域。", g_ClassLabels[i]);
        g_RoleArea[i] = Setting(name, "1", classNote, 0.0, 1.0);
    }
}

int LocatorMode()
{
    int mode = g_LocatorMode.IntValue;
    return mode == 2 || mode == 4 ? mode : 1;
}

void LocatorStop()
{
    delete g_NavTimer;
    delete g_NavToRead;
    if (g_NavBuckets != null)
    {
        for (int i = 0; i < g_NavBuckets.Length; i++)
        {
            ArrayList bucket = g_NavBuckets.Get(i);
            delete bucket;
        }
    }
    delete g_NavBuckets;
    delete g_NavIndex;
    delete g_LocalBuckets;
    g_NavReady = false;
}

void LocatorStart()
{
    if (LocatorMode() == 1 || g_NavReady || g_NavTimer != null || !g_MapLive) return;
    g_NavToRead = new ArrayList();
    L4D_GetAllNavAreas(g_NavToRead);
    if (g_NavToRead.Length == 0)
    {
        delete g_NavToRead;
        return;
    }
    g_NavIndex = new StringMap();
    g_NavBuckets = new ArrayList();
    g_NavReadAt = 0;
    g_NavTimer = CreateTimer(0.1, TimerReadNav, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

public Action TimerReadNav(Handle timer)
{
    char key[32];
    int bucketIndex;
    SpawnSpot spot;
    int bound = g_NavReadAt + NAV_BUILD_BATCH;
    if (bound > g_NavToRead.Length) bound = g_NavToRead.Length;
    for (; g_NavReadAt < bound; g_NavReadAt++)
    {
        spot.area = g_NavToRead.Get(g_NavReadAt);
        if (spot.area == Address_Null) continue;
        int flags = L4D_GetNavArea_SpawnAttributes(spot.area);
        if (flags & (NAV_SPAWN_PLAYER_START | NAV_SPAWN_CHECKPOINT | NAV_SPAWN_RESCUE_CLOSET | NAV_SPAWN_NO_MOBS))
            continue;

        L4D_GetNavAreaCenter(spot.area, spot.pos);
        Format(key, sizeof(key), "%d:%d", RoundToFloor(spot.pos[0] / NAV_CELL), RoundToFloor(spot.pos[1] / NAV_CELL));
        ArrayList bucket;
        if (g_NavIndex.GetValue(key, bucketIndex)) bucket = g_NavBuckets.Get(bucketIndex);
        else
        {
            bucket = new ArrayList(sizeof(SpawnSpot));
            bucketIndex = g_NavBuckets.Push(bucket);
            g_NavIndex.SetValue(key, bucketIndex);
        }
        bucket.PushArray(spot);
    }

    if (g_NavReadAt < g_NavToRead.Length) return Plugin_Continue;
    delete g_NavToRead;
    g_NavTimer = null;
    g_NavReady = true;
    return Plugin_Stop;
}

bool FindSpawnPosition(int &client, int type, int attempts, float pos[3], bool second)
{
    int mode = LocatorMode();
    g_LastPlacement = Place_Engine;
    g_StrictRejected = false;
    bool route = RouteFrontActive();
    if (!PrepareRoute(client, route))
    {
        g_LastPlacement = Place_NoAnchor;
        return false;
    }
    if (mode != 1)
    {
        LocatorStart();
        if (g_NavReady && FindNavPosition(client, type, mode, attempts, pos, route, second))
        {
            g_LastPlacement = Place_Nav;
            return true;
        }
        if (PathBudgetSpent())
        {
            g_LastPlacement = Place_Nav;
            return false;
        }
        g_LastPlacement = g_NavReady ? Place_NavMiss : Place_NotReady;
    }
    if (route) g_QueueDirection = 7;
    if (!L4D_GetRandomPZSpawnPosition(client, type + 1, 1, pos)) return false;
    pos[2] += 5.0;
    if (mode != 1 && (g_StrictSpot.BoolValue || route))
    {
        Address area = L4D2Direct_GetTerrorNavArea(pos, 48.0);
        if (!StrictPosition(client, type, mode, pos, area))
        {
            g_StrictRejected = true;
            return false;
        }
    }
    return RouteAllows(client, pos, route);
}

void PlacementDistances(int type, int mode, float &minimum, float &maximum)
{
    minimum = mode == 4 ? g_RoleMin[type].FloatValue : g_QueueMinDist.FloatValue;
    maximum = mode == 4 ? g_RoleMax[type].FloatValue : g_QueueMaxDist.FloatValue;
    if (minimum >= maximum) minimum = maximum * 0.75;
}

bool StrictPosition(int client, int type, int mode, const float pos[3], Address area)
{
    if (area == Address_Null) return false;
    int flags = L4D_GetNavArea_SpawnAttributes(area);
    if (flags & (NAV_SPAWN_PLAYER_START | NAV_SPAWN_CHECKPOINT | NAV_SPAWN_RESCUE_CLOSET | NAV_SPAWN_NO_MOBS)) return false;
    if (mode == 4 && !g_RoleArea[type].BoolValue && !(flags & (NAV_SPAWN_OBSCURED | NAV_SPAWN_THREAT | NAV_SPAWN_BATTLESTATION))) return false;
    float center[3];
    GetClientAbsOrigin(client, center);
    float distance = GetVectorDistance(center, pos);
    float minimum, maximum;
    PlacementDistances(type, mode, minimum, maximum);
    return distance >= minimum && distance <= maximum && SpawnHullClear(pos)
        && ((mode == 4 && g_VariableVisible.BoolValue) || !AnySurvivorSees(pos));
}

#define PICK_LIMIT 6

// A capped squared distance makes all sufficiently separated points equal.
// Stable ties preserve random sample order without another random draw.
float SeparationScore(const float origin[3])
{
    if (g_QueueWay.IntValue != Refill_Waves || !g_PointCount || !g_BatchSeparation) return 0.0;
    float score = float(g_BatchSeparation * g_BatchSeparation);
    for (int i = 0; i < g_PointCount; i++)
    {
        float d = GetVectorDistance(origin, g_BatchPoints[i], true);
        if (d < score) score = d;
    }
    return score;
}

bool CheckNavSpot(int client, int type, int mode, SpawnSpot spot, bool route, bool allowVisible, float pos[3])
{
    float test[3];
    test = spot.pos;
    test[2] += 8.0;
    if (g_StrictSpot.BoolValue || route)
    {
        test[2] += 5.0;
        if (!StrictPosition(client, type, mode, test, spot.area)) return false;
    }
    else
    {
        if (!SpawnHullClear(test) || (!allowVisible && AnySurvivorSees(test))) return false;
        test[2] += 5.0;
    }
    if (!RouteAllows(client, test, route)) return false;
    pos = test;
    return true;
}

int ActivePick()
{
    return g_QueueWay.IntValue == Refill_Waves ? g_BatchPick : g_VariablePick.IntValue;
}

// Transient positions from the same scan that builds the team axis.
// Only the prefix returned by TeamAxis is read during this request.
static float s_TeamFrame[MAXPLAYERS + 1][3];

int Coverage(const float origin[3], int members)
{
    if (members <= 1) return 0;
    int near;
    for (int i = 0; i < members; i++)
    {
        if (FloatAbs(s_TeamFrame[i][2] - origin[2]) > 160.0) continue;
        if (GetVectorDistance(s_TeamFrame[i], origin, true) > 900.0 * 900.0) continue;
        near++;
        if (near == 3) break;
    }
    return near;
}

// The horizontal axis points from the active team's centroid to the anchor.
// Leave it zero for solo play or ambiguous formations.
int TeamAxis(const float center[3], float axis[3], bool capture)
{
    int count;
    float sum[3], origin[3];
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!CanTargetSurvivor(i)) continue;
        GetClientAbsOrigin(i, origin);
        sum[0] += origin[0];
        sum[1] += origin[1];
        if (capture) s_TeamFrame[count] = origin;
        count++;
    }
    if (count <= 1) return count;
    sum[0] /= float(count);
    sum[1] /= float(count);
    sum[2] = center[2];
    float len = GetVectorDistance(sum, center);
    if (len < 64.0) return count;
    axis[0] = (center[0] - sum[0]) / len;
    axis[1] = (center[1] - sum[1]) / len;
    return count;
}

float FormationScore(int type, const float center[3], const float origin[3], const float axis[3])
{
    if (axis[0] == 0.0 && axis[1] == 0.0) return 50.0;
    float flat[3];
    flat = origin;
    flat[2] = center[2];
    float len = GetVectorDistance(flat, center);
    if (len <= 0.0) return 50.0;
    float u = ((flat[0] - center[0]) * axis[0] + (flat[1] - center[1]) * axis[1]) / len;
    if (u > 1.0) u = 1.0;
    if (u < -1.0) u = -1.0;
    if (type == 0) return 50.0 * (1.0 + u);
    if (type == 1 || type == 3) return 50.0 * (1.0 - u);
    if (type == 5) return 100.0 * FloatAbs(u);
    return 100.0 * (1.0 - FloatAbs(u));
}

float Preference(float deviation)
{
    float value = 1.0 - FloatAbs(deviation);
    return value > 0.0 ? value * 100.0 : 0.0;
}

float TacticalScore(int type, float ratio, float height, float lead, bool validFlow, float formation, bool closer)
{
    // Smoker, Boomer, Hunter, Spitter, Jockey, Charger.
    static const float range[] = {0.60, 0.25, 0.48, 0.40, 0.28, 0.30};
    static const float rise[] = {160.0, 0.0, 180.0, 80.0, 0.0, 0.0};
    static const float ahead[] = {4.0, 1.0, 3.0, 4.0, 2.0, 2.0};
    static const int weights[][] = {
        {25,35,25,15}, {40,25,15,20}, {25,30,20,25},
        {30,25,25,20}, {40,20,15,25}, {40,25,25,10}
    };
    float ideal = closer ? range[type] * 0.75 : range[type];
    float d = Preference(ratio - ideal);
    float h = Preference((height - rise[type]) / 320.0);
    float f = validFlow ? Preference((lead - ahead[type]) / 8.0) : 50.0;
    return (d * weights[type][0] + h * weights[type][1] + f * weights[type][2] + formation * weights[type][3]) * 0.01;
}

// Use the same current anchor for both vectors. Neither view angles nor
// direction preferences can change the strict route boundary.
float SpreadPenalty(const float center[3], const float origin[3], bool second)
{
    if (g_BatchSpread == 0 || !g_PointCount) return 0.0;
    float flat[3];
    flat = origin;
    flat[2] = center[2];
    float len = GetVectorDistance(flat, center);
    if (len < 64.0) return 0.0;
    float x = (flat[0] - center[0]) / len, y = (flat[1] - center[1]) / len;
    float same, prior;
    int recent;
    for (int i = g_PointCount - 1; i >= 0; i--)
    {
        bool own = g_PointSecond[i] == second;
        if (!own && (!second || g_BatchSpread != 2)) continue;
        if (own && recent >= 2) continue;
        if (own) recent++;
        flat = g_BatchPoints[i];
        flat[2] = center[2];
        float radius = GetVectorDistance(flat, center);
        if (radius < 64.0) continue;
        float u = (x * (flat[0] - center[0]) + y * (flat[1] - center[1])) / radius;
        if (u <= 0.5) continue;
        float overlap = u >= 1.0 ? 1.0 : u * 2.0 - 1.0;
        if (own && overlap > same) same = overlap;
        if (!own && overlap > prior) prior = overlap;
    }
    float penalty = same * 12.0 + prior * 8.0;
    return penalty > 16.0 ? 16.0 : penalty;
}

bool PickNavSpot(int client, int type, SpawnSpot candidates[PICK_LIMIT], int count,
    bool route, bool allowVisible, const float center[3], float middle, float pos[3], bool second)
{
    int order[PICK_LIMIT];
    float spread[PICK_LIMIT];
    float risk[PICK_LIMIT];
    bool avoid = RiskEnabled();
    float now = avoid ? GetGameTime() : 0.0;
    float space[PICK_LIMIT], offset[PICK_LIMIT], origin[3];
    bool tactical = ActivePick() == 2;
    bool waves = g_QueueWay.IntValue == Refill_Waves;
    bool closer = tactical && (waves ? g_BatchClose : g_CloseBias.BoolValue);
    bool team = tactical && (waves ? g_BatchTeam : g_TeamBias.BoolValue);
    int members, covered[PICK_LIMIT];
    float axis[3], reference, mapFlow, low, high;
    if (tactical)
    {
        members = TeamAxis(center, axis, team);
        reference = L4D2Direct_GetFlowDistance(client);
        mapFlow = route ? g_MaxRouteFlow : L4D2Direct_GetMapMaxFlowDistance();
        PlacementDistances(type, 4, low, high);
    }
    for (int i = 0; i < count; i++)
    {
        origin = candidates[i].pos;
        origin[2] += 13.0;
        space[i] = SeparationScore(origin);
        if (tactical)
        {
            float flow = L4D2Direct_GetTerrorNavAreaFlow(candidates[i].area);
            bool valid = mapFlow > 0.0 && mapFlow < 10000000.0 && reference >= 0.0 && reference <= mapFlow
                && flow >= 0.0 && flow <= mapFlow;
            float lead = valid ? 100.0 * (flow - reference) / mapFlow : 0.0;
            float ratio = high > low ? (GetVectorDistance(center, origin) - low) / (high - low) : 0.5;
            offset[i] = -TacticalScore(type, ratio, origin[2] - center[2], lead, valid, FormationScore(type, center, origin, axis), closer);
            if (team)
            {
                covered[i] = Coverage(origin, members);
                offset[i] -= 3.0 * float(covered[i]);
            }
            if (g_BatchSpread)
            {
                spread[i] = SpreadPenalty(center, origin, second);
                offset[i] += spread[i];
            }
        }
        else offset[i] = FloatAbs(GetVectorDistance(center, origin) - middle);
        if (avoid)
        {
            risk[i] = StallRisk(origin, now);
            offset[i] += risk[i] * (tactical ? 12.0 : 90.0);
        }
        int j = i;
        while (j > 0)
        {
            int prev = order[j-1];
            if (space[prev] > space[i] || (space[prev] == space[i] && offset[prev] <= offset[i])) break;
            order[j] = prev;
            j--;
        }
        order[j] = i;
    }
    for (int i = 0; i < count && !PathBudgetSpent(); i++)
    {
        int index = order[i];
        if (!CheckNavSpot(client, type, 4, candidates[index], route, allowVisible, pos)) continue;
        if (g_QueueDebug.IntValue == 2 && tactical)
            LogMessage("[MS tactical] class=%s score=%.1f separationSquared=%.0f rank=%d/%d batch=%d spread=%.1f risk=%.2f close=%d covered=%d",
                g_ClassNames[type], -offset[index], space[index], i + 1, count, second ? 2 : 1, spread[index], risk[index], closer, covered[index]);
        else if (avoid && g_QueueDebug.IntValue == 2)
            LogMessage("[MS ranked] class=%s rank=%d/%d risk=%.2f", g_ClassNames[type], i + 1, count, risk[index]);
        return true;
    }
    return false;
}

bool FindNavPosition(int client, int type, int mode, int attempts, float pos[3], bool route, bool second)
{
    float center[3], aim[3], facing[3], delta[3];
    GetClientAbsOrigin(client, center);
    if (!route && mode == 4)
    {
        GetClientEyeAngles(client, aim);
        aim[0] = aim[2] = 0.0;
        GetAngleVectors(aim, facing, NULL_VECTOR, NULL_VECTOR);
    }

    float minimum, maximum;
    PlacementDistances(type, mode, minimum, maximum);
    int minX = RoundToFloor((center[0] - maximum) / NAV_CELL);
    int maxX = RoundToFloor((center[0] + maximum) / NAV_CELL);
    int minY = RoundToFloor((center[1] - maximum) / NAV_CELL);
    int maxY = RoundToFloor((center[1] + maximum) / NAV_CELL);
    bool sparse = g_SparseScan.BoolValue;
    if (sparse) CollectLocalBuckets(minX, maxX, minY, maxY);
    bool front = !route && mode == 4 && GetRandomInt(1, 100) <= g_RoleFront[type].IntValue;
    bool allowVisible = mode == 4 && g_VariableVisible.BoolValue;
    char key[32];
    int bucketIndex;
    SpawnSpot spot;

    bool ranked = mode == 4 && ActivePick() > 0;
    SpawnSpot candidates[PICK_LIMIT];
    int count;
    float middle = (minimum + maximum) * 0.5;
    int tries = route ? NAV_TRIES * 2 : NAV_TRIES;
    for (int attempt = 0; attempt < tries; attempt++)
    {
        if (sparse)
        {
            if (!g_LocalBuckets.Length) break;
            bucketIndex = g_LocalBuckets.Get(GetRandomInt(0, g_LocalBuckets.Length-1));
        }
        else
        {
            Format(key, sizeof(key), "%d:%d", GetRandomInt(minX, maxX), GetRandomInt(minY, maxY));
            if (!g_NavIndex.GetValue(key, bucketIndex)) continue;
        }
        ArrayList bucket = g_NavBuckets.Get(bucketIndex);
        bucket.GetArray(GetRandomInt(0, bucket.Length - 1), spot);
        if (FloatAbs(spot.pos[2] - center[2]) > 320.0) continue;
        if (mode == 4 && !g_RoleArea[type].BoolValue
            && (L4D_GetNavArea_SpawnAttributes(spot.area) & (NAV_SPAWN_OBSCURED | NAV_SPAWN_THREAT | NAV_SPAWN_BATTLESTATION)) == 0)
            continue;

        float distance = GetVectorDistance(center, spot.pos);
        if (distance < minimum || distance > maximum) continue;
        if (route && !AheadOfTeam(spot.area))
        {
            g_FlowRejects++;
            continue;
        }
        if (!route && mode == 4 && attempts < 2 && attempt < NAV_TRIES / 2)
        {
            SubtractVectors(spot.pos, center, delta);
            if ((GetVectorDotProduct(delta, facing) >= 0.0) != front) continue;
        }
        if (ranked)
        {
            bool duplicate;
            for (int i = 0; i < count; i++)
            {
                if (spot.area != candidates[i].area && GetVectorDistance(spot.pos, candidates[i].pos, true) > 0.01) continue;
                duplicate = true;
                break;
            }
            if (duplicate) continue;
            candidates[count] = spot;
            count++;
            if (count < PICK_LIMIT) continue;
            if (PickNavSpot(client, type, candidates, count, route, allowVisible, center, middle, pos, second)) return true;
            // Continue with single samples using only the remaining original budget.
            ranked = false;
        }
        else if (CheckNavSpot(client, type, mode, spot, route, allowVisible, pos)) return true;
        if (PathBudgetSpent()) return false;
    }
    return ranked && count > 0 && PickNavSpot(client, type, candidates, count, route, allowVisible, center, middle, pos, second);
}

// Discover at most NAV_TRIES grid cells per request. A stable search rectangle
// is scanned once; moving the rectangle or changing maps invalidates the list.
void CollectLocalBuckets(int minX, int maxX, int minY, int maxY)
{
    int height = maxY - minY + 1;
    int cells = (maxX - minX + 1) * height;
    if (g_LocalBuckets == null || g_LocalBounds[0] != minX || g_LocalBounds[1] != maxX
        || g_LocalBounds[2] != minY || g_LocalBounds[3] != maxY)
    {
        if (g_LocalBuckets == null) g_LocalBuckets = new ArrayList();
        else g_LocalBuckets.Clear();
        g_LocalBounds[0] = minX;
        g_LocalBounds[1] = maxX;
        g_LocalBounds[2] = minY;
        g_LocalBounds[3] = maxY;
        g_LocalCursor = GetRandomInt(0, cells-1);
        g_LocalRemaining = cells;
    }
    int bucket;
    char key[32];
    for (int i = 0; i < NAV_TRIES && g_LocalRemaining > 0; i++)
    {
        Format(key, sizeof(key), "%d:%d", minX + g_LocalCursor / height, minY + g_LocalCursor % height);
        if (g_NavIndex.GetValue(key, bucket)) g_LocalBuckets.Push(bucket);
        g_LocalCursor = (g_LocalCursor+1) % cells;
        g_LocalRemaining--;
    }
}

bool SpawnHullClear(const float pos[3])
{
    static const float mins[3] = { -16.0, -16.0, 0.0 };
    static const float maxs[3] = { 16.0, 16.0, 64.0 };
    Handle trace = TR_TraceHullEx(pos, pos, mins, maxs, MASK_PLAYERSOLID);
    bool clear = !TR_StartSolid(trace) && !TR_DidHit(trace);
    delete trace;
    return clear;
}

bool AnySurvivorSees(const float pos[3])
{
    float eye[3], angles[3], view[3], diff[3], test[3];
    test = pos;
    test[2] += 36.0;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivorQueueRole(g_Roles[client]) || !IsClientInGame(client) || !IsPlayerAlive(client))
            continue;
        GetClientEyePosition(client, eye);
        GetClientEyeAngles(client, angles);
        GetAngleVectors(angles, view, NULL_VECTOR, NULL_VECTOR);
        SubtractVectors(test, eye, diff);
        NormalizeVector(diff, diff);
        if (GetVectorDotProduct(diff, view) < 0.45) continue;
        Handle trace = TR_TraceRayFilterEx(eye, test, MASK_VISIBLE, RayType_EndPoint, TraceIgnoreClients);
        bool unobstructed = !TR_DidHit(trace);
        delete trace;
        if (unobstructed) return true;
    }
    return false;
}

public bool TraceIgnoreClients(int entity, int mask)
{
    return entity == 0 || entity > MaxClients;
}

int VariableRecipient(int ordinary, int attempts)
{
    if (LocatorMode() != 4 || ordinary <= 0 || attempts % 2 == 1) return ordinary;
    if (g_CatchIdle.BoolValue)
    {
        float oldest = GetGameTime() - g_IdleTargetTime.FloatValue;
        int idle;
        for (int client = 1; client <= MaxClients; client++)
        {
            if (!IsSurvivorQueueRole(g_Roles[client]) || g_LastThreat[client] > oldest || !CanTargetSurvivor(client)) continue;
            oldest = g_LastThreat[client];
            idle = client;
        }
        if (idle > 0) return idle;
    }
    if (g_CatchFast.BoolValue && g_LeadGap >= g_CatchFastDist.FloatValue && CanTargetSurvivor(g_Leader)) return g_Leader;
    if (g_CatchSlow.BoolValue && g_TailGap >= g_CatchSlowDist.FloatValue && CanTargetSurvivor(g_Tail)) return g_Tail;
    return CanTargetSurvivor(g_Alternate) ? g_Alternate : ordinary;
}

public void L4D_OnVomitedUpon_Post(int victim, int attacker, bool boomerExplosion)
{
    if (BehaviorCanRun() && victim > 0 && victim <= MaxClients) g_BiledAt[victim] = GetGameTime();
}

public Action L4D2_OnChooseVictim(int infected, int &target)
{
    if (!BehaviorCanRun() || (!g_AttackBiled.BoolValue && !g_AttackIdle.BoolValue) || infected < 1 || infected > MaxClients)
        return Plugin_Continue;
    int role = ReadQueueRole(infected);
    if (role < 1 || role > CLASS_COUNT || !IsFakeClient(infected)) return Plugin_Continue;
    float source[3], destination[3], now = GetGameTime();
    GetClientAbsOrigin(infected, source);
    int chosen, bestPriority;
    float bestDist = 900.0 * 900.0;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!CanTargetSurvivor(client)) continue;
        int priority;
        if (g_AttackBiled.BoolValue && g_BiledAt[client] > 0.0 && now - g_BiledAt[client] < g_BiledWindow.FloatValue) priority = 2;
        else if (g_AttackIdle.BoolValue && now - g_LastThreat[client] >= g_IdleTargetTime.FloatValue) priority = 1;
        if (priority == 0 || priority < bestPriority) continue;
        GetClientAbsOrigin(client, destination);
        float distance = GetVectorDistance(source, destination, true);
        if (distance >= 900.0 * 900.0 || (priority == bestPriority && distance >= bestDist)) continue;
        chosen = client;
        bestPriority = priority;
        bestDist = distance;
    }
    if (chosen == 0 || chosen == target) return Plugin_Continue;
    target = chosen;
    return Plugin_Changed;
}

void ReportPlacementRange(int client)
{
    int mode = LocatorMode();
    ReplyToCommand(client, "[出生点] %s｜路径检查%s｜%s", g_LocatorLabels[mode == 2 ? 1 : (mode == 4 ? 2 : 0)],
        g_PathCheck.BoolValue ? "开启" : "关闭", RouteFrontActive() ? "仅地图路线前方" : (mode == 4 ? "职业视角偏好" : "常规方向"));
    if (mode == 1) return;
    int count = mode == 4 ? CLASS_COUNT : 1;
    for (int role = 0; role < count; role++)
    {
        float lo = mode == 4 ? g_RoleMin[role].FloatValue : g_QueueMinDist.FloatValue;
        float hi = mode == 4 ? g_RoleMax[role].FloatValue : g_QueueMaxDist.FloatValue;
        if (lo < hi) continue;
        float effectiveMin, effectiveMax;
        PlacementDistances(role, mode, effectiveMin, effectiveMax);
        ReplyToCommand(client, "[出生距离] %s设定 %.1f–%.1f 单位，采样和复检使用 %.1f–%.1f 单位。",
            mode == 4 ? g_ClassLabels[role] : "通用", lo, hi, effectiveMin, effectiveMax);
    }
}
