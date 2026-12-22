#if defined _bot_t_coordination_included
    #endinput
#endif
#define _bot_t_coordination_included

enum TGuardRole
{
    TGuard_None,
    TGuard_Near,
    TGuard_Middle,
    TGuard_Outer,
    TGuard_Return,
    TGuard_Escape,
    TGuard_Contest
}

enum struct TCoordClient
{
    int serial;
    int round;
    int targetRef;
    bool approachMember;
    bool approachMoved;
    bool approachSpotAssigned;
    float approachDistance;
    float approachSpot[3];
    bool returning;
    bool wasReturning;
    bool escapeAllowed;
    bool contesting;
    CNavArea escapeStartArea;
    bool guardAnchored;
    bool issuingMove;
    float guardTarget[3];
    float returnStep[3];
    CNavArea guardAnchorArea;
    CNavArea guardSearchArea;
    TGuardRole guardAnchorBand;
    int guardCandidate;
    int rejectedSites;
    TGuardRole guardRole;
    TGuardRole guardBand;
    float guardNearRetryAt;
    bool guardStalled;
    BotNavStatus objectiveStatus;
    float objectiveDistance;
    float objectiveSampleAt;
}

ConVar g_cvTCoordDebug;
TCoordClient g_TCoord[MAXPLAYERS + 1];
bool g_TCoordPaused;
bool g_TCoordResolved;
float g_TEscapeDefuseEnd;
int g_TEscapeDefuserSerial;
int g_TCoordGeneration;

#define T_COORD_NEAR 350.0
#define T_COORD_MIDDLE 650.0
#define T_COORD_OUTER 850.0

int g_TSiteRefs[16];
int g_TSiteCount;
int g_TSiteTouches[MAXPLAYERS + 1];

enum struct TApproachState
{
    int carrierSerial;
    int candidateRef;
    int siteRef;
    int unreachableSites;
    float retryAt;
    bool planting;
    float previousDistance;
    float lastProgressAt;
    float nextAt;
    int coverCycles;
}

TApproachState g_TApproach;

#define T_GUARD_CANDIDATES_PER_BAND 10
float g_TGuardSites[T_GUARD_CANDIDATES_PER_BAND * 3][3];
int g_TGuardSiteIDs[T_GUARD_CANDIDATES_PER_BAND * 3];
int g_TGuardSiteCounts[3];
int g_TGuardSitesRef;
ArrayList g_TGuardFirePoints;

void ResetTCoordination(int client)
{
    if (client == 0)
    {
        for (int member = 1; member <= MaxClients; member++)
            ResetTCoordination(member);
        TApproachState empty;
        g_TApproach = empty;
        g_TGuardSitesRef = 0;
        if (g_TGuardFirePoints != null)
            g_TGuardFirePoints.Clear();
        g_TCoordGeneration++;
        g_TCoordPaused = false;
        g_TEscapeDefuseEnd = 0.0;
        g_TEscapeDefuserSerial = 0;
        return;
    }

    CancelBotNavWork(client, BotNav_TObjective);
    CancelBotNavWork(client, BotNav_TGuardSpot);
    if (g_TCoord[client].guardRole != TGuard_None)
        ClearTEscapeRoute(client);
    TCoordClient cleared;
    g_TCoord[client] = cleared;
}

bool TCoordIdentityMatches(int client, int targetRef)
{
    return DR_IsClient(client) && GetClientTeam(client) == CS_TEAM_T
        && g_TCoord[client].serial == GetClientSerial(client)
        && g_TCoord[client].round == g_DRRoundSerial
        && g_TCoord[client].targetRef == targetRef;
}

void BindTCoordination(int client, int targetRef)
{
    if (TCoordIdentityMatches(client, targetRef))
        return;

    ResetTCoordination(client);
    g_TCoord[client].serial = GetClientSerial(client);
    g_TCoord[client].round = g_DRRoundSerial;
    g_TCoord[client].targetRef = targetRef;
}

void InvalidateTCoordinationRoutes()
{
    g_TApproach.previousDistance = -1.0;
    g_TApproach.nextAt = 0.0;
    g_TGuardSitesRef = 0;
    for (int client = 1; client <= MaxClients; client++)
    {
        CancelBotNavWork(client, BotNav_TObjective);
        CancelBotNavWork(client, BotNav_TGuardSpot);
        g_TCoord[client].guardAnchored = false;
        g_TCoord[client].guardCandidate = 0;
        g_TCoord[client].rejectedSites = 0;
        if (g_TCoord[client].guardRole != TGuard_None)
        {
            g_TCoord[client].escapeAllowed = false;
            ClearTEscapeRoute(client);
            ResetClientBombMove(client);
        }
    }
}

bool UpdateTCoordinationPause()
{
    bool paused = DR_Paused();
    if (g_TCoordPaused && !paused)
    {
        if (!g_bBombPlanted)
            InvalidateTCoordinationRoutes();
        for (int client = 1; client <= MaxClients; client++)
            g_C4Move[client].sampled = false;
    }
    g_TCoordPaused = paused;
    return paused;
}

bool TCoordRoundReady()
{
    return g_bIsBombScenario && !g_TCoordResolved && DR_FormalRound()
        && g_bFreezetimeEnd && !g_TCoordPaused && !DR_Paused();
}

BotNavStatus ReadTObjectiveDistance(int client, int targetRef, const float goal[3], float &distance)
{
    float origin[3];
    GetClientAbsOrigin(client, origin);
    distance = -1.0;
    return RequestBotNavWork(client, BotNav_TObjective, targetRef, origin, goal, g_TCoord[client].returnStep, distance);
}

void TraceTCoordEvent(const char[] event, int coverCycles = -1)
{
    if (!g_cvTCoordDebug.BoolValue)
        return;

    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    LogMessage("BB_T_COORD event=%s map=%s round=%d tick=%d ref=%d gen=%d movement_trace=4 cover_cycles=%d", event, map,
        g_DRRoundSerial, GetGameTickCount(), g_bBombPlanted ? g_iPlantedBombRef : g_TApproach.siteRef,
        g_TCoordGeneration, coverCycles);
}

void SampleTCoordination(int bomb, float now, float timeLeft, int defuser)
{
    float defuseEnd = defuser ? GetEntPropFloat(bomb, Prop_Send, "m_flDefuseCountDown") : 0.0;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!DR_IsClient(client) || GetClientTeam(client) != CS_TEAM_T)
            continue;

        float origin[3];
        GetClientAbsOrigin(client, origin);
        CNavArea area = g_TCoord[client].guardAnchored
            ? BotNavEndpointArea(origin, BotNav_TGuardSpot, true) : INVALID_NAV_AREA;
        char map[PLATFORM_MAX_PATH], blocked[24];
        GetCurrentMap(map, sizeof(map));
        TCoordBlockReason(client, blocked, sizeof(blocked));
        LogMessage("BB_T_COORD event=sample map=%s round=%d tick=%d serial=%d team=%d ref=%d gen=%d native=%d pos=%.5f,%.5f,%.5f nav=%d dist=%.5f role=%d band=%d ret=%d now=%.6f t=%.6f defuse=%.6f alive_t=%d alive_ct=%d goal=%.5f,%.5f,%.5f route=%.5f guards=%d blocked=%s anchored=%d area=%d anchor_area=%d contest=%d recall=%d move_at=%.6f move_from=%.5f,%.5f,%.5f",
            map, g_DRRoundSerial, GetGameTickCount(), g_TCoord[client].serial, CS_TEAM_T,
            g_TCoord[client].targetRef, g_TCoordGeneration, GetTask(client), origin[0], origin[1], origin[2],
            g_TCoord[client].objectiveStatus, g_TCoord[client].objectiveDistance, g_TCoord[client].guardRole,
            g_TCoord[client].guardBand, g_TCoord[client].returning, now, timeLeft, defuseEnd, g_iAliveCountT, g_iAliveCountCT,
            g_TCoord[client].guardTarget[0], g_TCoord[client].guardTarget[1], g_TCoord[client].guardTarget[2],
            g_BombEscape[client].travelDistance, CountTGuardPresent(), blocked, g_TCoord[client].guardAnchored,
            area, g_TCoord[client].guardAnchorArea, g_TCoord[client].contesting, 0,
            g_bBombMoveTargetValid[client] ? g_fNextBombMoveAt[client] : 0.0,
            g_fBombMoveTarget[client][0], g_fBombMoveTarget[client][1], g_fBombMoveTarget[client][2]);
    }
}

