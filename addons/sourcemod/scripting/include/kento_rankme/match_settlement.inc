#if defined _rankme_match_settlement_included
	#endinput
#endif
#define _rankme_match_settlement_included

#include <kento_rankme/match_scoring>

#define RANKME_TEAM_SIZE 5
#define RANKME_MATCH_SIZE (2 * RANKME_TEAM_SIZE)
#define RANKME_MATCH_IDENTITY_SIZE (MAX_NAME_LENGTH + 5)

enum RankMeMatchState
{
	RankMeMatch_Idle,
	RankMeMatch_WaitingForFirstRound,
	RankMeMatch_Live,
};

enum RankMeRoundState
{
	RankMeRound_Idle,
	RankMeRound_Freeze,
	RankMeRound_Active,
	RankMeRound_Ended,
};

enum
{
	RankMeImpact_Low,
	RankMeImpact_Normal,
	RankMeImpact_Key,
	RankMeImpact_Decisive,
};

enum struct RankMeMatchPlayer
{
	char identity[RANKME_MATCH_IDENTITY_SIZE];
	int recordId;
	int team;
	int startScore;
	int rounds;
	float impact;
	int damage;
	int supportRounds;
	float objectiveUnits;
	int contributionRounds;
}

enum struct RankMeRoundPlayer
{
	int serial;
	int health;
	int healthBeforeDeath;
	int equipment;
	int damage;
	bool alive;
	bool died;
	bool participated;
	bool killed;
	bool supported;
}

enum struct RankMeRoundDeath
{
	int killer;
	int flashAssister;
	int tier;
	int order;
	float time;
	bool traded;
}

enum struct RankMePendingSettlement
{
	int recordId;
	int serial;
	int startScore;
	int finalScore;
	bool won;
	float noticeAt;
}

RankMeMatchState g_RankMeMatchState;
RankMePendingSettlement g_RankMePendingSettlement[MAXPLAYERS + 1];

RankMeRoundState g_RankMeRoundState;
RankMeMatchPlayer g_RankMeMatchPlayers[RANKME_MATCH_SIZE];
RankMeRoundPlayer g_RankMeRoundPlayers[RANKME_MATCH_SIZE];
RankMeRoundDeath g_RankMeRoundDeaths[RANKME_MATCH_SIZE];
int g_iRankMeRoundDamage[RANKME_MATCH_SIZE][RANKME_MATCH_SIZE];
int g_iRankMeClutchPlayer[2];
int g_iRankMeDecisiveVictim;
int g_iRankMeRoundTTeam;
int g_iRankMeRoundKills;
int g_iRankMeRoundWinner;
CSRoundEndReason g_RankMeRoundEndReason;
bool g_bRankMeRoundPlanted;
bool g_bRankMeRoundExploded;
int g_iRankMeRoundPlanter;
int g_iRankMeRoundDefuser;
int g_iRankMeDefuseUnits;

void ResetRankMeMatch()
{
	g_RankMeMatchState = RankMeMatch_Idle;
	g_RankMeRoundState = RankMeRound_Idle;
}

bool IsRankMeGet5Live()
{
	return GetFeatureStatus(FeatureType_Native, "Get5_GetGameState") == FeatureStatus_Available
		&& Get5_GetGameState() == Get5State_Live;
}

bool GetRankMeMatchIdentity(int client, char[] identity, int size)
{
	if (!IsRankMeClient(client))
		return false;

	if (IsRankMeBotIdentity(client)) {
		char name[MAX_NAME_LENGTH];
		GetClientName(client, name, sizeof(name));
		FormatEx(identity, size, "bot:%s", name);
		return name[0] != '\0';
	}

	char steam[32];
	if (!GetClientAuthId(client, AuthId_Steam2, steam, sizeof(steam)))
		return false;

	FormatEx(identity, size, "steam:%s", steam);
	return true;
}

int FindRankMeMatchPlayer(int client)
{
	char identity[RANKME_MATCH_IDENTITY_SIZE];
	if (g_RankMeMatchState != RankMeMatch_Live || !GetRankMeMatchIdentity(client, identity, sizeof(identity)))
		return -1;

	return FindRankMeMatchIdentity(identity);
}

int FindRankMeMatchIdentity(const char[] identity)
{
	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		if (StrEqual(identity, g_RankMeMatchPlayers[i].identity))
			return i;
	}
	return -1;
}

bool CanRecordRankMeCombat()
{
	return g_RankMeMatchState == RankMeMatch_Live && g_RankMeRoundState == RankMeRound_Active;
}

bool IsRankMeRoundSide(int player, int side)
{
	return player >= 0 && ((side == CS_TEAM_T && g_RankMeMatchPlayers[player].team == g_iRankMeRoundTTeam)
		|| (side == CS_TEAM_CT && g_RankMeMatchPlayers[player].team == 1 - g_iRankMeRoundTTeam));
}

void StartRankMeRound(int tTeam)
{
	RankMeRoundPlayer emptyPlayer;
	RankMeRoundDeath emptyDeath;
	emptyDeath.killer = -1;
	emptyDeath.flashAssister = -1;
	for (int player = 0; player < RANKME_MATCH_SIZE; player++) {
		g_RankMeRoundPlayers[player] = emptyPlayer;
		g_RankMeRoundDeaths[player] = emptyDeath;
		for (int attacker = 0; attacker < RANKME_MATCH_SIZE; attacker++)
			g_iRankMeRoundDamage[player][attacker] = 0;
	}
	g_iRankMeClutchPlayer[0] = -1;
	g_iRankMeClutchPlayer[1] = -1;
	g_iRankMeDecisiveVictim = -1;
	g_iRankMeRoundTTeam = tTeam;
	g_iRankMeRoundKills = 0;
	g_bRankMeRoundPlanted = false;
	g_bRankMeRoundExploded = false;
	g_iRankMeRoundPlanter = -1;
	g_iRankMeRoundDefuser = -1;
	g_iRankMeDefuseUnits = 0;
	g_RankMeRoundState = RankMeRound_Freeze;
}

