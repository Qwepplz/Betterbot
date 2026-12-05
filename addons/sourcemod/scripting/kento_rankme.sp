#pragma semicolon  1

#define PLUGIN_VERSION "3.0.3.Kento.33.3"

#include <sourcemod>
#include <bb_client_translations>
#include <adminmenu>
#include <kento_csgocolors>
#include <geoip>
#include <sdktools>
#include <sdkhooks>
#include <cstrike>
#include <clientprefs>
#include <kento_rankme/rankme>

#pragma newdecls required
#pragma dynamic 131072 

#define SPEC 1
#define TR 2
#define CT 3

#define SENDER_WORLD 0
#define MAX_LENGTH_MENU 470

enum Get5State {
	Get5State_None,
	Get5State_PreVeto,
	Get5State_Veto,
	Get5State_Warmup,
	Get5State_KnifeRound,
	Get5State_WaitingForKnifeRoundDecision,
	Get5State_GoingLive,
	Get5State_Live,
	Get5State_PendingRestore,
	Get5State_PostGame,
};

native Get5State Get5_GetGameState();
native int Get5_GetMapNumber();
native int Get5_CSTeamToGet5Team(int csTeam);

static const char g_sSqliteCreate[] = "CREATE TABLE IF NOT EXISTS `%s` (id INTEGER PRIMARY KEY, steam VARCHAR(40) NOT NULL, name TEXT, lastip TEXT, score NUMERIC, kills NUMERIC, deaths NUMERIC, assists NUMERIC, suicides NUMERIC, tk NUMERIC, shots NUMERIC, hits NUMERIC, headshots NUMERIC, connected NUMERIC, rounds_tr NUMERIC, rounds_ct NUMERIC, lastconnect NUMERIC,knife NUMERIC,glock NUMERIC,hkp2000 NUMERIC,usp_silencer NUMERIC,p250 NUMERIC,deagle NUMERIC,elite NUMERIC,fiveseven NUMERIC,tec9 NUMERIC,cz75a NUMERIC,revolver NUMERIC,nova NUMERIC,xm1014 NUMERIC,mag7 NUMERIC,sawedoff NUMERIC,bizon NUMERIC,mac10 NUMERIC,mp9 NUMERIC,mp7 NUMERIC,ump45 NUMERIC,p90 NUMERIC,galilar NUMERIC,ak47 NUMERIC,scar20 NUMERIC,famas NUMERIC,m4a1 NUMERIC,m4a1_silencer NUMERIC,aug NUMERIC,ssg08 NUMERIC,sg556 NUMERIC,awp NUMERIC,g3sg1 NUMERIC,m249 NUMERIC,negev NUMERIC,hegrenade NUMERIC,flashbang NUMERIC,smokegrenade NUMERIC,inferno NUMERIC,decoy NUMERIC,taser NUMERIC,mp5sd NUMERIC,breachcharge NUMERIC,head NUMERIC, chest NUMERIC, stomach NUMERIC, left_arm NUMERIC, right_arm NUMERIC, left_leg NUMERIC, right_leg NUMERIC,c4_planted NUMERIC,c4_exploded NUMERIC,c4_defused NUMERIC,ct_win NUMERIC, tr_win NUMERIC, hostages_rescued NUMERIC, vip_killed NUMERIC, vip_escaped NUMERIC, vip_played NUMERIC, mvp NUMERIC, damage NUMERIC, match_win NUMERIC, match_draw NUMERIC, match_lose NUMERIC, first_blood NUMERIC, no_scope NUMERIC, no_scope_dis NUMERIC, thru_smoke NUMERIC, blind NUMERIC, assist_flash NUMERIC, assist_team_flash NUMERIC, assist_team_kill NUMERIC, wallbang NUMERIC);";
static const char g_sRankMeColumns[] =
	"id,steam,name,lastip,score,kills,deaths,assists,suicides,tk,shots,hits,headshots,connected,rounds_tr,rounds_ct,lastconnect," ...
	"knife,glock,hkp2000,usp_silencer,p250,deagle,elite,fiveseven,tec9,cz75a,revolver,nova,xm1014,mag7,sawedoff,bizon," ...
	"mac10,mp9,mp7,ump45,p90,galilar,ak47,scar20,famas,m4a1,m4a1_silencer,aug,ssg08," ...
	"sg556,awp,g3sg1,m249,negev,hegrenade,flashbang,smokegrenade,inferno,decoy,taser,mp5sd,breachcharge," ...
	"head,chest,stomach,left_arm,right_arm,left_leg,right_leg," ...
	"c4_planted,c4_exploded,c4_defused,ct_win,tr_win,hostages_rescued,vip_killed,vip_escaped,vip_played,mvp,damage,match_win,match_draw,match_lose," ...
	"first_blood,no_scope,no_scope_dis,thru_smoke,blind,assist_flash,assist_team_flash,assist_team_kill,wallbang";
static const char g_sMysqlCreate[] = "CREATE TABLE IF NOT EXISTS `%s` (id INTEGER AUTO_INCREMENT PRIMARY KEY, steam VARCHAR(40), name TEXT, lastip TEXT, score NUMERIC, kills NUMERIC, deaths NUMERIC, assists NUMERIC, suicides NUMERIC, tk NUMERIC, shots NUMERIC, hits NUMERIC, headshots NUMERIC, connected NUMERIC, rounds_tr NUMERIC, rounds_ct NUMERIC, lastconnect NUMERIC,knife NUMERIC,glock NUMERIC,hkp2000 NUMERIC,usp_silencer NUMERIC,p250 NUMERIC,deagle NUMERIC,elite NUMERIC,fiveseven NUMERIC,tec9 NUMERIC,cz75a NUMERIC,revolver NUMERIC,nova NUMERIC,xm1014 NUMERIC,mag7 NUMERIC,sawedoff NUMERIC,bizon NUMERIC,mac10 NUMERIC,mp9 NUMERIC,mp7 NUMERIC,ump45 NUMERIC,p90 NUMERIC,galilar NUMERIC,ak47 NUMERIC,scar20 NUMERIC,famas NUMERIC,m4a1 NUMERIC,m4a1_silencer NUMERIC,aug NUMERIC,ssg08 NUMERIC,sg556 NUMERIC,awp NUMERIC,g3sg1 NUMERIC,m249 NUMERIC,negev NUMERIC,hegrenade NUMERIC,flashbang NUMERIC,smokegrenade NUMERIC,inferno NUMERIC,decoy NUMERIC,taser NUMERIC,mp5sd NUMERIC,breachcharge NUMERIC,head NUMERIC, chest NUMERIC, stomach NUMERIC, left_arm NUMERIC, right_arm NUMERIC, left_leg NUMERIC, right_leg NUMERIC,c4_planted NUMERIC,c4_exploded NUMERIC,c4_defused NUMERIC,ct_win NUMERIC, tr_win NUMERIC, hostages_rescued NUMERIC, vip_killed NUMERIC, vip_escaped NUMERIC, vip_played NUMERIC, mvp NUMERIC, damage NUMERIC, match_win NUMERIC, match_draw NUMERIC, match_lose NUMERIC, first_blood NUMERIC, no_scope NUMERIC, no_scope_dis NUMERIC, thru_smoke NUMERIC, blind NUMERIC, assist_flash NUMERIC, assist_team_flash NUMERIC, assist_team_kill NUMERIC, wallbang NUMERIC) ENGINE=InnoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci";
static const char g_sSqlInsert[] = "INSERT INTO `%s` (%s) SELECT NULL,'%s','%s','%s','%d','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0' FROM (SELECT 1) AS new_record LEFT JOIN `%s` AS existing_record ON %s WHERE existing_record.id IS NULL;";

static const char g_sSqlSaveBase[] = "UPDATE `%s` SET kills = '%i', deaths='%i', assists='%i',suicides='%i',tk='%i',shots='%i',hits='%i',headshots='%i', rounds_tr = '%i', rounds_ct = '%i',lastip='%s',name='%s'%s,head='%i',chest='%i', stomach='%i',left_arm='%i',right_arm='%i',left_leg='%i',right_leg='%i' WHERE id = %d;";
static const char g_sSqlSave2Base[] = "UPDATE `%s` SET c4_planted='%i',c4_exploded='%i',c4_defused='%i',ct_win='%i',tr_win='%i', hostages_rescued='%i',vip_killed = '%d',vip_escaped = '%d',vip_played = '%d', mvp='%i', damage='%i', first_blood='%i', no_scope='%i', no_scope_dis='%i', thru_smoke='%i', blind='%i', assist_flash='%i', assist_team_flash='%i', assist_team_kill='%i', wallbang='%i', lastconnect='%i', connected='%i' WHERE id = %d;";

static const char g_sSqlRetrieveClient[] = "SELECT %s FROM `%s` WHERE %s ORDER BY id LIMIT 1;";
static const char g_sSqlRemoveDuplicateSQLite[] = "DELETE FROM `%s` WHERE id IN (SELECT newer.id FROM `%s` AS newer JOIN `%s` AS older ON older.id < newer.id AND (%s));";
static const char g_sSqlRemoveDuplicateMySQL[] = "DELETE newer FROM `%s` AS newer JOIN `%s` AS older ON older.id < newer.id AND (%s);";
stock const char g_sWeaponsNamesGame[42][] =  { "knife", "glock", "hkp2000", "usp_silencer", "p250", "deagle", "elite", "fiveseven", "tec9", "cz75a", "revolver", "nova", "xm1014", "mag7", "sawedoff", "bizon", "mac10", "mp9", "mp7", "ump45", "p90", "galilar", "ak47", "scar20", "famas", "m4a1", "m4a1_silencer", "aug", "ssg08", "sg556", "awp", "g3sg1", "m249", "negev", "hegrenade", "flashbang", "smokegrenade", "inferno", "decoy", "taser", "mp5sd", "breachcharge"};
stock const char g_sWeaponsNamesFull[42][] =  { "WeaponName_knife", "WeaponName_glock", "WeaponName_hkp2000", "WeaponName_usp_silencer", "WeaponName_p250", "WeaponName_deagle", "WeaponName_elite", "WeaponName_fiveseven", "WeaponName_tec9", "WeaponName_cz75a", "WeaponName_revolver", "WeaponName_nova", "WeaponName_xm1014", "WeaponName_mag7", "WeaponName_sawedoff", "WeaponName_bizon", "WeaponName_mac10", "WeaponName_mp9", "WeaponName_mp7", "WeaponName_ump45", "WeaponName_p90", "WeaponName_galilar", "WeaponName_ak47", "WeaponName_scar20", "WeaponName_famas", "WeaponName_m4a1", "WeaponName_m4a1_silencer", "WeaponName_aug", "WeaponName_ssg08", "WeaponName_sg556", "WeaponName_awp", "WeaponName_g3sg1", "WeaponName_m249", "WeaponName_negev", "WeaponName_hegrenade", "WeaponName_flashbang", "WeaponName_smokegrenade", "WeaponName_inferno", "WeaponName_decoy", "WeaponName_taser", "WeaponName_mp5sd", "WeaponName_breachcharge" };