void RegisterTCoordSite(int entity)
{
    if (g_TSiteCount >= sizeof(g_TSiteRefs))
        return;
    g_TSiteRefs[g_TSiteCount++] = EntIndexToEntRef(entity);
    SDKHook(entity, SDKHook_StartTouch, TCoordSiteEnter);
    SDKHook(entity, SDKHook_EndTouch, TCoordSiteLeave);
}

void TCoordUpdateSiteTouch(int entity, int client, bool entering)
{
    if (client < 1 || client > MaxClients)
        return;
    int ref = EntIndexToEntRef(entity);
    for (int index = 0; index < g_TSiteCount; index++)
    {
        if (g_TSiteRefs[index] != ref)
            continue;
        if (entering)
            g_TSiteTouches[client] |= 1 << index;
        else
            g_TSiteTouches[client] &= ~(1 << index);
        return;
    }
}

public void TCoordSiteEnter(int entity, int client)
{
    TCoordUpdateSiteTouch(entity, client, true);
}

public void TCoordSiteLeave(int entity, int client)
{
    TCoordUpdateSiteTouch(entity, client, false);
}

int TCoordContainingSite(int client)
{
    if (!GetEntProp(client, Prop_Send, "m_bInBombZone"))
        return 0;

    int inside = g_TSiteTouches[client];
    int siteRef;
    for (int index = 0; index < g_TSiteCount; index++)
    {
        if (!(inside & (1 << index)))
            continue;
        if (siteRef != 0)
            return 0;
        siteRef = g_TSiteRefs[index];
    }
    return siteRef;
}

bool TCoordSiteGoal(int ref, float goal[3])
{
    int entity = EntRefToEntIndex(ref);
    if (entity <= MaxClients || !IsValidEntity(entity) || !NavMesh_Exists())
        return false;

    float mins[3], maxs[3];
    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", goal);
    GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
    GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);
    for (int axis = 0; axis < 3; axis++)
        goal[axis] += (mins[axis] + maxs[axis]) * 0.5;

    CNavArea area = NavMesh_GetNearestArea(goal, false, 120.0);
    if (area == INVALID_NAV_AREA)
        return false;
    goal[2] = area.GetZ(goal);
    return true;
}

int TCoordApproachCandidate(int carrier)
{
    float origin[3], velocity[3];
    GetClientAbsOrigin(carrier, origin);
    GetEntPropVector(carrier, Prop_Data, "m_vecVelocity", velocity);
    velocity[2] = 0.0;
    if (GetVectorLength(velocity, true) < 16.0 * 16.0)
        return 0;

    int candidate;
    float best;
    for (int index = 0; index < g_TSiteCount; index++)
    {
        float goal[3], toward[3];
        if ((g_TApproach.unreachableSites & (1 << index)) || !TCoordSiteGoal(g_TSiteRefs[index], goal))
            continue;
        MakeVectorFromPoints(origin, goal, toward);
        if (GetVectorDotProduct(toward, velocity) <= 0.0)
            continue;
        float length = GetVectorLength(toward, true);
        if (!candidate || length < best)
        {
            candidate = g_TSiteRefs[index];
            best = length;
        }
    }
    return candidate;
}

void ReleaseTApproachMove(int client)
{
    CancelBotNavWork(client, BotNav_TGuardSpot);
    ResetClientBombMove(client);
    if (g_TCoord[client].approachMoved && TCoordRoundReady() && CanPlanBombMovement(client)
        && !IsBotPlantingOrDefusing(client) && !ShouldSaveInsteadOfRetake(client))
        DR_ReevaluateNativeTask(client);
    g_TCoord[client].approachMoved = false;
    g_TCoord[client].approachSpotAssigned = false;
}

void ClearTApproach()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_TCoord[client].approachMember)
            ReleaseTApproachMove(client);
        if (g_TCoord[client].targetRef != 0 && !g_bBombPlanted)
            ResetTCoordination(client);
    }
    if (g_TApproach.siteRef)
        TraceTCoordEvent("approach_clear");
    if (g_TApproach.candidateRef || g_TApproach.siteRef)
        g_TCoordGeneration++;
    TApproachState cleared;
    g_TApproach = cleared;
    g_TApproach.previousDistance = -1.0;
}

void CaptureTApproachPlant(int planter, int siteIndex)
{
    if (!TCoordRoundReady() || !IsValidClient(planter) || !IsPlayerAlive(planter)
        || GetClientTeam(planter) != CS_TEAM_T)
        return;

    int siteRef = TCoordContainingSite(planter);
    for (int index = 0; index < g_TSiteCount; index++)
        if (EntRefToEntIndex(g_TSiteRefs[index]) == siteIndex)
            siteRef = g_TSiteRefs[index];

    if (!siteRef)
        return;

    int serial = GetClientSerial(planter);
    if (g_TApproach.siteRef != siteRef || g_TApproach.carrierSerial != serial)
        ClearTApproach();

    g_TApproach.carrierSerial = serial;
    g_TApproach.candidateRef = siteRef;
    g_TApproach.siteRef = siteRef;
    g_TApproach.planting = true;
    g_TApproach.coverCycles = 0;
    g_TApproach.nextAt = 0.0;
    TraceTCoordEvent("beginplant");
}

bool IsTApproachMember(int client)
{
    return !g_bBombPlanted && TCoordRoundReady() && g_TApproach.siteRef != 0
        && TCoordIdentityMatches(client, g_TApproach.siteRef) && g_TCoord[client].approachMember;
}

int TApproachCarrier()
{
    int carrier;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidClient(client) || !IsPlayerAlive(client) || GetClientTeam(client) != CS_TEAM_T
            || !IsValidEntity(GetPlayerWeaponSlot(client, CS_SLOT_C4)))
            continue;
        if (carrier)
            return 0;
        carrier = client;
    }
    return carrier;
}

int TApproachQuota(int alive)
{
    return alive < 3 ? alive : 3;
}

bool TCoordPositionTaken(int client, const float spot[3])
{
    for (int teammate = 1; teammate <= MaxClients; teammate++)
    {
        if (teammate == client || !DR_IsClient(teammate) || GetClientTeam(teammate) != CS_TEAM_T)
            continue;
        if (g_TCoord[teammate].approachSpotAssigned
            && GetVectorDistance(g_TCoord[teammate].approachSpot, spot, true) <= 80.0 * 80.0)
            return true;
        float origin[3];
        GetClientAbsOrigin(teammate, origin);
        if (GetVectorDistance(origin, spot, true) <= 80.0 * 80.0)
            return true;
    }
    return false;
}

bool ChooseTApproachSpot(int client, const float origin[3], const float goal[3], float spot[3])
{
    CNavArea center = BotNavEndpointArea(goal, BotNav_TGuardSpot, false);
    if (center == INVALID_NAV_AREA)
        return false;

    ArrayList neighbors = new ArrayList();
    center.GetAdjacentList(NAV_DIR_COUNT, neighbors);
    bool found;
    float best;
    int bestID;
    for (int index = 0; index < neighbors.Length; index++)
    {
        CNavArea area = CNavArea(neighbors.Get(index));
        float point[3];
        if (!area.GetCenter(point) || FloatAbs(point[2] - goal[2]) > 80.0
            || GetVectorDistance(goal, point, true) > 260.0 * 260.0 || TCoordPositionTaken(client, point))
            continue;

        float movement = GetVectorDistance(origin, point, true);
        if (!found || movement < best || (movement == best && area.ID < bestID))
        {
            found = true;
            best = movement;
            bestID = area.ID;
            Array_Copy(point, spot, 3);
        }
    }
    delete neighbors;
    return found;
}

