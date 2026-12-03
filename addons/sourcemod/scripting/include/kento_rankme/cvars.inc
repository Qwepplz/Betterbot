ConVar g_cvarAnnounceAdmin;
ConVar g_cvarAnnounceConnect;
ConVar g_cvarAnnounceConnectChat;
ConVar g_cvarAnnounceConnectHint;
ConVar g_cvarAnnounceDisconnect;
ConVar g_cvarAnnounceTopConnect;
ConVar g_cvarAnnounceTopConnectChat;
ConVar g_cvarAnnounceTopConnectHint;
ConVar g_cvarAnnounceTopPosConnect;
ConVar g_cvarAutopurge;
ConVar g_cvarChatChange;
ConVar g_cvarChatTriggers;
ConVar g_cvarDaysToNotShowOnRank;
ConVar g_cvarDumpDB;
ConVar g_cvarEnabled;
ConVar g_cvarDebugLog;
ConVar g_cvarFfa;
ConVar g_cvarGatherStats;
ConVar g_cvarMinimalKills;
ConVar g_cvarMinimumPlayers;
ConVar g_cvarMysql;
ConVar g_cvarNSAllSnipers;
ConVar g_cvarPointsStart;
ConVar g_cvarRankAllTimer;
ConVar g_cvarRankBy;
ConVar g_cvarRankCache;
ConVar g_cvarRankMode;
ConVar g_cvarSQLTable;
ConVar g_cvarShowBotsOnRank;
ConVar g_cvarShowRankAll;
ConVar g_cvarVipEnabled;

Handle g_arrayRankCache[3];
bool firstblood = false;
bool g_bAnnounceConnect;
bool g_bAnnounceConnectChat;
bool g_bAnnounceConnectHint;
bool g_bAnnounceDisconnect;
bool g_bAnnounceTopConnect;
bool g_bAnnounceTopConnectChat;
bool g_bAnnounceTopConnectHint;
bool g_bChatChange;
bool g_bChatTriggers;
bool g_bDebugLog;
bool g_bDumpDB;
bool g_bEnabled;
bool g_bFfa;
bool g_bMysql;
bool g_bNSAllSnipers;
bool g_bRankCache;
bool g_bShowBotsOnRank;
bool g_bShowRankAll;
bool g_bVipEnabled;
char g_sAnnounceAdmin[AdminFlags_TOTAL];
char g_sBufferClientName[MAXPLAYERS+1][MAX_NAME_LENGTH];
float g_fRankAllTimer;
int g_AnnounceTopPosConnect;
int g_DaysToNotShowOnRank;
int g_MinimalKills;
int g_MinimumPlayers;
int g_PointsStart;
int g_RankBy;
int g_RankMode;
int g_aPointsOnConnect[MAXPLAYERS+1];
int g_aPointsOnDisconnect[MAXPLAYERS+1];
int g_aRankOnConnect[MAXPLAYERS+1];
int g_AutoPurge;

