#include <sourcemod>
#include <sdkhooks>
#include <sdktools>
#include <cstrike>
#include <clientprefs>
#include <bb_client_translations>

#undef REQUIRE_PLUGIN
#include <kento_rankme/rankme>
#include <zr_rank>
#include <hlstatsx_api>
#define REQUIRE_PLUGIN

#pragma newdecls required
#pragma semicolon 1

#define RANK_COUNT 18
#define RANK_NAME_COUNT 19
#define RANK_STRING_LENGTH 256

static const char g_RankPhraseKeys[RANK_NAME_COUNT][] =
{
	"Unranked",
	"Silver I",
	"Silver II",
	"Silver III",
	"Silver IV",
	"Silver Elite",
	"Silver Elite Master",
	"Gold Nova I",
	"Gold Nova II",
	"Gold Nova III",
	"Gold Nova Master",
	"Master Guardian I",
	"Master Guardian II",
	"Master Guardian Elite",
	"Distinguished Master Guardian",
	"Legendary Eagle",
	"Legendary Eagle Master",
	"Supreme First Master Class",
	"Global Elite"
};

static const char g_RankPointCvarNames[RANK_COUNT][] =
{
	"ranks_matchmaking_point_s1",
	"ranks_matchmaking_point_s2",
	"ranks_matchmaking_point_s3",
	"ranks_matchmaking_point_s4",
	"ranks_matchmaking_point_se",
	"ranks_matchmaking_point_sem",
	"ranks_matchmaking_point_g1",
	"ranks_matchmaking_point_g2",
	"ranks_matchmaking_point_g3",
	"ranks_matchmaking_point_g4",
	"ranks_matchmaking_point_mg1",
	"ranks_matchmaking_point_mg2",
	"ranks_matchmaking_point_mge",
	"ranks_matchmaking_point_dmg",
	"ranks_matchmaking_point_le",
	"ranks_matchmaking_point_lem",
	"ranks_matchmaking_point_smfc",
	"ranks_matchmaking_point_ge"
};

static const int g_RankMePointDefaultValues[RANK_COUNT] =
{
	0, 1200, 1400, 1600, 1800, 2000, 2200, 2400, 2600,
	2800, 3000, 3200, 3400, 3600, 3800, 4000, 4200, 4400
};

static const int g_LegacyRankPointDefaultValues[RANK_COUNT] =
{
	0, 1300, 1600, 1900, 2200, 2500, 2800, 3100, 3400,
	3700, 4000, 4300, 4600, 4900, 5200, 5500, 5800, 6300
};

static const char g_RankPointDescriptions[RANK_COUNT][] =
{
	"Number of Points to reach Silver I",
	"Number of Points to reach Silver II",
	"Number of Points to reach Silver III",
	"Number of Points to reach Silver IV",
	"Number of Points to reach Silver Elite",
	"Number of Points to reach Silver Elite Master",
	"Number of Points to reach Gold Nova I",
	"Number of Points to reach Gold Nova II",
	"Number of Points to reach Gold Nova III",
	"Number of Points to reach Gold Nova IV",
	"Number of Points to reach Master Guardian I",
	"Number of Points to reach Master Guardian II",
	"Number of Points to reach Master Guardian Elite",
	"Number of Points to reach Distinguished Master Guardian",
	"Number of Points to reach Legendary Eagle",
	"Number of Points to reach Legendary Eagle Master",
	"Number of Points to reach Supreme Master First Class",
	"Number of Points to reach Global Elite"
};

int rank[MAXPLAYERS + 1] = {0, ...};
int oldrank[MAXPLAYERS + 1] = {0, ...};

ConVar g_CVAR_RanksPoints[RANK_COUNT];
ConVar g_CVAR_RankPoints_Type;
ConVar g_CVAR_RankPoints_Flag;
ConVar g_CVAR_RankPoints_Prefix;

int g_RankPoints_Type;
int g_RankPoints_Flag;
char g_RankPoints_Prefix[40];
int RankPoints[RANK_COUNT];

bool g_zrank;
bool g_kentorankme;
bool g_hlstatsx;