bool PrepareTApproachMove(int client, const float goal[3], float distance, float routeGoal[3])
{
    bool cover = g_TApproach.planting;
    if ((!cover && distance <= T_COORD_NEAR) || !CanPlanBombMovement(client))
        return false;

    float origin[3];
    GetClientAbsOrigin(client, origin);
    if (!g_TCoord[client].approachSpotAssigned)
    {
        if (cover && distance <= T_COORD_NEAR && !TCoordPositionTaken(client, origin))
            Array_Copy(origin, g_TCoord[client].approachSpot, 3);
        else if (!ChooseTApproachSpot(client, origin, goal, g_TCoord[client].approachSpot))
        {
            if (cover)
                Array_Copy(origin, g_TCoord[client].approachSpot, 3);
            else
                Array_Copy(goal, g_TCoord[client].approachSpot, 3);
        }
        g_TCoord[client].approachSpotAssigned = true;
    }

    float travel;
    BotNavStatus status = RequestBotNavWork(client, BotNav_TGuardSpot, g_TApproach.siteRef, origin,
        g_TCoord[client].approachSpot, routeGoal, travel);
    if (status == BotNav_Unreachable)
    {
        if (cover)
            Array_Copy(origin, g_TCoord[client].approachSpot, 3);
        else
            Array_Copy(goal, g_TCoord[client].approachSpot, 3);
        CancelBotNavWork(client, BotNav_TGuardSpot);
    }
    return status == BotNav_Reachable;
}

void ApplyTApproachMove(int client, float target[3])
{
    float origin[3];
    GetClientAbsOrigin(client, origin);
    if (GetVectorDistance(origin, target, true) <= 48.0 * 48.0 || !ThrottleBombMove(client, target))
        return;

    g_TCoord[client].approachMoved = true;
    g_TCoord[client].issuingMove = true;
    BotMoveTo(client, target, FASTEST_ROUTE);
    g_TCoord[client].issuingMove = false;
    TraceTCoordMove(client, "approach_move", g_TApproach.planting ? "cover" : "escort", target);
}

bool ReadTApproachCover(int client, float target[3])
{
    if (!g_TApproach.planting || !IsTApproachMember(client) || !g_TCoord[client].approachSpotAssigned)
        return false;

    float origin[3], travel;
    BotNavStatus status;
    GetClientAbsOrigin(client, origin);
    return ReadBotNavWork(client, BotNav_TGuardSpot, g_TApproach.siteRef, origin,
        g_TCoord[client].approachSpot, target, travel, status) && status == BotNav_Reachable;
}

void TraceTApproachCoverPlan(int members)
{
    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    LogMessage("BB_T_COORD event=cover_plan map=%s round=%d tick=%d ref=%d gen=%d members=%d",
        map, g_DRRoundSerial, GetGameTickCount(), g_TApproach.siteRef, g_TCoordGeneration, members);
}

void TraceTApproachCoverInput(int client)
{
    char map[PLATFORM_MAX_PATH], blocked[24];
    GetCurrentMap(map, sizeof(map));
    float origin[3], target[3], travel;
    GetClientAbsOrigin(client, origin);
    BotNavStatus route = BotNav_Pending;
    if (g_TCoord[client].approachSpotAssigned && !ReadBotNavWork(client, BotNav_TGuardSpot, g_TApproach.siteRef,
        origin, g_TCoord[client].approachSpot, target, travel, route))
        route = BotNav_Pending;
    TCoordBlockReason(client, blocked, sizeof(blocked));
    LogMessage("BB_T_COORD event=cover_input map=%s round=%d tick=%d serial=%d team=%d ref=%d gen=%d pos=%.5f,%.5f,%.5f goal=%.5f,%.5f,%.5f nav=%d route_nav=%d blocked=%s now=%.6f move_at=%.6f move_from=%.5f,%.5f,%.5f",
        map, g_DRRoundSerial, GetGameTickCount(), g_TCoord[client].serial, CS_TEAM_T, g_TApproach.siteRef,
        g_TCoordGeneration, origin[0], origin[1], origin[2], target[0], target[1], target[2],
        g_TCoord[client].objectiveStatus, route, blocked, GetGameTime(),
        g_bBombMoveTargetValid[client] ? g_fNextBombMoveAt[client] : 0.0,
        g_fBombMoveTarget[client][0], g_fBombMoveTarget[client][1], g_fBombMoveTarget[client][2]);
}

void AssignTApproach(int carrier, const float goal[3])
{
    int alive, humansAtSite;
    float paths[MAXPLAYERS + 1];
    bool assigned[MAXPLAYERS + 1];

    for (int client = 1; client <= MaxClients; client++)
    {
        paths[client] = -1.0;
        if (!IsValidClient(client) || !IsPlayerAlive(client) || GetClientTeam(client) != CS_TEAM_T)
            continue;

        alive++;
        if (client == carrier)
            continue;
        if (!IsFakeClient(client))
        {
            if (TCoordContainingSite(client) == g_TApproach.siteRef)
                humansAtSite++;
            continue;
        }
        if (!CanPlanBombMovement(client) || ShouldSaveInsteadOfRetake(client)
            || GetTask(client) == ESCAPE_FROM_BOMB || GetClientSerial(client) == g_iLooseBombRescueSerial)
            continue;

        BindTCoordination(client, g_TApproach.siteRef);
        float distance;
        BotNavStatus status = ReadTObjectiveDistance(client, g_TApproach.siteRef, goal, distance);
        g_TCoord[client].objectiveStatus = status;
        g_TCoord[client].objectiveDistance = distance;
        if (status == BotNav_Reachable)
            g_TCoord[client].approachDistance = distance;
        else if (status == BotNav_Pending && g_TCoord[client].approachMember)
            distance = g_TCoord[client].approachDistance;
        if (distance >= 0.0 && (!g_TApproach.planting || distance <= T_COORD_MIDDLE))
            paths[client] = distance;
    }

    int selected;
    int members = TApproachQuota(alive) - 1 - humansAtSite;
    for (int slot = 0; slot < members; slot++)
    {
        int best;
        for (int client = 1; client <= MaxClients; client++)
        {
            if (assigned[client] || paths[client] < 0.0)
                continue;
            if (!best || paths[client] < paths[best]
                || (paths[client] == paths[best] && g_TCoord[client].serial < g_TCoord[best].serial))
                best = client;
        }
        if (!best)
            break;
        assigned[best] = true;
        selected++;
    }

    bool traceCover = g_TApproach.planting && g_cvTCoordDebug.BoolValue;
    if (traceCover)
        TraceTApproachCoverPlan(selected);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_TCoord[client].approachMember && !assigned[client])
        {
            ReleaseTApproachMove(client);
        }
        g_TCoord[client].approachMember = assigned[client];
        if (!assigned[client])
            continue;

        float target[3];
        bool ready = g_TCoord[client].objectiveStatus == BotNav_Reachable
            && PrepareTApproachMove(client, goal, paths[client], target);
        if (traceCover)
            TraceTApproachCoverInput(client);
        if (ready)
            ApplyTApproachMove(client, target);
    }
}

