/**
 * Bot Mimic - Record your movments and have bots playing it back.
 * by Peace-Maker
 * visit http://wcfan.de
 * 
 * Changelog:
 * 2.0   - 22.07.2013: Released rewrite
 * 2.0.1 - 01.08.2013: Actually made DHooks an optional dependency.
 * 2.1   - 02.10.2014: Added bookmarks and pausing/resuming while recording. Fixed crashes and problems with CS:GO.
 */

#pragma semicolon 1
#include <sourcemod>
#include <sdktools>
#include <cstrike>
#include <sdkhooks>
#include <smlib>
#include <botmimic>
#include <eItems>

#undef REQUIRE_EXTENSIONS
#include <dhooks>

#pragma newdecls required

native int BB_FilterBotReactionButtons(int client, int buttons);

#define PLUGIN_VERSION "2.1"

#define BM_MAGIC 0xdeadbeef

// New in 0x02: bookmarkCount and bookmarks list
#define BINARY_FORMAT_VERSION 0x02

enum
{
	BM_DEFIDX_GLOCK = 4,
	BM_DEFIDX_FAMAS = 10,
	BM_DEFIDX_M4A1S = 60,
	BM_DEFIDX_USPS = 61
};

#define DEFAULT_RECORD_FOLDER "data/botmimic/"

// Flags set in FramInfo.additionalFields to inform, that there's more info afterwards.
#define ADDITIONAL_FIELD_TELEPORTED_ORIGIN (1<<0)
#define ADDITIONAL_FIELD_TELEPORTED_ANGLES (1<<1)
#define ADDITIONAL_FIELD_TELEPORTED_VELOCITY (1<<2)

enum struct FrameInfo {
    int playerButtons;
    int playerImpulse;
    float actualVelocity[3];
    float predictedVelocity[3];
    float predictedAngles[2]; // Ignore roll
	float origin[3];
    CSWeaponID newWeapon;
    int playerSubtype;
    int playerSeed;
    int additionalFields; // see ADDITIONAL_FIELD_* defines
}

enum struct AdditionalTeleport {
	float atOrigin[3];
	float atAngles[3];
	float atVelocity[3];
	int atFlags;
}


enum struct FileHeader {
	int FH_binaryFormatVersion;
	int FH_recordEndTime;
	char FH_recordName[MAX_RECORD_NAME_LENGTH];
	int FH_tickCount;
	int FH_bookmarkCount;
	float FH_initialPosition[3];
	float FH_initialAngles[3];
	ArrayList FH_bookmarks;
	ArrayList FH_frames;
    bool FH_releaseWhenIdle;
    int FH_generation;
}

enum struct Bookmarks {
	int BKM_frame;
	int BKM_additionalTeleportTick;
	char BKM_name[MAX_BOOKMARK_NAME_LENGTH];
}

// Used to fire the OnPlayerMimicBookmark effciently during playback
enum struct BookmarkWhileMimicing {
	int BWM_frame; // The frame this bookmark was saved in
	int BWM_index; // The index into the FH_bookmarks array in the fileheader for the corresponding bookmark (to get the name)
}

// Initial position and angles cached for playback.
float g_fInitialPosition[MAXPLAYERS+1][3];
float g_fInitialAngles[MAXPLAYERS+1][3];

int g_iCurrentAdditionalTeleportIndex[MAXPLAYERS+1];

#define BM_TELEPORT_FIELDS 7
#define BM_PREP_WORK_BUDGET 256

enum struct BMStartState
{
    CSWeaponID weapon;
    int teleportIndex;
    int bookmarkIndex;
    int bookmarkFrame;
    float position[3];
    float angles[3];
}

enum struct BMPreparation
{
    int id;
    char path[PLATFORM_MAX_PATH];
    int generation;
    int startFrame;
    int status;
    BMError failure;
    bool prefixReady;
    int prefixFrame;
    int bookmarkCursor;
    BMStartState start;
}

ArrayList g_BMPreparations;
int g_BMNextRecordGeneration;
int g_BMNextPreparation;
int g_BMPreparationTick = -1;
File g_BMReadFile;
char g_BMReadPath[PLATFORM_MAX_PATH];
FileHeader g_BMReadHeader;
ArrayList g_BMReadTeleports;
int g_BMReadBookmark;
int g_BMReadFrame;
int g_BMReadNextStart;
int g_BMReadTeleportCount;
CSWeaponID g_BMReadWeapon;

StringMap g_hLoadedRecords;
StringMap g_hLoadedRecordsAdditionalTeleport;
StringMap g_hLoadedRecordsCategory;
ArrayList g_hSortedRecordList;
ArrayList g_hSortedCategoryList;

ArrayList g_hBotMimicsRecord[MAXPLAYERS+1] = {null,...};
int g_iBotMimicTick[MAXPLAYERS+1] = {0,...};
int g_iBotMimicRecordTickCount[MAXPLAYERS+1] = {0,...};
int g_iBotActiveWeapon[MAXPLAYERS+1] = {-1,...};
bool g_bBotSwitchedWeapon[MAXPLAYERS+1];
BMPlaybackMode g_PlaybackMode[MAXPLAYERS+1];
int g_PlaybackSerial[MAXPLAYERS+1];
int g_PlaybackInstance[MAXPLAYERS+1];
bool g_FirstFramePending[MAXPLAYERS+1];
bool g_AlignStartPending[MAXPLAYERS+1];
bool g_PluginEnding;
bool g_RejectingStart[MAXPLAYERS+1];
bool g_StopContextActive[MAXPLAYERS+1];
bool g_StopReachedEnd[MAXPLAYERS+1];
int g_StopClientSerial[MAXPLAYERS+1];
int g_StopInstance[MAXPLAYERS+1];
char g_StopPath[MAXPLAYERS+1][PLATFORM_MAX_PATH];
CSWeaponID g_InitialRecordedWeapon[MAXPLAYERS+1];
CSWeaponID g_RecordedWeapon[MAXPLAYERS+1];
int g_RecordedGrenadeRef[MAXPLAYERS+1];
bool g_RecordedGrenadeStarted[MAXPLAYERS+1];
bool g_RecordedGrenadeCommitted[MAXPLAYERS+1];
int g_RecordedGrenadeInheritedButtons[MAXPLAYERS+1];
bool g_RecordedGrenadeInputWindow[MAXPLAYERS+1];
bool g_WeaponSelectionPending[MAXPLAYERS+1];
bool g_bValidTeleportCall[MAXPLAYERS+1];
BookmarkWhileMimicing g_iBotMimicNextBookmarkTick[MAXPLAYERS+1];

GlobalForward g_hfwdOnPlayerStartsMimicing;
GlobalForward g_hfwdOnPlayerStopsMimicing;
GlobalForward g_hfwdOnPlayerMimicLoops;
GlobalForward g_hfwdOnPlayerMimicBookmark;
GlobalForward g_hfwdOnPlayerMimicFrame;

// DHooks/SDK
Handle g_hTeleport;
Handle g_hSetOrigin;
Handle g_hSetVelocity;
Handle g_hSwitchWeaponCall;


public Plugin myinfo = 
{
	name = "Bot Mimic",
	author = "Jannik \"Peace-Maker\" Hartung",
	description = "Bots mimic your movements!",
	version = PLUGIN_VERSION,
	url = "http://www.wcfan.de/"
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	MarkNativeAsOptional("BB_FilterBotReactionButtons");
	RegPluginLibrary("botmimic");
	CreateNative("BotMimic_IsPlayerMimicing", IsPlayerMimicing);
	CreateNative("BotMimic_GetRecordPlayerMimics", GetRecordPlayerMimics);
	CreateNative("BotMimic_PlayRecordFromFile", PlayRecordFromFile);
	CreateNative("BotMimic_PlayRecordFromFileEx", PlayRecordFromFileEx);
	CreateNative("BotMimic_PlayRecordByName", PlayRecordByName);
	CreateNative("BotMimic_ResetPlayback", ResetPlayback);
	CreateNative("BotMimic_GoToBookmark", GoToBookmark);
	CreateNative("BotMimic_StopPlayerMimic", StopPlayerMimic);
	CreateNative("BotMimic_GetFileHeaders", GetFileHeaders);
	CreateNative("BotMimic_GetLoadedRecordCategoryList", GetLoadedRecordCategoryList);
	CreateNative("BotMimic_GetLoadedRecordList", GetLoadedRecordList);
	CreateNative("BotMimic_GetFileCategory", GetFileCategory);
	CreateNative("BotMimic_GetRecordBookmarks", GetRecordBookmarks);
	
	g_hfwdOnPlayerStartsMimicing = new GlobalForward("BotMimic_OnPlayerStartsMimicing", ET_Hook, Param_Cell, Param_String, Param_String, Param_String);
	g_hfwdOnPlayerStopsMimicing = new GlobalForward("BotMimic_OnPlayerStopsMimicing", ET_Ignore, Param_Cell, Param_String, Param_String, Param_String);
	g_hfwdOnPlayerMimicLoops = new GlobalForward("BotMimic_OnPlayerMimicLoops", ET_Ignore, Param_Cell);
	g_hfwdOnPlayerMimicBookmark = new GlobalForward("BotMimic_OnPlayerMimicBookmark", ET_Ignore, Param_Cell, Param_String);
	g_hfwdOnPlayerMimicFrame = new GlobalForward("BotMimic_OnPlayerMimicFrame", ET_Hook, Param_Cell, Param_Cell, Param_Array, Param_Array);
	
	return APLRes_Success;
}

public void OnPluginStart()
{
	ConVar hVersion = CreateConVar("sm_botmimic_version", PLUGIN_VERSION, "Bot Mimic version", FCVAR_NOTIFY|FCVAR_DONTRECORD);
	if(hVersion != null)
	{
		hVersion.SetString(PLUGIN_VERSION);
		hVersion.AddChangeHook(ConVar_VersionChanged);
	}
	
	// Maps path to .rec -> record enum
	g_hLoadedRecords = new StringMap();
	g_BMPreparations = new ArrayList(sizeof(BMPreparation));
	g_hLoadedRecordsAdditionalTeleport = new StringMap();
	
	// Maps path to .rec -> record category
	g_hLoadedRecordsCategory = new StringMap();
	
	// Save all paths to .rec files in the trie sorted by time
	g_hSortedRecordList = new ArrayList(ByteCountToCells(PLATFORM_MAX_PATH));
	g_hSortedCategoryList = new ArrayList(ByteCountToCells(64));
	
	HookEvent("player_spawn", Event_OnPlayerSpawn);
	HookEvent("player_death", Event_OnPlayerDeath);
	
	if(LibraryExists("dhooks"))
	{
		OnLibraryAdded("dhooks");
	}
	
	GameData hGameConfig = new GameData("botmimic.games");
	if (hGameConfig == null)
		SetFailState("Failed to find botstuff.games game config.");
	
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(hGameConfig, SDKConf_Signature, "CBaseEntity::SetLocalOrigin");
	PrepSDKCall_AddParameter(SDKType_Vector, SDKPass_Pointer);
	if ((g_hSetOrigin = EndPrepSDKCall()) == null)SetFailState("Failed to create SDKCall for CBaseEntity::SetLocalOrigin signature!");
	
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(hGameConfig, SDKConf_Signature, "CBaseEntity::SetAbsVelocity");
	PrepSDKCall_AddParameter(SDKType_Vector, SDKPass_Pointer);
	if ((g_hSetVelocity = EndPrepSDKCall()) == null)SetFailState("Failed to create SDKCall for CBaseEntity::SetAbsVelocity signature!");
	
	StartPrepSDKCall(SDKCall_Player);
	PrepSDKCall_SetFromConf(hGameConfig, SDKConf_Virtual, "Weapon_Switch");
	PrepSDKCall_AddParameter(SDKType_CBaseEntity, SDKPass_Pointer, VDECODE_FLAG_ALLOWNULL);
	PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain);
	if ((g_hSwitchWeaponCall = EndPrepSDKCall()) == null)SetFailState("Failed to create SDKCall for Weapon_Switch offset!");
	
	delete hGameConfig;
}