char g_sSQLTable[200];
Handle g_hStatsDb;
Handle g_hRankMeReconnectTimer;
bool g_bRankMeConfigPending;
bool OnDB[MAXPLAYERS + 1];
int g_iRankMeRecordId[MAXPLAYERS + 1];
int g_iRankMeLoadGeneration[MAXPLAYERS + 1];
int g_iRankMeCacheGeneration;
STATS_NAMES g_aSession[MAXPLAYERS + 1];
STATS_NAMES g_aStats[MAXPLAYERS + 1];
WEAPONS_ENUM g_aWeapons[MAXPLAYERS + 1];
HITBOXES g_aHitBox[MAXPLAYERS + 1];
int g_TotalPlayers;
Handle g_fwdOnPlayerLoaded;
Handle g_fwdOnPlayerSaved;

bool DEBUGGING = false;
int g_iRankMeBombPlanterSerial;

// Preventing duplicates
char g_aClientSteam[MAXPLAYERS + 1][64];
char g_aClientName[MAXPLAYERS + 1][MAX_NAME_LENGTH];
char g_aClientIp[MAXPLAYERS + 1][64];

/* Cooldown Timer */
Handle hRankTimer[MAXPLAYERS + 1];

/* Hide Chat */
Handle hidechatcookie;
bool hidechat[MAXPLAYERS+1];

bool g_bRankMeLanguageReady[MAXPLAYERS + 1];
bool g_bPendingRankConnectAnnounce[MAXPLAYERS + 1];
bool g_bRankMeBotIdentity[MAXPLAYERS + 1];

#include <kento_rankme/cvars>
#include <kento_rankme/match_settlement>
#include <kento_rankme/natives>
#include <kento_rankme/cmds>

bool IsRankMeBotIdentity(int client)
{
	return client > 0 && client <= MaxClients && g_bRankMeBotIdentity[client];
}

int GetRankMeIdentityMode(int client)
{
	if (IsRankMeBotIdentity(client))
		return 1;
	return g_RankBy;
}

void BuildRankMeIdentityWhere(int client, char[] where, int whereSize)
{
	bool isBot = IsRankMeBotIdentity(client);
	if (isBot || g_RankBy == 1) {
		char escapedName[MAX_NAME_LENGTH * 2 + 1];
		SQL_EscapeString(g_hStatsDb, g_aClientName[client], escapedName, sizeof(escapedName));
		if (isBot) {
			if (g_bMysql)
				FormatEx(where, whereSize, "steam = 'BOT' AND BINARY name = BINARY '%s'", escapedName);
			else
				FormatEx(where, whereSize, "steam = 'BOT' AND name = '%s' COLLATE BINARY", escapedName);
		} else {
			FormatEx(where, whereSize, "steam <> 'BOT' AND name = '%s'", escapedName);
		}
	} else if (g_RankBy == 2) {
		FormatEx(where, whereSize, "steam <> 'BOT' AND lastip = '%s'", g_aClientIp[client]);
	} else {
		FormatEx(where, whereSize, "steam = '%s'", g_aClientSteam[client]);
	}
}

bool IsRankMeIdentityMatch(int client, const char[] steam, const char[] name, const char[] ip)
{
	if (IsRankMeBotIdentity(client))
		return StrEqual(steam, "BOT", false) && StrEqual(name, g_aClientName[client]);

	if (StrEqual(steam, "BOT", false))
		return false;

	if (g_RankBy == 1)
		return StrEqual(name, g_aClientName[client], false);
	if (g_RankBy == 2)
		return StrEqual(ip, g_aClientIp[client], false);
	return StrEqual(steam, g_aClientSteam[client], false);
}

int FindRankMeCachedIdentity(int client)
{
	if (GetRankMeIdentityMode(client) == 0)
		return FindStringInArray(g_arrayRankCache[0], g_aClientSteam[client]);

	char steam[64], name[MAX_NAME_LENGTH], ip[64];
	int rankCount = GetArraySize(g_arrayRankCache[0]);
	for (int rank = 1; rank < rankCount; rank++) {
		GetArrayString(g_arrayRankCache[0], rank, steam, sizeof(steam));
		GetArrayString(g_arrayRankCache[1], rank, name, sizeof(name));
		GetArrayString(g_arrayRankCache[2], rank, ip, sizeof(ip));
		if (IsRankMeIdentityMatch(client, steam, name, ip))
			return rank;
	}
	return -1;
}

public Plugin myinfo =  {
	name = "RankMe", 
	author = "lok1, Scooby, Kento, pracc, Kxnrl, CrazyHackGUT, Matt Rewrite", 
	description = "Improved RankMe for CSGO", 
	version = PLUGIN_VERSION, 
	url = "https://github.com/rogeraabbccdd/Kento-Rankme"
};

bool ShouldGatherRankStats()
{
	return g_bEnabled && g_cvarGatherStats.BoolValue && IsRankMeGet5Live()
		&& (g_RankMeMatchState == RankMeMatch_Live || g_MinimumPlayers <= GetCurrentPlayers());
}

public void OnPluginStart() {
	
	// CREATE CVARS
	CreateCvars();
	
	// EVENTS
	HookEventEx("player_death", EventPlayerDeath);
	HookEventEx("player_hurt", EventPlayerHurt);
	HookEventEx("weapon_fire", EventWeaponFire);
	HookEventEx("bomb_planted", Event_BombPlanted);
	HookEventEx("bomb_defused", Event_BombDefused);
	HookEventEx("bomb_exploded", Event_BombExploded);
	HookEventEx("hostage_rescued", Event_HostageRescued);
	HookEventEx("vip_killed", Event_VipKilled);
	HookEventEx("vip_escaped", Event_VipEscaped);
	HookEventEx("round_end", Event_RoundEnd);
	HookEventEx("round_start", Event_RoundStart);
	HookEventEx("round_freeze_end", Event_RoundFreezeEnd);
	HookEventEx("round_mvp", Event_RoundMVP);
	HookEventEx("player_changename", OnClientChangeName, EventHookMode_Pre);
	HookEventEx("player_disconnect", Event_PlayerDisconnect, EventHookMode_Pre);
	
	// ADMNIN COMMANDS
	RegAdminCmd("sm_rankme_remove_duplicate", CMD_Duplicate, ADMFLAG_ROOT, "RankMe: Removes the duplicated rows on the database");
	RegAdminCmd("sm_rankpurge", CMD_Purge, ADMFLAG_ROOT, "RankMe: Purges from the rank players that didn't connected for X days");
	
	// PLAYER COMMANDS
	RegConsoleCmd("sm_session", CMD_Session, "RankMe: Shows the stats of your current session");
	RegConsoleCmd("sm_rank", CMD_Rank, "RankMe: Shows your rank");
	RegConsoleCmd("sm_top", CMD_Top, "RankMe: Shows the TOP");
	RegConsoleCmd("sm_topweapon", CMD_TopWeapon, "RankMe: Shows the TOP ordered by kills with a specific weapon");
	RegConsoleCmd("sm_topacc", CMD_TopAcc, "RankMe: Shows the TOP ordered by accuracy");
	RegConsoleCmd("sm_tophs", CMD_TopHS, "RankMe: Shows the TOP ordered by HeadShots");
	RegConsoleCmd("sm_toptime", CMD_TopTime, "RankMe: Shows the TOP ordered by Connected Time");
	RegConsoleCmd("sm_topkills", CMD_TopKills, "RankMe: Shows the TOP ordered by kills");
	RegConsoleCmd("sm_topdeaths", CMD_TopDeaths, "RankMe: Shows the TOP ordered by deaths");
	RegConsoleCmd("sm_hitboxme", CMD_HitBox, "RankMe: Shows the HitBox stats");
	RegConsoleCmd("sm_weaponme", CMD_WeaponMe, "RankMe: Shows the kills with each weapon");
	RegConsoleCmd("sm_statsme", CMD_StatsMe, "RankMe: Shows your stats");
	RegConsoleCmd("sm_next", CMD_Next, "RankMe: Shows the next 9 players above you on the TOP");
	RegConsoleCmd("sm_statsme2", CMD_StatsMe2, "RankMe: Shows the stats from a player");
	RegConsoleCmd("sm_topassists", CMD_TopAssists, "RankMe: Shows the TOP ordered by Assists");
	RegConsoleCmd("sm_toptk", CMD_TopTK, "RankMe: Shows the TOP ordered by TKs");
	RegConsoleCmd("sm_topmvp", CMD_TopMVP, "RankMe: Shows the TOP ordered by MVPs");
	RegConsoleCmd("sm_topdamage", CMD_TopDamage, "RankMe: Shows the TOP ordered by damage");
	RegConsoleCmd("sm_topkdr", CMD_TopKDR, "RankMe: Shows the TOP ordered by kdr");
	RegConsoleCmd("sm_toppoints", CMD_TopPoints, "RankMe: Shows the TOP ordered by points");
	RegConsoleCmd("sm_topfb", CMD_TopFB, "RankMe: Shows the TOP ordered by first bloods");
	RegConsoleCmd("sm_topns", CMD_TopNS, "RankMe: Shows the TOP ordered by no scopes");
	RegConsoleCmd("sm_topnsd", CMD_TopNSD, "RankMe: Shows the TOP ordered by no scope distance");
	RegConsoleCmd("sm_topfk", CMD_TopBlind, "RankMe: Shows the TOP ordered by flashed kills");
	RegConsoleCmd("sm_topthrusmoke", CMD_TopSmoke, "RankMe: Shows the TOP ordered by killing through smokes");
	RegConsoleCmd("sm_topwall", CMD_TopWall, "RankMe: Shows the TOP ordered by wallbangs");
	RegConsoleCmd("sm_rankmechat", CMD_HideChat, "Disable rankme chat messages");

	// LOAD RANKME.CFG
	AutoExecConfig(true, "kento.rankme");
		
	// LOAD TRANSLATIONS
	BB_LoadClientTranslations("kento.rankme.phrases");
	
	//	Hook the say and say_team for chat triggers
	AddCommandListener(OnSayText, "say");
	AddCommandListener(OnSayText, "say_team");
	
	ConVar cvarVersion = CreateConVar("rankme_version", PLUGIN_VERSION, "RankMe Version", FCVAR_REPLICATED | FCVAR_NOTIFY | FCVAR_DONTRECORD);
	// UPDATE THE CVAR IF NEEDED
	char sVersionOnCvar[10];
	cvarVersion.GetString(sVersionOnCvar, sizeof(sVersionOnCvar));
	if (!StrEqual(PLUGIN_VERSION, sVersionOnCvar))
		cvarVersion.SetString(PLUGIN_VERSION, true, true);
	
	// Create the forwards
	g_fwdOnPlayerLoaded = CreateGlobalForward("RankMe_OnPlayerLoaded", ET_Hook, Param_Cell);
	g_fwdOnPlayerSaved = CreateGlobalForward("RankMe_OnPlayerSaved", ET_Hook, Param_Cell);
	
	/* Hide chat */
	hidechatcookie = RegClientCookie("rankme_hidechat", "Hide rankme chat messages", CookieAccess_Private);

	for (int i = 1; i <= MaxClients; i++) {
		if (IsClientConnected(i) && !IsFakeClient(i)) {
			RefreshRankMeClientLanguage(i);
		}
	}
}