void UpdateTApproach(float now)
{
    if (!TCoordRoundReady() || g_bBombPlanted || now < g_TApproach.nextAt)
        return;
    g_TApproach.nextAt = now + 0.25;

    int carrier = TApproachCarrier();
    int serial = carrier ? GetClientSerial(carrier) : 0;
    if (serial != g_TApproach.carrierSerial)
    {
        ClearTApproach();
        g_TApproach.carrierSerial = serial;
        g_TApproach.nextAt = now + 0.25;
    }
    if (!carrier)
        return;

    if (now >= g_TApproach.retryAt)
        g_TApproach.unreachableSites = 0;

    int siteRef = g_TApproach.planting ? g_TApproach.siteRef : TCoordContainingSite(carrier);
    int proposed = siteRef;
    if (!proposed && IsFakeClient(carrier) && GetTask(carrier) == PLANT_BOMB)
        proposed = TCoordApproachCandidate(carrier);

    if (proposed != g_TApproach.candidateRef)
    {
        int unreachable = g_TApproach.unreachableSites;
        float retryAt = g_TApproach.retryAt;
        ClearTApproach();
        g_TApproach.unreachableSites = unreachable;
        g_TApproach.retryAt = retryAt;
        g_TApproach.carrierSerial = serial;
        g_TApproach.candidateRef = proposed;
        g_TApproach.nextAt = now + 0.25;
    }
    float goal[3];
    if (!proposed || !TCoordSiteGoal(proposed, goal))
        return;

    if (!siteRef)
    {
        BindTCoordination(carrier, proposed);
        float distance;
        BotNavStatus status = ReadTObjectiveDistance(carrier, proposed, goal, distance);
        if (status == BotNav_Reachable)
        {
            if (g_TApproach.previousDistance >= 0.0 && distance + 0.01 < g_TApproach.previousDistance)
                g_TApproach.lastProgressAt = now;
            g_TApproach.previousDistance = distance;
        }
        if (status == BotNav_Unreachable)
        {
            for (int index = 0; index < g_TSiteCount; index++)
                if (g_TSiteRefs[index] == proposed)
                    g_TApproach.unreachableSites |= 1 << index;
            g_TApproach.retryAt = now + 1.0;
        }
        if (status == BotNav_Unreachable || g_TApproach.lastProgressAt <= 0.0
            || now - g_TApproach.lastProgressAt > 1.25)
        {
            if (g_TApproach.siteRef)
            {
                TraceTCoordEvent("approach_clear");
                for (int client = 1; client <= MaxClients; client++)
                {
                    if (g_TCoord[client].approachMember)
                    {
                        ReleaseTApproachMove(client);
                        ResetTCoordination(client);
                    }
                }
                g_TCoordGeneration++;
            }
            g_TApproach.siteRef = 0;
            return;
        }
        siteRef = proposed;
    }

    if (g_TApproach.siteRef != siteRef)
    {
        g_TApproach.siteRef = siteRef;
        TraceTCoordEvent("approach");
    }
    if (g_TApproach.planting)
        TraceTCoordEvent("cover_tick", g_TApproach.coverCycles);
    AssignTApproach(carrier, goal);
}

TGuardRole TGuardDistanceBand(float distance)
{
    if (distance <= T_COORD_NEAR) return TGuard_Near;
    if (distance <= T_COORD_MIDDLE) return TGuard_Middle;
    if (distance <= T_COORD_OUTER) return TGuard_Outer;
    return TGuard_Return;
}

void TGuardQuotas(int alive, int &near, int &middle)
{
    near = alive <= 2 ? (alive > 0 ? 1 : 0) : 2;
    middle = alive - near;
    if (middle > 2)
        middle = 2;
}

bool FillTGuardNeighborhood(int targetRef, CNavArea bombArea)
{
    if (bombArea == INVALID_NAV_AREA)
        return false;

    for (int band = 0; band < 3; band++)
        g_TGuardSiteCounts[band] = 0;

    ArrayStack areas = NavMesh_CollectSurroundingAreas(bombArea, T_COORD_OUTER, StepHeight, 100.0);
    while (!areas.Empty)
    {
        CNavArea area = CNavArea(areas.Pop());
        float center[3];
        if (!area.GetCenter(center))
            continue;

        float bombDistance = GetVectorDistance(center, g_fBombPos);
        TGuardRole band = TGuardDistanceBand(bombDistance);
        if (bombDistance < 75.0 || band == TGuard_Return)
            continue;
        int group = view_as<int>(band) - view_as<int>(TGuard_Near);
        int count = g_TGuardSiteCounts[group];
        if (count >= T_GUARD_CANDIDATES_PER_BAND)
            continue;

        int offset = group * T_GUARD_CANDIDATES_PER_BAND;
        bool tooClose;
        for (int existing = 0; existing < count; existing++)
            if (GetVectorDistance(center, g_TGuardSites[offset + existing], true) < 75.0 * 75.0)
                tooClose = true;

        if (!tooClose)
        {
            Array_Copy(center, g_TGuardSites[offset + count], 3);
            g_TGuardSiteIDs[offset + count] = area.ID;
            g_TGuardSiteCounts[group]++;
        }
    }
    delete areas;
    g_TGuardSitesRef = targetRef;
    return true;
}

bool PumpTGuardPath(BotNavWork work, bool &reachable)
{
    if (GetVectorDistance(work.destination, g_fBombPos, true) < 0.01)
    {
        reachable = g_TGuardSitesRef == work.targetRef || FillTGuardNeighborhood(work.targetRef, work.goalArea);
        return true;
    }

    if (!work.guardLegChecked)
    {
        CNavArea bombArea = BotNavEndpointArea(g_fBombPos, BotNav_TGuardSpot, false);
        if (!GetNavTravelDistance(work.destination, g_fBombPos, work.goalArea, bombArea, work.guardDistance))
        {
            reachable = false;
            return true;
        }
        work.guardLegChecked = true;
        work.order = ++g_BotNavOrder;
        return false;
    }

    reachable = GetNavTravelDistance(work.origin, work.destination, work.startArea, work.goalArea, work.distance);
    work.stationDistance = work.distance;
    work.distance = work.guardDistance;
    return true;
}

bool TGuardSpotOccupied(int client, const float spot[3])
{
    if (TGuardFireNear(spot))
        return true;
    for (int member = 1; member <= MaxClients; member++)
    {
        if (member == client || !TCoordIdentityMatches(member, g_iPlantedBombRef))
            continue;

        if (!TReleasedFromGuard(member) && g_TCoord[member].guardAnchored
            && GetVectorDistance(g_TCoord[member].guardTarget, spot, true) < 80.0 * 80.0)
            return true;
        float occupied[3];
        GetClientAbsOrigin(member, occupied);
        if (GetVectorDistance(occupied, spot, true) < 64.0 * 64.0)
            return true;
    }
    return false;
}

int ChooseTGuardCandidate(int client, const float origin[3])
{
    int best = -1;
    float bestScore;
    int desired = view_as<int>(g_TCoord[client].guardBand) - view_as<int>(TGuard_Near);
    for (int group = 0; group <= desired; group++)
    {
        for (int slot = 0; slot < g_TGuardSiteCounts[group]; slot++)
        {
            int index = group * T_GUARD_CANDIDATES_PER_BAND + slot;
            if ((g_TCoord[client].rejectedSites & (1 << index)) || TGuardSpotOccupied(client, g_TGuardSites[index]))
                continue;

            float score = GetVectorDistance(origin, g_TGuardSites[index]) + 180.0 * float(desired - group);
            float eyes[3], bomb[3];
            Array_Copy(g_TGuardSites[index], eyes, 3);
            Array_Copy(g_fBombPos, bomb, 3);
            eyes[2] += 55.0;
            bomb[2] += 24.0;
            if (IsPointVisible(eyes, bomb))
                score += 100.0;

            if (best < 0 || score < bestScore || (score == bestScore && g_TGuardSiteIDs[index] < g_TGuardSiteIDs[best]))
            {
                best = index;
                bestScore = score;
            }
        }
    }
    return best;
}