bool StartRankMeRoundCombat()
{
	if (g_RankMeMatchState != RankMeMatch_Live || g_RankMeRoundState != RankMeRound_Freeze)
		return false;
	g_RankMeRoundState = RankMeRound_Active;
	return true;
}

void ReadRankMeRoundSituation(int alive[2], int health[2], int last[2])
{
	for (int player = 0; player < RANKME_MATCH_SIZE; player++) {
		if (!g_RankMeRoundPlayers[player].alive)
			continue;

		int team = g_RankMeMatchPlayers[player].team;
		alive[team]++;
		int hp = g_RankMeRoundPlayers[player].health;
		health[team] += hp > 0 ? hp : g_RankMeRoundPlayers[player].healthBeforeDeath;
		last[team] = player;
	}
}

void UpdateRankMeClutchPlayers()
{
	int alive[2] = {0, 0}, health[2] = {0, 0}, last[2] = {-1, -1};
	ReadRankMeRoundSituation(alive, health, last);
	for (int team = 0; team < 2; team++) {
		if (alive[team] != 1)
			g_iRankMeClutchPlayer[team] = -1;
		else if (alive[1 - team] >= 2)
			g_iRankMeClutchPlayer[team] = last[team];
	}
}

void CaptureRankMeRoundPlayer(int player, int serial, int health, int equipment, bool participated = true)
{
	if (participated)
		g_RankMeRoundPlayers[player].participated = true;
	if (health <= 0 || g_RankMeRoundPlayers[player].died)
		return;

	bool becameAlive = !g_RankMeRoundPlayers[player].alive;
	g_RankMeRoundPlayers[player].serial = serial;
	g_RankMeRoundPlayers[player].health = health;
	g_RankMeRoundPlayers[player].healthBeforeDeath = 0;
	g_RankMeRoundPlayers[player].equipment = equipment;
	g_RankMeRoundPlayers[player].alive = true;
	if (becameAlive)
		UpdateRankMeClutchPlayers();
}

void DropRankMeRoundPlayer(int serial)
{
	if (!CanRecordRankMeCombat())
		return;

	for (int player = 0; player < RANKME_MATCH_SIZE; player++) {
		if (g_RankMeRoundPlayers[player].serial != serial || !g_RankMeRoundPlayers[player].alive)
			continue;

		g_RankMeRoundPlayers[player].alive = false;
		UpdateRankMeClutchPlayers();
		return;
	}
}

void RecordRankMeRoundHurt(int victim, int attacker, int remainingHealth, int reportedDamage)
{
	if (!CanRecordRankMeCombat() || !g_RankMeRoundPlayers[victim].alive)
		return;

	int previousHealth = g_RankMeRoundPlayers[victim].health;
	int damage = previousHealth - remainingHealth;
	if (damage > reportedDamage)
		damage = reportedDamage;
	if (remainingHealth == 0 && previousHealth > 0)
		g_RankMeRoundPlayers[victim].healthBeforeDeath = previousHealth;
	g_RankMeRoundPlayers[victim].health = remainingHealth;
	g_RankMeRoundPlayers[victim].participated = true;

	if (damage <= 0 || attacker < 0 || g_RankMeMatchPlayers[attacker].team == g_RankMeMatchPlayers[victim].team)
		return;

	g_RankMeRoundPlayers[attacker].participated = true;
	g_RankMeRoundPlayers[attacker].damage += damage;
	g_iRankMeRoundDamage[victim][attacker] += damage;
}

int FindRankMeTradedDeath(int killer, int team, float now)
{
	int traded = -1;
	for (int victim = 0; victim < RANKME_MATCH_SIZE; victim++) {
		if (g_RankMeRoundDeaths[victim].killer != killer || g_RankMeRoundDeaths[victim].traded
			|| g_RankMeMatchPlayers[victim].team != team || now - g_RankMeRoundDeaths[victim].time > 5.0)
			continue;
		if (traded < 0 || g_RankMeRoundDeaths[victim].order > g_RankMeRoundDeaths[traded].order)
			traded = victim;
	}
	return traded;
}

int ClassifyRankMeKill(int victim, int attacker, int traded, float bombTime, float defuseTime)
{
	int alive[2] = {0, 0}, health[2] = {0, 0}, last[2] = {-1, -1};
	ReadRankMeRoundSituation(alive, health, last);
	int team = g_RankMeMatchPlayers[attacker].team;
	int enemy = 1 - team;

	if (g_bRankMeRoundPlanted && IsRankMeRoundSide(attacker, CS_TEAM_CT) && bombTime >= 0.0) {
		if (alive[enemy] == 1 && (defuseTime < 0.0 || bombTime < defuseTime))
			return RankMeImpact_Low;
	} else if (alive[team] >= alive[enemy] + 3 && health[team] > health[enemy]) {
		return RankMeImpact_Low;
	}

	if (alive[enemy] == 1 && g_iRankMeClutchPlayer[team] == attacker && g_RankMeRoundPlayers[attacker].alive)
		g_iRankMeDecisiveVictim = victim;

	int equipmentLead = g_RankMeRoundPlayers[attacker].equipment - g_RankMeRoundPlayers[victim].equipment;
	if ((g_iRankMeRoundKills == 0 && alive[team] == 5 && alive[enemy] == 5 && equipmentLead < 2)
		|| (traded >= 0 && alive[team] + 1 == alive[enemy]))
		return RankMeImpact_Key;
	return RankMeImpact_Normal;
}

