/*
 * Warp Survivor Bots 1.2 by dotfl0w, based on work by Darkness_ and DeathChaos25.
 * https://forums.alliedmods.net/showthread.php?nojs=1&p=2834929
 * Source copy: Nodzimo/L4L-Server, Git blob 629d8b970ef03b592bc1c688989284e359d79bcf.
 * 2026-12-15: laoyutang added configurable command access and sm_wbs in 1.3.
 * GNU GPL v3 with the SourceMod linking exception. See LICENSE and
 * https://github.com/alliedmodders/sourcemod/blob/1.11-dev/licenses/LICENSE.txt
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define TEAM_SURVIVOR 2
#define WARP_COMMAND "sm_warpbots"

public Plugin myinfo = {
    name = "Warp Survivor Bots",
    author = "dotfl0w, laoyutang",
    description = "Warp survivor bots to the player issuing the command",
    version = "1.3",
    url = "https://forums.alliedmods.net/showthread.php?nojs=1&p=2834929"
};

int g_RequiredFlags;
char g_CommandGroup[PLATFORM_MAX_PATH];

public void OnPluginStart() {
    ConVar flags = CreateConVar("sm_warpbots_flags", "f",
        "sm_warpbots 和 sm_wbs 共用权限，默认 f（Slay）。\n" ...
        "最多 26 个小写字母，如 bf 须同时有 b 和 f，不按等级排序。\n" ...
        "\"\" 允许所有已进游戏的玩家。空格或非法值默认限 Root，手动覆盖优先。");

    flags.AddChangeHook(OnFlagsChanged);
    UpdateFlags(flags);
    GetPluginFilename(null, g_CommandGroup, sizeof(g_CommandGroup));
    RegConsoleCmd(WARP_COMMAND, Command_warpBots);
    RegConsoleCmd("sm_wbs", Command_warpBots);
    AutoExecConfig(true, "sm_warpbots");
}

public void OnFlagsChanged(ConVar convar, const char[] oldValue, const char[] newValue) {
    UpdateFlags(convar);
}

void UpdateFlags(ConVar convar) {
    // Leave room beyond 26 letters so a truncated value cannot look valid.
    char value[32];
    convar.GetString(value, sizeof(value));
    if (!value[0]) {
        g_RequiredFlags = 0;
        return;
    }

    int consumed;
    int flags = ReadFlagString(value, consumed);
    if (!flags || consumed > 26 || value[consumed] != '\0') {
        g_RequiredFlags = ADMFLAG_ROOT;
        LogError("Invalid sm_warpbots_flags. Defaulting to Root unless overridden.");
        return;
    }
    g_RequiredFlags = flags;
}

public Action Command_warpBots(int client, int args) {
    if (!client) {
        PrintToServer("[SM] Unable to execute this command from the server console!");
        return Plugin_Handled;
    }
    if (!IsClientInGame(client)) {
        return Plugin_Handled;
    }

    // Apply the original command's group and command overrides to both names.
    // Ignore the zero flags from RegConsoleCmd when looking up command access.
    int flags = g_RequiredFlags;
    GetCommandOverride(g_CommandGroup, Override_CommandGroup, flags);
    if (!CheckCommandAccess(client, WARP_COMMAND, flags, true)) {
        ReplyToCommand(client, "[SM] %t.", "No Access");
        return Plugin_Handled;
    }

    float clientPos[3];
    GetEntPropVector(client, Prop_Data, "m_vecOrigin", clientPos);

    bool botFound = false;
    for (int i = 1; i <= MaxClients; i++) {
        if (!IsClientInGame(i)) continue;
        if (!IsFakeClient(i)) continue;
        if (GetClientTeam(i) != TEAM_SURVIVOR) continue;

        // V1.1: Check if bot is incapacitated, alive, or hanging
        bool isIncapacitated = GetEntProp(i, Prop_Send, "m_isIncapacitated") > 0;
        bool isHanging = GetEntProp(i, Prop_Send, "m_isHangingFromLedge") == 1;

        if (!IsPlayerAlive(i) && !isIncapacitated && !isHanging) continue;

        // V1.2: If bot is hanging, make them drop first
        if (isHanging) {
            SetEntProp(i, Prop_Send, "m_isHangingFromLedge", 0);
        }

        TeleportEntity(i, clientPos, NULL_VECTOR, NULL_VECTOR);
        ReplyToCommand(client, "[SM] Teleported %N to you.", i);
        botFound = true;
    }

    if (!botFound) {
        ReplyToCommand(client, "[SM] Could not find any bots to teleport.");
    }

    return Plugin_Handled;
}