void UpdateTGuardAnchor(int client, TGuardRole band)
{
    float origin[3], result[3], distance;
    GetClientAbsOrigin(client, origin);
    CNavArea start = BotNavEndpointArea(origin, BotNav_TGuardSpot, true);
    TGuardRole limit = g_TCoord[client].returning ? TGuard_Middle : TGuard_Outer;

    int rejected;
    if (g_TCoord[client].guardAnchored)
    {
        if (g_TCoord[client].guardAnchorBand <= limit && !TGuardFireNear(g_TCoord[client].guardTarget))
        {
            if (start == INVALID_NAV_AREA || start == g_TCoord[client].guardAnchorArea)
                return;

            BotNavStatus status = RequestBotNavWork(client, BotNav_TGuardSpot, g_iPlantedBombRef, origin,
                g_TCoord[client].guardTarget, result, distance);
            if (status == BotNav_Pending)
                return;
            if (status == BotNav_Reachable && TGuardDistanceBand(distance) <= limit)
            {
                g_TCoord[client].guardAnchorArea = start;
                g_TCoord[client].guardAnchorBand = TGuardDistanceBand(distance);
                return;
            }
            rejected = g_TCoord[client].guardCandidate;
        }
        g_TCoord[client].guardAnchored = false;
        g_TCoord[client].guardCandidate = 0;
        CancelBotNavWork(client, BotNav_TGuardSpot);
    }

    if (g_TCoord[client].guardBand != band || g_TCoord[client].guardSearchArea != start)
    {
        if (g_TCoord[client].guardSearchArea != start)
            g_TCoord[client].guardNearRetryAt = 0.0;
        g_TCoord[client].guardBand = band;
        g_TCoord[client].guardSearchArea = start;
        g_TCoord[client].guardCandidate = 0;
        g_TCoord[client].rejectedSites = 0;
        CancelBotNavWork(client, BotNav_TGuardSpot);
    }
    if (rejected > 0)
        g_TCoord[client].rejectedSites |= 1 << (rejected - 1);
    if (start == INVALID_NAV_AREA)
    {
        if (band == TGuard_Near)
            g_TCoord[client].guardNearRetryAt = GetGameTime() + 1.0;
        return;
    }

    TGuardRole here = TGuardDistanceBand(g_TCoord[client].objectiveDistance);
    if (g_TCoord[client].objectiveStatus == BotNav_Reachable && here <= band
        && GetVectorDistance(origin, g_fBombPos, true) > 0.01 && !TGuardSpotOccupied(client, origin))
    {
        CancelBotNavWork(client, BotNav_TGuardSpot);
        g_TCoord[client].guardCandidate = 0;
        Array_Copy(origin, g_TCoord[client].guardTarget, 3);
        g_TCoord[client].guardAnchorArea = start;
        g_TCoord[client].guardAnchorBand = here;
        g_TCoord[client].guardAnchored = true;
        return;
    }

    if (g_TGuardSitesRef != g_iPlantedBombRef)
    {
        BotNavStatus status = RequestBotNavWork(client, BotNav_TGuardSpot, g_iPlantedBombRef, origin, g_fBombPos,
            result, distance);
        if (band == TGuard_Near && status == BotNav_Unreachable)
            g_TCoord[client].guardNearRetryAt = GetGameTime() + 1.0;
        return;
    }

    int candidate = g_TCoord[client].guardCandidate - 1;
    if (candidate < 0)
    {
        candidate = ChooseTGuardCandidate(client, origin);
        if (candidate < 0)
        {
            if (band == TGuard_Near)
                g_TCoord[client].guardNearRetryAt = GetGameTime() + 1.0;
            return;
        }
        g_TCoord[client].guardCandidate = candidate + 1;
    }

    BotNavStatus status = RequestBotNavWork(client, BotNav_TGuardSpot, g_iPlantedBombRef, origin,
        g_TGuardSites[candidate], result, distance);
    if (status == BotNav_Pending)
        return;
    if (status == BotNav_Reachable && TGuardDistanceBand(distance) <= band && !TGuardSpotOccupied(client, result))
    {
        Array_Copy(result, g_TCoord[client].guardTarget, 3);
        g_TCoord[client].guardAnchorArea = start;
        g_TCoord[client].guardAnchorBand = TGuardDistanceBand(distance);
        g_TCoord[client].guardAnchored = true;
        return;
    }

    g_TCoord[client].rejectedSites |= 1 << candidate;
    g_TCoord[client].guardCandidate = 0;
    CancelBotNavWork(client, BotNav_TGuardSpot);
}

void SelectTNearGuards(int slots, bool nearGuard[MAXPLAYERS + 1])
{
    float now = GetGameTime();
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!TCoordIdentityMatches(client, g_iPlantedBombRef) || TReleasedFromGuard(client) || g_TCoord[client].guardStalled
            || g_TCoord[client].returning || g_TCoord[client].contesting
            || g_TCoord[client].objectiveStatus == BotNav_Unreachable
            || (!g_TCoord[client].guardAnchored && now < g_TCoord[client].guardNearRetryAt))
            continue;

        TGuardRole current = g_TCoord[client].guardAnchored
            ? g_TCoord[client].guardAnchorBand : g_TCoord[client].guardBand;
        if (current == TGuard_Near)
        {
            nearGuard[client] = true;
            slots--;
        }
    }

    while (slots > 0)
    {
        int best;
        for (int client = 1; client <= MaxClients; client++)
        {
            if (nearGuard[client] || !TCoordIdentityMatches(client, g_iPlantedBombRef) || TReleasedFromGuard(client)
                || g_TCoord[client].returning || g_TCoord[client].contesting
                || g_TCoord[client].objectiveStatus != BotNav_Reachable || now < g_TCoord[client].guardNearRetryAt || !TGuardCanSupport(client))
                continue;
            if (!best || TGuardRanksBefore(client, best))
                best = client;
        }
        if (!best)
            return;
        nearGuard[best] = true;
        slots--;
    }
}

void PlanTPostPlant(int bomb, float now, float timeLeft, int defuser)
{
    if (!TCoordRoundReady() || timeLeft <= 0.0 || EntRefToEntIndex(g_iPlantedBombRef) != bomb)
        return;

    UpdateTGuardFirePoints();
    bool ranked[MAXPLAYERS + 1];
    int alive;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!DR_IsClient(client) || GetClientTeam(client) != CS_TEAM_T)
            continue;

        alive++;
        BindTCoordination(client, g_iPlantedBombRef);
        float distance;
        BotNavStatus status = ReadTObjectiveDistance(client, g_iPlantedBombRef, g_fBombPos, distance);
        g_TCoord[client].objectiveStatus = status;
        g_TCoord[client].wasReturning = g_TCoord[client].returning;
        if (status == BotNav_Reachable)
        {
            g_TCoord[client].objectiveDistance = distance;
            g_TCoord[client].objectiveSampleAt = now;
            g_TCoord[client].returning = distance > (g_TCoord[client].returning ? T_COORD_MIDDLE : T_COORD_OUTER);
        }
        else if (status != BotNav_Pending || !g_TCoord[client].contesting)
        {
            g_TCoord[client].objectiveDistance = -1.0;
            g_TCoord[client].objectiveSampleAt = 0.0;
        }
    }

    int keepers = PlanTEscape(bomb, now, timeLeft, defuser, alive);
    int near, middle;
    TGuardQuotas(keepers, near, middle);
    bool nearGuard[MAXPLAYERS + 1];
    SelectTNearGuards(near, nearGuard);
    for (int rank = 0; rank < keepers; rank++)
    {
        int best;
        for (int client = 1; client <= MaxClients; client++)
        {
            if (ranked[client] || !TCoordIdentityMatches(client, g_iPlantedBombRef) || TReleasedFromGuard(client))
                continue;
            if (!best || TGuardRanksBefore(client, best))
                best = client;
        }
        if (best == 0)
            break;

        ranked[best] = true;
        if (g_TCoord[best].contesting)
        {
            g_TCoord[best].guardRole = TGuard_Contest;
            continue;
        }
        if (g_TCoord[best].returning)
        {
            if (g_TCoord[best].guardBand != TGuard_None)
                CancelBotNavWork(best, BotNav_TGuardSpot);
            g_TCoord[best].guardAnchored = false;
            g_TCoord[best].guardCandidate = 0;
            g_TCoord[best].guardBand = TGuard_None;
            g_TCoord[best].guardRole = TGuard_Return;
            continue;
        }

        TGuardRole band = nearGuard[best] ? TGuard_Near : TGuard_Outer;
        if (!nearGuard[best] && middle > 0)
        {
            band = TGuard_Middle;
            middle--;
        }
        if (g_TCoord[best].objectiveStatus == BotNav_Reachable)
        {
            TGuardRole current = TGuardDistanceBand(g_TCoord[best].objectiveDistance);
            if (current < band)
                band = current;
        }
        UpdateTGuardAnchor(best, band);
        if (g_TCoord[best].guardAnchored)
            band = g_TCoord[best].guardAnchorBand;
        g_TCoord[best].guardRole = band;
    }

    if (g_cvTCoordDebug.BoolValue)
        SampleTCoordination(bomb, now, timeLeft, defuser);
}

bool TGuardRanksBefore(int client, int other)
{
    bool reachable = g_TCoord[client].objectiveStatus == BotNav_Reachable;
    bool otherReachable = g_TCoord[other].objectiveStatus == BotNav_Reachable;
    if (reachable != otherReachable)
        return reachable;
    if (reachable && g_TCoord[client].objectiveDistance != g_TCoord[other].objectiveDistance)
        return g_TCoord[client].objectiveDistance < g_TCoord[other].objectiveDistance;
    return g_TCoord[client].serial < g_TCoord[other].serial;
}