void RecordRankMeRoundDeath(int victim, int attacker, int assister, bool flash, float now, float bombTime, float defuseTime)
{
	if (!CanRecordRankMeCombat() || !g_RankMeRoundPlayers[victim].alive || g_RankMeRoundPlayers[victim].died)
		return;

	if (attacker >= 0 && g_RankMeMatchPlayers[attacker].team != g_RankMeMatchPlayers[victim].team) {
		int team = g_RankMeMatchPlayers[attacker].team;
		int traded = FindRankMeTradedDeath(victim, team, now);
		g_RankMeRoundDeaths[victim].tier = ClassifyRankMeKill(victim, attacker, traded, bombTime, defuseTime);
		g_RankMeRoundDeaths[victim].killer = attacker;
		g_RankMeRoundDeaths[victim].order = ++g_iRankMeRoundKills;
		g_RankMeRoundDeaths[victim].time = now;
		g_RankMeRoundPlayers[attacker].killed = true;
		g_RankMeRoundPlayers[attacker].participated = true;

		if (traded >= 0) {
			g_RankMeRoundDeaths[traded].traded = true;
			g_RankMeRoundPlayers[traded].supported = true;
			g_RankMeRoundPlayers[attacker].supported = true;
		}
		if (assister >= 0 && assister != attacker && g_RankMeMatchPlayers[assister].team == team) {
			g_RankMeRoundPlayers[assister].supported = true;
			g_RankMeRoundPlayers[assister].participated = true;
			if (flash)
				g_RankMeRoundDeaths[victim].flashAssister = assister;
		}
	}

	g_RankMeRoundPlayers[victim].participated = true;
	g_RankMeRoundPlayers[victim].died = true;
	g_RankMeRoundPlayers[victim].alive = false;
	UpdateRankMeClutchPlayers();
}

void RecordRankMeBombPlant(int planter)
{
	if (!CanRecordRankMeCombat() || g_bRankMeRoundPlanted)
		return;

	g_bRankMeRoundPlanted = true;
	if (IsRankMeRoundSide(planter, CS_TEAM_T)) {
		g_iRankMeRoundPlanter = planter;
		g_RankMeRoundPlayers[planter].participated = true;
	}
}

bool CanRecordRankMeBombResult(int winner, CSRoundEndReason reason)
{
	return g_bRankMeRoundPlanted && g_RankMeMatchState == RankMeMatch_Live
		&& (g_RankMeRoundState == RankMeRound_Active
			|| (g_RankMeRoundState == RankMeRound_Ended && g_iRankMeRoundWinner == winner && g_RankMeRoundEndReason == reason));
}

void RecordRankMeBombDefuse(int defuser, float timeLeft)
{
	if (!CanRecordRankMeBombResult(CS_TEAM_CT, CSRoundEnd_BombDefused) || g_iRankMeRoundDefuser >= 0
		|| !IsRankMeRoundSide(defuser, CS_TEAM_CT))
		return;

	g_iRankMeRoundDefuser = defuser;
	g_iRankMeDefuseUnits = timeLeft >= 0.0 && timeLeft <= 5.0 ? 2 : 1;
}

void RecordRankMeBombExplosion()
{
	if (CanRecordRankMeBombResult(CS_TEAM_T, CSRoundEnd_TargetBombed))
		g_bRankMeRoundExploded = true;
}

void EndRankMeRound(int winner, CSRoundEndReason reason)
{
	if (g_RankMeMatchState == RankMeMatch_Live
		&& (reason == CSRoundEnd_CTSurrender || reason == CSRoundEnd_TerroristsSurrender)) {
		ResetRankMeMatch();
		return;
	}

	if (!CanRecordRankMeCombat())
		return;
	if ((winner != CS_TEAM_T && winner != CS_TEAM_CT) || reason == CSRoundEnd_GameStart || reason == CSRoundEnd_Draw) {
		g_RankMeRoundState = RankMeRound_Idle;
		return;
	}

	g_iRankMeRoundWinner = winner;
	g_RankMeRoundEndReason = reason;
	g_RankMeRoundState = RankMeRound_Ended;
}

void ApplyRankMeKillImpact(int victim)
{
	int killer = g_RankMeRoundDeaths[victim].killer;
	int flash = g_RankMeRoundDeaths[victim].flashAssister;
	float weight = GetRankMeImpactWeight(g_RankMeRoundDeaths[victim].tier);
	g_RankMeMatchPlayers[killer].impact += weight * 0.40;
	g_RankMeMatchPlayers[victim].impact -= weight * (g_RankMeRoundDeaths[victim].traded ? 0.50 : 1.0);

	float damageWeight = weight * (flash >= 0 ? 0.50 : 0.60);
	if (flash >= 0)
		g_RankMeMatchPlayers[flash].impact += weight * 0.10;

	int damage = 0;
	for (int player = 0; player < RANKME_MATCH_SIZE; player++)
		damage += g_iRankMeRoundDamage[victim][player];

	if (damage == 0) {
		g_RankMeMatchPlayers[killer].impact += damageWeight;
		return;
	}
	for (int player = 0; player < RANKME_MATCH_SIZE; player++)
		g_RankMeMatchPlayers[player].impact += damageWeight * float(g_iRankMeRoundDamage[victim][player]) / float(damage);
}