public void OnConVarChanged_Database(Handle convar, const char[] oldValue, const char[] newValue)
{
	if (DB_Connect() && g_bRankMeConfigPending)
		FinishRankMeDatabaseConfig();
}

bool DB_Connect()
{
	char table[sizeof(g_sSQLTable)];
	g_cvarSQLTable.GetString(table, sizeof(table));
	bool useMysql = g_cvarMysql.BoolValue;
	bool storageChanged = useMysql != g_bMysql || !StrEqual(table, g_sSQLTable);
	if (g_hStatsDb != INVALID_HANDLE && !storageChanged)
		return true;

	if (storageChanged) {
		ResetRankMeMatch();
		for (int client = 1; client <= MaxClients; client++) {
			ClearRankMePendingSettlement(client);
			OnDB[client] = false;
			g_iRankMeRecordId[client] = 0;
			g_aSession[client].MVP = 0;
		}
	}

	delete g_hStatsDb;
	g_iRankMeCacheGeneration++;
	g_bMysql = useMysql;
	strcopy(g_sSQLTable, sizeof(g_sSQLTable), table);
	char sError[256];
	if (g_bMysql) {
		g_hStatsDb = SQL_Connect("rankme", false, sError, sizeof(sError));
	} else {
		g_hStatsDb = SQLite_UseDatabase("rankme", sError, sizeof(sError));
	}

	if (g_hStatsDb == INVALID_HANDLE)
	{
		if (g_hRankMeReconnectTimer == null)
			SetFailState("[RankMe] Unable to connect to the database (%s)", sError);
		else
			LogError("[RankMe] Unable to connect to the database (%s)", sError);
		return false;
	}

	// SQL_LockDatabase is redundent for SQL_SetCharset
	if(!SQL_SetCharset(g_hStatsDb, "utf8mb4")){
		SQL_SetCharset(g_hStatsDb, "utf8");
	}

	SQL_LockDatabase(g_hStatsDb);
	bool initialized = EnsureRankMeSchema() && DropLegacyRankMeSteamIndex();
	if (!initialized)
		SQL_GetError(g_hStatsDb, sError, sizeof(sError));
	SQL_UnlockDatabase(g_hStatsDb);

	if (!initialized) {
		LogError("[RankMe] Cannot initialize the database schema: %s", sError);
		HandleDatabaseError();
		return false;
	}

	for (int client = 1; client <= MaxClients; client++) {
		if (IsRankMeClient(client) && (storageChanged || !OnDB[client]))
			OnClientPutInServer(client);
	}
	return true;
}

bool EnsureRankMeSchema()
{
	char query[2048];
	FormatEx(query, sizeof(query), g_bMysql ? g_sMysqlCreate : g_sSqliteCreate, g_sSQLTable);
	if (!SQL_FastQuery(g_hStatsDb, query))
		return false;

	if (g_bMysql)
		FormatEx(query, sizeof(query), "SHOW COLUMNS FROM `%s`", g_sSQLTable);
	else
		FormatEx(query, sizeof(query), "PRAGMA table_info(`%s`)", g_sSQLTable);

	DBResultSet columns = SQL_Query(g_hStatsDb, query);
	if (columns == null)
		return false;

	static const char g_sAlterColumns[][] = {
		"vip_killed", "vip_escaped", "vip_played",
		"match_win", "match_draw", "match_lose",
		"first_blood", "no_scope", "no_scope_dis",
		"thru_smoke", "blind", "assist_flash",
		"assist_team_flash", "assist_team_kill", "wallbang",
		"mp5sd", "breachcharge"
	};
	bool present[sizeof(g_sAlterColumns)];
	bool alterId, alterSteam;
	char name[64], definition[64];
	while (SQL_FetchRow(columns)) {
		SQL_FetchString(columns, g_bMysql ? 0 : 1, name, sizeof(name));
		for (int i = 0; i < sizeof(g_sAlterColumns); i++) {
			if (StrEqual(name, g_sAlterColumns[i], false)) {
				present[i] = true;
				break;
			}
		}
		if (g_bMysql) {
			if (StrEqual(name, "id", false)) {
				SQL_FetchString(columns, 5, definition, sizeof(definition));
				alterId = StrContains(definition, "auto_increment", false) == -1;
			} else if (StrEqual(name, "steam", false)) {
				SQL_FetchString(columns, 1, definition, sizeof(definition));
				alterSteam = StrEqual(definition, "text", false);
			}
		}
	}
	delete columns;

	if (alterId) {
		FormatEx(query, sizeof(query), "ALTER TABLE `%s` MODIFY id INTEGER AUTO_INCREMENT", g_sSQLTable);
		if (!SQL_FastQuery(g_hStatsDb, query))
			return false;
	}
	for (int i = 0; i < sizeof(g_sAlterColumns); i++) {
		if (present[i])
			continue;

		FormatEx(query, sizeof(query), "ALTER TABLE `%s` ADD COLUMN %s NUMERIC", g_sSQLTable, g_sAlterColumns[i]);
		if (g_bMysql) {
			if (StrEqual(g_sAlterColumns[i], "mp5sd"))
				StrCat(query, sizeof(query), " AFTER taser");
			else if (StrEqual(g_sAlterColumns[i], "breachcharge"))
				StrCat(query, sizeof(query), " AFTER mp5sd");
		}
		if (!SQL_FastQuery(g_hStatsDb, query))
			return false;
	}
	if (alterSteam) {
		FormatEx(query, sizeof(query), "ALTER TABLE `%s` CHANGE steam steam VARCHAR(40)", g_sSQLTable);
		if (!SQL_FastQuery(g_hStatsDb, query))
			return false;
	}
	return true;
}

public void OnConfigsExecuted() {
	GetCvarValues();

	g_bRankMeConfigPending = true;
	if (DB_Connect())
		FinishRankMeDatabaseConfig();
}

void FinishRankMeDatabaseConfig()
{
	g_bRankMeConfigPending = false;
	char sQuery[2048];
	if (g_AutoPurge > 0) {
		int DeleteBefore = GetTime() - (g_AutoPurge * 86400);
		Format(sQuery, sizeof(sQuery), "DELETE FROM `%s` WHERE lastconnect < '%d'", g_sSQLTable, DeleteBefore);
		SQL_TQuery(g_hStatsDb, SQL_PurgeCallback, sQuery);
	}
	
	MakeSelectQuery(sQuery, sizeof(sQuery));
	SQL_TQuery(g_hStatsDb, SQL_GetPlayersCallback, sQuery);

	BuildRankCache();
}

bool DropLegacyRankMeSteamIndex()
{
	char query[512];
	if (g_bMysql)
		FormatEx(query, sizeof(query), "SHOW INDEX FROM `%s` WHERE Key_name = 'steam' AND Non_unique = 0", g_sSQLTable);
	else
		FormatEx(query, sizeof(query), "PRAGMA INDEX_LIST('%s')", g_sSQLTable);

	DBResultSet indexes = SQL_Query(g_hStatsDb, query);
	if (indexes == null)
		return false;

	bool found;
	if (g_bMysql) {
		found = SQL_FetchRow(indexes);
	} else {
		char name[64];
		while (SQL_FetchRow(indexes)) {
			SQL_FetchString(indexes, 1, name, sizeof(name));
			if (StrEqual(name, "steam") && SQL_FetchInt(indexes, 2) != 0) {
				found = true;
				break;
			}
		}
	}
	delete indexes;

	if (!found)
		return true;

	if (g_bMysql)
		FormatEx(query, sizeof(query), "ALTER TABLE `%s` DROP INDEX steam", g_sSQLTable);
	else
		strcopy(query, sizeof(query), "DROP INDEX steam");

	return SQL_FastQuery(g_hStatsDb, query);
}

void BuildRankCache()
{
	if (!g_bRankCache || g_hStatsDb == INVALID_HANDLE)
		return;

	char query[2048];
	MakeSelectQuery(query, sizeof(query));

	if (g_RankMode == 1)
		Format(query, sizeof(query), "%s ORDER BY score DESC", query);
	else if(g_RankMode == 2)
		Format(query, sizeof(query), "%s ORDER BY CAST(kills as DECIMAL)/CAST(Case when deaths=0 then 1 ELSE deaths END as DECIMAL) DESC", query);

	SQL_TQuery(g_hStatsDb, SQL_BuildRankCache, query, ++g_iRankMeCacheGeneration);
}