bool ReadTGuardTarget(int client, float target[3])
{
    if (!g_bBombPlanted || g_iPlantedBombRef == 0 || EntRefToEntIndex(g_iPlantedBombRef) <= MaxClients
        || !TCoordIdentityMatches(client, g_iPlantedBombRef)
        || g_TCoord[client].guardRole == TGuard_None || TReleasedFromGuard(client)
        || !TCoordRoundReady() || IsForceSaveEnabled())
        return false;

    if (g_TCoord[client].guardAnchored && !g_TCoord[client].returning && !g_TCoord[client].contesting)
    {
        if (TGuardFireNear(g_TCoord[client].guardTarget))
            return false;
        Array_Copy(g_TCoord[client].guardTarget, target, 3);
        return true;
    }
    bool contestRefreshing = g_TCoord[client].contesting && g_TCoord[client].objectiveStatus == BotNav_Pending;
    if ((!contestRefreshing && g_TCoord[client].objectiveStatus != BotNav_Reachable) || TGuardFireNear(g_fBombPos))
        return false;

    if (g_TCoord[client].returning && !g_TCoord[client].contesting)
        Array_Copy(g_TCoord[client].returnStep, target, 3);
    else
        Array_Copy(g_fBombPos, target, 3);
    return true;
}

void ApplyTGuardMove(int client)
{
    if (!TCoordIdentityMatches(client, g_iPlantedBombRef) || IsForceSaveEnabled())
    {
        ClearC4Move(client);
        return;
    }
    if (TReleasedFromGuard(client))
        return;

    float target[3];
    if (!ReadTGuardTarget(client, target))
    {
        if (g_C4Move[client].kind == C4_Return && g_TCoord[client].objectiveStatus == BotNav_Pending)
            UpdateC4Move(client, C4_Return, g_iPlantedBombRef, g_fBombPos, g_TCoord[client].returnStep,
                BotNav_Pending, -1.0, GetGameTime());
        else if (g_C4Move[client].kind != C4_None)
            ClearC4Move(client);
        return;
    }

    C4MoveKind kind = C4_TGuard;
    BotNavStatus status = BotNav_Reachable;
    float remaining = -1.0, goal[3];
    Array_Copy(target, goal, 3);
    if (g_TCoord[client].contesting || g_TCoord[client].returning)
    {
        kind = g_TCoord[client].contesting ? C4_Contest : C4_Return;
        status = g_TCoord[client].objectiveStatus;
        remaining = g_TCoord[client].objectiveDistance;
        Array_Copy(g_fBombPos, goal, 3);
    }
    else if (!g_TCoord[client].guardAnchored)
    {
        ClearC4Move(client);
        return;
    }
    else
    {
        float origin[3], result[3], guardDistance;
        GetClientAbsOrigin(client, origin);
        if (ReadBotNavWork(client, BotNav_TGuardSpot, g_iPlantedBombRef, origin, goal, result, guardDistance, status)
            && status == BotNav_Reachable)
            remaining = g_BotNavWork[client][BotNav_TGuardSpot].stationDistance;
        else if (BotNavEndpointArea(origin, BotNav_TGuardSpot, true) != g_TCoord[client].guardAnchorArea)
            status = BotNav_Pending;
    }

    bool stalled = g_TCoord[client].guardStalled;
    if (UpdateC4Move(client, kind, g_iPlantedBombRef, goal, target, status, remaining, GetGameTime()))
        TraceTCoordMove(client, "guard_move", kind == C4_Contest ? "contest" : "guard", g_C4Move[client].step);
    g_TCoord[client].guardStalled = g_C4Move[client].stalled;
    if (!stalled && g_TCoord[client].guardStalled)
    {
        TraceTCoordMove(client, "guard_stall", "no_progress", target);
        if (kind == C4_TGuard)
        {
            int candidate = g_TCoord[client].guardCandidate;
            if (candidate != 0)
                g_TCoord[client].rejectedSites |= 1 << (candidate - 1);
            g_TCoord[client].guardAnchored = false;
            g_TCoord[client].guardCandidate = 0;
            CancelBotNavWork(client, BotNav_TGuardSpot);
        }
    }
}

MRESReturn OverrideTGuardDeparture(int client, DHookParam params)
{
    if (GetClientTeam(client) != CS_TEAM_T || g_bBombPlanted || !g_TApproach.planting
        || g_TCoord[client].issuingMove || params.IsNull(1) || !CanPlanBombMovement(client))
        return MRES_Ignored;

    float station[3];
    if (!ReadTApproachCover(client, station))
        return MRES_Ignored;

    float requested[3];
    params.GetVector(1, requested);
    TaskType task = GetTask(client);
    if (task != ESCAPE_FROM_BOMB && task != MOVE_TO_LAST_KNOWN_ENEMY_POSITION
        && GetVectorDistance(station, requested, true) <= 120.0 * 120.0 && FloatAbs(station[2] - requested[2]) <= 40.0)
        return MRES_Ignored;

    if (GetVectorDistance(station, requested, true) < 1.0)
        return MRES_Ignored;
    if (!ThrottleBombMove(client, station))
        return MRES_Supercede;

    params.SetVector(1, station);
    g_TCoord[client].approachMoved = true;
    TraceTCoordMove(client, "approach_move", "cover_redirect", station);
    return MRES_ChangedHandled;
}

bool TCoordPostPlantSaveBlocked(int client)
{
    return (g_bBombPlanted || g_TCoordResolved) && GetClientTeam(client) == CS_TEAM_T && DR_FormalRound();
}

void ClearTPostPlantSave()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!DR_IsClient(client) || GetClientTeam(client) != CS_TEAM_T)
            continue;

        g_bSaveLocked[client] = false;
        g_bSaveActiveCache[client] = false;
        g_fSaveConditionSince[client] = 0.0;
        ResetClientSaveTarget(client);
        CancelBotNavWork(client, BotNav_Save);
    }
}

int CountTCoordLiveTeam(int team)
{
    int count;
    for (int client = 1; client <= MaxClients; client++)
        if (IsValidClient(client) && IsPlayerAlive(client) && GetClientTeam(client) == team)
            count++;
    return count;
}

bool TReleasedFromGuard(int client)
{
    return g_TCoord[client].escapeAllowed || (g_BombEscape[client].unreachable && !g_TCoord[client].contesting);
}

bool TGuardPresent(int client)
{
    return TCoordIdentityMatches(client, g_iPlantedBombRef) && !TReleasedFromGuard(client)
        && g_TCoord[client].objectiveStatus == BotNav_Reachable && !g_TCoord[client].returning
        && g_TCoord[client].objectiveDistance <= T_COORD_OUTER && TGuardCanSupport(client);
}

int CountTGuardPresent()
{
    int present;
    for (int client = 1; client <= MaxClients; client++)
        if (TGuardPresent(client))
            present++;
    return present;
}

bool CanTEscape(int client, int bomb)
{
	if (bomb <= MaxClients || EntRefToEntIndex(g_iPlantedBombRef) != bomb || !g_bBombPlanted
		|| !TCoordIdentityMatches(client, g_iPlantedBombRef) || !TCoordRoundReady() || IsForceSaveEnabled()
		|| !g_TCoord[client].escapeAllowed || g_TCoord[client].contesting)
		return false;

	float now = GetGameTime();
	if (GetEntPropFloat(bomb, Prop_Send, "m_flC4Blow") <= now)
		return false;

	int defuser = GetActiveCTDefuser(bomb);
	if (!g_BombEscape[client].active && defuser != 0 && IsDefuseInTime(bomb))
	{
		float defuseEnd = GetEntPropFloat(bomb, Prop_Send, "m_flDefuseCountDown");
		if (defuseEnd > now && (defuseEnd != g_TEscapeDefuseEnd || GetClientSerial(defuser) != g_TEscapeDefuserSerial))
			return false;
	}
	return true;
}

