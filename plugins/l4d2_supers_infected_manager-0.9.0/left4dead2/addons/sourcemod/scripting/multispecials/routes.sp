// SPDX-License-Identifier: GPL-3.0-or-later
// Synchronous, bounded checks for queued SI only. No nav addresses survive a search.
#define ROUTE_SOLID (MASK_PLAYERSOLID | CONTENTS_MONSTERCLIP)
#define ROUTE_EXCLUDED (NAV_BASE_OUTSIDE_WORLD | NAV_BASE_PLAYERCLIP | NAV_BASE_TANK_ONLY | NAV_BASE_MOB_ONLY)
#define ROUTE_PATH_BUDGET 3
#define BAD_SPOTS 24

ConVar g_PathCheck, g_RouteFront;
float g_FrontFlow, g_CandidateFlow, g_MaxRouteFlow;
int g_FlowRejects, g_SpaceRejects, g_PathRejects, g_BadRejects, g_StallClears;
static float s_BadSpot[BAD_SPOTS][3], s_BadUntil[BAD_SPOTS];
static int s_BadCursor;
// Separate evidence from the original 60s hard cooldown. One incident per
// plugin spawn, even if both its stall position and origin enter the bad list.
static bool s_Recorded[MAXPLAYERS + 1];
static float s_Incident[BAD_SPOTS][3], s_EvidenceUntil[BAD_SPOTS], s_ClusterUntil[BAD_SPOTS];
static int s_IncidentCursor;
static float s_LastMove[MAXPLAYERS + 1], s_MoveOrigin[MAXPLAYERS + 1][3];
static float s_SpawnOrigin[MAXPLAYERS + 1][3];
static int s_SpawnOwner[MAXPLAYERS + 1];
static int s_PathBudget;
static Address s_TargetArea;

bool RouteFrontActive()
{
    return LocatorMode() == 4 && g_RouteFront.BoolValue;
}

void ResetRouteStats()
{
    g_FlowRejects = g_SpaceRejects = g_PathRejects = g_BadRejects = g_StallClears = 0;
}

void ResetRouteMemory()
{
    for (int i = 0; i < BAD_SPOTS; i++) s_BadUntil[i] = 0.0;
    s_BadCursor = 0;
    s_IncidentCursor = 0;
    for (int i = 0; i < BAD_SPOTS; i++) s_EvidenceUntil[i] = s_ClusterUntil[i] = 0.0;
    for (int i = 1; i <= MaxClients; i++)
    {
        s_LastMove[i] = 0.0;
        s_SpawnOwner[i] = 0;
    }
}

void TrackQueueSpawn(int client, const float pos[3])
{
    s_SpawnOwner[client] = GetClientUserId(client);
    s_Recorded[client] = false;
    s_SpawnOrigin[client] = pos;
}

void ForgetQueueSpawn(int client)
{
    s_SpawnOwner[client] = 0;
}

void RecordStallIncident(int client, const float pos[3], float now)
{
    if (s_Recorded[client] || s_SpawnOwner[client] != GetClientUserId(client)) return;
    s_Recorded[client] = true;
    float until;
    for (int i = 0; i < BAD_SPOTS; i++)
    {
        if (s_EvidenceUntil[i] <= now || FloatAbs(pos[2] - s_Incident[i][2]) > 64.0) continue;
        if (GetVectorDistance(pos, s_Incident[i], true) > 128.0 * 128.0) continue;
        // Expire the pair as soon as its older observation leaves the window.
        if (s_EvidenceUntil[i] > until) until = s_EvidenceUntil[i];
    }
    s_Incident[s_IncidentCursor] = pos;
    s_EvidenceUntil[s_IncidentCursor] = now + 120.0;
    s_ClusterUntil[s_IncidentCursor] = until;
    s_IncidentCursor = (s_IncidentCursor + 1) % BAD_SPOTS;
}

// Linear falloff in squared distance. A confirmed cluster only changes rank.
float StallRisk(const float pos[3], float now)
{
    float nearest = 256.0 * 256.0;
    for (int i = 0; i < BAD_SPOTS; i++)
    {
        if (s_ClusterUntil[i] <= now || FloatAbs(pos[2] - s_Incident[i][2]) > 64.0) continue;
        float d = GetVectorDistance(pos, s_Incident[i], true);
        if (d <= 128.0 * 128.0) return 1.0;
        if (d < nearest) nearest = d;
    }
    return (256.0 * 256.0 - nearest) / (256.0 * 256.0 - 128.0 * 128.0);
}