public void ConVar_VersionChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	convar.SetString(PLUGIN_VERSION);
}

/**
 * Public forwards
 */
public void OnLibraryAdded(const char[] name)
{
	if(StrEqual(name, "dhooks") && g_hTeleport == null)
	{
		// Optionally setup a hook on CBaseEntity::Teleport to keep track of sudden place changes
		GameData hGameData = new GameData("botmimic.games");
		if(hGameData == null)
			return;
		int iOffset = hGameData.GetOffset("Teleport");
		delete hGameData;
		if(iOffset == -1)
			return;
		
		g_hTeleport = DHookCreate(iOffset, HookType_Entity, ReturnType_Void, ThisPointer_CBaseEntity, DHooks_OnTeleport);
		if(g_hTeleport == null)
			return;
		DHookAddParam(g_hTeleport, HookParamType_VectorPtr);
		DHookAddParam(g_hTeleport, HookParamType_ObjectPtr);
		DHookAddParam(g_hTeleport, HookParamType_VectorPtr);
		if(GetEngineVersion() == Engine_CSGO)
			DHookAddParam(g_hTeleport, HookParamType_Bool);
		
		for(int i=1;i<=MaxClients;i++)
		{
			if(IsClientInGame(i))
				OnClientPutInServer(i);
		}
	}
}

public void OnLibraryRemoved(const char[] name)
{
	if(StrEqual(name, "dhooks"))
	{
		g_hTeleport = null;
	}
}

public void OnMapStart()
{
	// Create our record directory
	char sPath[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, sPath, sizeof(sPath), DEFAULT_RECORD_FOLDER);
	if(!DirExists(sPath))
		CreateDirectory(sPath, 511);
	
	// Check for categories
	DirectoryListing hDir = OpenDirectory(sPath);
	if(hDir == null)
		return;
	
	char sFile[64];
	FileType fileType;
	while(hDir.GetNext(sFile, sizeof(sFile), fileType))
	{
		switch(fileType)
		{
			// Check all directories for records on this map
			case FileType_Directory:
			{
				// INFINITE RECURSION ANYONE?
				if(StrEqual(sFile, ".") || StrEqual(sFile, ".."))
					continue;
				
				BuildPath(Path_SM, sPath, sizeof(sPath), "%s%s", DEFAULT_RECORD_FOLDER, sFile);
				ParseRecordsInDirectory(sPath, sFile, false);
			}
		}
		
	}
	delete hDir;
}

public void OnPluginEnd()
{
    g_PluginEnding = true;
    BM_DiscardRecordReader();
    delete g_BMPreparations;
    for (int client = 1; client <= MaxClients; client++)
        if (g_hBotMimicsRecord[client] != null)
            StopMimicPlayback(client);
}

public void OnClientPutInServer(int client)
{
    BM_ClearRecordedWeapon(client);
	if(g_hTeleport != null)
		DHookEntity(g_hTeleport, false, client);
}

public void OnClientDisconnect(int client)
{
    BM_ClearRecordedWeapon(client);
    g_AlignStartPending[client] = false;
    if (g_hBotMimicsRecord[client] != null)
        StopMimicPlayback(client);
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon, int &subtype, int &cmdnum, int &tickcount, int &seed, int mouse[2])
{
	// Bot is mimicing something
	if(g_hBotMimicsRecord[client] == null)
		return Plugin_Continue;

	// Is this a valid living bot?
	if(!IsPlayerAlive(client) || GetClientTeam(client) < CS_TEAM_T)
		return Plugin_Continue;
	
	if (GameRules_GetProp("m_bMatchWaitingForResume") != 0
        || GameRules_GetProp("m_bTerroristTimeOutActive") != 0
        || GameRules_GetProp("m_bCTTimeOutActive") != 0)
    {
        buttons = 0;
        impulse = 0;
        weapon = 0;
        vel[0] = vel[1] = vel[2] = 0.0;
        return Plugin_Changed;
    }
	if(g_iBotMimicTick[client] >= g_iBotMimicRecordTickCount[client])
	{
		StopMimicPlayback(client, true);
		return Plugin_Continue;
	}
	
	FrameInfo iFrame;
	g_hBotMimicsRecord[client].GetArray(g_iBotMimicTick[client], iFrame, sizeof(FrameInfo));

	bool liveInput = g_PlaybackMode[client] == BMPlayback_LiveInput;
    int playbackSerial = g_PlaybackSerial[client];
    if (liveInput)
    {
        Action result;
        Call_StartForward(g_hfwdOnPlayerMimicFrame);
        Call_PushCell(client);
        Call_PushCell(g_iBotMimicTick[client]);
        Call_PushArray(iFrame.origin, 3);
        Call_PushArray(iFrame.predictedVelocity, 3);
        Call_Finish(result);
        if (g_PlaybackSerial[client] != playbackSerial || g_hBotMimicsRecord[client] == null)
            return Plugin_Continue;
        if (result >= Plugin_Handled)
        {
            StopMimicPlayback(client);
            return Plugin_Continue;
        }
        if (result == Plugin_Changed)
            return Plugin_Continue;
        if (g_AlignStartPending[client])
        {
            g_AlignStartPending[client] = false;
            g_bValidTeleportCall[client] = true;
            TeleportEntity(client, g_fInitialPosition[client], g_fInitialAngles[client], iFrame.actualVelocity);
        }
    }
    bool firstFrame = g_FirstFramePending[client];
    bool preserveReadyWeapon = !liveInput && firstFrame && g_AlignStartPending[client];
    if ((firstFrame || g_WeaponSelectionPending[client]) && iFrame.newWeapon == CSWeapon_NONE)
        iFrame.newWeapon = g_InitialRecordedWeapon[client];
    if (preserveReadyWeapon && iFrame.newWeapon == CSWeapon_KNIFE)
    {
        int activeWeapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
        if (IsValidEntity(activeWeapon) && HasEntProp(activeWeapon, Prop_Send, "m_bPinPulled")
            && !GetEntProp(activeWeapon, Prop_Send, "m_bPinPulled")
            && GetEntPropFloat(activeWeapon, Prop_Send, "m_fThrowTime") <= 0.0
            && GetEntPropFloat(client, Prop_Send, "m_flNextAttack") <= GetGameTime()
            && GetEntPropFloat(activeWeapon, Prop_Send, "m_flNextPrimaryAttack") <= GetGameTime())
        {
            iFrame.newWeapon = CSWeapon_NONE;
            g_RecordedWeapon[client] = BM_WeaponType(activeWeapon);
        }
    }

    if (!liveInput && iFrame.newWeapon == CSWeapon_MOLOTOV
        && !BotMimic_ClientHasWeapon(client, "weapon_molotov")
        && BotMimic_ClientHasWeapon(client, "weapon_incgrenade"))
        iFrame.newWeapon = CSWeapon_INCGRENADE;
    else if (!liveInput && iFrame.newWeapon == CSWeapon_INCGRENADE
        && !BotMimic_ClientHasWeapon(client, "weapon_incgrenade")
        && BotMimic_ClientHasWeapon(client, "weapon_molotov"))
        iFrame.newWeapon = CSWeapon_MOLOTOV;

    g_WeaponSelectionPending[client] = false;
    buttons = iFrame.playerButtons;
    if (!liveInput)
        BlockBotDisruptiveAltFire(client, buttons);
	impulse = iFrame.playerImpulse;
	Array_Copy(iFrame.predictedVelocity, vel, 3);
	
	Array_Copy(iFrame.predictedAngles, angles, 2);
    if (liveInput)
    {
        g_bValidTeleportCall[client] = true;
        TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
    }
	subtype = iFrame.playerSubtype;
	seed = iFrame.playerSeed;
	weapon = 0;
	
	float fActualVelocity[3];
	Array_Copy(iFrame.actualVelocity, fActualVelocity, 3);
	
	// We're supposed to teleport stuff?
	if(iFrame.additionalFields & (ADDITIONAL_FIELD_TELEPORTED_ORIGIN|ADDITIONAL_FIELD_TELEPORTED_ANGLES|ADDITIONAL_FIELD_TELEPORTED_VELOCITY))
	{
		AdditionalTeleport iAT;
		ArrayList hAdditionalTeleport;
		char sPath[PLATFORM_MAX_PATH];
		GetFileFromFrameHandle(g_hBotMimicsRecord[client], sPath, sizeof(sPath));
		g_hLoadedRecordsAdditionalTeleport.GetValue(sPath, hAdditionalTeleport);
		hAdditionalTeleport.GetArray(g_iCurrentAdditionalTeleportIndex[client], iAT, sizeof(AdditionalTeleport));
		
		float fOrigin[3], fAngles[3], fVelocity[3];
		Array_Copy(iAT.atOrigin, fOrigin, 3);
		Array_Copy(iAT.atAngles, fAngles, 3);
		Array_Copy(iAT.atVelocity, fVelocity, 3);
		
		// The next call to Teleport is ok.
		g_bValidTeleportCall[client] = true;
		
		// THATS STUPID!
		// Only pass the arguments, if they were set..
		if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_ORIGIN)
		{
			if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_ANGLES)
			{
				if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_VELOCITY)
				{
					SDKCall(g_hSetOrigin, client, fOrigin);
					TeleportEntity(client, NULL_VECTOR, fAngles, NULL_VECTOR);
					SDKCall(g_hSetVelocity, client, fVelocity);
				}
				else
				{
					SDKCall(g_hSetOrigin, client, fOrigin);
					TeleportEntity(client, NULL_VECTOR, fAngles, NULL_VECTOR);
				}
			}
			else
			{
				if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_VELOCITY)
				{
					SDKCall(g_hSetOrigin, client, fOrigin);
					SDKCall(g_hSetVelocity, client, fVelocity);
				}
				else
					SDKCall(g_hSetOrigin, client, fOrigin);
			}
		}
		else
		{
			if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_ANGLES)
			{
				if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_VELOCITY)
				{
					TeleportEntity(client, NULL_VECTOR, fAngles, NULL_VECTOR);
					SDKCall(g_hSetVelocity, client, fVelocity);
				}
				else
					TeleportEntity(client, NULL_VECTOR, fAngles, NULL_VECTOR);
			}
			else
			{
				if(iAT.atFlags & ADDITIONAL_FIELD_TELEPORTED_VELOCITY)
					SDKCall(g_hSetVelocity, client, fVelocity);
			}
		}
		
		g_iCurrentAdditionalTeleportIndex[client]++;
	}
	
	// This is the first tick. Teleport him to the initial position
	if (liveInput)
    {
        if (g_FirstFramePending[client])
        {
            g_FirstFramePending[client] = false;
            Call_StartForward(g_hfwdOnPlayerMimicLoops);
            Call_PushCell(client);
            Call_Finish();
        }
    }
    else if(firstFrame || g_iBotMimicTick[client] == 0)
    {
		g_bValidTeleportCall[client] = true;
		TeleportEntity(client, g_fInitialPosition[client], g_fInitialAngles[client], fActualVelocity);
		if (g_iBotMimicTick[client] == 0 && !preserveReadyWeapon)
            SDKCall(g_hSwitchWeaponCall, client, GetPlayerWeaponSlot(client, CS_SLOT_KNIFE), 0);
        g_FirstFramePending[client] = false;
        g_AlignStartPending[client] = false;
		Call_StartForward(g_hfwdOnPlayerMimicLoops);
		Call_PushCell(client);
		Call_Finish();
	}
	else
	{
		g_bValidTeleportCall[client] = true;
		
		SDKCall(g_hSetOrigin, client, iFrame.origin);
		SDKCall(g_hSetVelocity, client, fActualVelocity);
		TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
	}
	
	if (g_PlaybackSerial[client] != playbackSerial || g_hBotMimicsRecord[client] == null)
        return Plugin_Changed;

    if (iFrame.newWeapon != CSWeapon_NONE)
    {
        g_RecordedWeapon[client] = iFrame.newWeapon;
        g_RecordedGrenadeRef[client] = INVALID_ENT_REFERENCE;
        g_RecordedGrenadeStarted[client] = false;
        g_RecordedGrenadeCommitted[client] = false;
        BM_InitRecordedGrenadeInput(client, iFrame.playerButtons);
    }
    if (BM_IsGrenade(g_RecordedWeapon[client]))
    {
        g_bBotSwitchedWeapon[client] = false;
        // The old active firearm's mode filter must not swallow recorded grenade ATTACK2.
        buttons = iFrame.playerButtons;
        bool prepared = BM_PrepareRecordedGrenade(client, g_RecordedWeapon[client], iFrame.playerButtons);
        if (g_PlaybackSerial[client] != playbackSerial || g_hBotMimicsRecord[client] == null)
            return Plugin_Changed;
        if (!g_RecordedGrenadeStarted[client] && !g_RecordedGrenadeInputWindow[client])
            buttons &= ~(IN_ATTACK | IN_ATTACK2);
        if (!prepared)
        {
            buttons = 0;
            impulse = 0;
            vel[0] = vel[1] = vel[2] = 0.0;
            StopMimicPlayback(client);
            return Plugin_Changed;
        }
    }
    else if(iFrame.newWeapon != CSWeapon_NONE)
    {
		char sAlias[64];
		CS_WeaponIDToAlias(iFrame.newWeapon, sAlias, sizeof(sAlias));
		
		Format(sAlias, sizeof(sAlias), "weapon_%s", sAlias);
		
		if(BotMimic_ClientHasWeapon(client, sAlias))
		{
			weapon = BotMimic_GetClientWeapon(client, sAlias);
			g_iBotActiveWeapon[client] = weapon;
			g_bBotSwitchedWeapon[client] = true;
			SDKCall(g_hSwitchWeaponCall, client, weapon, 0);
		}
		else
		{
			weapon = GetPlayerWeaponSlot(client, BotMimic_GetWeaponSlotByClassName(sAlias));
            if (liveInput && !IsValidEntity(weapon))
            {
                StopMimicPlayback(client);
                return Plugin_Changed;
            }
            g_iBotActiveWeapon[client] = weapon;
			g_bBotSwitchedWeapon[client] = true;
			SDKCall(g_hSwitchWeaponCall, client, weapon, 0);
		}
	}
	// Switch the weapon on the next frame after it was selected.
	else if (g_bBotSwitchedWeapon[client])
	{
		g_bBotSwitchedWeapon[client] = false;
		if (!liveInput || (IsValidEntity(g_iBotActiveWeapon[client])
            && GetEntPropEnt(g_iBotActiveWeapon[client], Prop_Send, "m_hOwnerEntity") == client))
            SDKCall(g_hSwitchWeaponCall, client, g_iBotActiveWeapon[client], 0);
    }
    if (g_PlaybackSerial[client] != playbackSerial || g_hBotMimicsRecord[client] == null)
        return Plugin_Changed;
    if (liveInput)
        BlockBotDisruptiveAltFire(client, buttons);

    // See if there's a bookmark on this tick
	if(g_iBotMimicTick[client] == g_iBotMimicNextBookmarkTick[client].BWM_frame)
	{
		// Get the file header of the current playing record.
		char sPath[PLATFORM_MAX_PATH];
		GetFileFromFrameHandle(g_hBotMimicsRecord[client], sPath, sizeof(sPath));
		FileHeader iFileHeader;
		g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader));

		Bookmarks iBookmark;
		iFileHeader.FH_bookmarks.GetArray(g_iBotMimicNextBookmarkTick[client].BWM_index, iBookmark, sizeof(Bookmarks));
		
		// Cache the next tick in which we should fire the forward.
		UpdateNextBookmarkTick(client);
		
		// Call the forward
		Call_StartForward(g_hfwdOnPlayerMimicBookmark);
		Call_PushCell(client);
		Call_PushString(iBookmark.BKM_name);
		Call_Finish();
	}
	

    if (g_PlaybackSerial[client] != playbackSerial || g_hBotMimicsRecord[client] == null)
        return Plugin_Changed;
	g_iBotMimicTick[client]++;
	
	if (GetFeatureStatus(FeatureType_Native, "BB_FilterBotReactionButtons") == FeatureStatus_Available)
		buttons = BB_FilterBotReactionButtons(client, buttons);

	return Plugin_Changed;
}

