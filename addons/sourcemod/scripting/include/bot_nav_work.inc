#if defined _bot_nav_work_included
    #endinput
#endif
#define _bot_nav_work_included

enum BotNavStatus
{
    BotNav_Pending,
    BotNav_Reachable,
    BotNav_Unreachable,
    BotNav_Retry
}

enum BotNavPurpose
{
    BotNav_BombTravel,
    BotNav_BombEscape,
    BotNav_LooseBomb,
    BotNav_RetakeCover,
    BotNav_Save,
    BotNav_DropPickup,
    BotNav_WeaponPickup,
    BotNav_TObjective,
    BotNav_TGuardSpot,
    BotNav_C4Progress,
    BotNav_CTLooseGuard,
    BotNavPurpose_Count
}

enum struct BotNavWork
{
    int serial;
    int round;
    int team;
    int revision;
    int order;
    int queuedTick;
    int targetRef;
    Get5State phase;
    bool unfrozen;
    bool planted;
    BotNavStatus status;
    bool consumed;
    bool guardLegChecked;
    float guardDistance;
    float stationDistance;
    float checkedAt;
    float origin[3];
    float destination[3];
    CNavArea startArea;
    CNavArea goalArea;
    float resultPosition[3];
    float distance;
}

BotNavWork g_BotNavWork[MAXPLAYERS + 1][BotNavPurpose_Count];
int g_BotNavRevision;
int g_BotNavOrder;
int g_BotNavPumpTick = -1;

void CancelBotNavWork(int client, BotNavPurpose purpose)
{
    g_BotNavWork[client][purpose].serial = 0;
}

void InvalidateBotNavWork()
{
    g_BotNavRevision++;
}

bool BotNavContextMatches(int client, BotNavWork work)
{
    return work.serial != 0 && work.revision == g_BotNavRevision && work.round == g_DRRoundSerial
        && work.planted == g_bBombPlanted && work.unfrozen == g_bFreezetimeEnd
        && work.phase == Get5_GetGameState()
        && DR_IsClient(client) && work.serial == GetClientSerial(client) && work.team == GetClientTeam(client);
}

CNavArea BotNavEndpointArea(const float position[3], BotNavPurpose purpose, bool start)
{
    if (!NavMesh_Exists()) return INVALID_NAV_AREA;
    return NavMesh_GetNearestArea(position, false, start && purpose == BotNav_Save ? 10000.0 : 120.0);
}

bool IsBotNavResultCurrent(BotNavWork work, BotNavPurpose purpose, const float origin[3], const float destination[3])
{
    float moved = GetVectorDistance(origin, work.origin, true);
    if (purpose == BotNav_BombTravel)
    {
        float age = GetGameTime() - work.checkedAt;
        if (age >= 1.0 || (age >= 0.25 && moved >= 200.0 * 200.0))
            return false;
        if (work.consumed)
            return true;
    }
    if (purpose == BotNav_TObjective || purpose == BotNav_TGuardSpot || purpose == BotNav_C4Progress
        || purpose == BotNav_RetakeCover || purpose == BotNav_CTLooseGuard)
    {
        if ((purpose == BotNav_TGuardSpot || purpose == BotNav_C4Progress || purpose == BotNav_RetakeCover
            || purpose == BotNav_CTLooseGuard)
            && GetVectorDistance(destination, work.destination, true) > 0.01)
            return false;
        float age = GetGameTime() - work.checkedAt;
        if (age >= 1.0 || (age >= 0.25 && moved >= 200.0 * 200.0))
            return false;
    }
    if (moved != 0.0 && BotNavEndpointArea(origin, purpose, true) != work.startArea)
        return false;
    if (GetVectorDistance(destination, work.destination, true) != 0.0
        && BotNavEndpointArea(destination, purpose, false) != work.goalArea)
        return false;

    return purpose != BotNav_Save || work.status != BotNav_Reachable
        || GetVectorDistance(work.resultPosition, destination, true) > GetVectorDistance(origin, destination, true);
}