public void SQL_BuildRankCache(Handle owner, Handle hndl, const char[] error, any generation)
{
	if (!g_bRankCache || generation != g_iRankMeCacheGeneration)
		return;

	if (hndl == INVALID_HANDLE)
	{
		LogError("[RankMe] Build rank cache failed: %s", error);
		return;
	}

	ClearArray(g_arrayRankCache[0]);
	ClearArray(g_arrayRankCache[1]);
	ClearArray(g_arrayRankCache[2]);

	PushArrayString(g_arrayRankCache[0], "Rank By SteamId: This is First Line in Array");
	PushArrayString(g_arrayRankCache[1], "Rank By Name: This is First Line in Array");
	PushArrayString(g_arrayRankCache[2], "Rank By IP: This is First Line in Array");

	if (SQL_GetRowCount(hndl))
	{
		char steamid[32], name[128], ip[32];
		while(SQL_FetchRow(hndl))
		{
			SQL_FetchString(hndl, 1, steamid, 32);
			SQL_FetchString(hndl, 2, name, 128);
			SQL_FetchString(hndl, 3, ip, 32);
			PushArrayString(g_arrayRankCache[0], steamid);
			PushArrayString(g_arrayRankCache[1], name);
			PushArrayString(g_arrayRankCache[2], ip);
		}
	}
	else
		LogMessage("[RankMe] :  No mork rank");
}

public void OnClientChangeName(Handle event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (!g_bEnabled || !IsRankMeClient(client) || IsFakeClient(client) || g_aClientSteam[client][0] == '\0')
		return;

	char newName[MAX_NAME_LENGTH];
	GetEventString(event, "newname", newName, sizeof(newName));

	if (GetRankMeIdentityMode(client) == 1) {
		SalvarPlayer(client);
		ResetRankMePlayerStats(client);
		strcopy(g_aClientName[client], sizeof(g_aClientName[]), newName);
		if (g_hStatsDb != INVALID_HANDLE)
			QueueRankMeLoad(client);
		return;
	}

	strcopy(g_aClientName[client], sizeof(g_aClientName[]), newName);
	if (!CanSaveRankMePlayer(client))
		return;

	char query[512], escapedName[MAX_NAME_LENGTH * 2 + 1];
	SQL_EscapeString(g_hStatsDb, newName, escapedName, sizeof(escapedName));
	FormatEx(query, sizeof(query), "UPDATE `%s` SET name = '%s' WHERE id = %d", g_sSQLTable, escapedName, g_iRankMeRecordId[client]);
	SQL_TQuery(g_hStatsDb, SQL_NothingCallback, query);
}

int GetCurrentPlayers()
{
	int count;
	for (int i = 1; i <= MaxClients; i++) {
		if (IsRankMeClient(i) && (GetClientTeam(i) == CS_TEAM_T || GetClientTeam(i) == CS_TEAM_CT)) {
			count++;
		}
	}
	return count;
}

void BuildSaveQueries(int client, char[] query, int qSize, char[] query2, int q2Size)
{
	char sEscapeName[MAX_NAME_LENGTH * 2 + 1];
	SQL_EscapeString(g_hStatsDb, g_aClientName[client], sEscapeName, sizeof(sEscapeName));

	char weapons_query[2000] = "";
	int weapon_array[42];
	g_aWeapons[client].GetData(weapon_array);
	for (int i = 0; i < 42; i++) {
		Format(weapons_query, sizeof(weapons_query), "%s,%s='%d'", weapons_query, g_sWeaponsNamesGame[i], weapon_array[i]);
	}

	int id = g_iRankMeRecordId[client];
	Format(query, qSize, g_sSqlSaveBase, g_sSQLTable, g_aStats[client].KILLS, g_aStats[client].DEATHS, g_aStats[client].ASSISTS, g_aStats[client].SUICIDES, g_aStats[client].TK,
		g_aStats[client].SHOTS, g_aStats[client].HITS, g_aStats[client].HEADSHOTS, g_aStats[client].ROUNDS_TR, g_aStats[client].ROUNDS_CT, g_aClientIp[client], sEscapeName, weapons_query,
		g_aHitBox[client].HEAD, g_aHitBox[client].CHEST, g_aHitBox[client].STOMACH, g_aHitBox[client].LEFT_ARM, g_aHitBox[client].RIGHT_ARM, g_aHitBox[client].LEFT_LEG, g_aHitBox[client].RIGHT_LEG,
		id);

	Format(query2, q2Size, g_sSqlSave2Base, g_sSQLTable, g_aStats[client].C4_PLANTED, g_aStats[client].C4_EXPLODED, g_aStats[client].C4_DEFUSED, g_aStats[client].CT_WIN, g_aStats[client].TR_WIN,
		g_aStats[client].HOSTAGES_RESCUED, g_aStats[client].VIP_KILLED, g_aStats[client].VIP_ESCAPED, g_aStats[client].VIP_PLAYED, g_aStats[client].MVP, g_aStats[client].DAMAGE,
		g_aStats[client].FB, g_aStats[client].NS, g_aStats[client].NSD,
		g_aStats[client].SMOKE, g_aStats[client].BLIND, g_aStats[client].AF, g_aStats[client].ATF, g_aStats[client].ATK, g_aStats[client].WALL,
		GetTime(), g_aStats[client].CONNECTED + GetTime() - g_aSession[client].CONNECTED,
		id);
}

void ResetPlayerRuntimeData(int client) {
	g_bRankMeLanguageReady[client] = false;
	g_bPendingRankConnectAnnounce[client] = false;
}

void LoadHideChatPreference(int client) {
	if (!IsValidClient(client) || IsFakeClient(client))
		return;

	char buffer[5];
	GetClientCookie(client, hidechatcookie, buffer, sizeof(buffer));
	if (StrEqual(buffer, "") || StrEqual(buffer, "0"))
		hidechat[client] = false;
	else if (StrEqual(buffer, "1"))
		hidechat[client] = true;
}

void RefreshRankMeClientLanguage(int client) {
	if (client < 1 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client)) return;
	g_bRankMeLanguageReady[client] = false;
	QueryClientConVar(client, "cl_language", OnRankMeLanguageQueried);
}

public void OnRankMeLanguageQueried(QueryCookie cookie, int client, ConVarQueryResult result, const char[] cvarName, const char[] cvarValue, any value) {
	if (client < 1 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client)) return;
	g_bRankMeLanguageReady[client] = true;
	if (g_bPendingRankConnectAnnounce[client]) AnnounceRankConnect(client);
}

void FormatRankMeJoinChatMessage(int client, char[] buffer, int maxlen, const char[] playerName, int rank, int points, const char[] country) {

	int previousLanguage;
	buffer[0] = '\0';
	if (!BB_BeginClientTranslation(client, previousLanguage)) return;
	char localizedCountry[64];
	if (country[0] == '\0') FormatEx(localizedCountry, sizeof(localizedCountry), "%T", "UnknownCountry", client);
	else strcopy(localizedCountry, sizeof(localizedCountry), country);
	FormatEx(buffer, maxlen, "%T", "ClientJoinChat", client, playerName, localizedCountry, rank, points);
	BB_EndClientTranslation(client, previousLanguage);
}

void FormatRankMeTopJoinChatMessage(int client, char[] buffer, int maxlen, int topPosition, const char[] playerName, int rank, const char[] country) {

	int previousLanguage;
	buffer[0] = '\0';
	if (!BB_BeginClientTranslation(client, previousLanguage)) return;
	char localizedCountry[64];
	if (country[0] == '\0') FormatEx(localizedCountry, sizeof(localizedCountry), "%T", "UnknownCountry", client);
	else strcopy(localizedCountry, sizeof(localizedCountry), country);
	FormatEx(buffer, maxlen, "%T", "ClientTopJoinChat", client, topPosition, playerName, localizedCountry, rank);
	BB_EndClientTranslation(client, previousLanguage);
}

void FormatRankMeJoinHintMessage(int client, char[] buffer, int maxlen, const char[] playerName, int rank, int points, const char[] country) {

	int previousLanguage;
	buffer[0] = '\0';
	if (!BB_BeginClientTranslation(client, previousLanguage)) return;
	char localizedCountry[64];
	if (country[0] == '\0') FormatEx(localizedCountry, sizeof(localizedCountry), "%T", "UnknownCountry", client);
	else strcopy(localizedCountry, sizeof(localizedCountry), country);
	FormatEx(buffer, maxlen, "%T", "ClientJoinHint", client, playerName, localizedCountry, rank, points);
	BB_EndClientTranslation(client, previousLanguage);
}

void FormatRankMeTopJoinHintMessage(int client, char[] buffer, int maxlen, int topPosition, const char[] playerName, int rank, const char[] country) {

	int previousLanguage;
	buffer[0] = '\0';
	if (!BB_BeginClientTranslation(client, previousLanguage)) return;
	char localizedCountry[64];
	if (country[0] == '\0') FormatEx(localizedCountry, sizeof(localizedCountry), "%T", "UnknownCountry", client);
	else strcopy(localizedCountry, sizeof(localizedCountry), country);
	FormatEx(buffer, maxlen, "%T", "ClientTopJoinHint", client, topPosition, playerName, localizedCountry, rank);
	BB_EndClientTranslation(client, previousLanguage);
}

void FormatRankMePlayerLeftMessage(int client, char[] buffer, int maxlen, const char[] playerName, int points, const char[] reason) {
	int previousLanguage;
	buffer[0] = '\0';
	if (!BB_BeginClientTranslation(client, previousLanguage)) return;
	FormatEx(buffer, maxlen, "%T", "ClientLeft", client, playerName, points, reason);
	BB_EndClientTranslation(client, previousLanguage);
}

public void OnPluginEnd() {
	if (!g_bEnabled || g_hStatsDb == INVALID_HANDLE)
		return;
	for (int client = 1; client <= MaxClients; client++) {
		if (CanSaveRankMePlayer(client)) {
			char query[4000];
			char query2[4000];
			BuildSaveQueries(client, query, sizeof(query), query2, sizeof(query2));

			LogMessage(query);
			LogMessage(query2);
			SQL_LockDatabase(g_hStatsDb);
			SQL_FastQuery(g_hStatsDb, query);
			SQL_FastQuery(g_hStatsDb, query2);
			SQL_UnlockDatabase(g_hStatsDb);

			Action fResult;
			Call_StartForward(g_fwdOnPlayerSaved);
			Call_PushCell(client);
			int fError = Call_Finish(fResult);

			if (fError != SP_ERROR_NONE)
			{
				ThrowNativeError(fError, "Forward failed");
			}
		}
	}
}