/**
 * Event Callbacks
 */
public void Event_OnPlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if(!IsValidClient(client))
		return;
	
	// Restart moving on spawn!
	if(g_hBotMimicsRecord[client] != null)
		BotMimic_StopPlayerMimic(client);
}

public void Event_OnPlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if(!IsValidClient(client))
		return;
	
	if(g_hBotMimicsRecord[client] != null)
		BotMimic_StopPlayerMimic(client);
}


/**
 * SDKHooks Callbacks
 */
// Don't allow mimicing players any other weapon than the one recorded!!
public Action Hook_WeaponCanSwitchTo(int client, int weapon)
{
	if(g_hBotMimicsRecord[client] == null)
		return Plugin_Continue;
	
	if(g_iBotActiveWeapon[client] != weapon)
		return Plugin_Stop;

	return Plugin_Continue;
}

/**
 * DHooks Callbacks
 */
public MRESReturn DHooks_OnTeleport(int client, Handle hParams)
{
	// This one is currently mimicing something.
	if(g_hBotMimicsRecord[client] != null)
	{
		// We didn't allow that teleporting. STOP THAT.
		if(!g_bValidTeleportCall[client])
			return MRES_Supercede;
		g_bValidTeleportCall[client] = false;
		return MRES_Ignored;
	}
	
	return MRES_Ignored;
}

/**
 * Natives
 */
public int IsPlayerMimicing(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Bad player index %d", client);
		return false;
	}
	
	return g_hBotMimicsRecord[client] != null;
}

public int GetRecordPlayerMimics(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Bad player index %d", client);
		return -1;
	}
	
	if(!BotMimic_IsPlayerMimicing(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Player is not mimicing.");
		return -1;
	}
	
	int iLen = GetNativeCell(3);
	char[] sPath = new char[iLen];
	GetFileFromFrameHandle(g_hBotMimicsRecord[client], sPath, iLen);
	SetNativeString(2, sPath, iLen);
	
	return 1;
}

public int GoToBookmark(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Bad player index %d", client);
		return -1;
	}
	
	if(!BotMimic_IsPlayerMimicing(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Player is not mimicing.");
		return -1;
	}
	
	char sBookmarkName[MAX_BOOKMARK_NAME_LENGTH];
	GetNativeString(2, sBookmarkName, sizeof(sBookmarkName));
	
	// Get the file header
	char sPath[PLATFORM_MAX_PATH];
	GetFileFromFrameHandle(g_hBotMimicsRecord[client], sPath, sizeof(sPath));
	
	FileHeader iFileHeader;
	g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader));
	
	// Get the bookmark with this name
	Bookmarks iBookmark;
	int	iBookmarkIndex;
	bool bBookmarkFound;
	for(;iBookmarkIndex<iFileHeader.FH_bookmarkCount;iBookmarkIndex++)
	{
		iFileHeader.FH_bookmarks.GetArray(iBookmarkIndex, iBookmark, sizeof(Bookmarks));
		if(StrEqual(iBookmark.BKM_name, sBookmarkName, false))
		{
			bBookmarkFound = true;
			break;
		}
	}
	
	if(!bBookmarkFound)
	{
		ThrowNativeError(SP_ERROR_NATIVE, "There is no bookmark named \"%s\" in this record.", sBookmarkName);
		return -1;
	}
	
	g_PlaybackSerial[client]++;
    g_AlignStartPending[client] = false;
    g_FirstFramePending[client] = false;
    BM_ClearRecordedWeapon(client);
    g_InitialRecordedWeapon[client] = CSWeapon_NONE;
    FrameInfo precedingFrame;
    for (int tick = 0; tick < iBookmark.BKM_frame; tick++)
    {
        g_hBotMimicsRecord[client].GetArray(tick, precedingFrame, sizeof(FrameInfo));
        if (precedingFrame.newWeapon != CSWeapon_NONE)
            g_InitialRecordedWeapon[client] = precedingFrame.newWeapon;
    }
    g_WeaponSelectionPending[client] = true;
    g_bBotSwitchedWeapon[client] = false;
    g_iBotMimicTick[client] = iBookmark.BKM_frame;
	g_iCurrentAdditionalTeleportIndex[client] = iBookmark.BKM_additionalTeleportTick;
	
	// Remember that we're now at this bookmark.
	g_iBotMimicNextBookmarkTick[client].BWM_frame = iBookmark.BKM_frame;
	g_iBotMimicNextBookmarkTick[client].BWM_index = iBookmarkIndex;
	
	return 1;
}