bool ReadBotNavWork(int client, BotNavPurpose purpose, int targetRef, const float origin[3],
    const float destination[3], float resultPosition[3], float &distance, BotNavStatus &status)
{
    BotNavWork work;
    work = g_BotNavWork[client][purpose];
    if (work.targetRef != targetRef || !BotNavContextMatches(client, work))
        return false;

    status = work.status;
    if (status == BotNav_Pending)
    {
        if (((purpose == BotNav_TGuardSpot && work.guardLegChecked) || purpose == BotNav_C4Progress)
            && GetVectorDistance(work.destination, destination, true) > 0.01)
            return false;
        Array_Copy(destination, g_BotNavWork[client][purpose].destination, 3);
        return true;
    }
    if (!IsBotNavResultCurrent(work, purpose, origin, destination))
        return false;

    if (purpose == BotNav_BombTravel || purpose == BotNav_TObjective || purpose == BotNav_TGuardSpot
        || purpose == BotNav_C4Progress || purpose == BotNav_RetakeCover || purpose == BotNav_CTLooseGuard)
        g_BotNavWork[client][purpose].consumed = true;
    else
        CancelBotNavWork(client, purpose);
    if (status == BotNav_Reachable)
    {
        Array_Copy(work.resultPosition, resultPosition, 3);
        distance = work.distance;
    }
    return true;
}

void QueueBotNavWork(int client, BotNavPurpose purpose, int targetRef, const float destination[3])
{
    BotNavWork work;
    work.serial = GetClientSerial(client);
    work.round = g_DRRoundSerial;
    work.team = GetClientTeam(client);
    work.phase = Get5_GetGameState();
    work.unfrozen = g_bFreezetimeEnd;
    work.planted = g_bBombPlanted;
    work.revision = g_BotNavRevision;
    work.targetRef = targetRef;
    work.order = ++g_BotNavOrder;
    work.queuedTick = GetGameTickCount();
    work.status = BotNav_Pending;
    work.consumed = false;
    work.guardLegChecked = false;
    Array_Copy(destination, work.destination, 3);
    g_BotNavWork[client][purpose] = work;
}

BotNavStatus RequestBotNavWork(int client, BotNavPurpose purpose, int targetRef, const float origin[3],
    const float destination[3], float resultPosition[3], float &distance)
{
    BotNavStatus status;
    if (ReadBotNavWork(client, purpose, targetRef, origin, destination, resultPosition, distance, status))
        return status;
    QueueBotNavWork(client, purpose, targetRef, destination);
    return BotNav_Pending;
}

int BotNavPriority(BotNavPurpose purpose)
{
    switch (purpose)
    {
        case BotNav_BombTravel, BotNav_BombEscape, BotNav_LooseBomb, BotNav_RetakeCover: return 0;
        case BotNav_WeaponPickup: return 2;
    }
    return 1;
}

bool FindNextBotNavWork(int &selected, BotNavPurpose &purpose)
{
    selected = 0;
    int priority = 3, order = 0;
    for (int client = 1; client <= MaxClients; client++)
    {
        for (int slot = 0; slot < view_as<int>(BotNavPurpose_Count); slot++)
        {
            if (g_BotNavWork[client][slot].serial == 0 || g_BotNavWork[client][slot].status != BotNav_Pending)
                continue;
            BotNavPurpose candidate = view_as<BotNavPurpose>(slot);
            int candidatePriority = BotNavPriority(candidate), candidateOrder = g_BotNavWork[client][slot].order;
            if (candidatePriority < priority || (candidatePriority == priority && candidateOrder < order))
            {
                selected = client;
                purpose = candidate;
                priority = candidatePriority;
                order = candidateOrder;
            }
        }
    }
    return selected != 0;
}

void SetBotNavFirstHop(BotNavWork work)
{
    if (work.startArea == work.goalArea)
        return;

    CNavArea next = work.goalArea;
    CNavArea parent = next.Parent;
    while (parent != INVALID_NAV_AREA && parent != work.startArea)
    {
        next = parent;
        parent = next.Parent;
    }

    if (parent == work.startArea && next != work.goalArea)
        next.GetCenter(work.resultPosition);
}

