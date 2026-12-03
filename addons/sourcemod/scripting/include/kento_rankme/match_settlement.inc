#if defined _rankme_match_settlement_included
	#endinput
#endif
#define _rankme_match_settlement_included

#define RANKME_TEAM_SIZE 5
#define RANKME_MATCH_SIZE (2 * RANKME_TEAM_SIZE)
#define RANKME_MATCH_IDENTITY_SIZE (MAX_NAME_LENGTH + 5)

enum RankMeMatchState
{
	RankMeMatch_Idle,
	RankMeMatch_WaitingForFirstRound,
	RankMeMatch_Live,
	RankMeMatch_ResultPending,
};

enum struct RankMeMatchPlayer
{
	char identity[RANKME_MATCH_IDENTITY_SIZE];
	int recordId;
	int team;
	int startScore;
	int kills;
	int deaths;
}

enum struct RankMePendingSettlement
{
	int recordId;
	int serial;
	int startScore;
	int finalScore;
	bool won;
}

RankMeMatchState g_RankMeMatchState;
RankMeMatchPlayer g_RankMeMatchPlayers[RANKME_MATCH_SIZE];
RankMePendingSettlement g_RankMePendingSettlement[MAXPLAYERS + 1];
int g_iRankMeMatchGeneration;
int g_iRankMeResultTick;
int g_iRankMeWinningTeam;