public int StopPlayerMimic(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Bad player index %d", client);
		return -1;
	}
	
	if(!BotMimic_IsPlayerMimicing(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Player is not mimicing.");
		return -1;
	}
	
	StopMimicPlayback(client);
    return 1;
}

// Internal synchronous query; playback instance is stable across Reset and bookmarks.
public bool BM_ReadPlaybackContext(int client, const char[] path, bool stopped, int &instance, bool &reachedEnd)
{
    instance = 0;
    reachedEnd = false;
    if (client < 1 || client > MaxClients || !IsClientInGame(client)) return false;
    if (stopped)
    {
        if (!g_StopContextActive[client] || g_StopClientSerial[client] != GetClientSerial(client)
            || !StrEqual(g_StopPath[client], path)) return false;
        instance = g_StopInstance[client];
        reachedEnd = g_StopReachedEnd[client];
    }
    else
    {
        if (g_hBotMimicsRecord[client] == null) return false;
        char activePath[PLATFORM_MAX_PATH];
        GetFileFromFrameHandle(g_hBotMimicsRecord[client], activePath, sizeof(activePath));
        if (!StrEqual(activePath, path)) return false;
        instance = g_PlaybackInstance[client];
    }
    return instance != 0;
}

void StopMimicPlayback(int client, bool reachedEnd = false)
{
    int ownerSerial = IsClientInGame(client) ? GetClientSerial(client) : 0;
    int instance = g_PlaybackInstance[client];
    g_PlaybackInstance[client] = 0;
    char sPath[PLATFORM_MAX_PATH];
    GetFileFromFrameHandle(g_hBotMimicsRecord[client], sPath, sizeof(sPath));

    g_PlaybackSerial[client]++;
    g_PlaybackMode[client] = BMPlayback_Legacy;
    BM_ClearRecordedWeapon(client);
    g_FirstFramePending[client] = false;
    g_AlignStartPending[client] = false;
    g_InitialRecordedWeapon[client] = CSWeapon_NONE;
    g_iBotActiveWeapon[client] = INVALID_ENT_REFERENCE;
    g_bBotSwitchedWeapon[client] = false;
    g_hBotMimicsRecord[client] = null;
	g_iBotMimicTick[client] = 0;
	g_iCurrentAdditionalTeleportIndex[client] = 0;
	g_iBotMimicRecordTickCount[client] = 0;
	g_bValidTeleportCall[client] = false;
	g_iBotMimicNextBookmarkTick[client].BWM_frame = -1;
	g_iBotMimicNextBookmarkTick[client].BWM_index = -1;
	
	FileHeader iFileHeader;
	g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader));
	
	if (IsClientInGame(client))
        SDKUnhook(client, SDKHook_WeaponCanSwitchTo, Hook_WeaponCanSwitchTo);
	
	char sCategory[64];
	g_hLoadedRecordsCategory.GetString(sPath, sCategory, sizeof(sCategory));
	
    bool previousActive = g_StopContextActive[client], previousEnd = g_StopReachedEnd[client];
    int previousOwner = g_StopClientSerial[client], previousInstance = g_StopInstance[client];
    char previousPath[PLATFORM_MAX_PATH];
    strcopy(previousPath, sizeof(previousPath), g_StopPath[client]);
    g_StopContextActive[client] = true;
    g_StopReachedEnd[client] = reachedEnd;
    g_StopClientSerial[client] = ownerSerial;
    g_StopInstance[client] = instance;
    strcopy(g_StopPath[client], sizeof(g_StopPath[]), sPath);

	Call_StartForward(g_hfwdOnPlayerStopsMimicing);
	Call_PushCell(client);
	Call_PushString(iFileHeader.FH_recordName);
	Call_PushString(sCategory);
	Call_PushString(sPath);
    Call_Finish();
    g_StopContextActive[client] = previousActive;
    g_StopReachedEnd[client] = previousEnd;
    g_StopClientSerial[client] = previousOwner;
    g_StopInstance[client] = previousInstance;
    strcopy(g_StopPath[client], sizeof(g_StopPath[]), previousPath);
    ReleaseUnusedFrames(sPath);
}

void ReleaseUnusedFrames(const char[] path)
{
    FileHeader header;
    if (!g_hLoadedRecords.GetArray(path, header, sizeof(FileHeader))
        || !header.FH_releaseWhenIdle || header.FH_frames == null
        || BM_HasPreparationForPath(path, header.FH_generation))
        return;
    for (int client = 1; client <= MaxClients; client++)
        if (g_hBotMimicsRecord[client] == header.FH_frames)
            return;
    delete header.FH_frames;
    ArrayList teleports;
    if (g_hLoadedRecordsAdditionalTeleport.GetValue(path, teleports))
    {
        delete teleports;
        g_hLoadedRecordsAdditionalTeleport.Remove(path);
    }
    g_hLoadedRecords.SetArray(path, header, sizeof(FileHeader));
}

public int PlayRecordFromFile(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		return view_as<int>(BM_BadClient);
	}
	
	int iLen;
	GetNativeStringLength(2, iLen);
	char[] sPath = new char[iLen+1];
	GetNativeString(2, sPath, iLen+1);
	
	if(!FileExists(sPath))
		return view_as<int>(BM_FileNotFound);
	
	int instance;
	return view_as<int>(PlayRecord(client, sPath, instance));
}

public int PlayRecordFromFileEx(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
        return view_as<int>(BM_BadClient);
    int startFrame = GetNativeCell(3);
    BMPlaybackMode mode = view_as<BMPlaybackMode>(GetNativeCell(4));
    bool alignStart = numParams >= 5 && GetNativeCell(5) != 0;
    if (startFrame < 0 || (mode != BMPlayback_Legacy && mode != BMPlayback_LiveInput)
        || (alignStart && startFrame != 0))
        return view_as<int>(BM_BadParameter);
    char path[PLATFORM_MAX_PATH];
    int length;
    GetNativeStringLength(2, length);
    if (length >= sizeof(path))
        return view_as<int>(BM_BadParameter);
    GetNativeString(2, path, sizeof(path));
    if (!FileExists(path))
        return view_as<int>(BM_FileNotFound);
    int instance;
    return view_as<int>(PlayRecord(client, path, instance, startFrame, mode, alignStart));
}

public int PlayRecordByName(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		return view_as<int>(BM_BadClient);
	}
	
	int iLen;
	GetNativeStringLength(2, iLen);
	char[] sName = new char[iLen+1];
	GetNativeString(2, sName, iLen+1);
	
	char sPath[PLATFORM_MAX_PATH];
	int iSize = g_hSortedRecordList.Length;
	FileHeader iFileHeader;
	int iRecentTimeStamp;
	char sRecentPath[PLATFORM_MAX_PATH];
	for(int i=0;i<iSize;i++)
	{
		g_hSortedRecordList.GetString(i, sPath, sizeof(sPath));
		g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader));
		if(StrEqual(sName, iFileHeader.FH_recordName))
		{
			if(iRecentTimeStamp == 0 || iRecentTimeStamp < iFileHeader.FH_recordEndTime)
			{
				iRecentTimeStamp = iFileHeader.FH_recordEndTime;
				strcopy(sRecentPath, sizeof(sRecentPath), sPath);
			}
		}
	}
	
	if(!iRecentTimeStamp || !FileExists(sRecentPath))
		return view_as<int>(BM_FileNotFound);
	
	int instance;
	return view_as<int>(PlayRecord(client, sRecentPath, instance));
}

public int ResetPlayback(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if(client < 1 || client > MaxClients || !IsClientInGame(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Bad player index %d", client);
		return -1;
	}
	
	if(!BotMimic_IsPlayerMimicing(client))
	{
		ThrowNativeError(SP_ERROR_NATIVE, "Player is not mimicing.");
		return -1;
	}
	
	g_PlaybackSerial[client]++;
    g_FirstFramePending[client] = true;
    BM_ClearRecordedWeapon(client);
    g_AlignStartPending[client] = false;
    g_InitialRecordedWeapon[client] = CSWeapon_NONE;
    char path[PLATFORM_MAX_PATH];
    GetFileFromFrameHandle(g_hBotMimicsRecord[client], path, sizeof(path));
    FileHeader header;
    g_hLoadedRecords.GetArray(path, header, sizeof(FileHeader));
    Array_Copy(header.FH_initialPosition, g_fInitialPosition[client], 3);
    Array_Copy(header.FH_initialAngles, g_fInitialAngles[client], 3);
    g_bBotSwitchedWeapon[client] = false;
    if (g_PlaybackMode[client] == BMPlayback_LiveInput)
        g_iBotActiveWeapon[client] = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    g_iBotMimicTick[client] = 0;
    g_iCurrentAdditionalTeleportIndex[client] = 0;
    g_bValidTeleportCall[client] = false;
	g_iBotMimicNextBookmarkTick[client].BWM_frame = -1;
	g_iBotMimicNextBookmarkTick[client].BWM_index = -1;
	UpdateNextBookmarkTick(client);
	
	return 1;
}

public int GetFileHeaders(Handle plugin, int numParams)
{
	int iLen;
	GetNativeStringLength(1, iLen);
	char[] sPath = new char[iLen+1];
	GetNativeString(1, sPath, iLen+1);
	
	if(!FileExists(sPath))
	{
		return view_as<int>(BM_FileNotFound);
	}
	
	FileHeader iFileHeader;
	if(!g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader)))
	{
		char sCategory[64];
		if(!g_hLoadedRecordsCategory.GetString(sPath, sCategory, sizeof(sCategory)))
			strcopy(sCategory, sizeof(sCategory), DEFAULT_CATEGORY);
		BMError error = LoadRecordFromFile(sPath, sCategory, iFileHeader, true, false);
		if(error != BM_NoError)
			return view_as<int>(error);
	}
	
	BMFileHeader iExposedFileHeader;
	iExposedFileHeader.BMFH_binaryFormatVersion = iFileHeader.FH_binaryFormatVersion;
	iExposedFileHeader.BMFH_recordEndTime = iFileHeader.FH_recordEndTime;
	strcopy(iExposedFileHeader.BMFH_recordName, MAX_RECORD_NAME_LENGTH, iFileHeader.FH_recordName);
	iExposedFileHeader.BMFH_tickCount = iFileHeader.FH_tickCount;
	Array_Copy(iFileHeader.FH_initialPosition, iExposedFileHeader.BMFH_initialPosition, 3);
	Array_Copy(iFileHeader.FH_initialAngles, iExposedFileHeader.BMFH_initialAngles, 3);
	iExposedFileHeader.BMFH_bookmarkCount = iFileHeader.FH_bookmarkCount;
	
	
	int iSize = sizeof(BMFileHeader);
	if(numParams > 2)
		iSize = GetNativeCell(3);
	if(iSize > sizeof(BMFileHeader))
		iSize = sizeof(BMFileHeader);
	
	SetNativeArray(2, iExposedFileHeader, iSize);
	return view_as<int>(BM_NoError);
}