void CacheTEscapeRoute(int client, BotNavStatus status, const float origin[3], float now)
{
    if (status == BotNav_Pending)
        return;

    g_BombEscape[client].nextSearchAt = now + 1.0;
    g_BombEscape[client].reachable = status == BotNav_Reachable;
    if (status != BotNav_Retry)
        g_BombEscape[client].unreachable = status == BotNav_Unreachable;
    if (g_BombEscape[client].unreachable)
        g_BombEscape[client].travelDistance = 0.0;
    g_TCoord[client].escapeStartArea = BotNavEndpointArea(origin, BotNav_BombEscape, true);
}

void PrepareTEscapeRoute(int client, float now, bool requestRoute)
{
    if (g_BombEscape[client].active || g_BombEscape[client].safe
        || (!requestRoute && !g_BombEscape[client].reachable && !g_BombEscape[client].unreachable))
        return;

    float origin[3];
    GetClientAbsOrigin(client, origin);
    CNavArea start = BotNavEndpointArea(origin, BotNav_BombEscape, true);
    bool sameStart = start == g_TCoord[client].escapeStartArea;
    if (!sameStart)
    {
        g_BombEscape[client].reachable = false;
        g_BombEscape[client].travelDistance = 0.0;
        if (GetTask(client) != ESCAPE_FROM_BOMB)
            g_BombEscape[client].unreachable = false;
    }
    if (!requestRoute || C4MovementInterrupted(client) || (sameStart && now < g_BombEscape[client].nextSearchAt))
        return;
    g_BombEscape[client].reachable = false;
    BotNavStatus status = RequestBotNavWork(client, BotNav_BombEscape, g_iPlantedBombRef, origin, g_fBombPos,
        g_BombEscape[client].target, g_BombEscape[client].travelDistance);
    CacheTEscapeRoute(client, status, origin, now);
}

bool TCanReachContest(int client, float remaining)
{
    return g_TCoord[client].objectiveStatus == BotNav_Reachable
        && g_TCoord[client].objectiveDistance / 210.0 < remaining && CanPlanBombMovement(client);
}

void ClearTEscapeRoute(int client)
{
    CancelBotNavWork(client, BotNav_BombEscape);
    BombEscape cleared;
    g_BombEscape[client] = cleared;
}

void RecallTEscape(int client)
{
    ClearTEscapeRoute(client);
    g_TCoord[client].escapeAllowed = false;
    ClearC4Move(client);
    ResetClientBombMove(client);
}

void TraceTEscapeChange(int client, const char[] event, const char[] reason, float remaining, int guardCount)
{
    if (!g_cvTCoordDebug.BoolValue)
        return;

    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    LogMessage("BB_T_COORD event=%s map=%s round=%d tick=%d serial=%d team=%d ref=%d gen=%d t=%.6f dist=%.3f route=%.3f guards=%d reason=%s",
        event, map, g_DRRoundSerial, GetGameTickCount(), g_TCoord[client].serial, CS_TEAM_T, g_iPlantedBombRef,
        g_TCoordGeneration, remaining, g_TCoord[client].objectiveDistance, g_BombEscape[client].travelDistance,
        guardCount, reason);
}

float ShortestCTDefuseDuration()
{
	float shortest;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsValidClient(client) || !IsPlayerAlive(client) || GetClientTeam(client) != CS_TEAM_CT)
			continue;
		float duration = GetDefuseDuration(client);
		if (shortest == 0.0 || duration < shortest)
			shortest = duration;
	}
	return shortest;
}

bool CTCanStillDefuse(int bomb, float now)
{
	float blow = GetEntPropFloat(bomb, Prop_Send, "m_flC4Blow");
	if (GetActiveCTDefuser(bomb) != 0 && IsDefuseInTime(bomb)
		&& GetEntPropFloat(bomb, Prop_Send, "m_flDefuseCountDown") > now)
		return true;
	float shortest = ShortestCTDefuseDuration();
	return shortest > 0.0 && now + shortest < blow;
}

float EscapeLeadTime(float distance)
{
	return distance / 210.0 + 2.0;
}

bool TCanKeepContest(int client, float remaining, float now)
{
	if (g_TCoord[client].guardStalled)
		return false;
	if (TCanReachContest(client, remaining))
		return true;

	return g_TCoord[client].objectiveStatus == BotNav_Pending && g_TCoord[client].objectiveDistance >= 0.0
		&& now - g_TCoord[client].objectiveSampleAt <= 1.0
		&& g_TCoord[client].objectiveDistance / 210.0 < remaining && CanPlanBombMovement(client);
}

int SelectTDefuseContestant(float remaining, float now, bool sameDefuse)
{
	int held, escaping;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!TCoordIdentityMatches(client, g_iPlantedBombRef))
			continue;
		if (sameDefuse && g_TCoord[client].contesting)
		{
			if (TCanKeepContest(client, remaining, now))
				return client;
			continue;
		}
		if (!TCanReachContest(client, remaining))
			continue;
		if (TReleasedFromGuard(client))
		{
			if (escaping == 0 || TGuardRanksBefore(client, escaping))
				escaping = client;
		}
		else if (held == 0 || TGuardRanksBefore(client, held))
			held = client;
	}
	return held != 0 ? held : escaping;
}

int PlanTEscape(int bomb, float now, float timeLeft, int defuser, int alive)
{
	int ct = CountTCoordLiveTeam(CS_TEAM_CT);
	float deadline = defuser != 0 && IsDefuseInTime(bomb) ? GetEntPropFloat(bomb, Prop_Send, "m_flDefuseCountDown") : 0.0;
	float remaining = deadline - now;
	bool all = !CTCanStillDefuse(bomb, now);
	bool adjust = !IsForceSaveEnabled();
	int defuserSerial = remaining > 0.0 ? GetClientSerial(defuser) : 0;
	bool sameDefuse = defuserSerial != 0 && defuserSerial == g_TEscapeDefuserSerial && deadline == g_TEscapeDefuseEnd;
	if (adjust)
	{
		bool prepareRoutes = all || timeLeft <= EscapeLeadTime(6000.0);
		for (int client = 1; client <= MaxClients; client++)
		{
			if (!TCoordIdentityMatches(client, g_iPlantedBombRef))
				continue;
			bool keepingContest = sameDefuse && g_TCoord[client].contesting && TCanKeepContest(client, remaining, now);
			PrepareTEscapeRoute(client, now, prepareRoutes && !keepingContest);
		}
	}

	int contest = adjust && remaining > 0.0 ? SelectTDefuseContestant(remaining, now, sameDefuse) : 0;
	g_TEscapeDefuseEnd = deadline;
	g_TEscapeDefuserSerial = defuserSerial;

	TraceTPlanInputs(bomb, now, timeLeft, defuser, alive, ct, remaining, adjust, sameDefuse);
	int kept = alive;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!TCoordIdentityMatches(client, g_iPlantedBombRef))
			continue;

		if (client == contest)
		{
			if (g_TCoord[client].escapeAllowed)
			{
				RecallTEscape(client);
				TraceTEscapeChange(client, "recall", "defuse", timeLeft, 0);
			}
			else
				CancelBotNavWork(client, BotNav_BombEscape);
		}
		g_TCoord[client].contesting = client == contest;
		if (g_TCoord[client].escapeAllowed)
			kept--;
		else if (adjust && !all && TReleasedFromGuard(client))
		{
			if (g_TCoord[client].guardRole != TGuard_Escape)
			{
				g_TCoord[client].guardAnchored = false;
				g_TCoord[client].guardCandidate = 0;
				CancelBotNavWork(client, BotNav_TGuardSpot);
			}
			g_TCoord[client].guardRole = TGuard_Escape;
			if (g_C4Move[client].kind != C4_None)
				ClearC4Move(client);
			kept--;
		}
	}
	if (!adjust)
		return kept;

	while (kept > 0)
	{
		int chosen;
		for (int client = 1; client <= MaxClients; client++)
		{
			if (client == contest || !TCoordIdentityMatches(client, g_iPlantedBombRef) || g_TCoord[client].escapeAllowed)
				continue;
			if (!all && (!g_BombEscape[client].reachable
				|| timeLeft > EscapeLeadTime(g_BombEscape[client].travelDistance)))
				continue;
			if (chosen == 0 || g_BombEscape[client].travelDistance > g_BombEscape[chosen].travelDistance
				|| (g_BombEscape[client].travelDistance == g_BombEscape[chosen].travelDistance
					&& g_TCoord[client].serial < g_TCoord[chosen].serial))
				chosen = client;
		}
		if (chosen == 0)
			break;

		g_TCoord[chosen].escapeAllowed = true;
		g_TCoord[chosen].guardRole = TGuard_Escape;
		if (g_C4Move[chosen].kind != C4_Escape)
			ClearC4Move(chosen);
		kept--;
		TraceTEscapeChange(chosen, "release", ct == 0 ? "ct_eliminated" : (all ? "no_timely_defuse" : "timed"), timeLeft, 0);
	}
	return kept;
}