public int GetWeaponNum(char[] weaponname) 
{
	for (int i = 0; i < 42; i++) {
		if (StrEqual(weaponname, g_sWeaponsNamesGame[i]))
			return i;
	}
	return 44;
}

public void Event_VipEscaped(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (!IsRankMeClient(client))
		return;

	g_aStats[client].VIP_PLAYED++;
	g_aSession[client].VIP_PLAYED++;
	g_aStats[client].VIP_ESCAPED++;
	g_aSession[client].VIP_ESCAPED++;
}

public void Event_VipKilled(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	int killer = GetClientOfUserId(GetEventInt(event, "attacker"));
	if (IsRankMeClient(client)) {
		g_aStats[client].VIP_PLAYED++;
		g_aSession[client].VIP_PLAYED++;
	}
	if (IsRankMeClient(killer)) {
		g_aStats[killer].VIP_KILLED++;
		g_aSession[killer].VIP_KILLED++;
	}
}

public void Event_HostageRescued(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (!IsRankMeClient(client))
		return;

	g_aStats[client].HOSTAGES_RESCUED++;
	g_aSession[client].HOSTAGES_RESCUED++;
}

bool ShouldCountRoundMVP(int client)
{
	return ShouldGatherRankStats() && IsRankMeClient(client);
}

public void Event_RoundMVP(Handle event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (!ShouldCountRoundMVP(client))
		return;

	g_aStats[client].MVP++;
	g_aSession[client].MVP++;
}

public void Event_RoundEnd(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int winner = GetEventInt(event, "winner");
	EndRankMeRound(winner, view_as<CSRoundEndReason>(GetEventInt(event, "reason") - 1));
	for (int client = 1; client <= MaxClients; client++) {
		if (!IsRankMeClient(client))
			continue;

		int team = GetClientTeam(client);
		if (team == winner && team == TR) {
			g_aStats[client].TR_WIN++;
			g_aSession[client].TR_WIN++;
		} else if (team == winner && team == CT) {
			g_aStats[client].CT_WIN++;
			g_aSession[client].CT_WIN++;
		}
		SalvarPlayer(client);
	}

	DumpDB();
}

public void Event_RoundStart(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	firstblood = false;
	g_iRankMeBombPlanterSerial = 0;
	for (int client = 1; client <= MaxClients; client++) {
		if (!IsRankMeClient(client))
			continue;

		int team = GetClientTeam(client);
		if (team == TR) {
			g_aStats[client].ROUNDS_TR++;
			g_aSession[client].ROUNDS_TR++;
		} else if (team == CT) {
			g_aStats[client].ROUNDS_CT++;
			g_aSession[client].ROUNDS_CT++;
		}
	}
}

public void Event_RoundFreezeEnd(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats() || !StartRankMeRoundCombat())
		return;

	for (int client = 1; client <= MaxClients; client++) {
		int player = FindRankMeRoundClient(client);
		if (player >= 0)
			CaptureRankMeRoundClient(player, client);
	}
}

public void Event_BombPlanted(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	RecordRankMeBombPlant(FindRankMeRoundClient(client));
	if (!IsRankMeClient(client))
		return;

	g_iRankMeBombPlanterSerial = GetClientSerial(client);
	g_aStats[client].C4_PLANTED++;
	g_aSession[client].C4_PLANTED++;
}

public void Event_BombDefused(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	RecordRankMeBombDefuse(FindRankMeRoundClient(client), GetRankMeBombTimeLeft(FindRankMePlantedBomb(false), GetGameTime()));
	if (!IsRankMeClient(client))
		return;

	g_aStats[client].C4_DEFUSED++;
	g_aSession[client].C4_DEFUSED++;
}

public void Event_BombExploded(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	RecordRankMeBombExplosion();
	int client = GetClientFromSerial(g_iRankMeBombPlanterSerial);
	if (!IsRankMeClient(client))
		return;

	g_aStats[client].C4_EXPLODED++;
	g_aSession[client].C4_EXPLODED++;
}

public void EventPlayerDeath(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;

	int victim = GetClientOfUserId(GetEventInt(event, "userid"));
	int attacker = GetClientOfUserId(GetEventInt(event, "attacker"));
	int assister = GetClientOfUserId(GetEventInt(event, "assister"));
	bool flash = GetEventBool(event, "assistedflash");
	GatherRankMeRoundDeath(victim, attacker, assister, flash);
	if (!IsRankMeClient(victim) || (attacker != 0 && !IsRankMeClient(attacker)))
		return;

	int victimTeam = GetClientTeam(victim);
	if (attacker == victim || attacker == 0) {
		g_aStats[victim].SUICIDES++;
		g_aSession[victim].SUICIDES++;
	} else if (!g_bFfa && victimTeam == GetClientTeam(attacker)) {
		g_aStats[attacker].TK++;
		g_aSession[attacker].TK++;
	} else {
		g_aStats[victim].DEATHS++;
		g_aSession[victim].DEATHS++;
		g_aStats[attacker].KILLS++;
		g_aSession[attacker].KILLS++;

		char weapon[64];
		GetEventString(event, "weapon", weapon, sizeof(weapon));
		ReplaceString(weapon, sizeof(weapon), "weapon_", "");
		if (StrContains(weapon, "knife") != -1 || StrEqual(weapon, "bayonet") || StrEqual(weapon, "melee")
			|| StrEqual(weapon, "axe") || StrEqual(weapon, "hammer") || StrEqual(weapon, "spanner") || StrEqual(weapon, "fists"))
			weapon = "knife";
		else if (StrContains(weapon, "breachcharge") != -1)
			weapon = "breachcharge";
		else if (StrEqual(weapon, "firebomb"))
			weapon = "molotov";
		else if (StrContains(weapon, "diversion") != -1 || StrContains(weapon, "decoy") != -1)
			weapon = "decoy";

		int weaponIndex = GetWeaponNum(weapon);
		if (weaponIndex < 42)
			g_aWeapons[attacker].AddKill(weaponIndex);

		if (GetEventBool(event, "headshot")) {
			g_aStats[attacker].HEADSHOTS++;
			g_aSession[attacker].HEADSHOTS++;
		}
		if (GetEventBool(event, "attackerblind")) {
			g_aStats[attacker].BLIND++;
			g_aSession[attacker].BLIND++;
		}
		if (GetEventBool(event, "thrusmoke")) {
			g_aStats[attacker].SMOKE++;
			g_aSession[attacker].SMOKE++;
		}
		if (GetEventInt(event, "penetrated") > 0) {
			g_aStats[attacker].WALL++;
			g_aSession[attacker].WALL++;
		}
		if (!firstblood) {
			g_aStats[attacker].FB++;
			g_aSession[attacker].FB++;
			firstblood = true;
		}

		bool sniper = StrContains(weapon, "awp") != -1 || StrContains(weapon, "ssg08") != -1
			|| (g_bNSAllSnipers && (StrContains(weapon, "g3sg1") != -1 || StrContains(weapon, "scar20") != -1));
		if (sniper) {
			int fov = GetEntProp(attacker, Prop_Data, "m_iFOV");
			if (fov <= 0 || fov == GetEntProp(attacker, Prop_Data, "m_iDefaultFOV")) {
				g_aStats[attacker].NS++;
				g_aSession[attacker].NS++;
				int distance = RoundToFloor(Math_UnitsToMeters(Entity_GetDistance(victim, attacker)) * 100);
				if (distance > g_aStats[attacker].NSD)
					g_aStats[attacker].NSD = distance;
				if (distance > g_aSession[attacker].NSD)
					g_aSession[attacker].NSD = distance;
			}
		}

		if (g_aStats[attacker].KILLS == 50)
			g_TotalPlayers++;
	}

	if (!IsRankMeClient(assister))
		return;

	if (!g_bFfa && victimTeam == GetClientTeam(assister)) {
		if (flash) {
			g_aStats[assister].ATF++;
			g_aSession[assister].ATF++;
		} else {
			g_aStats[assister].ATK++;
			g_aSession[assister].ATK++;
		}
	} else if (flash) {
		g_aStats[assister].AF++;
		g_aSession[assister].AF++;
	} else {
		g_aStats[assister].ASSISTS++;
		g_aSession[assister].ASSISTS++;
	}
}

public void EventPlayerHurt(Handle event, const char [] name, bool dontBroadcast)
// ----------------------------------------------------------------------------
{
	if (!ShouldGatherRankStats())
		return;
	int victim = GetClientOfUserId(GetEventInt(event, "userid"));
	int attacker = GetClientOfUserId(GetEventInt(event, "attacker"));
	GatherRankMeRoundHurt(event, victim, attacker);
	if (!IsRankMeClient(attacker) || !IsRankMeClient(victim))
		return;
		
	if (victim != attacker && attacker > 0 && attacker < MAXPLAYERS) {
		int hitgroup = GetEventInt(event, "hitgroup");
		if (hitgroup == 0) // Player was hit by knife, he, flashbang, or smokegrenade.
			return;
		
		if(hitgroup == 8) hitgroup = 1;
		
		g_aStats[attacker].HITS++;
		g_aSession[attacker].HITS++;
		switch(hitgroup) {
			case 1:
			{
				g_aHitBox[attacker].HEAD++;
			}
			case 2:
			{
				g_aHitBox[attacker].CHEST++;
			}
			case 3:
			{
				g_aHitBox[attacker].STOMACH++;
			}
			case 4:
			{
				g_aHitBox[attacker].LEFT_ARM++;
			}
			case 5:
			{
				g_aHitBox[attacker].RIGHT_ARM++;
			}
			case 6:
			{
				g_aHitBox[attacker].LEFT_LEG++;
			}
			case 7:
			{
				g_aHitBox[attacker].RIGHT_LEG++;
			}
		}
		
		int damage = GetEventInt(event, "dmg_health");
		g_aStats[attacker].DAMAGE += damage;
		g_aSession[attacker].DAMAGE += damage;
		
		//PrintToChat(attacker, "Hitgroup %i: %i hits", hitgroup, g_aHitBox[attacker][hitgroup]);
		//PrintToServer("Stats Hits: %i\nSession Hits: %i\nHitBox %i -> %i",g_aStats[attacker].HITS,g_aSession[attacker].HITS,hitgroup,g_aHitBox[attacker][hitgroup]);
	}
}