void ResetRankMeMatch()
{
	g_iRankMeMatchGeneration++;
	g_RankMeMatchState = RankMeMatch_Idle;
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

bool TryStartRankMeMatch()
{
	if (!g_bEnabled || !g_cvarGatherStats.BoolValue)
		return false;

	if (GetFeatureStatus(FeatureType_Native, "Get5_GetMapNumber") != FeatureStatus_Available
		|| GetFeatureStatus(FeatureType_Native, "Get5_CSTeamToGet5Team") != FeatureStatus_Available) {
		LogError("[RankMe] Cannot capture the match roster: Get5 map or team native unavailable");
		return false;
	}
	if (Get5_GetMapNumber() != 0)
		return false;

	int tTeam = Get5_CSTeamToGet5Team(CS_TEAM_T);
	int ctTeam = Get5_CSTeamToGet5Team(CS_TEAM_CT);
	if ((tTeam != 0 && tTeam != 1) || ctTeam != 1 - tTeam) {
		LogError("[RankMe] Cannot capture the match roster: invalid Get5 team mapping");
		return false;
	}

	int count;
	int teamCounts[2];
	for (int client = 1; client <= MaxClients; client++) {
		if (!IsRankMeClient(client))
			continue;

		int side = GetClientTeam(client);
		if (side != CS_TEAM_T && side != CS_TEAM_CT)
			continue;

		int team = side == CS_TEAM_T ? tTeam : ctTeam;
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

		strcopy(g_RankMeMatchPlayers[count].identity, RANKME_MATCH_IDENTITY_SIZE, identity);
		g_RankMeMatchPlayers[count].recordId = recordId;
		g_RankMeMatchPlayers[count].team = team;
		g_RankMeMatchPlayers[count].startScore = g_aStats[client].SCORE;
		g_RankMeMatchPlayers[count].kills = 0;
		g_RankMeMatchPlayers[count].deaths = 0;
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
	if (g_RankMeMatchState != RankMeMatch_WaitingForFirstRound || !IsRankMeGet5Live())
		return;

	g_RankMeMatchState = RankMeMatch_Idle;
	TryStartRankMeMatch();
}

public void OnMapEnd()
{
	ResetRankMeMatch();
}


#define RANKME_SCORE_MAX 2147483647
#define RANKME_SCORE_MIN (-RANKME_SCORE_MAX - 1)
#define RANKME_EXTRA_QUOTIENT_LIMIT (RANKME_SCORE_MAX / 10 + RANKME_SCORE_MAX / 100 + 1)

int NormalizeRankMeScore(int score)
{
	return score > 0 ? score : 0;
}

int RoundRankMeRatio(int numerator, int denominator)
{
	int quotient = numerator / denominator;
	int remainder = numerator % denominator;
	if (remainder > (denominator - 1) / 2)
		return quotient + 1;
	if (remainder < -(denominator / 2))
		return quotient - 1;
	return quotient;
}

int AverageRankMeValues(const int values[RANKME_TEAM_SIZE])
{
	int whole = 0;
	int remainder = 0;
	for (int i = 0; i < RANKME_TEAM_SIZE; i++) {
		whole += values[i] / RANKME_TEAM_SIZE;
		remainder += values[i] % RANKME_TEAM_SIZE;
	}
	return whole + RoundRankMeRatio(remainder, RANKME_TEAM_SIZE);
}

int RankMeDifferenceBits(int larger, int smaller)
{
	int high = (larger >> 16) - (smaller >> 16);
	int low = (larger & 0xffff) - (smaller & 0xffff);
	if (low < 0) {
		high--;
		low += 0x10000;
	}
	return (high << 16) | low;
}

int AddRankMeRemainder(int denominator, int &remainder, int addition)
{
	if (remainder >= denominator - addition) {
		remainder -= denominator - addition;
		return 1;
	}
	remainder += addition;
	return 0;
}

// 额外分乘十后若已超过赛前积分与基础分之和，可直接判溢出或归零。
bool DivideRankMeExtra(int differenceBits, int averageScore, int denominator, int &quotient, int &remainder)
{
	quotient = 0;
	remainder = 0;

	int unitQuotient = averageScore / denominator;
	int unitRemainder = averageScore % denominator;
	for (int bit = 31; bit >= 0; bit--) {
		quotient = quotient * 2 + AddRankMeRemainder(denominator, remainder, remainder);
		if (((differenceBits >> bit) & 1) != 0) {
			if (unitQuotient > RANKME_EXTRA_QUOTIENT_LIMIT - quotient)
				return false;
			quotient += unitQuotient + AddRankMeRemainder(denominator, remainder, unitRemainder);
		}
		if (quotient > RANKME_EXTRA_QUOTIENT_LIMIT)
			return false;
	}
	return true;
}

bool CalculateRankMeTeamScores(const int scores[RANKME_TEAM_SIZE], const int kdDiffs[RANKME_TEAM_SIZE], bool isWinner, int finalScores[RANKME_TEAM_SIZE])
{
	int startScores[RANKME_TEAM_SIZE];
	for (int i = 0; i < RANKME_TEAM_SIZE; i++)
		startScores[i] = NormalizeRankMeScore(scores[i]);

	int averageScore = AverageRankMeValues(startScores);
	int averageDiff = AverageRankMeValues(kdDiffs);
	int base = isWinner ? RoundRankMeRatio(averageScore, 10)
		: -3 * (averageScore / 50) + RoundRankMeRatio(-3 * (averageScore % 50), 50);

	for (int i = 0; i < RANKME_TEAM_SIZE; i++) {
		int startScore = startScores[i];
		int denominator = startScore > 0 ? startScore : 1;
		bool negative = kdDiffs[i] < averageDiff;
		int difference = negative ? RankMeDifferenceBits(averageDiff, kdDiffs[i])
			: RankMeDifferenceBits(kdDiffs[i], averageDiff);
		int quotient, remainder;
		if (!DivideRankMeExtra(difference, averageScore, denominator, quotient, remainder)) {
			if (!negative)
				return false;
			finalScores[i] = 0;
			continue;
		}

		int fractional = 0;
		int scaledRemainder = 0;
		for (int j = 0; j < 10; j++)
			fractional += AddRankMeRemainder(denominator, scaledRemainder, remainder);

		// 把整数部分分开合并，避免抵消前的中间值超过单元范围。
		int half = quotient * 5;
		int offset;
		if (negative) {
			offset = base - half - fractional + RoundRankMeRatio(-scaledRemainder, denominator);
			if (offset < half - RANKME_SCORE_MAX) {
				finalScores[i] = 0;
				continue;
			}
			offset -= half;
		} else {
			offset = base + half + fractional + RoundRankMeRatio(scaledRemainder, denominator);
			if (offset > RANKME_SCORE_MAX - half)
				return false;
			offset += half;
		}

		if (offset > RANKME_SCORE_MAX - startScore)
			return false;
		finalScores[i] = NormalizeRankMeScore(startScore + offset);
	}
	return true;
}

public void Get5_OnMapResult(Handle event)
{
	if (g_RankMeMatchState != RankMeMatch_Live)
		return;

	if (!g_bEnabled || !g_cvarGatherStats.BoolValue || !IsRankMeGet5Live()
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

	g_iRankMeWinningTeam = winner;
	g_iRankMeResultTick = GetGameTickCount();
	g_RankMeMatchState = RankMeMatch_ResultPending;
	RequestFrame(DiscardRankMeResult, g_iRankMeMatchGeneration);
}

public void DiscardRankMeResult(any generation)
{
	if (g_RankMeMatchState == RankMeMatch_ResultPending && generation == g_iRankMeMatchGeneration)
		ResetRankMeMatch();
}

public void Get5_OnSeriesResult(Handle event)
{
	bool settle = g_RankMeMatchState == RankMeMatch_ResultPending
		&& g_iRankMeResultTick == GetGameTickCount()
		&& GetFeatureStatus(FeatureType_Native, "Get5_GetMapNumber") == FeatureStatus_Available
		&& Get5_GetMapNumber() == 1;
	int winner = g_iRankMeWinningTeam;
	ResetRankMeMatch();

	if (settle)
		CommitRankMeMatchResult(winner);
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

bool WriteRankMeMatchRows(int winningTeam, const int finalScores[RANKME_MATCH_SIZE], int wins[RANKME_MATCH_SIZE], int losses[RANKME_MATCH_SIZE])
{
	if (!ReadRankMeMatchRows(wins, losses) || (g_bMysql && !RankMeTableSupportsTransactions()))
		return false;

	char query[512];
	for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
		bool won = g_RankMeMatchPlayers[i].team == winningTeam;
		int count = won ? wins[i] : losses[i];
		if (count == RANKME_SCORE_MAX) {
			LogError("[RankMe] Cannot settle the match: result count exceeds the RankMe integer range");
			return false;
		}

		FormatEx(query, sizeof(query), "UPDATE `%s` SET score = %d, %s = %d WHERE id = %d%s", g_sSQLTable,
			finalScores[i], won ? "match_win" : "match_lose", count + 1, g_RankMeMatchPlayers[i].recordId,
			g_bMysql ? " AND @rankme_settlement_session = CONNECTION_ID()" : "");
		if (!SQL_FastQuery(g_hStatsDb, query)) {
			LogRankMeMatchSqlError("Cannot write a match result row");
			return false;
		}
		if (SQL_GetAffectedRows(g_hStatsDb) != 1) {
			LogError("[RankMe] Cannot settle the match: an update did not affect one row for ID %d", g_RankMeMatchPlayers[i].recordId);
			return false;
		}

		if (won)
			wins[i]++;
		else
			losses[i]++;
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

void ApplyRankMeSessionSettlement(int client, int startScore, int finalScore, bool won)
{
	char change[16];
	if (startScore < 0 && finalScore > RANKME_SCORE_MAX + startScore) {
		FormatEx(change, sizeof(change), "%u", RankMeDifferenceBits(finalScore, startScore));
		if (g_aSession[client].SCORE < 0) {
			g_aSession[client].SCORE -= startScore;
			AddRankMeSessionPoints(client, finalScore);
		} else {
			g_aSession[client].SCORE = RANKME_SCORE_MAX;
		}
	} else {
		int delta = finalScore - startScore;
		FormatEx(change, sizeof(change), "%d", delta);
		AddRankMeSessionPoints(client, delta);
	}
	if (won)
		g_aSession[client].MATCH_WIN++;
	else
		g_aSession[client].MATCH_LOSE++;

	if (g_bChatChange && !hidechat[client] && !IsFakeClient(client))
		RankMePrintToChat(client, "%T %T", "DefaultChatPrefix", client, "MatchSettlement", client, change, finalScore);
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
		g_RankMePendingSettlement[client].finalScore, g_RankMePendingSettlement[client].won);
}

void PublishRankMeMatchResult(int winningTeam, const int finalScores[RANKME_MATCH_SIZE],
	const int wins[RANKME_MATCH_SIZE], const int losses[RANKME_MATCH_SIZE])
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
		ApplyRankMeSessionSettlement(client, startScore, finalScore, won);
		NotifyRankMePlayerLoaded(client);
	}
	BuildRankCache();
}

bool CommitRankMeMatchResult(int winningTeam)
{
	if (g_hStatsDb == INVALID_HANDLE) {
		LogError("[RankMe] Cannot settle the match: database is unavailable");
		return false;
	}

	int finalScores[RANKME_MATCH_SIZE];
	for (int team = 0; team < 2; team++) {
		int members[RANKME_TEAM_SIZE], scores[RANKME_TEAM_SIZE], diffs[RANKME_TEAM_SIZE], results[RANKME_TEAM_SIZE];
		int memberCount;
		for (int i = 0; i < RANKME_MATCH_SIZE; i++) {
			if (g_RankMeMatchPlayers[i].team != team)
				continue;
			members[memberCount] = i;
			scores[memberCount] = g_RankMeMatchPlayers[i].startScore;
			diffs[memberCount] = g_RankMeMatchPlayers[i].kills - g_RankMeMatchPlayers[i].deaths;
			memberCount++;
		}

		if (!CalculateRankMeTeamScores(scores, diffs, team == winningTeam, results)) {
			LogError("[RankMe] Cannot settle the match: a score exceeds the RankMe integer range");
			return false;
		}
		for (int i = 0; i < RANKME_TEAM_SIZE; i++)
			finalScores[members[i]] = results[i];
	}

	int wins[RANKME_MATCH_SIZE], losses[RANKME_MATCH_SIZE];
	if (!WriteRankMeMatchTransaction(winningTeam, finalScores, wins, losses))
		return false;

	PublishRankMeMatchResult(winningTeam, finalScores, wins, losses);
	return true;
}