void CreateCvars()
{
	g_cvarEnabled = CreateConVar("rankme_enabled", "1", "Is RankMe enabled? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarDebugLog = CreateConVar("rankme_debug_log", "0", "Enable debug logging? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarAutopurge = CreateConVar("rankme_autopurge", "0", "Auto-Purge inactive players? X = Days  0 = Off", _, true, 0.0);
	g_cvarPointsStart = CreateConVar("rankme_points_start", "1000", "Starting points", _, true, 0.0);
	g_cvarMinimalKills = CreateConVar("rankme_minimal_kills", "0", "Minimal kills for entering the rank", _, true, 0.0);
	g_cvarChatChange = CreateConVar("rankme_changes_chat", "1", "Show match settlement and explicit point changes in chat? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarShowRankAll = CreateConVar("rankme_show_rank_all", "0", "When rank command is used, show for all the rank of the player? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarRankAllTimer = CreateConVar("rankme_rank_all_timer", "30.0", "Cooldown timer to prevent rank command spam.\n0.0 = disabled", _, true, 0.0);
	g_cvarShowBotsOnRank = CreateConVar("rankme_show_bots_on_rank", "0", "Show bots on rank/top/etc? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarMinimumPlayers = CreateConVar("rankme_minimumplayers", "1", "Minimum players for Live statistics outside an eligible 5v5 match", _, true, 0.0);
	g_cvarVipEnabled = CreateConVar("rankme_vip_enabled", "0", "Show AS_ maps statiscs (VIP mod) on statsme and session?", _, true, 0.0, true, 1.0);
	g_cvarNSAllSnipers = CreateConVar("rankme_points_ns_allsnipers", "0", "0: ssg08 and awp only, 1: ssg08, awp, g3sg1, scar20", _, true, 0.0, true, 1.0);	
	g_cvarRankBy = CreateConVar("rankme_rank_by", "0", "Rank players by? 0 = STEAM:ID 1 = Name 2 = IP", _, true, 0.0, true, 2.0);
	g_cvarFfa = CreateConVar("rankme_ffa", "0", "Free-For-All (FFA) mode? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarMysql = CreateConVar("rankme_mysql", "1", "Using MySQL? 1 = true 0 = false (SQLite)", _, true, 0.0, true, 1.0);
	g_cvarDumpDB = CreateConVar("rankme_dump_db", "0", "Dump the Database to SQL file? (required to be 1 if using the web interface and SQLite, case MySQL, it won't be dumped) 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarGatherStats = CreateConVar("rankme_gather_stats", "1", "Gather statistics during Get5 Live and settle eligible matches? 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarDaysToNotShowOnRank = CreateConVar("rankme_days_to_not_show_on_rank", "0", "Days inactive to not be shown on rank? X = days 0 = off", _, true, 0.0);
	g_cvarRankMode = CreateConVar("rankme_rank_mode", "1", "Rank by what? 1 = by points 2 = by KDR ", _, true, 1.0, true, 2.0);
	g_cvarSQLTable = CreateConVar("rankme_sql_table", "rankme", "The name of the table that will be used. (Max: 100)");
	g_cvarChatTriggers = CreateConVar("rankme_chat_triggers", "1", "Enable (non-command) chat triggers. (e.g: rank, statsme, top) Recommended to be set to 0 when running with EventScripts for avoiding double responses. 1 = true 0 = false", _, true, 0.0, true, 1.0);
	g_cvarRankCache = CreateConVar("rankme_rank_cache", "0", "Get player rank via cache, auto build cache on every OnMapStart.", _, true, 0.0, true, 1.0);
	g_arrayRankCache[0] = CreateArray(ByteCountToCells(128));
	g_arrayRankCache[1] = CreateArray(ByteCountToCells(128));
	g_arrayRankCache[2] = CreateArray(ByteCountToCells(128));
	g_cvarAnnounceConnect = CreateConVar("rankme_announcer_player_connect","1","Announce when a player connect with position and points?",_,true,0.0,true,1.0);
	g_cvarAnnounceConnectChat = CreateConVar("rankme_announcer_player_connect_chat","1","Announce when a player connect at chat?",_,true,0.0,true,1.0);
	g_cvarAnnounceConnectHint = CreateConVar("rankme_announcer_player_connect_hint","0","Announce when a player connect at hintbox?",_,true,0.0,true,1.0);
	g_cvarAnnounceDisconnect = CreateConVar("rankme_announcer_player_disconnect","1","Announce when a player disconnect with position and points?",_,true,0.0,true,1.0);
	g_cvarAnnounceTopConnect = CreateConVar("rankme_announcer_top_player_connect","1","Announce when a top player connect?",_,true,0.0,true,1.0);
	g_cvarAnnounceTopPosConnect = CreateConVar("rankme_announcer_top_pos_player_connect","10","Max position to announce that a top player connect?",_,true,0.0);
	g_cvarAnnounceTopConnectChat = CreateConVar("rankme_announcer_top_player_connect_chat","1","Announce when a top player connect at chat?",_,true,0.0,true,1.0);
	g_cvarAnnounceTopConnectHint = CreateConVar("rankme_announcer_top_player_connect_hint","0","Announce when a top player connect at hintbox?",_,true,0.0,true,1.0);
	g_cvarAnnounceAdmin = CreateConVar("rankme_announcer_admin","","Admin flag to disable announce. blank = disabled");

	// CVAR HOOK
	g_cvarEnabled.AddChangeHook(OnConVarChanged);
	g_cvarChatChange.AddChangeHook(OnConVarChanged);
	g_cvarShowBotsOnRank.AddChangeHook(OnConVarChanged);
	g_cvarShowRankAll.AddChangeHook(OnConVarChanged);
	g_cvarRankAllTimer.AddChangeHook(OnConVarChanged);
	g_cvarMinimumPlayers.AddChangeHook(OnConVarChanged);
	g_cvarAutopurge.AddChangeHook(OnConVarChanged);
	g_cvarPointsStart.AddChangeHook(OnConVarChanged);
	g_cvarMinimalKills.AddChangeHook(OnConVarChanged);
	g_cvarVipEnabled.AddChangeHook(OnConVarChanged);
	g_cvarRankBy.AddChangeHook(OnConVarChanged);
	g_cvarFfa.AddChangeHook(OnConVarChanged);
	g_cvarDumpDB.AddChangeHook(OnConVarChanged);
	g_cvarGatherStats.AddChangeHook(OnConVarChanged);
	g_cvarDaysToNotShowOnRank.AddChangeHook(OnConVarChanged);
	g_cvarRankMode.AddChangeHook(OnConVarChanged);
	g_cvarMysql.AddChangeHook(OnConVarChanged_Database);
	g_cvarSQLTable.AddChangeHook(OnConVarChanged_Database);
	g_cvarChatTriggers.AddChangeHook(OnConVarChanged);
	g_cvarNSAllSnipers.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceConnect.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceConnectChat.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceConnectHint.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceDisconnect.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceTopConnect.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceTopPosConnect.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceTopConnectChat.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceTopConnectHint.AddChangeHook(OnConVarChanged);
	g_cvarAnnounceAdmin.AddChangeHook(OnConVarChanged);
}

void GetCvarValues()
{
	g_bShowBotsOnRank = g_cvarShowBotsOnRank.BoolValue;
	g_RankBy = g_cvarRankBy.IntValue;
	g_bEnabled = g_cvarEnabled.BoolValue;
	g_bDebugLog = g_cvarDebugLog.BoolValue;
	g_bChatChange = g_cvarChatChange.BoolValue;
	g_bShowRankAll = g_cvarShowRankAll.BoolValue;
	g_fRankAllTimer = g_cvarRankAllTimer.FloatValue;
	g_bFfa = g_cvarFfa.BoolValue;
	g_bDumpDB = g_cvarDumpDB.BoolValue;
	g_PointsStart = g_cvarPointsStart.IntValue;
	g_MinimalKills = g_cvarMinimalKills.IntValue;
	g_MinimumPlayers = g_cvarMinimumPlayers.IntValue;
	g_bVipEnabled = g_cvarVipEnabled.BoolValue;
	g_DaysToNotShowOnRank = g_cvarDaysToNotShowOnRank.IntValue;
	g_RankMode = g_cvarRankMode.IntValue;
	g_bChatTriggers = g_cvarChatTriggers.BoolValue;
	g_bNSAllSnipers = g_cvarNSAllSnipers.BoolValue;
	
	/* Assist */
	
	/* Enable Or Disable Points In Warmup */
	
	/* Min points */
	
	/*RankMe Connect Announcer*/
	g_bAnnounceConnect = g_cvarAnnounceConnect.BoolValue;
	g_bAnnounceConnectChat = g_cvarAnnounceConnectChat.BoolValue;
	g_bAnnounceConnectHint = g_cvarAnnounceConnectHint.BoolValue;
	g_bAnnounceDisconnect = g_cvarAnnounceDisconnect.BoolValue;
	g_bAnnounceTopConnect = g_cvarAnnounceTopConnect.BoolValue;
	g_AnnounceTopPosConnect = g_cvarAnnounceTopPosConnect.IntValue;
	g_bAnnounceTopConnectChat = g_cvarAnnounceTopConnectChat.BoolValue;
	g_bAnnounceTopConnectHint = g_cvarAnnounceTopConnectHint.BoolValue;
	g_cvarAnnounceAdmin.GetString(g_sAnnounceAdmin, sizeof(g_sAnnounceAdmin));

	/* Rank Cache */
	g_bRankCache = g_cvarRankCache.BoolValue;
}

public void OnConVarChanged(Handle convar, const char[] oldValue, const char[] newValue) {
	GetCvarValues();

	if (convar == g_cvarRankMode || convar == g_cvarRankCache || convar == g_cvarShowBotsOnRank || convar == g_cvarDaysToNotShowOnRank)
		BuildRankCache();

	if ((convar == g_cvarShowBotsOnRank || convar == g_cvarDaysToNotShowOnRank) && g_hStatsDb != INVALID_HANDLE) {
		char query[10000];
		MakeSelectQuery(query, sizeof(query));
		SQL_TQuery(g_hStatsDb, SQL_GetPlayersCallback, query);
	}
}