public Plugin myinfo = 
{
	name = "[CS:GO] Matchmaking Ranks by Points",
	author = "Hallucinogenic Troll",
	description = "Prints the Matchmaking Ranks on scoreboard, based on points stats by a certain rank.",
	version = "1.6",
	url = "https://PTFun.net/"
};

public void OnPluginStart()
{
	RegConsoleCmd("sm_mm", Menu_Points);
	HookEvent("announce_phase_end", Event_AnnouncePhaseEnd);
	HookEventEx("cs_win_panel_match", cs_win_panel_match);
	HookEvent("player_disconnect", Event_Disconnect, EventHookMode_Pre);
	HookEvent("round_start", Event_RoundStart);
	
	g_CVAR_RankPoints_Type = CreateConVar("ranks_matchmaking_typeofrank", "0", "Type of Rank that you want to use for this plugin (0 for Kento Rankme, 1 for GameMe, 2 for ZR Rank, 3 for HLStatsX)", _, true, 0.0, true, 3.0);
	g_CVAR_RankPoints_Prefix = CreateConVar("ranks_matchmaking_prefix", "[{purple}段位系统{default}]", "Chat Prefix");
	g_CVAR_RankPoints_Flag = CreateConVar("ranks_matchmaking_flag", "", "Flag to restrict the ranks to certain players (leave it empty to enable for everyone)");
	CreateRankPointConVars();
	
	BB_LoadClientTranslations("ranks_matchmaking.phrases");
	AutoExecConfig(true, "ranks_matchmaking");
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	MarkNativeAsOptional("ZR_Rank_GetPoints");
	MarkNativeAsOptional("RankMe_OnPlayerLoaded");
	MarkNativeAsOptional("RankMe_GetPoints");
	return APLRes_Success;
}

void CreateRankPointConVars()
{
	char description[128];
	for (int i = 0; i < RANK_COUNT; i++)
	{
		FormatEx(description, sizeof(description), "%s (-1 uses the default for the selected rank source)", g_RankPointDescriptions[i]);
		g_CVAR_RanksPoints[i] = CreateConVar(g_RankPointCvarNames[i], "-1", description, _, true, -1.0, false);
	}
}

void LoadRankPointValues()
{
	g_RankPoints_Type = g_CVAR_RankPoints_Type.IntValue;
	for (int i = 0; i < RANK_COUNT; i++)
	{
		int points = g_CVAR_RanksPoints[i].IntValue;
		if (points < 0)
			points = g_RankPoints_Type == 0 ? g_RankMePointDefaultValues[i] : g_LegacyRankPointDefaultValues[i];

		RankPoints[i] = points;
	}
}

void LoadRankSettings()
{
	char flagBuffer[10];
	
	g_CVAR_RankPoints_Prefix.GetString(g_RankPoints_Prefix, sizeof(g_RankPoints_Prefix));
	g_CVAR_RankPoints_Flag.GetString(flagBuffer, sizeof(flagBuffer));
	
	if (StrEqual(flagBuffer, "0") || strlen(flagBuffer) < 1)
		g_RankPoints_Flag = -1;
	else
		g_RankPoints_Flag = ReadFlagString(flagBuffer);
}

int GetPlayerManagerEntity()
{
	int playerManager = FindEntityByClassname(MaxClients + 1, "cs_player_manager");
	if (playerManager == -1)
		SetFailState("Unable to find cs_player_manager entity");
	
	return playerManager;
}

int GetRankFromPoints(int points)
{
	if (g_RankPoints_Type != 0 && points < RankPoints[0])
		return 0;
	
	for (int i = 1; i < RANK_COUNT; i++)
	{
		if (points < RankPoints[i])
			return i;
	}
	
	return RANK_COUNT;
}

bool CanUseRank(int client)
{
	return g_RankPoints_Flag == -1 || CheckCommandAccess(client, "", g_RankPoints_Flag, true);
}