void FinishRankMeRound()
{
	if (g_RankMeRoundState != RankMeRound_Ended)
		return;
	g_RankMeRoundState = RankMeRound_Idle;

	int winner = g_iRankMeRoundWinner == CS_TEAM_T ? g_iRankMeRoundTTeam : 1 - g_iRankMeRoundTTeam;
	CSRoundEndReason elimination = g_iRankMeRoundWinner == CS_TEAM_T ? CSRoundEnd_TerroristWin : CSRoundEnd_CTWin;
	int decisive = g_iRankMeDecisiveVictim;
	if (g_RankMeRoundEndReason == elimination && decisive >= 0
		&& g_iRankMeClutchPlayer[winner] == g_RankMeRoundDeaths[decisive].killer)
		g_RankMeRoundDeaths[decisive].tier = RankMeImpact_Decisive;

	int objective = -1, units = 0;
	if (g_iRankMeRoundWinner == CS_TEAM_T && g_RankMeRoundEndReason == CSRoundEnd_TargetBombed && g_bRankMeRoundExploded) {
		objective = g_iRankMeRoundPlanter;
		units = 1;
	} else if (g_iRankMeRoundWinner == CS_TEAM_CT && g_RankMeRoundEndReason == CSRoundEnd_BombDefused) {
		objective = g_iRankMeRoundDefuser;
		units = g_iRankMeDefuseUnits;
	}

	for (int player = 0; player < RANKME_MATCH_SIZE; player++) {
		if (g_RankMeRoundDeaths[player].killer >= 0)
			ApplyRankMeKillImpact(player);

		if (player == objective)
			g_RankMeMatchPlayers[player].objectiveUnits += float(units);
		else if (!g_RankMeRoundPlayers[player].participated)
			continue;

		g_RankMeMatchPlayers[player].rounds++;
		g_RankMeMatchPlayers[player].damage += g_RankMeRoundPlayers[player].damage;
		if (g_RankMeRoundPlayers[player].supported)
			g_RankMeMatchPlayers[player].supportRounds++;
		if (g_RankMeRoundPlayers[player].killed || g_RankMeRoundPlayers[player].supported
			|| player == objective || g_RankMeRoundPlayers[player].damage >= 30)
			g_RankMeMatchPlayers[player].contributionRounds++;
	}
}

int FindRankMeRoundClient(int client)
{
	int player = FindRankMeMatchPlayer(client);
	return player >= 0 && IsRankMeRoundSide(player, GetClientTeam(client)) ? player : -1;
}

int GetRankMeRoundEquipment(int client)
{
	return (GetPlayerWeaponSlot(client, CS_SLOT_PRIMARY) != -1 ? 1 : 0) + (GetClientArmor(client) > 0 ? 1 : 0);
}

void CaptureRankMeRoundClient(int player, int client, bool participated = true)
{
	bool alive = IsPlayerAlive(client);
	CaptureRankMeRoundPlayer(player, GetClientSerial(client), alive ? GetClientHealth(client) : 0,
		alive ? GetRankMeRoundEquipment(client) : 0, participated);
}

Action RankMeOnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damageType)
{
	if (CanRecordRankMeCombat() && damage > 0.0 && ShouldGatherRankStats() && IsPlayerAlive(victim)) {
		int player = FindRankMeRoundClient(victim);
		if (player >= 0)
			CaptureRankMeRoundClient(player, victim, false);
	}
	return Plugin_Continue;
}

void GatherRankMeRoundHurt(Handle event, int victim, int attacker)
{
	if (!CanRecordRankMeCombat())
		return;

	int target = FindRankMeRoundClient(victim);
	if (target < 0 || g_RankMeRoundPlayers[target].died)
		return;

	int damage = GetEventInt(event, "dmg_health");
	int health = GetEventInt(event, "health");
	if (health < 0)
		health = 0;

	int serial = GetClientSerial(victim);
	bool canSampleEquipment = health > 0 && IsPlayerAlive(victim);
	if (!g_RankMeRoundPlayers[target].alive || g_RankMeRoundPlayers[target].serial != serial) {
		int previousHealth = health + damage;
		int maxHealth = GetEntProp(victim, Prop_Data, "m_iMaxHealth");
		CaptureRankMeRoundPlayer(target, serial, previousHealth < maxHealth ? previousHealth : maxHealth,
			canSampleEquipment ? GetRankMeRoundEquipment(victim) : 0);
	} else if (canSampleEquipment) {
		g_RankMeRoundPlayers[target].equipment = GetRankMeRoundEquipment(victim);
	}

	int shooter = FindRankMeRoundClient(attacker);
	if (shooter >= 0 && shooter != target && IsPlayerAlive(attacker))
		CaptureRankMeRoundClient(shooter, attacker);
	RecordRankMeRoundHurt(target, shooter, health, damage);
}

int FindRankMePlantedBomb(bool ticking)
{
	int bomb = -1;
	while ((bomb = FindEntityByClassname(bomb, "planted_c4")) != -1) {
		if (!ticking || GetEntProp(bomb, Prop_Send, "m_bBombTicking"))
			return bomb;
	}
	return -1;
}