public void EventWeaponFire(Handle event, const char[] name, bool dontBroadcast)
{
	if (!ShouldGatherRankStats())
		return;
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (!IsRankMeClient(client))
		return;
		
	// Don't count knife being used neither hegrenade, flashbang and smokegrenade being threw
	char sWeaponUsed[50];
	GetEventString(event, "weapon", sWeaponUsed, sizeof(sWeaponUsed));
	ReplaceString(sWeaponUsed, sizeof(sWeaponUsed), "weapon_", "");
	if (StrContains(sWeaponUsed, "knife") != -1 || 
		StrEqual(sWeaponUsed, "bayonet") || 
		StrEqual(sWeaponUsed, "melee") || 
		StrEqual(sWeaponUsed, "axe") || 
		StrEqual(sWeaponUsed, "hammer") || 
		StrEqual(sWeaponUsed, "spanner") || 
		StrEqual(sWeaponUsed, "fists") || 
		StrEqual(sWeaponUsed, "hegrenade") || 
		StrEqual(sWeaponUsed, "flashbang") || 
		StrEqual(sWeaponUsed, "smokegrenade") || 
		StrEqual(sWeaponUsed, "inferno") || 
		StrEqual(sWeaponUsed, "molotov") || 
		StrEqual(sWeaponUsed, "incgrenade") ||
		StrContains(sWeaponUsed, "decoy") != -1 ||
		StrEqual(sWeaponUsed, "firebomb") ||
		StrEqual(sWeaponUsed, "diversion") ||
		StrContains(sWeaponUsed, "breachcharge") != -1)
		return; 
	
	g_aStats[client].SHOTS++;
	g_aSession[client].SHOTS++;
}

bool CanSaveRankMePlayer(int client)
{
	return g_bEnabled && g_hStatsDb != INVALID_HANDLE && OnDB[client] && g_iRankMeRecordId[client] > 0;
}

public void SalvarPlayer(int client) {
	if (!CanSaveRankMePlayer(client))
		return;

	char query[4000];
	char query2[4000];
	BuildSaveQueries(client, query, sizeof(query), query2, sizeof(query2));

	int serial = GetClientSerial(client);
	SQL_TQuery(g_hStatsDb, SQL_SaveCallback, query, serial, DBPrio_High);
	SQL_TQuery(g_hStatsDb, SQL_SaveCallback, query2, serial, DBPrio_High);

	if (DEBUGGING) {
		PrintToServer(query);
		PrintToServer(query2);
		LogError("%s", query);
		LogError("%s", query2);
	}
}


public void SQL_SaveCallback(Handle owner, Handle hndl, const char[] error, any serial)
{
	if (hndl == INVALID_HANDLE)
	{
		LogError("[RankMe] Save Player Fail: %s", error);
		return;
	}
	
	int client = GetClientFromSerial(serial);
	if (client == 0)
		return;

	Action fResult;
	Call_StartForward(g_fwdOnPlayerSaved);
	Call_PushCell(client);
	int fError = Call_Finish(fResult);
	
	if (fError != SP_ERROR_NONE)
	{
		ThrowNativeError(fError, "Forward failed");
	}
	
}

public void OnClientPutInServer(int client)
{
	if (!IsRankMeClient(client))
		return;

	SDKUnhook(client, SDKHook_OnTakeDamage, RankMeOnTakeDamage);
	SDKHook(client, SDKHook_OnTakeDamage, RankMeOnTakeDamage);
	g_bRankMeBotIdentity[client] = IsFakeClient(client);
	ResetPlayerRuntimeData(client);

	if (g_hStatsDb != INVALID_HANDLE)
		LoadPlayer(client);

	if (!IsRankMeBotIdentity(client))
		RefreshRankMeClientLanguage(client);
	LoadHideChatPreference(client);
}

public void OnClientAuthorized(int client, const char[] auth)
{
	if (g_hStatsDb != INVALID_HANDLE && IsRankMeClient(client) && !IsFakeClient(client) && g_aClientSteam[client][0] == '\0')
		LoadPlayer(client);
}

public void OnClientSettingsChanged(int client) {
	RefreshRankMeClientLanguage(client);
}

void ResetRankMePlayerStats(int client)
{
	OnDB[client] = false;
	g_iRankMeRecordId[client] = 0;
	g_aSession[client].Reset();
	g_aStats[client].Reset();
	g_aStats[client].SCORE = g_PointsStart;
	g_aWeapons[client].Reset();
	g_aHitBox[client].Reset();
	g_aSession[client].CONNECTED = GetTime();
}

void LoadPlayer(int client)
{
	int loadingMVP = !OnDB[client] ? g_aSession[client].MVP : 0;
	ResetRankMePlayerStats(client);
	g_aStats[client].MVP = loadingMVP;
	g_aSession[client].MVP = loadingMVP;
	if (IsRankMeBotIdentity(client)) {
		strcopy(g_aClientSteam[client], sizeof(g_aClientSteam[]), "BOT");
	} else if (!GetClientAuthId(client, AuthId_Steam2, g_aClientSteam[client], sizeof(g_aClientSteam[]))) {
		g_aClientSteam[client][0] = '\0';
		return;
	}

	GetClientName(client, g_aClientName[client], sizeof(g_aClientName[]));
	GetClientIP(client, g_aClientIp[client], sizeof(g_aClientIp[]));
	QueueRankMeLoad(client);
}

DataPack CreateRankMeLoadRequest(int client, bool inserted)
{
	DataPack request = new DataPack();
	request.WriteCell(GetClientSerial(client));
	request.WriteCell(++g_iRankMeLoadGeneration[client]);
	int mode = GetRankMeIdentityMode(client);
	request.WriteCell(mode);
	if (mode == 1)
		request.WriteString(g_aClientName[client]);
	else if (mode == 2)
		request.WriteString(g_aClientIp[client]);
	else
		request.WriteString(g_aClientSteam[client]);
	request.WriteCell(inserted);
	return request;
}

int ReadRankMeLoadRequest(DataPack request, bool &inserted)
{
	request.Reset();
	int client = GetClientFromSerial(request.ReadCell());
	int generation = request.ReadCell();
	int mode = request.ReadCell();
	char requestedIdentity[MAX_NAME_LENGTH];
	request.ReadString(requestedIdentity, sizeof(requestedIdentity));
	inserted = request.ReadCell() != 0;
	delete request;

	if (g_hStatsDb == INVALID_HANDLE || !IsRankMeClient(client)
		|| generation != g_iRankMeLoadGeneration[client] || mode != GetRankMeIdentityMode(client))
		return 0;

	char currentIdentity[MAX_NAME_LENGTH];
	if (mode == 1)
		GetClientName(client, currentIdentity, sizeof(currentIdentity));
	else if (mode == 2)
		GetClientIP(client, currentIdentity, sizeof(currentIdentity));
	else if (!GetClientAuthId(client, AuthId_Steam2, currentIdentity, sizeof(currentIdentity)))
		return 0;

	return StrEqual(requestedIdentity, currentIdentity) ? client : 0;
}

void QueueRankMeLoad(int client, bool inserted = false)
{
	char query[2048], identityWhere[MAX_NAME_LENGTH * 2 + 48];
	BuildRankMeIdentityWhere(client, identityWhere, sizeof(identityWhere));
	FormatEx(query, sizeof(query), g_sSqlRetrieveClient, g_sRankMeColumns, g_sSQLTable, identityWhere);
	SQL_TQuery(g_hStatsDb, SQL_LoadPlayerCallback, query, CreateRankMeLoadRequest(client, inserted));
}

public void SQL_ConfirmRankMeInsert(Handle owner, Handle hndl, const char[] error, DataPack request)
{
	bool inserted;
	int client = ReadRankMeLoadRequest(request, inserted);
	if (client == 0)
		return;

	if (hndl == INVALID_HANDLE) {
		LogError("[RankMe] Insert player failed: %s", error);
		HandleDatabaseError();
		return;
	}
	QueueRankMeLoad(client, inserted);
}