void WriteRanksToPlayerManager(int playerManager, bool changeState)
{
	static int rankOffset = -1;
	if (rankOffset == -1)
		rankOffset = FindSendPropInfo("CCSPlayerResource", "m_iCompetitiveRanking");

	SetEntDataArray(playerManager, rankOffset, rank, MaxClients + 1, 4, changeState);
}

void MarkRanksChanged()
{
	int playerManager = FindEntityByClassname(MaxClients + 1, "cs_player_manager");
	if (playerManager != -1)
		WriteRanksToPlayerManager(playerManager, true);
}

void RevealAllRanksToClient(int client)
{
	Handle message = StartMessageOne("ServerRankRevealAll", client, USERMSG_RELIABLE);
	if (message != null)
		EndMessage();
}

void RevealAllRanksToAll()
{
	Handle message = StartMessageAll("ServerRankRevealAll", USERMSG_RELIABLE);
	if (message != null)
		EndMessage();
}

public Action Timer_RevealAllRanks(Handle timer)
{
	RevealAllRanksToAll();
	return Plugin_Stop;
}

public void OnLibraryAdded(const char[] name)
{
	if (StrEqual(name, "zr_rank")) {
		g_zrank = true;
	} else if (StrEqual(name, "rankme")) {
		g_kentorankme = true;
	} else if (StrEqual(name, "hlstatsx_api")) {
		g_hlstatsx = true;
	}
}

public void OnLibraryRemoved(const char[] name)
{
	if (StrEqual(name, "zr_rank")) {
		g_zrank = false;
	} else if(StrEqual(name, "rankme")) {
		g_kentorankme = false;
	} else if (StrEqual(name, "hlstatsx_api")) {
		g_hlstatsx = false;
	}		
}

public void OnMapStart()
{
	LoadRankPointValues();
	LoadRankSettings();
	SDKHook(GetPlayerManagerEntity(), SDKHook_ThinkPost, Hook_OnThinkPost);
}

public void OnConfigsExecuted()
{
	LoadRankPointValues();
}

public Action RankMe_OnPlayerLoaded(int client)
{
	if (g_kentorankme && g_RankPoints_Type == 0)
	{
		int points = RankMe_GetPoints(client);
		CheckRanks(client, points);
	}
	
	return Plugin_Continue;
}

public void OnClientPostAdminCheck(int client)
{
	if (IsValidClient(client)) {

		if (g_zrank && g_RankPoints_Type == 2) {
			int points = ZR_Rank_GetPoints(client);
			CheckRanks(client, points);

		} else if (g_hlstatsx && g_RankPoints_Type == 3) {

			HLStatsX_Api_GetStats("playerinfo", client, _HLStatsX_API_Response, 0);
		}
	}
}

public void _HLStatsX_API_Response(int command, int payload, int client, DataPack &datapack)
{
	if (!IsValidClient(client) || command != HLX_CALLBACK_TYPE_PLAYER_INFO) {
		return;
	}

	DataPack pack = view_as<DataPack>(CloneHandle(datapack));
	int points;
	
	points = pack.ReadCell();
	points = pack.ReadCell();

	delete datapack;
	delete pack;

	CheckRanks(client, points);
}

public Action Event_Disconnect(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));

	if (client)
	{
		rank[client] = 0;
		MarkRanksChanged();
	}

	return Plugin_Continue;
}

public Action Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	int playerManager = FindEntityByClassname(MaxClients + 1, "cs_player_manager");
	if (playerManager != -1)
		WriteRanksToPlayerManager(playerManager, true);

	CreateTimer(0.2, Timer_RevealAllRanks);

	return Plugin_Continue;
}

public void CheckPoints(int client)
{
	switch (g_RankPoints_Type)
	{
		case 0:
		{
			if (g_kentorankme)
			{
				CheckRanks(client, RankMe_GetPoints(client));
			}
		}
		case 2:
		{
			if (g_zrank)
			{
				CheckRanks(client, ZR_Rank_GetPoints(client));
			}
		}
		case 3:
		{
			if (g_hlstatsx)
			{
				HLStatsX_Api_GetStats("playerinfo", client, _HLStatsX_API_Response, 0);
			}
		}
	}
}