public int GetLoadedRecordCategoryList(Handle plugin, int numParams)
{
	return view_as<int>(g_hSortedCategoryList);
}

public int GetLoadedRecordList(Handle plugin, int numParams)
{
	return view_as<int>(g_hSortedRecordList);
}

public int GetFileCategory(Handle plugin, int numParams)
{
	int iLen;
	GetNativeStringLength(1, iLen);
	char[] sPath = new char[iLen+1];
	GetNativeString(1, sPath, iLen+1);
	
	iLen = GetNativeCell(3);
	char[] sCategory = new char[iLen];
	bool bFound = g_hLoadedRecordsCategory.GetString(sPath, sCategory, iLen);
	
	SetNativeString(2, sCategory, iLen);
	return view_as<int>(bFound);
}

public int GetRecordBookmarks(Handle plugin, int numParams)
{
	int iLen;
	GetNativeStringLength(1, iLen);
	char[] sPath = new char[iLen+1];
	GetNativeString(1, sPath, iLen+1);
	
	if(!FileExists(sPath))
	{
		return view_as<int>(BM_FileNotFound);
	}
	
	FileHeader iFileHeader;
	if(!g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader)))
	{
		char sCategory[64];
		if(!g_hLoadedRecordsCategory.GetString(sPath, sCategory, sizeof(sCategory)))
			strcopy(sCategory, sizeof(sCategory), DEFAULT_CATEGORY);
		BMError error = LoadRecordFromFile(sPath, sCategory, iFileHeader, true, false);
		if(error != BM_NoError)
			return view_as<int>(error);
	}
	
	ArrayList hBookmarks = new ArrayList(ByteCountToCells(MAX_BOOKMARK_NAME_LENGTH));
	Bookmarks iBookmark;
	for(int i=0;i<iFileHeader.FH_bookmarkCount;i++)
	{
		iFileHeader.FH_bookmarks.GetArray(i, iBookmark, sizeof(Bookmarks));
		hBookmarks.PushString(iBookmark.BKM_name);
	}
	
	Handle hClone = CloneHandle(hBookmarks, plugin);
	delete hBookmarks;
	SetNativeCellRef(2, hClone);
	return view_as<int>(BM_NoError);
}


/**
 * Helper functions
 */

void ParseRecordsInDirectory(const char[] sPath, const char[] sCategory, bool subdir)
{
	char sMapFilePath[PLATFORM_MAX_PATH];
	// We already are in the map folder? Don't add it again!
	if(subdir)
	{
		strcopy(sMapFilePath, sizeof(sMapFilePath), sPath);
	}
	// We're in a category. add the mapname to load the correct records for the current map
	else
	{
		char sMapName[64];
		GetCurrentMap(sMapName, sizeof(sMapName));
		Format(sMapFilePath, sizeof(sMapFilePath), "%s/%s", sPath, sMapName);
	}
	
	DirectoryListing hDir = OpenDirectory(sMapFilePath);
	if(hDir == null)
		return;
	
	char sFile[64], sFilePath[PLATFORM_MAX_PATH];
	FileType fileType;
	FileHeader iFileHeader;
	while(hDir.GetNext(sFile, sizeof(sFile), fileType))
	{
		switch(fileType)
		{
			// This is a record for this map.
			case FileType_File:
			{
				Format(sFilePath, sizeof(sFilePath), "%s/%s", sMapFilePath, sFile);
				LoadRecordFromFile(sFilePath, sCategory, iFileHeader, true, false);
			}
			// There's a subdir containing more records.
			case FileType_Directory:
			{
				// INFINITE RECURSION ANYONE?
				if(StrEqual(sFile, ".") || StrEqual(sFile, ".."))
					continue;
				
				Format(sFilePath, sizeof(sFilePath), "%s/%s", sMapFilePath, sFile);
				ParseRecordsInDirectory(sFilePath, sCategory, true);
			}
		}
		
	}
	delete hDir;
}

BMError BM_ReadRecordHeader(File file, FileHeader header)
{
	int magic, nameLength;
	if (!file.ReadInt32(magic) || magic != BM_MAGIC || !file.ReadUint8(header.FH_binaryFormatVersion))
		return BM_BadFile;
	if (header.FH_binaryFormatVersion > BINARY_FORMAT_VERSION)
		return BM_NewerBinaryVersion;
	if (!file.ReadInt32(header.FH_recordEndTime) || !file.ReadUint8(nameLength))
		return BM_BadFile;

	char[] recordName = new char[nameLength + 1];
	if (nameLength != 0 && file.ReadString(recordName, nameLength + 1, nameLength) != nameLength)
		return BM_BadFile;
	recordName[nameLength] = '\0';
	strcopy(header.FH_recordName, sizeof(header.FH_recordName), recordName);
	header.FH_initialAngles[2] = 0.0;
	header.FH_bookmarkCount = 0;
	if (file.Read(header.FH_initialPosition, 3, 4) != 3 || file.Read(header.FH_initialAngles, 2, 4) != 2
		|| !file.ReadInt32(header.FH_tickCount) || header.FH_tickCount <= 0
		|| (header.FH_binaryFormatVersion >= 0x02 && !file.ReadInt32(header.FH_bookmarkCount))
		|| header.FH_bookmarkCount < 0)
		return BM_BadFile;
	return BM_NoError;
}

bool BM_ReadBookmark(File file, int tickCount, Bookmarks bookmark)
{
	if (!file.ReadInt32(bookmark.BKM_frame) || !file.ReadInt32(bookmark.BKM_additionalTeleportTick)
		|| bookmark.BKM_frame < 0 || bookmark.BKM_frame >= tickCount || bookmark.BKM_additionalTeleportTick < 0)
		return false;

	for (int index = 0; index < sizeof(bookmark.BKM_name); index++)
	{
		int value;
		if (!file.ReadUint8(value)) return false;
		bookmark.BKM_name[index] = value;
		if (value == 0) return true;
	}
	return false;
}

bool BM_ReadFrame(File file, FrameInfo frame, AdditionalTeleport teleport)
{
	if (file.Read(frame, sizeof(FrameInfo), 4) != sizeof(FrameInfo) || (frame.additionalFields & ~BM_TELEPORT_FIELDS) != 0)
		return false;

	teleport.atFlags = frame.additionalFields & BM_TELEPORT_FIELDS;
	return ((teleport.atFlags & ADDITIONAL_FIELD_TELEPORTED_ORIGIN) == 0 || file.Read(teleport.atOrigin, 3, 4) == 3)
		&& ((teleport.atFlags & ADDITIONAL_FIELD_TELEPORTED_ANGLES) == 0 || file.Read(teleport.atAngles, 3, 4) == 3)
		&& ((teleport.atFlags & ADDITIONAL_FIELD_TELEPORTED_VELOCITY) == 0 || file.Read(teleport.atVelocity, 3, 4) == 3);
}

bool BM_SameRecordHeader(FileHeader a, FileHeader b)
{
	return a.FH_recordEndTime == b.FH_recordEndTime && a.FH_binaryFormatVersion == b.FH_binaryFormatVersion
		&& a.FH_tickCount == b.FH_tickCount && a.FH_bookmarkCount == b.FH_bookmarkCount
		&& StrEqual(a.FH_recordName, b.FH_recordName)
		&& GetVectorDistance(a.FH_initialPosition, b.FH_initialPosition, true) == 0.0
		&& GetVectorDistance(a.FH_initialAngles, b.FH_initialAngles, true) == 0.0;
}

void BM_PublishRecord(const char[] path, const char[] category, FileHeader header, ArrayList teleports)
{
	FileHeader previous;
	bool registered = g_hLoadedRecords.GetArray(path, previous, sizeof(FileHeader));
	header.FH_generation = registered && BM_SameRecordHeader(previous, header)
		? previous.FH_generation : ++g_BMNextRecordGeneration;
	if (registered)
	{
		header.FH_releaseWhenIdle = header.FH_releaseWhenIdle || previous.FH_releaseWhenIdle;
		if (previous.FH_bookmarks != header.FH_bookmarks)
			delete previous.FH_bookmarks;
		if (previous.FH_frames != header.FH_frames)
			delete previous.FH_frames;
	}

	g_hLoadedRecords.SetArray(path, header, sizeof(FileHeader));
	g_hLoadedRecordsCategory.SetString(path, category);
	if (teleports != null && teleports.Length > 0)
		g_hLoadedRecordsAdditionalTeleport.SetValue(path, teleports);
	else
		delete teleports;

	if (!registered)
		g_hSortedRecordList.PushString(path);
	bool newCategory = g_hSortedCategoryList.FindString(category) == -1;
	if (newCategory)
		g_hSortedCategoryList.PushString(category);
	if (!registered || newCategory || previous.FH_recordEndTime != header.FH_recordEndTime)
		SortRecordList();
}

BMError LoadRecordFromFile(const char[] path, const char[] category, FileHeader headerInfo, bool onlyHeader, bool forceReload)
{
	if (!FileExists(path))
		return BM_FileNotFound;
	if (onlyHeader && !forceReload && g_hLoadedRecords.GetArray(path, headerInfo, sizeof(FileHeader)))
		return BM_NoError;

	File file = OpenFile(path, "rb");
	if (file == null)
		return BM_FileNotFound;

	FileHeader decoded;
	BMError error = BM_ReadRecordHeader(file, decoded);
	if (error == BM_NoError && decoded.FH_bookmarkCount > 0)
	{
		decoded.FH_bookmarks = new ArrayList(sizeof(Bookmarks));
		Bookmarks bookmark;
		for (int index = 0; index < decoded.FH_bookmarkCount; index++)
		{
			if (!BM_ReadBookmark(file, decoded.FH_tickCount, bookmark))
			{
				error = BM_BadFile;
				break;
			}
			decoded.FH_bookmarks.PushArray(bookmark, sizeof(Bookmarks));
		}
	}
	ArrayList teleports = null;
	if (error == BM_NoError && !onlyHeader)
	{
		decoded.FH_frames = new ArrayList(sizeof(FrameInfo));
		teleports = new ArrayList(sizeof(AdditionalTeleport));
		FrameInfo frame;
		AdditionalTeleport teleport;
		for (int index = 0; index < decoded.FH_tickCount; index++)
		{
			if (!BM_ReadFrame(file, frame, teleport))
			{
				error = BM_BadFile;
				break;
			}
			decoded.FH_frames.PushArray(frame, sizeof(FrameInfo));
			if (teleport.atFlags != 0)
				teleports.PushArray(teleport, sizeof(AdditionalTeleport));
		}
	}
	delete file;
	if (error != BM_NoError)
	{
		delete decoded.FH_bookmarks;
		delete decoded.FH_frames;
		delete teleports;
		return error;
	}

	BM_PublishRecord(path, category, decoded, teleports);
	headerInfo = decoded;
	return BM_NoError;
}