public void SQL_LoadPlayerCallback(Handle owner, Handle hndl, const char[] error, DataPack request)
{
	bool inserted;
	int client = ReadRankMeLoadRequest(request, inserted);
	if (client == 0)
		return;

	if (hndl == INVALID_HANDLE) {
		LogError("[RankMe] Load player failed: %s", error);
		HandleDatabaseError();
		return;
	}

	if (!SQL_FetchRow(hndl)) {
		if (inserted) {
			LogError("[RankMe] No record found for client %d after inserting", client);
			return;
		}

		char query[4000], identityWhere[MAX_NAME_LENGTH * 2 + 48], escapedName[MAX_NAME_LENGTH * 2 + 1];
		BuildRankMeIdentityWhere(client, identityWhere, sizeof(identityWhere));
		SQL_EscapeString(g_hStatsDb, g_aClientName[client], escapedName, sizeof(escapedName));
		FormatEx(query, sizeof(query), g_sSqlInsert, g_sSQLTable, g_sRankMeColumns, g_aClientSteam[client], escapedName,
			g_aClientIp[client], g_PointsStart, g_sSQLTable, identityWhere);
		SQL_TQuery(g_hStatsDb, SQL_ConfirmRankMeInsert, query, CreateRankMeLoadRequest(client, true), DBPrio_High);
		return;
	}

	int recordId = SQL_FetchInt(hndl, 0);
	if (recordId <= 0) {
		LogError("[RankMe] Invalid record ID for client %d", client);
		return;
	}

	//Player infos
	g_aStats[client].SCORE = SQL_FetchInt(hndl, 4);
	g_aStats[client].KILLS = SQL_FetchInt(hndl, 5);
	g_aStats[client].DEATHS = SQL_FetchInt(hndl, 6);
	g_aStats[client].ASSISTS = SQL_FetchInt(hndl, 7);
	g_aStats[client].SUICIDES = SQL_FetchInt(hndl, 8);
	g_aStats[client].TK = SQL_FetchInt(hndl, 9);
	g_aStats[client].SHOTS = SQL_FetchInt(hndl, 10);
	g_aStats[client].HITS = SQL_FetchInt(hndl, 11);
	g_aStats[client].HEADSHOTS = SQL_FetchInt(hndl, 12);
	g_aStats[client].CONNECTED = SQL_FetchInt(hndl, 13);
	g_aStats[client].ROUNDS_TR = SQL_FetchInt(hndl, 14);
	g_aStats[client].ROUNDS_CT = SQL_FetchInt(hndl, 15);

	//Weapons
	g_aWeapons[client].KNIFE = SQL_FetchInt(hndl, 17);
	g_aWeapons[client].GLOCK = SQL_FetchInt(hndl, 18);
	g_aWeapons[client].HKP2000 = SQL_FetchInt(hndl, 19);
	g_aWeapons[client].USP_SILENCER = SQL_FetchInt(hndl, 20);
	g_aWeapons[client].P250 = SQL_FetchInt(hndl, 21);
	g_aWeapons[client].DEAGLE = SQL_FetchInt(hndl, 22);
	g_aWeapons[client].ELITE = SQL_FetchInt(hndl, 23);
	g_aWeapons[client].FIVESEVEN = SQL_FetchInt(hndl, 24);
	g_aWeapons[client].TEC9 = SQL_FetchInt(hndl, 25);
	g_aWeapons[client].CZ75A = SQL_FetchInt(hndl, 26);
	g_aWeapons[client].REVOLVER = SQL_FetchInt(hndl, 27);
	g_aWeapons[client].NOVA = SQL_FetchInt(hndl, 28);
	g_aWeapons[client].XM1014 = SQL_FetchInt(hndl, 29);
	g_aWeapons[client].MAG7 = SQL_FetchInt(hndl, 30);
	g_aWeapons[client].SAWEDOFF = SQL_FetchInt(hndl, 31);
	g_aWeapons[client].BIZON = SQL_FetchInt(hndl, 32);
	g_aWeapons[client].MAC10 = SQL_FetchInt(hndl, 33);
	g_aWeapons[client].MP9 = SQL_FetchInt(hndl, 34);
	g_aWeapons[client].MP7 = SQL_FetchInt(hndl, 35);
	g_aWeapons[client].UMP45 = SQL_FetchInt(hndl, 36);
	g_aWeapons[client].P90 = SQL_FetchInt(hndl, 37);
	g_aWeapons[client].GALILAR = SQL_FetchInt(hndl, 38);
	g_aWeapons[client].AK47 = SQL_FetchInt(hndl, 39);
	g_aWeapons[client].SCAR20 = SQL_FetchInt(hndl, 40);
	g_aWeapons[client].FAMAS = SQL_FetchInt(hndl, 41);
	g_aWeapons[client].M4A1 = SQL_FetchInt(hndl, 42);
	g_aWeapons[client].M4A1_SILENCER = SQL_FetchInt(hndl, 43);
	g_aWeapons[client].AUG = SQL_FetchInt(hndl, 44);
	g_aWeapons[client].SSG08 = SQL_FetchInt(hndl, 45);
	g_aWeapons[client].SG556 = SQL_FetchInt(hndl, 46);
	g_aWeapons[client].AWP = SQL_FetchInt(hndl, 47);
	g_aWeapons[client].G3SG1 = SQL_FetchInt(hndl, 48);
	g_aWeapons[client].M249 = SQL_FetchInt(hndl, 49);
	g_aWeapons[client].NEGEV = SQL_FetchInt(hndl, 50);
	g_aWeapons[client].HEGRENADE = SQL_FetchInt(hndl, 51);
	g_aWeapons[client].FLASHBANG = SQL_FetchInt(hndl, 52);
	g_aWeapons[client].SMOKEGRENADE = SQL_FetchInt(hndl, 53);
	g_aWeapons[client].INFERNO = SQL_FetchInt(hndl, 54);
	g_aWeapons[client].DECOY = SQL_FetchInt(hndl, 55);
	g_aWeapons[client].TASER = SQL_FetchInt(hndl, 56);
	g_aWeapons[client].MP5SD = SQL_FetchInt(hndl, 57);
	g_aWeapons[client].BREACHCHARGE = SQL_FetchInt(hndl, 58);

	//ALL 8 Hitboxes
	g_aHitBox[client].HEAD = SQL_FetchInt(hndl, 59);
	g_aHitBox[client].CHEST = SQL_FetchInt(hndl, 60);
	g_aHitBox[client].STOMACH = SQL_FetchInt(hndl, 61);
	g_aHitBox[client].LEFT_ARM = SQL_FetchInt(hndl, 62);
	g_aHitBox[client].RIGHT_ARM = SQL_FetchInt(hndl, 63);
	g_aHitBox[client].LEFT_LEG = SQL_FetchInt(hndl, 64);
	g_aHitBox[client].RIGHT_LEG = SQL_FetchInt(hndl, 65);

	// other stats
	g_aStats[client].C4_PLANTED = SQL_FetchInt(hndl, 66);
	g_aStats[client].C4_EXPLODED = SQL_FetchInt(hndl, 67);
	g_aStats[client].C4_DEFUSED = SQL_FetchInt(hndl, 68);
	g_aStats[client].CT_WIN = SQL_FetchInt(hndl, 69);
	g_aStats[client].TR_WIN = SQL_FetchInt(hndl, 70);
	g_aStats[client].HOSTAGES_RESCUED = SQL_FetchInt(hndl, 71);
	g_aStats[client].VIP_KILLED = SQL_FetchInt(hndl, 72);
	g_aStats[client].VIP_ESCAPED = SQL_FetchInt(hndl, 73);
	g_aStats[client].VIP_PLAYED = SQL_FetchInt(hndl, 74);
	g_aStats[client].MVP = SQL_FetchInt(hndl, 75) + g_aSession[client].MVP;
	g_aStats[client].DAMAGE = SQL_FetchInt(hndl, 76);
	g_aStats[client].MATCH_WIN = SQL_FetchInt(hndl, 77);
	g_aStats[client].MATCH_DRAW = SQL_FetchInt(hndl, 78);
	g_aStats[client].MATCH_LOSE = SQL_FetchInt(hndl, 79);
	g_aStats[client].FB = SQL_FetchInt(hndl, 80);
	g_aStats[client].NS = SQL_FetchInt(hndl, 81);
	g_aStats[client].NSD = SQL_FetchInt(hndl, 82);
	g_aStats[client].SMOKE = SQL_FetchInt(hndl, 83);
	g_aStats[client].BLIND = SQL_FetchInt(hndl, 84);
	g_aStats[client].AF = SQL_FetchInt(hndl, 85);
	g_aStats[client].ATF = SQL_FetchInt(hndl, 86);
	g_aStats[client].ATK = SQL_FetchInt(hndl, 87);
	g_aStats[client].WALL = SQL_FetchInt(hndl, 88);
	g_iRankMeRecordId[client] = recordId;
	OnDB[client] = true;
	ApplyPendingRankMeSettlement(client);
	NotifyRankMePlayerLoaded(client);
	QueueRankMeConnectAnnouncement(client);
}

void NotifyRankMePlayerLoaded(int client)
{
	Action result;
	Call_StartForward(g_fwdOnPlayerLoaded);
	Call_PushCell(client);
	int error = Call_Finish(result);
	if (error != SP_ERROR_NONE)
		LogError("[RankMe] RankMe_OnPlayerLoaded forward failed (%d)", error);
}

public void SQL_PurgeCallback(Handle owner, Handle hndl, const char[] error, any client)
{
	if (hndl == INVALID_HANDLE)
	{
		LogError("[RankMe] Query Fail: %s", error);
		return;
	}
	
	PrintToServer("[RankMe]: %d players purged by inactivity", SQL_GetAffectedRows(owner));
	if (client != 0) {
		RankMePrintToChat(client, "%T", "MaintenancePlayersPurged", client, SQL_GetAffectedRows(owner));
	}
}

public void SQL_NothingCallback(Handle owner, Handle hndl, const char[] error, any client)
{
	if (hndl == INVALID_HANDLE)
	{
		LogError("[RankMe] Query Fail: %s", error);
		return;
	}
}

public void OnClientDisconnect(int client)
{
	SalvarPlayer(client);
	ClearRankMePendingSettlement(client);
	OnDB[client] = false;
	g_iRankMeRecordId[client] = 0;
	g_aSession[client].MVP = 0;
	g_aClientSteam[client][0] = '\0';
	g_bRankMeBotIdentity[client] = false;
	ResetPlayerRuntimeData(client);
}

void HandleDatabaseError()
{
	delete g_hStatsDb;
	g_iRankMeCacheGeneration++;
	for (int client = 1; client <= MaxClients; client++)
		g_iRankMeLoadGeneration[client]++;

	if (g_hRankMeReconnectTimer == null)
		g_hRankMeReconnectTimer = CreateTimer(5.0, Timer_ReconnectDatabase, 0, TIMER_REPEAT);
}

public Action Timer_ReconnectDatabase(Handle timer)
{
	if (g_hStatsDb == INVALID_HANDLE) {
		if (!DB_Connect())
			return Plugin_Continue;

		if (g_bRankMeConfigPending)
			FinishRankMeDatabaseConfig();
		else
			BuildRankCache();
		LogMessage("[RankMe] Database reconnected successfully.");
	}
	g_hRankMeReconnectTimer = null;
	return Plugin_Stop;
}

public void DumpDB()
{
	if (!g_bDumpDB || g_bMysql || g_hStatsDb == INVALID_HANDLE)
		return;

	char query[3072];
	FormatEx(query, sizeof(query), "SELECT quote(%s)", g_sRankMeColumns);
	ReplaceString(query, sizeof(query), ",", ") || ',' || quote(");
	int offset = strlen(query);
	FormatEx(query[offset], sizeof(query) - offset, " FROM `%s`", g_sSQLTable);

	DataPack request = new DataPack();
	request.WriteString(g_sSQLTable);
	SQL_TQuery(g_hStatsDb, SQL_DumpCallback, query, request);
}