public void CheckRanks(int client, int points)
{
	if (!CanUseRank(client))
	{
		if (rank[client] != 0)
		{
			rank[client] = 0;
			MarkRanksChanged();
		}
		return;
	}

	int previousRank = rank[client];
	rank[client] = GetRankFromPoints(points);
	if (rank[client] != previousRank)
		MarkRanksChanged();

	if (rank[client] > oldrank[client] && rank[client] > 0)
		RankUpdate(client, oldrank[client], rank[client]);

	oldrank[client] = rank[client];
}

public void RankUpdate(int client, int old_rank, int new_rank)
{
	Protobuf pb = view_as<Protobuf>(StartMessageAll("ServerRankUpdate", USERMSG_RELIABLE));

	// Add a rank_update entry to the ServerRankUpdate message.
	Protobuf rank_update = pb.AddMessage("rank_update");
	
	int stats_return[35];
	
	RankMe_GetStats(client, stats_return);
	
	rank_update.SetInt("account_id", GetSteamAccountID(client)); // Steam account ID
	rank_update.SetInt("rank_old", old_rank); // Previous rank
	rank_update.SetInt("rank_new", new_rank); // New rank
	rank_update.SetInt("num_wins", stats_return[23]); // RankMe value passed as num_wins
	
	EndMessage();
}

public void Hook_OnThinkPost(int iEnt)
{
	WriteRanksToPlayerManager(iEnt, false);
}

public Action Menu_Points(int client, int args)
{

	Menu menu = new Menu(Panel_Handler);
	char buffer[RANK_STRING_LENGTH];
	char indexText[4];
	char rankName[RANK_STRING_LENGTH];
	
	BB_FormatClient(client, buffer, sizeof(buffer), "%T", "Rank Menu Title", client);
	menu.SetTitle("%s", buffer);
	int firstRank = g_RankPoints_Type == 0 ? 1 : 0;
	int firstUpperBound = RankPoints[firstRank] - (firstRank == 0 ? 1 : 0);
	IntToString(firstRank, indexText, sizeof(indexText));
	BB_FormatClient(client, rankName, sizeof(rankName), "%T", g_RankPhraseKeys[firstRank], client);
	BB_FormatClient(client, buffer, sizeof(buffer), "%T", "Less Than X Points", client, rankName, firstUpperBound);
	menu.AddItem(indexText, buffer);

	for (int i = firstRank + 1; i < RANK_COUNT; i++)
	{
		IntToString(i, indexText, sizeof(indexText));
		BB_FormatClient(client, rankName, sizeof(rankName), "%T", g_RankPhraseKeys[i], client);
		BB_FormatClient(client, buffer, sizeof(buffer), "%T", "Between X and Y", client, rankName, RankPoints[i - 1], RankPoints[i] - 1);
		menu.AddItem(indexText, buffer);
	}
	
	BB_FormatClient(client, rankName, sizeof(rankName), "%T", g_RankPhraseKeys[RANK_COUNT], client);
	BB_FormatClient(client, buffer, sizeof(buffer), "%T", "More Than X Points", client, rankName, RankPoints[RANK_COUNT - 1] - 1);
	menu.AddItem("18", buffer);
	menu.ExitButton = true;
	menu.Display(client, 20);
	return Plugin_Handled;

}

public int Panel_Handler(Menu menu, MenuAction action, int client, int choice)
{
	if (action == MenuAction_End)
		delete menu;
	
	return 0;
}

public void cs_win_panel_match(Handle event, const char[] eventname, bool dontBroadcast)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsValidClient(i))
		{
			CheckPoints(i);
		}
	}
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	if (buttons & IN_SCORE && !(GetEntProp(client, Prop_Data, "m_nOldButtons") & IN_SCORE))
		RevealAllRanksToClient(client);
	
	return Plugin_Continue;
}

public Action Event_AnnouncePhaseEnd(Handle event, const char[] name, bool dontBroadcast)
{
	RevealAllRanksToAll();
	return Plugin_Continue;
}

stock bool IsValidClient(int client)
{
	return client >= 1 && client <= MaxClients && IsClientInGame(client);
}