float GetRankMeBombTimeLeft(int bomb, float now)
{
	if (bomb == -1)
		return -1.0;

	float blowTime = GetEntPropFloat(bomb, Prop_Send, "m_flC4Blow");
	return blowTime > 0.0 ? blowTime - now : -1.0;
}

float GetRankMeFastestDefuse(int bomb, float now)
{
	int defuser = GetEntPropEnt(bomb, Prop_Send, "m_hBombDefuser");
	float countdown = GetEntPropFloat(bomb, Prop_Send, "m_flDefuseCountDown");
	float fastest = -1.0;
	for (int client = 1; client <= MaxClients; client++) {
		if (!IsRankMeClient(client) || GetClientTeam(client) != CS_TEAM_CT || !IsPlayerAlive(client))
			continue;

		float duration = GetEntProp(client, Prop_Send, "m_bHasDefuser") ? 5.0 : 10.0;
		if (client == defuser && countdown > 0.0 && countdown >= now && GetEntProp(client, Prop_Send, "m_bIsDefusing")
			&& countdown - now < duration)
			duration = countdown - now;
		if (fastest < 0.0 || duration < fastest)
			fastest = duration;
	}
	return fastest;
}

void GatherRankMeRoundDeath(int victim, int attacker, int assister, bool flash)
{
	if (!CanRecordRankMeCombat())
		return;

	int target = FindRankMeRoundClient(victim);
	if (target < 0 || g_RankMeRoundPlayers[target].died)
		return;

	int serial = GetClientSerial(victim);
	if (g_RankMeRoundPlayers[target].serial != serial)
		CaptureRankMeRoundPlayer(target, serial, GetEntProp(victim, Prop_Data, "m_iMaxHealth"), 0);

	int killer = FindRankMeRoundClient(attacker);
	if (killer >= 0 && killer != target && IsPlayerAlive(attacker))
		CaptureRankMeRoundClient(killer, attacker);

	float now = GetGameTime();
	float bombTime = -1.0, defuseTime = -1.0;
	if (g_bRankMeRoundPlanted && IsRankMeRoundSide(killer, CS_TEAM_CT) && IsRankMeRoundSide(target, CS_TEAM_T)) {
		int bomb = FindRankMePlantedBomb(true);
		bombTime = GetRankMeBombTimeLeft(bomb, now);
		if (bombTime >= 0.0)
			defuseTime = GetRankMeFastestDefuse(bomb, now);
	}

	RecordRankMeRoundDeath(target, killer, FindRankMeRoundClient(assister), flash, now, bombTime, defuseTime);
}

bool TryStartRankMeMatch(int tTeam)
{
	if (!g_bEnabled || !g_cvarGatherStats.BoolValue)
		return false;

	RankMeMatchPlayer emptyPlayer;
	int count;
	int teamCounts[2];
	for (int client = 1; client <= MaxClients; client++) {
		if (!IsRankMeClient(client))
			continue;

		int side = GetClientTeam(client);
		if (side != CS_TEAM_T && side != CS_TEAM_CT)
			continue;

		int team = side == CS_TEAM_T ? tTeam : 1 - tTeam;
		if (++teamCounts[team] > RANKME_TEAM_SIZE) {
			LogError("[RankMe] Cannot capture the match roster: more than five players on a team");
			return false;
		}

		int recordId = g_iRankMeRecordId[client];
		char identity[RANKME_MATCH_IDENTITY_SIZE];
		if (!OnDB[client] || recordId <= 0 || !GetRankMeMatchIdentity(client, identity, sizeof(identity))) {
			LogError("[RankMe] Cannot capture the match roster: client %d has no loaded record or identity", client);
			return false;
		}

		for (int i = 0; i < count; i++) {
			if (g_RankMeMatchPlayers[i].recordId == recordId || StrEqual(g_RankMeMatchPlayers[i].identity, identity)) {
				LogError("[RankMe] Cannot capture the match roster: duplicate record or identity for client %d", client);
				return false;
			}
		}

		g_RankMeMatchPlayers[count] = emptyPlayer;
		strcopy(g_RankMeMatchPlayers[count].identity, RANKME_MATCH_IDENTITY_SIZE, identity);
		g_RankMeMatchPlayers[count].recordId = recordId;
		g_RankMeMatchPlayers[count].team = team;
		g_RankMeMatchPlayers[count].startScore = g_aStats[client].SCORE;
		count++;
	}

	if (count != RANKME_MATCH_SIZE) {
		LogError("[RankMe] Cannot capture the match roster: expected five players per team, got %d and %d", teamCounts[0], teamCounts[1]);
		return false;
	}

	g_RankMeMatchState = RankMeMatch_Live;
	return true;
}

public void Get5_OnGoingLive(Handle event)
{
	ResetRankMeMatch();
	g_RankMeMatchState = RankMeMatch_WaitingForFirstRound;
}