public void SQL_DumpCallback(Handle owner, Handle hndl, const char[] error, DataPack request)
{
	char table[sizeof(g_sSQLTable)];
	request.Reset();
	request.ReadString(table, sizeof(table));
	delete request;

	if (hndl == INVALID_HANDLE) {
		LogError("[RankMe] Query Fail: %s", error);
		PrintToServer(error);
		return;
	}

	File dump = OpenFile("rank.sql", "w");
	if (dump == null) {
		LogError("[RankMe] Unable to open dump file.");
		return;
	}

	char insertPrefix[sizeof(g_sSQLTable) + sizeof(g_sRankMeColumns) + 32];
	FormatEx(insertPrefix, sizeof(insertPrefix), "INSERT INTO `%s` (%s) VALUES (", table, g_sRankMeColumns);
	bool written = dump.WriteLine(g_sSqliteCreate, table) && dump.WriteLine("");
	while (written && SQL_FetchRow(hndl)) {
		int size = SQL_FetchSize(hndl, 0) + 1;
		char[] values = new char[size];
		SQL_FetchString(hndl, 0, values, size);
		written = dump.WriteString(insertPrefix, false) && dump.WriteString(values, false)
			&& dump.WriteString(");\n", false);
	}
	if (!written)
		LogError("[RankMe] Unable to write dump file.");
	delete dump;
}

stock bool IsValidClient(int client, bool nobots = true)
{
	if (client <= 0 || client > MaxClients || !IsClientConnected(client) || (nobots && IsFakeClient(client)))
	{
		return false;
	}
	return IsClientInGame(client);
}

stock bool IsRankMeClient(int client)
{
	if (!IsValidClient(client, false))
		return false;
	if (IsClientSourceTV(client) || IsClientReplay(client))
		return false;
	return true;
}

stock void RankMePrintToChat(int client, const char[] format, any ...)
{
	if (!IsRankMeClient(client)) return;
	char message[512];
	int previousLanguage;
	if (!BB_BeginClientTranslation(client, previousLanguage)) return;
	SetGlobalTransTarget(client);
	VFormat(message, sizeof(message), format, 3);
	BB_EndClientTranslation(client, previousLanguage);
	CPrintToChat(client, "%s", message);
}

stock void MakeSelectQuery(char[] sQuery, int strsize) {
	
	// Make basic query
	FormatEx(sQuery, strsize, "SELECT %s FROM `%s` WHERE kills >= '%d'", g_sRankMeColumns, g_sSQLTable, g_MinimalKills);
	
	// Append check for bots
	if (!g_bShowBotsOnRank)
		Format(sQuery, strsize, "%s AND steam <> 'BOT'", sQuery);
	
	// Append check for inactivity
	if (g_DaysToNotShowOnRank > 0)
		Format(sQuery, strsize, "%s AND lastconnect >= '%d'", sQuery, GetTime() - (g_DaysToNotShowOnRank * 86400));
} 

void QueueRankMeConnectAnnouncement(int client)
{
	if (g_bAnnounceConnect || g_bAnnounceTopConnect)
		RankMe_GetRank(client, RankConnectCallback);
}

public Action RankConnectCallback(int client, int rank, any data)
{
	if (!IsRankMeClient(client))
		return Plugin_Continue;
		
	g_aPointsOnConnect[client] = RankMe_GetPoints(client);
	g_aRankOnConnect[client] = rank;
	
	if (IsFakeClient(client) || g_bRankMeLanguageReady[client]) {
		AnnounceRankConnect(client);
	}
	else {
		g_bPendingRankConnectAnnounce[client] = true;
	}
	
	return Plugin_Continue;
}

void AnnounceRankConnect(int client)
{
	if (client <= 0 || client > MaxClients || !IsClientConnected(client)) {
		return;
	}

	g_bPendingRankConnectAnnounce[client] = false;
	
	char sClientName[MAX_NAME_LENGTH];
	GetClientName(client, sClientName, sizeof(sClientName));
	
	/* Geoip, code from cksurf */
	char s_Country[32];
	char s_address[32];
	GetClientIP(client, s_address, sizeof(s_address));
	s_Country[0] = '\0';
	GeoipCountry(s_address, s_Country, sizeof(s_Country));
	if (s_Country[0] == 0) {
		s_Country[0] = '\0';
	}
	else if (StrContains(s_Country, "United", false) != -1 || 
		StrContains(s_Country, "Republic", false) != -1 || 
		StrContains(s_Country, "Federation", false) != -1 || 
		StrContains(s_Country, "Island", false) != -1 || 
		StrContains(s_Country, "Netherlands", false) != -1 || 
		StrContains(s_Country, "Isle", false) != -1 || 
		StrContains(s_Country, "Bahamas", false) != -1 || 
		StrContains(s_Country, "Maldives", false) != -1 || 
		StrContains(s_Country, "Philippines", false) != -1 || 
		StrContains(s_Country, "Vatican", false) != -1) {
		Format(s_Country, sizeof(s_Country), "%T", "CountryArticle", LANG_SERVER, s_Country);
	}
	
	if (!ShouldHideAnnounce(client)) {
		if (g_bAnnounceConnect) {
			if (g_bAnnounceConnectChat) {
				for (int i = 1; i <= MaxClients; i++) {
					if (IsClientInGame(i) && !IsFakeClient(i) && !CSkipList[i]) {
						char message[256];
						FormatRankMeJoinChatMessage(i, message, sizeof(message), sClientName, g_aRankOnConnect[client], g_aPointsOnConnect[client], s_Country);
						RankMePrintToChat(i, "%T %s", "DefaultChatPrefix", i, message);
					}
					
					CSkipList[i] = false;
				}
			}
			
			if (g_bAnnounceConnectHint) {
				for (int i = 1; i <= MaxClients; i++) {
					if (IsClientInGame(i)) {
						char message[256];
						FormatRankMeJoinHintMessage(i, message, sizeof(message), sClientName, g_aRankOnConnect[client], g_aPointsOnConnect[client], s_Country);
						PrintHintText(i, "%s", message);
					}
				}
			}
		}
		
		if (g_bAnnounceTopConnect && g_aRankOnConnect[client] <= g_AnnounceTopPosConnect) {
			if (g_bAnnounceTopConnectChat) {
				for (int i = 1; i <= MaxClients; i++) {
					if (IsClientInGame(i) && !IsFakeClient(i) && !CSkipList[i]) {
						char message[256];
						FormatRankMeTopJoinChatMessage(i, message, sizeof(message), g_AnnounceTopPosConnect, sClientName, g_aRankOnConnect[client], s_Country);
						RankMePrintToChat(i, "%T %s", "DefaultChatPrefix", i, message);
					}
					
					CSkipList[i] = false;
				}
			}
			
			if (g_bAnnounceTopConnectHint) {
				for (int i = 1; i <= MaxClients; i++) {
					if (IsClientInGame(i)) {
						char message[256];
						FormatRankMeTopJoinHintMessage(i, message, sizeof(message), g_AnnounceTopPosConnect, sClientName, g_aRankOnConnect[client], s_Country);
						PrintHintText(i, "%s", message);
					}
				}
			}
		}
	}
}

public void Event_PlayerDisconnect(Handle event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (client > 0)
		DropRankMeRoundPlayer(GetClientSerial(client));

	if (!g_bAnnounceDisconnect)
		return;

	if (!IsRankMeClient(client) || ShouldHideAnnounce(client))
		return;
	
	char sName[MAX_NAME_LENGTH];
	GetClientName(client,sName,MAX_NAME_LENGTH);
	strcopy(g_sBufferClientName[client],MAX_NAME_LENGTH,sName);
	
	g_aPointsOnDisconnect[client] = RankMe_GetPoints(client);
	
	char disconnectReason[64];
	GetEventString(event, "reason", disconnectReason, sizeof(disconnectReason));
	
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && !IsFakeClient(i) && !CSkipList[i])
		{
			char message[256];
			FormatRankMePlayerLeftMessage(i, message, sizeof(message), g_sBufferClientName[client], g_aPointsOnDisconnect[client], disconnectReason);
			RankMePrintToChat(i, "%T %s", "DefaultChatPrefix", i, message);
		}
		
		CSkipList[i] = false;
	}
}

stock bool ShouldHideAnnounce(int client)
{
	if(StrEqual(g_sAnnounceAdmin, "") || StrEqual(g_sAnnounceAdmin, " "))	return false;
	else
	{
		if (CheckCommandAccess(client, "rankme_admin", ReadFlagString(g_sAnnounceAdmin), true))	return true;
		else return false;
	}
}

public Action CMD_Duplicate(int client, int args)
{
	if (g_hStatsDb == INVALID_HANDLE)
		return Plugin_Handled;

	static const char identityColumns[][] = {"steam", "name", "lastip"};
	char condition[320], query[1000];
	FormatEx(condition, sizeof(condition),
		"(newer.steam = 'BOT' AND older.steam = 'BOT' AND %s) OR (newer.steam <> 'BOT' AND older.steam <> 'BOT' AND newer.%s = older.%s)",
		g_bMysql ? "BINARY newer.name = BINARY older.name" : "newer.name = older.name COLLATE BINARY",
		identityColumns[g_RankBy], identityColumns[g_RankBy]);

	if (g_bMysql)
		FormatEx(query, sizeof(query), g_sSqlRemoveDuplicateMySQL, g_sSQLTable, g_sSQLTable, condition);
	else
		FormatEx(query, sizeof(query), g_sSqlRemoveDuplicateSQLite, g_sSQLTable, g_sSQLTable, g_sSQLTable, condition);

	SQL_TQuery(g_hStatsDb, SQL_DuplicateCallback, query, client);
	return Plugin_Handled;
}

public void SQL_DuplicateCallback(Handle owner, Handle hndl, const char[] error, any client)
{
	if (hndl == INVALID_HANDLE)
	{
		LogError("[RankMe] Query Fail: %s", error);
		return;
	}
	
	PrintToServer("[RankMe]: %d duplicated rows removed", SQL_GetAffectedRows(owner));
	if (client != 0) {
		RankMePrintToChat(client, "%T", "MaintenanceDuplicatesRemoved", client, SQL_GetAffectedRows(owner));
	}
}