void BM_AccumulatePrefix(FrameInfo frame, CSWeaponID &weapon, int &teleportIndex)
{
    if (frame.newWeapon != CSWeapon_NONE)
        weapon = frame.newWeapon;
    if ((frame.additionalFields & BM_TELEPORT_FIELDS) != 0)
        teleportIndex++;
}

void BM_SetStartPose(FrameInfo frame, BMStartState start)
{
    Array_Copy(frame.origin, start.position, 3);
    Array_Copy(frame.predictedAngles, start.angles, 2);
    start.angles[2] = 0.0;
}

void BM_InitializeStart(FileHeader header, BMStartState start)
{
    start.weapon = CSWeapon_NONE;
    start.teleportIndex = 0;
    start.bookmarkIndex = -1;
    start.bookmarkFrame = -1;
    Array_Copy(header.FH_initialPosition, start.position, 3);
    Array_Copy(header.FH_initialAngles, start.angles, 3);
}

int BM_FindPreparation(int id)
{
    if (id <= 0 || g_BMPreparations == null) return -1;
    BMPreparation request;
    for (int index = 0; index < g_BMPreparations.Length; index++)
    {
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.id == id) return index;
    }
    return -1;
}

bool BM_CurrentPreparation(BMPreparation request, FileHeader header)
{
    return g_hLoadedRecords.GetArray(request.path, header, sizeof(FileHeader))
        && request.generation == header.FH_generation && request.startFrame < header.FH_tickCount;
}

bool BM_HasPreparationForPath(const char[] path, int generation)
{
    if (g_BMPreparations == null) return false;
    BMPreparation request;
    for (int index = 0; index < g_BMPreparations.Length; index++)
    {
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.status >= 0 && request.generation == generation && StrEqual(request.path, path))
            return true;
    }
    return false;
}

public int BM_RequestRecordPreparation(const char[] path, int startFrame)
{
    FileHeader header;
    if (g_PluginEnding || g_BMPreparations == null || startFrame < 0 || strlen(path) >= PLATFORM_MAX_PATH
        || !g_hLoadedRecords.GetArray(path, header, sizeof(FileHeader)) || startFrame >= header.FH_tickCount)
        return 0;

    BMPreparation request;
    request.id = ++g_BMNextPreparation;
    request.generation = header.FH_generation;
    request.startFrame = startFrame;
    strcopy(request.path, sizeof(request.path), path);
    BM_InitializeStart(header, request.start);
    request.prefixReady = startFrame == 0;
    g_BMPreparations.PushArray(request, sizeof(BMPreparation));
    if (!request.prefixReady && g_BMReadFile != null && request.generation == g_BMReadHeader.FH_generation && StrEqual(path, g_BMReadPath)
        && startFrame >= g_BMReadFrame && (g_BMReadNextStart == -1 || startFrame < g_BMReadNextStart))
        g_BMReadNextStart = startFrame;
    return request.id;
}

public int BM_GetRecordPreparationStatus(int id)
{
    int index = BM_FindPreparation(id);
    if (index == -1) return -1;
    BMPreparation request;
    FileHeader header;
    g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
    if (!BM_CurrentPreparation(request, header)
        || (request.status == 1 && header.FH_frames == null))
        return -1;
    return request.status;
}

public BMError BM_GetRecordPreparationError(int id)
{
    int index = BM_FindPreparation(id);
    if (index == -1) return BM_BadParameter;
    BMPreparation request;
    FileHeader header;
    g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
    return BM_CurrentPreparation(request, header) ? request.failure : BM_BadParameter;
}

public void BM_ReleaseRecordPreparation(int id)
{
    int index = BM_FindPreparation(id);
    if (index == -1) return;
    BMPreparation request;
    g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
    g_BMPreparations.Erase(index);
    if (g_BMReadFile != null && StrEqual(request.path, g_BMReadPath)
        && !BM_HasPreparationForPath(g_BMReadPath, g_BMReadHeader.FH_generation))
        BM_DiscardRecordReader();
    ReleaseUnusedFrames(request.path);
}

int BM_FindPendingRecordPreparation()
{
    BMPreparation request;
    for (int index = 0; index < g_BMPreparations.Length; index++)
    {
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.status == 0) return index;
    }
    return -1;
}

int BM_NextReaderStart(int minimumFrame)
{
    int selected = -1;
    BMPreparation request;
    for (int index = 0; index < g_BMPreparations.Length; index++)
    {
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.status == 0 && !request.prefixReady && request.generation == g_BMReadHeader.FH_generation
            && request.startFrame >= minimumFrame && StrEqual(g_BMReadPath, request.path)
            && (selected == -1 || request.startFrame < selected))
            selected = request.startFrame;
    }
    return selected;
}

void BM_CaptureReaderStart(FrameInfo frame)
{
    BMPreparation request;
    for (int index = 0; index < g_BMPreparations.Length; index++)
    {
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.status != 0 || request.prefixReady || request.generation != g_BMReadHeader.FH_generation
            || request.startFrame != g_BMReadFrame || !StrEqual(g_BMReadPath, request.path))
            continue;
        request.start.weapon = g_BMReadWeapon;
        request.start.teleportIndex = g_BMReadTeleportCount;
        BM_SetStartPose(frame, request.start);
        request.prefixReady = true;
        g_BMPreparations.SetArray(index, request, sizeof(BMPreparation));
    }
    g_BMReadNextStart = BM_NextReaderStart(g_BMReadFrame + 1);
}

void BM_DiscardRecordReader()
{
    delete g_BMReadFile;
    delete g_BMReadHeader.FH_frames;
    delete g_BMReadHeader.FH_bookmarks;
    delete g_BMReadTeleports;
    g_BMReadPath[0] = '\0';
}

void BM_FailRecordReader(BMError error)
{
    BMPreparation request;
    for (int index = 0; index < g_BMPreparations.Length; index++)
    {
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.status == 0 && request.generation == g_BMReadHeader.FH_generation && StrEqual(request.path, g_BMReadPath))
        {
            request.status = -1;
            request.failure = error;
            g_BMPreparations.SetArray(index, request, sizeof(BMPreparation));
        }
    }
    BM_DiscardRecordReader();
}

void BM_BeginRecordReader(BMPreparation request, FileHeader header)
{
    strcopy(g_BMReadPath, sizeof(g_BMReadPath), request.path);
    g_BMReadHeader.FH_generation = request.generation;
    g_BMReadFile = OpenFile(request.path, "rb");
    if (g_BMReadFile == null)
    {
        BM_FailRecordReader(BM_FileNotFound);
        return;
    }
    BMError error = BM_ReadRecordHeader(g_BMReadFile, g_BMReadHeader);
    if (error == BM_NoError && !BM_SameRecordHeader(header, g_BMReadHeader))
        error = BM_BadFile;
    if (error != BM_NoError)
    {
        BM_FailRecordReader(error);
        return;
    }
    if (g_BMReadHeader.FH_bookmarkCount != 0)
        g_BMReadHeader.FH_bookmarks = new ArrayList(sizeof(Bookmarks));
    g_BMReadHeader.FH_frames = new ArrayList(sizeof(FrameInfo));
    g_BMReadHeader.FH_releaseWhenIdle = true;
    g_BMReadTeleports = new ArrayList(sizeof(AdditionalTeleport));
    g_BMReadBookmark = 0;
    g_BMReadFrame = 0;
    g_BMReadNextStart = BM_NextReaderStart(0);
    g_BMReadWeapon = CSWeapon_NONE;
    g_BMReadTeleportCount = 0;
}

bool BM_ReaderStillNeeded()
{
    FileHeader header;
    return g_hLoadedRecords.GetArray(g_BMReadPath, header, sizeof(FileHeader))
        && header.FH_generation == g_BMReadHeader.FH_generation && header.FH_frames == null;
}

void BM_FinishRecordReader()
{
    char category[64];
    if (!g_hLoadedRecordsCategory.GetString(g_BMReadPath, category, sizeof(category)))
        strcopy(category, sizeof(category), DEFAULT_CATEGORY);
    BM_PublishRecord(g_BMReadPath, category, g_BMReadHeader, g_BMReadTeleports);
    g_BMReadHeader.FH_frames = null;
    g_BMReadHeader.FH_bookmarks = null;
    g_BMReadTeleports = null;
    BM_DiscardRecordReader();
}

int BM_AdvanceRecordReader(int budget)
{
    if (!BM_ReaderStillNeeded())
    {
        BM_DiscardRecordReader();
        return 0;
    }

    int used = 0;
    Bookmarks bookmark;
    while (used < budget && g_BMReadBookmark < g_BMReadHeader.FH_bookmarkCount)
    {
        used++;
        if (!BM_ReadBookmark(g_BMReadFile, g_BMReadHeader.FH_tickCount, bookmark))
        {
            BM_FailRecordReader(BM_BadFile);
            return used;
        }
        g_BMReadHeader.FH_bookmarks.PushArray(bookmark, sizeof(Bookmarks));
        g_BMReadBookmark++;
    }

    FrameInfo frame;
    AdditionalTeleport teleport;
    while (used < budget && g_BMReadFrame < g_BMReadHeader.FH_tickCount)
    {
        used++;
        if (!BM_ReadFrame(g_BMReadFile, frame, teleport))
        {
            BM_FailRecordReader(BM_BadFile);
            return used;
        }
        if (g_BMReadFrame == g_BMReadNextStart)
            BM_CaptureReaderStart(frame);
        BM_AccumulatePrefix(frame, g_BMReadWeapon, g_BMReadTeleportCount);
        g_BMReadHeader.FH_frames.PushArray(frame, sizeof(FrameInfo));
        if (teleport.atFlags != 0)
            g_BMReadTeleports.PushArray(teleport, sizeof(AdditionalTeleport));
        g_BMReadFrame++;
    }
    if (g_BMReadFrame == g_BMReadHeader.FH_tickCount)
        BM_FinishRecordReader();

    return used;
}

int BM_AdvanceCachedPreparation(BMPreparation request, FileHeader header, int budget)
{
    int used = 0;
    FrameInfo frame;
    while (!request.prefixReady && used < budget)
    {
        header.FH_frames.GetArray(request.prefixFrame, frame, sizeof(FrameInfo));
        used++;
        if (request.prefixFrame == request.startFrame)
        {
            BM_SetStartPose(frame, request.start);
            request.prefixReady = true;
        }
        else
            BM_AccumulatePrefix(frame, request.start.weapon, request.start.teleportIndex);
        request.prefixFrame++;
    }
    Bookmarks bookmark;
    while (request.prefixReady && used < budget && request.bookmarkCursor < header.FH_bookmarkCount)
    {
        int index = request.bookmarkCursor++;
        header.FH_bookmarks.GetArray(index, bookmark, sizeof(Bookmarks));
        used++;
        if (bookmark.BKM_frame >= request.startFrame)
        {
            request.start.bookmarkFrame = bookmark.BKM_frame;
            request.start.bookmarkIndex = index;
            break;
        }
    }
    if (request.prefixReady && (request.start.bookmarkIndex != -1 || request.bookmarkCursor >= header.FH_bookmarkCount))
        request.status = 1;
    return used;
}