public void Get5_OnRoundStart(Handle event)
{
	bool firstRound = g_RankMeMatchState == RankMeMatch_WaitingForFirstRound;
	if ((!firstRound && g_RankMeMatchState != RankMeMatch_Live) || !IsRankMeGet5Live())
		return;

	if (firstRound)
		g_RankMeMatchState = RankMeMatch_Idle;
	else
		FinishRankMeRound();
	g_RankMeRoundState = RankMeRound_Idle;

	if (GetFeatureStatus(FeatureType_Native, "Get5_CSTeamToGet5Team") != FeatureStatus_Available) {
		LogError("[RankMe] Cannot start scoring the round: Get5 team native unavailable");
		return;
	}

	int tTeam = Get5_CSTeamToGet5Team(CS_TEAM_T);
	if ((tTeam != 0 && tTeam != 1) || Get5_CSTeamToGet5Team(CS_TEAM_CT) != 1 - tTeam) {
		LogError("[RankMe] Cannot start scoring the round: invalid Get5 team mapping");
		return;
	}

	if (!firstRound || TryStartRankMeMatch(tTeam))
		StartRankMeRound(tTeam);
}

#define RANKME_SCORE_MIN (-RANKME_SCORE_MAX - 1)

public void Get5_OnSeriesResult(Handle event)
{
	float noticeAt = GetTickedTime() + 3.0;
	if (g_RankMeMatchState != RankMeMatch_Live || !g_bEnabled || !g_cvarGatherStats.BoolValue
		|| !IsRankMeGet5Live()
		|| GetFeatureStatus(FeatureType_Native, "Get5_GetMapNumber") != FeatureStatus_Available
		|| GetFeatureStatus(FeatureType_Native, "Get5_CSTeamToGet5Team") != FeatureStatus_Available
		|| Get5_GetMapNumber() != 1) {
		ResetRankMeMatch();
		return;
	}

	int tScore = CS_GetTeamScore(CS_TEAM_T);
	int ctScore = CS_GetTeamScore(CS_TEAM_CT);
	if (tScore < 0 || ctScore < 0 || tScore == ctScore) {
		ResetRankMeMatch();
		return;
	}

	int winner = Get5_CSTeamToGet5Team(tScore > ctScore ? CS_TEAM_T : CS_TEAM_CT);
	if (winner != 0 && winner != 1) {
		LogError("[RankMe] Cannot settle the match: invalid winning team");
		ResetRankMeMatch();
		return;
	}

	int roundMargin = tScore > ctScore ? tScore - ctScore : ctScore - tScore;
	FinishRankMeRound();
	ResetRankMeMatch();
	CommitRankMeMatchResult(winner, roundMargin, noticeAt);
}

void LogRankMeMatchSqlError(const char[] operation)
{
	char error[256];
	SQL_GetError(g_hStatsDb, error, sizeof(error));
	LogError("[RankMe] %s: %s", operation, error);
}

bool RankMeTableSupportsTransactions()
{
	char query[768], table[sizeof(g_sSQLTable) * 2 + 1];
	if (!SQL_EscapeString(g_hStatsDb, g_sSQLTable, table, sizeof(table))) {
		LogRankMeMatchSqlError("Cannot escape the table name for engine lookup");
		return false;
	}

	FormatEx(query, sizeof(query), "SELECT e.`TRANSACTIONS` FROM information_schema.TABLES t JOIN information_schema.ENGINES e ON t.ENGINE = e.ENGINE WHERE t.TABLE_SCHEMA = DATABASE() AND t.TABLE_NAME = '%s'", table);
	DBResultSet row = SQL_Query(g_hStatsDb, query);
	if (row == null) {
		LogRankMeMatchSqlError("Cannot check the transactional table engine");
		return false;
	}

	char transactions[8];
	if (SQL_FetchRow(row))
		SQL_FetchString(row, 0, transactions, sizeof(transactions));
	delete row;

	if (!StrEqual(transactions, "YES", false)) {
		LogError("[RankMe] Cannot settle the match: the MySQL table does not support transactions");
		return false;
	}
	return true;
}

bool ReadRankMeMatchRows(int wins[RANKME_MATCH_SIZE], int losses[RANKME_MATCH_SIZE])
{
	char ids[RANKME_MATCH_SIZE * 12], query[512];
	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		Format(ids, sizeof(ids), "%s%s%d", ids, i == 0 ? "" : ",", g_RankMeMatchPlayers[i].recordId);
	}
	FormatEx(query, sizeof(query), "SELECT id, score, match_win, match_lose FROM `%s` WHERE id IN (%s)%s",
		g_sSQLTable, ids, g_bMysql ? " FOR UPDATE" : "");

	DBResultSet rows = SQL_Query(g_hStatsDb, query);
	if (rows == null) {
		LogRankMeMatchSqlError("Cannot lock and read the match rows");
		return false;
	}
	if (SQL_GetRowCount(rows) != RANKME_MATCH_SIZE) {
		LogError("[RankMe] Cannot settle the match: expected %d distinct database rows, found %d", RANKME_MATCH_SIZE, SQL_GetRowCount(rows));
		delete rows;
		return false;
	}

	int seen;
	while (SQL_FetchRow(rows)) {
		int id = SQL_FetchInt(rows, 0);
		int index = 0;
		while (index < RANKME_MATCH_SIZE && g_RankMeMatchPlayers[index].recordId != id)
			index++;

		if (index == RANKME_MATCH_SIZE || (seen & (1 << index)) != 0
			|| SQL_FetchInt(rows, 1) != g_RankMeMatchPlayers[index].startScore) {
			LogError("[RankMe] Cannot settle the match: unexpected record or changed starting score for ID %d", id);
			delete rows;
			return false;
		}

		seen |= 1 << index;
		wins[index] = SQL_FetchInt(rows, 2);
		losses[index] = SQL_FetchInt(rows, 3);
	}
	delete rows;
	return true;
}