bool TGuardCanSupport(int client)
{
    return !g_TCoord[client].guardStalled && GetTask(client) != ESCAPE_FROM_FLAMES
        && GetEntityMoveType(client) != MOVETYPE_LADDER && !IsBotReplayControlled(client);
}

void TCoordBlockReason(int client, char[] result, int size)
{
    if (GetTask(client) == ESCAPE_FROM_FLAMES)
        strcopy(result, size, "flames");
    else if (GetEntityMoveType(client) == MOVETYPE_LADDER)
        strcopy(result, size, "ladder");
    else if (IsBotReplayControlled(client))
        strcopy(result, size, "replay");
    else if (DR_VisibleEnemy(client))
        strcopy(result, size, "combat");
    else if (g_TCoord[client].objectiveStatus == BotNav_Pending)
        strcopy(result, size, "pending");
    else if (g_TCoord[client].objectiveStatus == BotNav_Unreachable)
        strcopy(result, size, "unreachable");
    else
        strcopy(result, size, "none");
}

void TraceTC4MoveInput(int client, C4MoveKind kind, const float origin[3], const float command[3], float now, bool rechecked)
{
    if (!g_cvTCoordDebug.BoolValue)
        return;

    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    LogMessage("BB_T_COORD event=move_input map=%s round=%d tick=%d serial=%d team=%d ref=%d gen=%d command=%s now=%.6f pos=%.2f,%.2f,%.2f goal=%.2f,%.2f,%.2f issued=%d lost=%d recheck=%d hop_gap=%.6f step_delta=%.6f throttle_valid=%d throttle_at=%.6f throttle_delta=%.6f",
        map, g_DRRoundSerial, GetGameTickCount(), GetClientSerial(client), CS_TEAM_T, g_iPlantedBombRef, g_TCoordGeneration,
        kind == C4_Escape ? "escape_move" : "guard_move", now, origin[0], origin[1], origin[2], command[0], command[1], command[2],
        g_C4Move[client].issued, g_C4Move[client].lost, rechecked, GetVectorDistance(origin, g_C4Move[client].step),
        GetVectorDistance(command, g_C4Move[client].step), g_bBombMoveTargetValid[client], g_fNextBombMoveAt[client],
        GetVectorDistance(g_fBombMoveTarget[client], command));
}

void TraceTCoordMove(int client, const char[] event, const char[] reason, const float goal[3])
{
    if (!g_cvTCoordDebug.BoolValue)
        return;

    char map[PLATFORM_MAX_PATH], blocked[24];
    GetCurrentMap(map, sizeof(map));
    float origin[3];
    GetClientAbsOrigin(client, origin);
    TCoordBlockReason(client, blocked, sizeof(blocked));
    LogMessage("BB_T_COORD event=%s map=%s round=%d tick=%d serial=%d team=%d ref=%d gen=%d native=%d nav=%d dist=%.5f role=%d pos=%.2f,%.2f,%.2f goal=%.2f,%.2f,%.2f blocked=%s reason=%s",
        event, map, g_DRRoundSerial, GetGameTickCount(), GetClientSerial(client), GetClientTeam(client), g_TCoord[client].targetRef,
        g_TCoordGeneration, GetTask(client), g_TCoord[client].objectiveStatus, g_TCoord[client].objectiveDistance,
        g_TCoord[client].guardRole, origin[0], origin[1], origin[2], goal[0], goal[1], goal[2], blocked, reason);
}

void TraceTPlanInputs(int bomb, float now, float remaining, int defuser, int alive, int ct, float recallWindow, bool adjust, bool sameDefuse)
{
    if (!g_cvTCoordDebug.BoolValue)
        return;

    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    float defuseEnd = defuser ? GetEntPropFloat(bomb, Prop_Send, "m_flDefuseCountDown") : 0.0;
    LogMessage("BB_T_COORD event=plan map=%s round=%d tick=%d ref=%d gen=%d now=%.6f t=%.6f blow=%.6f defuse=%.6f bots=%d alive_t=%d alive_ct=%d window=%.6f enabled=%d policy=dynamic c4_moves=2 native_handoff=1 ct_min=%.2f same_defuse=%d movement_trace=4 stall_support=1 return_objective=1 return_nav_step=1 bomb=%.5f,%.5f,%.5f bomb_fire=%d",
        map, g_DRRoundSerial, GetGameTickCount(), g_iPlantedBombRef, g_TCoordGeneration, now, remaining,
        GetEntPropFloat(bomb, Prop_Send, "m_flC4Blow"), defuseEnd, alive, g_iAliveCountT, ct, recallWindow, adjust,
        ShortestCTDefuseDuration(), sameDefuse, g_fBombPos[0], g_fBombPos[1], g_fBombPos[2], TGuardFireNear(g_fBombPos));
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!TCoordIdentityMatches(client, g_iPlantedBombRef))
            continue;
        float pos[3];
        GetClientAbsOrigin(client, pos);
        LogMessage("BB_T_COORD event=input map=%s round=%d tick=%d serial=%d team=%d ref=%d gen=%d nav=%d dist=%.5f was_returning=%d returning=%d support=%d can_move=%d active=%d recalling=0 allowed=%d contesting=%d route_at=%.6f ready=%d unreachable=%d route=%.5f pos=%.2f,%.2f,%.2f stalled=%d return_goal=%.5f,%.5f,%.5f",
            map, g_DRRoundSerial, GetGameTickCount(), g_TCoord[client].serial, CS_TEAM_T, g_iPlantedBombRef, g_TCoordGeneration,
            g_TCoord[client].objectiveStatus, g_TCoord[client].objectiveDistance, g_TCoord[client].wasReturning, g_TCoord[client].returning,
            TGuardCanSupport(client), CanPlanBombMovement(client), g_BombEscape[client].active, g_TCoord[client].escapeAllowed,
            g_TCoord[client].contesting, g_TCoord[client].objectiveSampleAt, g_BombEscape[client].reachable, g_BombEscape[client].unreachable, g_BombEscape[client].travelDistance, pos[0], pos[1], pos[2],
            g_TCoord[client].guardStalled, g_TCoord[client].returnStep[0], g_TCoord[client].returnStep[1], g_TCoord[client].returnStep[2]);
    }
}

void TraceTNavBudget(int tick, int client, BotNavPurpose purpose, int queuedTick)
{
    if (!g_cvTCoordDebug.BoolValue)
        return;

    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    LogMessage("BB_T_COORD event=nav map=%s round=%d tick=%d serial=%d team=%d purpose=%d queued_tick=%d",
        map, g_DRRoundSerial, tick, GetClientSerial(client), GetClientTeam(client), purpose, queuedTick);
}

void UpdateTGuardFirePoints()
{
    if (g_TGuardFirePoints != null)
        g_TGuardFirePoints.Clear();

    int inferno = -1;
    while ((inferno = FindEntityByClassname(inferno, "inferno")) != -1)
    {
        if (g_TGuardFirePoints == null)
            g_TGuardFirePoints = new ArrayList(3);
        float position[3];
        GetEntPropVector(inferno, Prop_Send, "m_vecOrigin", position);
        g_TGuardFirePoints.PushArray(position, 3);
    }
}

bool TGuardFireNear(const float spot[3])
{
    if (g_TGuardFirePoints == null)
        return false;

    for (int index = 0; index < g_TGuardFirePoints.Length; index++)
    {
        float fire[3];
        g_TGuardFirePoints.GetArray(index, fire, 3);
        if (FloatAbs(spot[2] - fire[2]) > 64.0)
            continue;
        fire[2] = spot[2];
        if (GetVectorDistance(spot, fire, true) < 120.0 * 120.0)
            return true;
    }
    return false;
}