void BM_PumpRecordPreparation(int tick, bool paused)
{
    if (g_BMPreparationTick == tick || paused || g_PluginEnding) return;
    g_BMPreparationTick = tick;
    int budget = BM_PREP_WORK_BUDGET;
    bool opened = false;
    while (budget > 0)
    {
        if (g_BMReadFile != null)
        {
            budget -= BM_AdvanceRecordReader(budget);
            if (g_BMReadFile != null) return;
            continue;
        }
        int index = BM_FindPendingRecordPreparation();
        if (index == -1) return;
        BMPreparation request;
        FileHeader header;
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (!BM_CurrentPreparation(request, header))
        {
            request.status = -1;
            g_BMPreparations.SetArray(index, request, sizeof(BMPreparation));
        }
        else if (header.FH_frames != null)
        {
            budget -= BM_AdvanceCachedPreparation(request, header, budget);
            g_BMPreparations.SetArray(index, request, sizeof(BMPreparation));
        }
        else
        {
            if (opened) return;
            opened = true;
            BM_BeginRecordReader(request, header);
        }
    }
}

public void OnGameFrame()
{
    if (g_BMPreparations == null || g_BMPreparations.Length == 0) return;
    bool paused = GameRules_GetProp("m_bMatchWaitingForResume") != 0
        || GameRules_GetProp("m_bTerroristTimeOutActive") != 0
        || GameRules_GetProp("m_bCTTimeOutActive") != 0;
    BM_PumpRecordPreparation(GetGameTickCount(), paused);
}

void SortRecordList()
{
	SortADTArrayCustom(g_hSortedRecordList, SortFuncADT_ByEndTime);
	SortADTArray(g_hSortedCategoryList, Sort_Descending, Sort_String);
}

public int SortFuncADT_ByEndTime(int index1, int index2, Handle arrayHndl, Handle hndl)
{
	char path1[PLATFORM_MAX_PATH], path2[PLATFORM_MAX_PATH];
	ArrayList array = view_as<ArrayList>(arrayHndl);
	array.GetString(index1, path1, sizeof(path1));
	array.GetString(index2, path2, sizeof(path2));
	
	FileHeader header1, header2;
	g_hLoadedRecords.GetArray(path1, header1, sizeof(FileHeader));
	g_hLoadedRecords.GetArray(path2, header2, sizeof(FileHeader));
	
	return header1.FH_recordEndTime - header2.FH_recordEndTime;
}

// Paired task caller receives the instance created by this request, even across reentrant callbacks.
public BMError BM_PlayRecordForTask(int client, const char[] path, int startFrame, bool alignStart, int &instance)
{
    instance = 0;
    if (client < 1 || client > MaxClients || !IsClientInGame(client)) return BM_BadClient;
    if (strlen(path) >= PLATFORM_MAX_PATH) return BM_BadParameter;
    if (!FileExists(path)) return BM_FileNotFound;
    return PlayRecord(client, path, instance, startFrame, BMPlayback_Legacy, alignStart);
}

void BM_BuildSynchronousStart(FileHeader header, int startFrame, BMPlaybackMode mode, BMStartState start)
{
    BM_InitializeStart(header, start);
    FrameInfo frame;
    for (int tick = 0; tick < startFrame; tick++)
    {
        header.FH_frames.GetArray(tick, frame, sizeof(FrameInfo));
        BM_AccumulatePrefix(frame, start.weapon, start.teleportIndex);
    }
    if (startFrame > 0 && mode == BMPlayback_Legacy)
    {
        header.FH_frames.GetArray(startFrame, frame, sizeof(FrameInfo));
        BM_SetStartPose(frame, start);
    }
    Bookmarks bookmark;
    for (int index = 0; index < header.FH_bookmarkCount; index++)
    {
        header.FH_bookmarks.GetArray(index, bookmark, sizeof(Bookmarks));
        if (bookmark.BKM_frame >= startFrame)
        {
            start.bookmarkFrame = bookmark.BKM_frame;
            start.bookmarkIndex = index;
            break;
        }
    }
}

public BMError BM_StartPreparedRecordForTask(int client, int requestID, bool alignStart, int &instance)
{
    instance = 0;
    if (client < 1 || client > MaxClients || !IsClientInGame(client) || g_PluginEnding || g_RejectingStart[client])
        return BM_BadClient;
    int index = BM_FindPreparation(requestID);
    if (index == -1) return BM_BadParameter;
    BMPreparation request;
    FileHeader header;
    g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
    if (request.status != 1 || (alignStart && request.startFrame != 0)
        || !BM_CurrentPreparation(request, header) || header.FH_frames == null)
        return BM_BadParameter;
    if (!FileExists(request.path))
        return BM_FileNotFound;

    if (g_hBotMimicsRecord[client] != null)
    {
        int serial = GetClientSerial(client);
        StopMimicPlayback(client);
        if (g_hBotMimicsRecord[client] != null)
            return BM_NoError;
        if (g_PluginEnding || !IsClientInGame(client) || serial != GetClientSerial(client))
            return BM_BadClient;
        index = BM_FindPreparation(requestID);
        if (index == -1)
            return BM_BadParameter;
        g_BMPreparations.GetArray(index, request, sizeof(BMPreparation));
        if (request.status != 1 || !BM_CurrentPreparation(request, header) || header.FH_frames == null)
            return BM_BadParameter;
    }

    return BM_StartPlayback(client, request.path, header, request.start, request.startFrame, BMPlayback_Legacy,
        alignStart, instance);
}

BMError PlayRecord(int client, const char[] path, int &instance, int startFrame = 0, BMPlaybackMode mode = BMPlayback_Legacy, bool alignStart = false)
{
    instance = 0;
    if (alignStart && startFrame != 0)
        return BM_BadParameter;
    if (g_PluginEnding || g_RejectingStart[client])
        return BM_BadClient;
    if (startFrame < 0 || (mode != BMPlayback_Legacy && mode != BMPlayback_LiveInput))
        return BM_BadParameter;
    FileHeader iFileHeader;
    if (!g_hLoadedRecords.GetArray(path, iFileHeader, sizeof(FileHeader)))
    {
        BMError error = LoadRecordFromFile(path, DEFAULT_CATEGORY, iFileHeader, true, false);
        if (error != BM_NoError)
            return error;
    }
    if (startFrame >= iFileHeader.FH_tickCount)
        return BM_BadParameter;
    if (g_hBotMimicsRecord[client] != null)
    {
        StopMimicPlayback(client);
        if (g_hBotMimicsRecord[client] != null)
            return BM_NoError;
    }
    if (g_PluginEnding || !IsClientInGame(client))
        return BM_BadClient;
    // A stop forward can release the final reference to the cached frames.
    g_hLoadedRecords.GetArray(path, iFileHeader, sizeof(FileHeader));
	
	// That record isn't fully loaded yet. Do that now.
	if(iFileHeader.FH_frames == null)
	{
		char sCategory[64];
		if(!g_hLoadedRecordsCategory.GetString(path, sCategory, sizeof(sCategory)))
			strcopy(sCategory, sizeof(sCategory), DEFAULT_CATEGORY);
		BMError error = LoadRecordFromFile(path, sCategory, iFileHeader, false, true);
		if(error != BM_NoError)
			return error;
	}
	
	if (mode == BMPlayback_LiveInput)
    {
        iFileHeader.FH_releaseWhenIdle = true;
        g_hLoadedRecords.SetArray(path, iFileHeader, sizeof(FileHeader));
    }
    if (startFrame >= iFileHeader.FH_tickCount)
    {
        ReleaseUnusedFrames(path);
        return BM_BadParameter;
    }
    if (mode == BMPlayback_LiveInput)
    {
        FrameInfo frame;
        for (int tick = 0; tick < iFileHeader.FH_tickCount; tick++)
        {
            iFileHeader.FH_frames.GetArray(tick, frame, sizeof(FrameInfo));
            if (frame.additionalFields != 0)
            {
                ReleaseUnusedFrames(path);
                return BM_BadParameter;
            }
        }
    }
    BMStartState start;
    BM_BuildSynchronousStart(iFileHeader, startFrame, mode, start);
    return BM_StartPlayback(client, path, iFileHeader, start, startFrame, mode, alignStart, instance);
}

BMError BM_StartPlayback(int client, const char[] path, FileHeader iFileHeader, BMStartState start, int startFrame,
    BMPlaybackMode mode, bool alignStart, int &instance)
{
    g_PlaybackSerial[client]++;
    if (g_PlaybackSerial[client] == 0) g_PlaybackSerial[client]++;
    int playbackSerial = g_PlaybackSerial[client];
    g_PlaybackInstance[client] = instance = playbackSerial;
    g_PlaybackMode[client] = mode;
    BM_ClearRecordedWeapon(client);
    g_RecordedWeapon[client] = alignStart ? BM_WeaponType(GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon")) : CSWeapon_NONE;
    g_FirstFramePending[client] = true;
    g_AlignStartPending[client] = alignStart;
    g_hBotMimicsRecord[client] = iFileHeader.FH_frames;
    g_iBotMimicTick[client] = startFrame;
	g_iBotMimicRecordTickCount[client] = iFileHeader.FH_tickCount;
    g_iCurrentAdditionalTeleportIndex[client] = start.teleportIndex;
    g_InitialRecordedWeapon[client] = start.weapon;
    g_iBotActiveWeapon[client] = mode == BMPlayback_LiveInput || alignStart
        ? GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") : INVALID_ENT_REFERENCE;
	g_bBotSwitchedWeapon[client] = false;
	
    g_iBotMimicNextBookmarkTick[client].BWM_frame = start.bookmarkFrame;
    g_iBotMimicNextBookmarkTick[client].BWM_index = start.bookmarkIndex;
    Array_Copy(start.position, g_fInitialPosition[client], 3);
    Array_Copy(start.angles, g_fInitialAngles[client], 3);

	SDKHook(client, SDKHook_WeaponCanSwitchTo, Hook_WeaponCanSwitchTo);
	
	char sCategory[64];
	g_hLoadedRecordsCategory.GetString(path, sCategory, sizeof(sCategory));
	
	Action result;
	Call_StartForward(g_hfwdOnPlayerStartsMimicing);
	Call_PushCell(client);
	Call_PushString(iFileHeader.FH_recordName);
	Call_PushString(sCategory);
	Call_PushString(path);
	Call_Finish(result);
	
	// Someone doesn't want this guy to play that record.
	if (result >= Plugin_Handled && g_PlaybackSerial[client] == playbackSerial
        && g_hBotMimicsRecord[client] != null)
    {
        // A rejected start's stop forward must not recursively create another rejected start.
        g_RejectingStart[client] = true;
        StopMimicPlayback(client);
        g_RejectingStart[client] = false;
    }
	
	return BM_NoError;
}

// Find the next frame in which a bookmark was saved, so the OnPlayerMimicBookmark forward can be called.
void UpdateNextBookmarkTick(int client)
{
	// Not mimicing anything.
	if(g_hBotMimicsRecord[client] == null)
		return;
	
	char sPath[PLATFORM_MAX_PATH];
	GetFileFromFrameHandle(g_hBotMimicsRecord[client], sPath, sizeof(sPath));
	FileHeader iFileHeader;
	g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader));
	
	if(iFileHeader.FH_bookmarks == null)
		return;
	
	int iSize = iFileHeader.FH_bookmarks.Length;
	if(iSize == 0)
		return;
	
	int iCurrentIndex = g_iBotMimicNextBookmarkTick[client].BWM_index;
	// We just reached some bookmark regularly and want to proceed to wait for the next one sequentially.
	// If there is no further bookmarks, restart from the first one.
	iCurrentIndex++;
	if(iCurrentIndex >= iSize)
		iCurrentIndex = 0;
	
	Bookmarks iBookmark;
	iFileHeader.FH_bookmarks.GetArray(iCurrentIndex, iBookmark, sizeof(Bookmarks));
	g_iBotMimicNextBookmarkTick[client].BWM_frame = iBookmark.BKM_frame;
	g_iBotMimicNextBookmarkTick[client].BWM_index = iCurrentIndex;
}