int AppendRankMeMatchCase(char[] query, int capacity, int offset, const char[] field,
	const int values[RANKME_MATCH_SIZE], int team)
{
	offset += FormatEx(query[offset], capacity - offset, "%s = CASE id", field);
	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		if (team == -1 || g_RankMeMatchPlayers[i].team == team) {
			offset += FormatEx(query[offset], capacity - offset, " WHEN %d THEN %d",
				g_RankMeMatchPlayers[i].recordId, values[i]);
		}
	}
	return offset + FormatEx(query[offset], capacity - offset, " ELSE %s END", field);
}

bool WriteRankMeMatchRows(int winningTeam, const int finalScores[RANKME_MATCH_SIZE], int wins[RANKME_MATCH_SIZE], int losses[RANKME_MATCH_SIZE])
{
	if (!ReadRankMeMatchRows(wins, losses) || (g_bMysql && !RankMeTableSupportsTransactions()))
		return false;

	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		bool won = g_RankMeMatchPlayers[i].team == winningTeam;
		int count = won ? wins[i] : losses[i];
		if (count == RANKME_SCORE_MAX) {
			LogError("[RankMe] Cannot settle the match: result count exceeds the RankMe integer range");
			return false;
		}
		if (won)
			wins[i]++;
		else
			losses[i]++;
	}

	char query[2048];
	int offset = FormatEx(query, sizeof(query), "UPDATE `%s` SET ", g_sSQLTable);
	offset = AppendRankMeMatchCase(query, sizeof(query), offset, "score", finalScores, -1);
	offset += FormatEx(query[offset], sizeof(query) - offset, ", ");
	offset = AppendRankMeMatchCase(query, sizeof(query), offset, "match_win", wins, winningTeam);
	offset += FormatEx(query[offset], sizeof(query) - offset, ", ");
	offset = AppendRankMeMatchCase(query, sizeof(query), offset, "match_lose", losses, 1 - winningTeam);
	offset += FormatEx(query[offset], sizeof(query) - offset, " WHERE id IN (");
	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		offset += FormatEx(query[offset], sizeof(query) - offset, "%s%d",
			i == 0 ? "" : ",", g_RankMeMatchPlayers[i].recordId);
	}
	FormatEx(query[offset], sizeof(query) - offset, ")%s",
		g_bMysql ? " AND @rankme_settlement_session = CONNECTION_ID()" : "");

	if (!SQL_FastQuery(g_hStatsDb, query)) {
		LogRankMeMatchSqlError("Cannot write the match result rows");
		return false;
	}
	int affected = SQL_GetAffectedRows(g_hStatsDb);
	if (affected != RANKME_MATCH_SIZE) {
		LogError("[RankMe] Cannot settle the match: expected %d updated rows, got %d", RANKME_MATCH_SIZE, affected);
		return false;
	}
	return true;
}

bool IsRankMeSettlementSessionCurrent()
{
	DBResultSet row = SQL_Query(g_hStatsDb, "SELECT @rankme_settlement_session = CONNECTION_ID()");
	if (row == null) {
		LogRankMeMatchSqlError("Cannot confirm the committing MySQL session");
		return false;
	}

	bool same = SQL_FetchRow(row) && SQL_FetchInt(row, 0) == 1;
	delete row;
	return same;
}

bool WriteRankMeMatchTransaction(int winningTeam, const int finalScores[RANKME_MATCH_SIZE], int wins[RANKME_MATCH_SIZE], int losses[RANKME_MATCH_SIZE])
{
	SQL_LockDatabase(g_hStatsDb);
	if ((g_bMysql && !SQL_FastQuery(g_hStatsDb, "SET @rankme_settlement_session = CONNECTION_ID()"))
		|| !SQL_FastQuery(g_hStatsDb, g_bMysql ? "START TRANSACTION" : "BEGIN IMMEDIATE")) {
		LogRankMeMatchSqlError("Cannot begin the match result transaction");
		SQL_UnlockDatabase(g_hStatsDb);
		return false;
	}

	bool committed;
	if (WriteRankMeMatchRows(winningTeam, finalScores, wins, losses)) {
		committed = SQL_FastQuery(g_hStatsDb, "COMMIT");
		if (!committed)
			LogRankMeMatchSqlError("Match result commit could not be confirmed");
	}

	bool rolledBack = committed || SQL_FastQuery(g_hStatsDb, "ROLLBACK");
	bool confirmed = committed && (!g_bMysql || IsRankMeSettlementSessionCurrent());
	if (committed && !confirmed)
		LogError("[RankMe] Match result commit could not be confirmed after a MySQL session change");

	if (!rolledBack)
		LogRankMeMatchSqlError("Cannot roll back the match result transaction");
	SQL_UnlockDatabase(g_hStatsDb);
	if (!rolledBack) {
		delete g_hStatsDb;
		SetFailState("[RankMe] Database connection closed after match result rollback failed");
	}
	return confirmed;
}

bool TryAddRankMeScore(int left, int right, int &result)
{
	if ((right > 0 && left > RANKME_SCORE_MAX - right) || (right < 0 && left < RANKME_SCORE_MIN - right))
		return false;
	result = left + right;
	return true;
}

void AddRankMeSessionPoints(int client, int change)
{
	int result;
	if (!TryAddRankMeScore(g_aSession[client].SCORE, change, result))
		result = change > 0 ? RANKME_SCORE_MAX : RANKME_SCORE_MIN;
	g_aSession[client].SCORE = result;
}