void PumpBotNavWork(int tick)
{
    if (g_BotNavPumpTick == tick || DR_Paused()) return;
    g_BotNavPumpTick = tick;

    int client;
    BotNavPurpose purpose;
    while (FindNextBotNavWork(client, purpose))
    {
        BotNavWork work;
        work = g_BotNavWork[client][purpose];
        if (!BotNavContextMatches(client, work))
        {
            CancelBotNavWork(client, purpose);
            continue;
        }

        GetClientAbsOrigin(client, work.origin);
        if (!ResolveBotNavDestination(client, purpose, work.targetRef, work.destination))
        {
            CancelBotNavWork(client, purpose);
            continue;
        }

        work.startArea = BotNavEndpointArea(work.origin, purpose, true);
        work.goalArea = BotNavEndpointArea(work.destination, purpose, false);
        work.distance = 0.0;
        Array_Copy(work.destination, work.resultPosition, 3);
        bool reachable;
        TraceTNavBudget(tick, client, purpose, work.queuedTick);
        if (purpose == BotNav_TGuardSpot && g_bBombPlanted)
        {
            if (!PumpTGuardPath(work, reachable))
            {
                g_BotNavWork[client][purpose] = work;
                return;
            }
        }
        else if (purpose == BotNav_CTLooseGuard && IsLooseGuardNeighborhoodRequest(client))
            reachable = BuildLooseGuardNeighborhood(work.goalArea);
        else if (purpose == BotNav_BombEscape)
            work.status = FindBombEscapeRoute(work.origin, work.destination, work.startArea, work.resultPosition, work.distance);
        else if (purpose == BotNav_Save)
            reachable = FindSaveTargetAwayFrom(work.origin, work.destination, work.startArea, work.resultPosition, work.distance);
        else
        {
            reachable = GetNavTravelDistance(work.origin, work.destination, work.startArea, work.goalArea, work.distance);
            if (reachable && ((purpose == BotNav_TObjective && g_bBombPlanted) || purpose == BotNav_C4Progress || purpose == BotNav_CTLooseGuard))
                SetBotNavFirstHop(work);
        }

        work.checkedAt = GetGameTime();
        if (purpose != BotNav_BombEscape)
            work.status = reachable ? BotNav_Reachable : BotNav_Unreachable;
        g_BotNavWork[client][purpose] = work;
        if (purpose == BotNav_BombTravel)
        {
            float distance, seconds;
            BotNavStatus status = GetBombTravelEstimate(client, distance, seconds);
            PublishRetakeLeadEstimate(client, status, work.distance, work.checkedAt);
            if (status == BotNav_Reachable && g_fNextBombPlanAt > 0.0 && g_bBombPlanted)
            {
                int bomb = EntRefToEntIndex(work.targetRef);
                int defuser = GetActiveCTDefuser(bomb);
                g_bRetakeTooLate[client] = !(defuser != 0 && IsDefuseInTime(bomb))
                    && GetEntPropFloat(bomb, Prop_Send, "m_flC4Blow") - work.checkedAt
                        < seconds + GetDefuseDuration(client) + 0.5;
                PlanCTRetake(client, bomb, 0, defuser, work.checkedAt);
            }
        }
        else if (purpose == BotNav_BombEscape)
            ConsumeBombEscapeRoute(client);
        else if (purpose == BotNav_LooseBomb)
            UpdateLooseBombRescue(work.checkedAt);
        else if (purpose == BotNav_RetakeCover)
        {
            int bomb = EntRefToEntIndex(work.targetRef);
            PlanCTRetake(client, bomb, 0, GetActiveCTDefuser(bomb), work.checkedAt);
        }
        else if (purpose == BotNav_CTLooseGuard)
            ConsumeLooseGuardRoute(client, work);
        else if (purpose == BotNav_DropPickup)
            ConsumeReservedDropRoute(client, work.targetRef);
        return;
    }
}