void AvoidStalledSpawn(int client, const float pos[3], float now)
{
    RememberBadSpot(pos, now);
    if (s_SpawnOwner[client] != GetClientUserId(client)) return;
    // An SI can reach the clip brush from a nearby room. Do not penalize
    // distant spawn zones after the bot has traversed the map.
    float distance = GetVectorDistance(pos, s_SpawnOrigin[client], true);
    if (distance >= 128.0 * 128.0 && distance <= 512.0 * 512.0)
        RememberBadSpot(s_SpawnOrigin[client], now);
}

void RememberBadSpot(const float pos[3], float now)
{
    s_BadSpot[s_BadCursor] = pos;
    s_BadUntil[s_BadCursor] = now + 60.0;
    s_BadCursor = (s_BadCursor + 1) % BAD_SPOTS;
}

bool RecentlyBlocked(const float pos[3])
{
    float now = GetGameTime();
    for (int i = 0; i < BAD_SPOTS; i++)
        if (s_BadUntil[i] > now && GetVectorDistance(s_BadSpot[i], pos, true) < 128.0 * 128.0)
            return true;
    return false;
}

// Count every living survivor for the cutoff, including bots and downed players.
// Use the foremost standing survivor as the search and pathfinding anchor.
bool PrepareRoute(int &client, bool front)
{
    s_PathBudget = ROUTE_PATH_BUDGET;
    s_TargetArea = Address_Null;
    g_CandidateFlow = g_FrontFlow = -1.0;
    float origin[3];
    if (front)
    {
        g_MaxRouteFlow = L4D2Direct_GetMapMaxFlowDistance();
        if (!(g_MaxRouteFlow > 0.0 && g_MaxRouteFlow < 10000000.0)) return false;
        float best = -1.0;
        for (int i = 1; i <= MaxClients; i++)
        {
            if (!IsClientInGame(i) || GetClientTeam(i) != 2 || !IsPlayerAlive(i)) continue;
            float flow = L4D2Direct_GetFlowDistance(i);
            // The client native also returns zero on failure. Confirm the area.
            if (flow == 0.0)
            {
                GetClientAbsOrigin(i, origin);
                Address here = L4D2Direct_GetTerrorNavArea(origin, 120.0);
                if (here == Address_Null) return false;
                flow = L4D2Direct_GetTerrorNavAreaFlow(here);
            }
            if (!(flow >= 0.0 && flow <= g_MaxRouteFlow)) return false;
            if (flow > g_FrontFlow) g_FrontFlow = flow;
            if (flow > best && CanTargetSurvivor(i))
            {
                best = flow;
                client = i;
            }
        }
        if (best < 0.0 || g_FrontFlow >= g_MaxRouteFlow) return false;
    }
    if (!g_PathCheck.BoolValue) return true;
    GetClientAbsOrigin(client, origin);
    s_TargetArea = L4D_GetNearestNavArea(origin, 160.0, false, true, true, 3);
    if (s_TargetArea == Address_Null)
    {
        g_PathRejects++;
        return false;
    }
    return true;
}

bool AheadOfTeam(Address area)
{
    if (area == Address_Null) return false;
    float flow = L4D2Direct_GetTerrorNavAreaFlow(area);
    return flow > g_FrontFlow && flow <= g_MaxRouteFlow;
}

// Check support and a short hull sweep in up to eight directions. A clear
// straight line to the survivor would incorrectly reject spawns behind cover.
bool HasLocalExit(float pos[3])
{
    if (TR_PointOutsideWorld(pos)) return false;
    static const float mins[3] = {-16.0, -16.0, 0.0};
    static const float maxs[3] = {16.0, 16.0, 72.0};
    static const float dirs[8][2] = {
        {64.0, 0.0}, {-64.0, 0.0}, {0.0, 64.0}, {0.0, -64.0},
        {45.0, 45.0}, {-45.0, 45.0}, {45.0, -45.0}, {-45.0, -45.0}
    };
    float end[3], normal[3], floor[3];
    end = pos;
    end[2] -= 48.0;
    Handle tr = TR_TraceHullFilterEx(pos, end, mins, maxs, ROUTE_SOLID, TraceIgnoreClients);
    bool supported = TR_DidHit(tr) && !TR_StartSolid(tr) && !TR_AllSolid(tr);
    if (supported)
    {
        TR_GetPlaneNormal(tr, normal);
        TR_GetEndPosition(floor, tr);
        supported = normal[2] >= 0.7;
    }
    delete tr;
    if (!supported) return false;
    floor[2] += 2.0;
    for (int i = 0; i < sizeof(dirs); i++)
    {
        end = floor;
        end[0] += dirs[i][0];
        end[1] += dirs[i][1];
        tr = TR_TraceHullFilterEx(floor, end, mins, maxs, ROUTE_SOLID, TraceIgnoreClients);
        bool clear = !TR_DidHit(tr) && !TR_StartSolid(tr);
        delete tr;
        if (!clear) continue;
        // A clear sweep over a void is not an exit. Permit short drops.
        float below[3];
        below = end;
        below[2] -= 72.0;
        tr = TR_TraceHullFilterEx(end, below, mins, maxs, ROUTE_SOLID, TraceIgnoreClients);
        clear = TR_DidHit(tr) && !TR_StartSolid(tr);
        if (clear)
        {
            TR_GetPlaneNormal(tr, normal);
            clear = normal[2] >= 0.7;
        }
        delete tr;
        if (clear) return true;
    }
    return false;
}