void ShowRankMeSettlementNotice(int serial, int startScore, int finalScore)
{
	int client = GetClientFromSerial(serial);
	if (!IsRankMeClient(client) || !g_bChatChange || hidechat[client])
		return;

	int delta = finalScore - startScore;
	char color[9], change[24];
	strcopy(color, sizeof(color), delta < 0 ? "{RED}" : "{YELLOW}");
	FormatEx(change, sizeof(change), delta < 0 ? "%s%d" : "%s+%d", color, delta);
	RankMePrintToChat(client, "%T", "MatchSettlement", client, startScore, change, delta == 0 ? "{NORMAL}" : color, finalScore);
}

public Action Timer_ShowRankMeSettlementNotice(Handle timer, DataPack pack)
{
	pack.Reset();
	int serial = pack.ReadCell();
	int startScore = pack.ReadCell();
	int finalScore = pack.ReadCell();
	ShowRankMeSettlementNotice(serial, startScore, finalScore);
	return Plugin_Stop;
}

void ApplyRankMeSessionSettlement(int client, int startScore, int finalScore, bool won, float noticeAt)
{
	AddRankMeSessionPoints(client, finalScore - startScore);
	if (won)
		g_aSession[client].MATCH_WIN++;
	else
		g_aSession[client].MATCH_LOSE++;

	if (IsFakeClient(client))
		return;

	int serial = GetClientSerial(client);
	float delay = noticeAt - GetTickedTime();
	if (delay <= 0.0) {
		ShowRankMeSettlementNotice(serial, startScore, finalScore);
		return;
	}

	DataPack pack;
	if (CreateDataTimer(delay, Timer_ShowRankMeSettlementNotice, pack, TIMER_FLAG_NO_MAPCHANGE) == null) {
		delete pack;
		return;
	}
	pack.WriteCell(serial);
	pack.WriteCell(startScore);
	pack.WriteCell(finalScore);
}

void ClearRankMePendingSettlement(int client)
{
	g_RankMePendingSettlement[client].recordId = 0;
}

void ApplyPendingRankMeSettlement(int client)
{
	int recordId = g_RankMePendingSettlement[client].recordId;
	ClearRankMePendingSettlement(client);
	if (recordId <= 0 || recordId != g_iRankMeRecordId[client] || g_RankMePendingSettlement[client].serial != GetClientSerial(client))
		return;

	ApplyRankMeSessionSettlement(client, g_RankMePendingSettlement[client].startScore,
		g_RankMePendingSettlement[client].finalScore, g_RankMePendingSettlement[client].won,
		g_RankMePendingSettlement[client].noticeAt);
}

void PublishRankMeMatchResult(int winningTeam, const int finalScores[RANKME_MATCH_SIZE],
	const int wins[RANKME_MATCH_SIZE], const int losses[RANKME_MATCH_SIZE], float noticeAt)
{
	for (int client = 1; client <= MaxClients; client++) {
		char identity[RANKME_MATCH_IDENTITY_SIZE];
		if (!GetRankMeMatchIdentity(client, identity, sizeof(identity)))
			continue;

		int index = FindRankMeMatchIdentity(identity);
		if (index < 0)
			continue;

		int recordId = g_RankMeMatchPlayers[index].recordId;
		int startScore = g_RankMeMatchPlayers[index].startScore;
		int finalScore = finalScores[index];
		bool won = g_RankMeMatchPlayers[index].team == winningTeam;
		if (!OnDB[client]) {
			g_RankMePendingSettlement[client].recordId = recordId;
			g_RankMePendingSettlement[client].serial = GetClientSerial(client);
			g_RankMePendingSettlement[client].startScore = startScore;
			g_RankMePendingSettlement[client].finalScore = finalScore;
			g_RankMePendingSettlement[client].won = won;
			g_RankMePendingSettlement[client].noticeAt = noticeAt;
			if (g_aClientSteam[client][0] != '\0')
				QueueRankMeLoad(client);
			else
				LoadPlayer(client);
			continue;
		}
		if (g_iRankMeRecordId[client] != recordId)
			continue;

		g_aStats[client].SCORE = finalScore;
		g_aStats[client].MATCH_WIN = wins[index];
		g_aStats[client].MATCH_LOSE = losses[index];
		ApplyRankMeSessionSettlement(client, startScore, finalScore, won, noticeAt);
		NotifyRankMePlayerLoaded(client);
	}
	BuildRankCache();
}

bool CommitRankMeMatchResult(int winningTeam, int roundMargin, float noticeAt)
{
	if (g_hStatsDb == INVALID_HANDLE) {
		LogError("[RankMe] Cannot settle the match: database is unavailable");
		return false;
	}

	int finalScores[RANKME_MATCH_SIZE];
	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		RankMeMatchPlayer player;
		player = g_RankMeMatchPlayers[i];
		int performance = CalculateRankMePerformance(player.rounds, player.impact, player.damage,
			player.supportRounds, player.objectiveUnits, player.contributionRounds);
		if (!CalculateRankMeMatchScore(player.startScore, roundMargin, player.team == winningTeam, performance, finalScores[i])) {
			LogError("[RankMe] Cannot settle the match: a score exceeds the RankMe integer range");
			return false;
		}
	}

	int wins[RANKME_MATCH_SIZE], losses[RANKME_MATCH_SIZE];
	if (!WriteRankMeMatchTransaction(winningTeam, finalScores, wins, losses))
		return false;

	PublishRankMeMatchResult(winningTeam, finalScores, wins, losses, noticeAt);
	return true;
}