void BlockBotDisruptiveAltFire(int client, int &buttons)
{
	if (!(buttons & IN_ATTACK2))
		return;

	int activeWeapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (!IsValidEntity(activeWeapon))
		return;

	int defIndex = GetEntProp(activeWeapon, Prop_Send, "m_iItemDefinitionIndex");
	switch (defIndex)
	{
		case BM_DEFIDX_GLOCK, BM_DEFIDX_FAMAS, BM_DEFIDX_M4A1S, BM_DEFIDX_USPS:
		{
			buttons &= ~IN_ATTACK2;
		}
	}
}

bool BM_IsGrenade(CSWeaponID weapon)
{
    return weapon == CSWeapon_HEGRENADE || weapon == CSWeapon_FLASHBANG
        || weapon == CSWeapon_SMOKEGRENADE || weapon == CSWeapon_MOLOTOV
        || weapon == CSWeapon_INCGRENADE || weapon == CSWeapon_DECOY;
}

CSWeaponID BM_WeaponType(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
        return CSWeapon_NONE;
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    if (strncmp(classname, "weapon_", 7) != 0)
        return CSWeapon_NONE;
    return CS_AliasToWeaponID(classname[7]);
}

void BM_ClearRecordedWeapon(int client)
{
    g_WeaponSelectionPending[client] = false;
    g_RecordedWeapon[client] = CSWeapon_NONE;
    g_RecordedGrenadeRef[client] = INVALID_ENT_REFERENCE;
    g_RecordedGrenadeStarted[client] = false;
    g_RecordedGrenadeCommitted[client] = false;
    g_RecordedGrenadeInheritedButtons[client] = 0;
    g_RecordedGrenadeInputWindow[client] = false;
}

void BM_InitRecordedGrenadeInput(int client, int recordedButtons)
{
    g_RecordedGrenadeInheritedButtons[client] = 0;
    g_RecordedGrenadeInputWindow[client] = false;
    if (!BM_IsGrenade(g_RecordedWeapon[client])) return;

    int selectedButtons = recordedButtons & (IN_ATTACK | IN_ATTACK2);
    if (selectedButtons == 0) return;

    int tick = g_iBotMimicTick[client];
    if (tick > 0)
    {
        FrameInfo previous;
        g_hBotMimicsRecord[client].GetArray(tick - 1, previous, sizeof(FrameInfo));
        if ((selectedButtons & ~previous.playerButtons) == 0)
        {
            g_RecordedGrenadeInheritedButtons[client] = selectedButtons;
            return;
        }
    }
    g_RecordedGrenadeInputWindow[client] = true;
}

bool BM_PrepareRecordedGrenade(int client, CSWeaponID expectedWeapon, int recordedButtons)
{
    int previous = EntRefToEntIndex(g_RecordedGrenadeRef[client]);
    if (previous > MaxClients && IsValidEntity(previous)
        && GetEntPropEnt(previous, Prop_Send, "m_hOwnerEntity") == client
        && BM_WeaponType(previous) == expectedWeapon)
    {
        g_RecordedGrenadeStarted[client] = g_RecordedGrenadeStarted[client]
            || GetEntProp(previous, Prop_Send, "m_bPinPulled") != 0;
        g_RecordedGrenadeCommitted[client] = g_RecordedGrenadeCommitted[client]
            || GetEntPropFloat(previous, Prop_Send, "m_fThrowTime") > 0.0;
    }
    // A committed throw consumes its inventory entity; never re-equip it.
    if (g_RecordedGrenadeCommitted[client])
        return true;

    char alias[64];
    CS_WeaponIDToAlias(expectedWeapon, alias, sizeof(alias));
    Format(alias, sizeof(alias), "weapon_%s", alias);
    int expected = BotMimic_GetClientWeapon(client, alias);
    bool owned = expected > MaxClients && IsValidEntity(expected)
        && GetEntPropEnt(expected, Prop_Send, "m_hOwnerEntity") == client
        && BM_WeaponType(expected) == expectedWeapon;
    int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    if (owned)
    {
        g_iBotActiveWeapon[client] = expected;
        g_RecordedGrenadeRef[client] = EntIndexToEntRef(expected);
        if (active != expected && !g_RecordedGrenadeStarted[client])
        {
            int serial = g_PlaybackSerial[client];
            SDKCall(g_hSwitchWeaponCall, client, expected, 0);
            if (serial != g_PlaybackSerial[client] || g_hBotMimicsRecord[client] == null)
                return true;
            active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
        }
    }
    if (owned && active == expected)
    {
        g_RecordedGrenadeStarted[client] = g_RecordedGrenadeStarted[client]
            || GetEntProp(expected, Prop_Send, "m_bPinPulled") != 0;
        g_RecordedGrenadeCommitted[client] = GetEntPropFloat(expected, Prop_Send, "m_fThrowTime") > 0.0;
        if (g_RecordedGrenadeCommitted[client]) return true;
    }
    int inputs = recordedButtons & (IN_ATTACK | IN_ATTACK2);
    if (g_RecordedGrenadeInheritedButtons[client] != 0
        ? inputs != g_RecordedGrenadeInheritedButtons[client] : inputs != 0)
        g_RecordedGrenadeInputWindow[client] = true;
    bool ready = owned && active == expected
        && GetEntPropFloat(client, Prop_Send, "m_flNextAttack") <= GetGameTime()
        && GetEntPropFloat(expected, Prop_Send, "m_flNextPrimaryAttack") <= GetGameTime();
    if (!g_RecordedGrenadeInputWindow[client] && !g_RecordedGrenadeStarted[client])
    {
        // A key inherited from the previous weapon may be held throughout deployment.
        // Only apply it once ready; a later release/new press defines the throw window.
        if (inputs != 0 && ready) g_RecordedGrenadeStarted[client] = true;
        return true;
    }
    if (!g_RecordedGrenadeStarted[client] && inputs == 0)
    {
        PrintToServer("[BotMimic] grenade_rejected serial=%d frame=%d expected=%d reason=release_before_pin",
            g_PlaybackSerial[client], g_iBotMimicTick[client], expectedWeapon);
        return false;
    }
    if (!owned || active != expected)
    {
        PrintToServer("[BotMimic] grenade_rejected serial=%d frame=%d expected=%d active=%d reason=weapon_mismatch",
            g_PlaybackSerial[client], g_iBotMimicTick[client], expectedWeapon, BM_WeaponType(active));
        return false;
    }
    if (!g_RecordedGrenadeStarted[client])
    {
        if (!ready)
        {
            PrintToServer("[BotMimic] grenade_rejected serial=%d frame=%d expected=%d reason=attack_not_ready",
                g_PlaybackSerial[client], g_iBotMimicTick[client], expectedWeapon);
            return false;
        }
        g_RecordedGrenadeStarted[client] = true;
    }
    return true;
}

bool BotMimic_ClientHasWeapon(int client, const char[] classname)
{
	return IsValidEntity(BotMimic_GetClientWeapon(client, classname));
}

int BotMimic_GetClientWeapon(int client, const char[] classname)
{
	int weapon = -1;
	while ((weapon = FindEntityByClassname(weapon, classname)) != -1)
	{
		if (GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") == client)
			return weapon;
	}

	return -1;
}

int BotMimic_GetWeaponSlotByClassName(const char[] classname)
{
	if (StrEqual(classname, "weapon_glock") || StrEqual(classname, "weapon_hkp2000") ||
		StrEqual(classname, "weapon_usp_silencer") || StrEqual(classname, "weapon_p250") ||
		StrEqual(classname, "weapon_deagle") || StrEqual(classname, "weapon_elite") ||
		StrEqual(classname, "weapon_fiveseven") || StrEqual(classname, "weapon_tec9") ||
		StrEqual(classname, "weapon_cz75a") || StrEqual(classname, "weapon_revolver"))
		return CS_SLOT_SECONDARY;

	if (StrEqual(classname, "weapon_flashbang") || StrEqual(classname, "weapon_hegrenade") ||
		StrEqual(classname, "weapon_smokegrenade") || StrEqual(classname, "weapon_molotov") ||
		StrEqual(classname, "weapon_incgrenade") || StrEqual(classname, "weapon_decoy"))
		return CS_SLOT_GRENADE;

	if (StrContains(classname, "weapon_knife") == 0 || StrEqual(classname, "weapon_bayonet"))
		return CS_SLOT_KNIFE;

	if (StrEqual(classname, "weapon_c4"))
		return CS_SLOT_C4;

	return CS_SLOT_PRIMARY;
}

stock void GetFileFromFrameHandle(ArrayList frames, char[] path, int maxlen)
{
	int iSize = g_hSortedRecordList.Length;
	char sPath[PLATFORM_MAX_PATH];
	FileHeader iFileHeader;
	for(int i=0;i<iSize;i++)
	{
		g_hSortedRecordList.GetString(i, sPath, sizeof(sPath));
		g_hLoadedRecords.GetArray(sPath, iFileHeader, sizeof(FileHeader));
		if(iFileHeader.FH_frames != frames)
			continue;
		
		strcopy(path, maxlen, sPath);
		break;
	}
}

stock bool IsValidClient(int client)
{
	return client > 0 && client <= MaxClients && IsClientConnected(client) && IsClientInGame(client) && !IsClientSourceTV(client);
}