// Reject exposed clip barriers even when the mapper linked the two nav areas.
// Ordinary cover between the endpoints can be negotiated by pathfinding.
bool ExposedClip(const float pos[3], const float goal[3])
{
    float from[3], to[3];
    from = pos;
    to = goal;
    from[2] += 28.0;
    to[2] += 36.0;
    Handle tr = TR_TraceRayFilterEx(from, to, CONTENTS_PLAYERCLIP | CONTENTS_MONSTERCLIP, RayType_EndPoint, TraceIgnoreClients);
    bool clip = TR_DidHit(tr);
    delete tr;
    if (!clip) return false;
    tr = TR_TraceRayFilterEx(from, to, MASK_SOLID, RayType_EndPoint, TraceIgnoreClients);
    bool exposed = !TR_DidHit(tr);
    delete tr;
    return exposed;
}

// All candidate sources converge here, including engine fallback and retries.
bool RouteAllows(int client, float pos[3], bool front)
{
    if (!front && !g_PathCheck.BoolValue) return true;
    Address area = L4D2Direct_GetTerrorNavArea(pos, 48.0);
    if (front)
    {
        if (!AheadOfTeam(area))
        {
            g_FlowRejects++;
            return false;
        }
        g_CandidateFlow = L4D2Direct_GetTerrorNavAreaFlow(area);
    }
    if (!g_PathCheck.BoolValue) return true;
    if (s_PathBudget <= 0) return false;
    if (area == Address_Null || (L4D_GetNavArea_AttributeFlags(area) & ROUTE_EXCLUDED)
        || (L4D_GetNavArea_SpawnAttributes(area) & (NAV_SPAWN_PLAYER_START | NAV_SPAWN_CHECKPOINT | NAV_SPAWN_RESCUE_CLOSET | NAV_SPAWN_NO_MOBS)))
    {
        g_SpaceRejects++;
        return false;
    }
    if (RecentlyBlocked(pos))
    {
        g_BadRejects++;
        return false;
    }
    if (!SpawnHullClear(pos) || !HasLocalExit(pos))
    {
        g_SpaceRejects++;
        return false;
    }
    float goal[3];
    GetClientAbsOrigin(client, goal);
    if (ExposedClip(pos, goal))
    {
        g_SpaceRejects++;
        return false;
    }
    float limit = GetVectorDistance(pos, goal) * 3.0 + 512.0;
    s_PathBudget--;
    if (area != s_TargetArea && !L4D2_NavAreaBuildPath(area, s_TargetArea, limit, 3, false))
    {
        g_PathRejects++;
        return false;
    }
    return true;
}

bool PathBudgetSpent()
{
    return g_PathCheck.BoolValue && s_PathBudget <= 0;
}

void ResetMovement(int client)
{
    s_LastMove[client] = 0.0;
}

// Visible threats can persist through a clip brush. Require a long stall,
// no recent damage or capture and a physical obstruction to every survivor.
bool StalledBehindWall(int client, float now, bool pinning, float origin[3])
{
    GetClientAbsOrigin(client, origin);
    if (!g_PathCheck.BoolValue || pinning || s_LastMove[client] <= 0.0
        || GetVectorDistance(origin, s_MoveOrigin[client], true) >= 96.0 * 96.0)
    {
        s_MoveOrigin[client] = origin;
        s_LastMove[client] = now;
        return false;
    }
    float timeout = g_InactiveTime.FloatValue;
    if (timeout < 15.0) timeout = 15.0;
    if (now - s_LastMove[client] < timeout) return false;

    float from[3], to[3];
    GetClientEyePosition(client, from);
    bool checked;
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsClientInGame(i) || GetClientTeam(i) != 2 || !IsPlayerAlive(i)) continue;
        GetClientEyePosition(i, to);
        Handle tr = TR_TraceRayFilterEx(from, to, ROUTE_SOLID, RayType_EndPoint, TraceIgnoreClients);
        bool blocked = TR_DidHit(tr);
        delete tr;
        if (!blocked) return false;
        checked = true;
    }
    return checked;
}
