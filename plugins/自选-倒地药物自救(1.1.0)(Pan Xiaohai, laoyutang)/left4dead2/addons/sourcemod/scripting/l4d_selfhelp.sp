#pragma semicolon 1
#include <sourcemod>
#include <sdktools>

#define PLUGIN_VERSION "1.1.0"

public Plugin:myinfo =
{
	name = "Self Help ",
	author = "Pan Xiaohai, laoyutang",
	description = " ",
	version = PLUGIN_VERSION,
}

#include "l4d_selfhelp/selfhelp.inc"

void SetSelfHelpTempHealth(int client, int health)
{
	int buffer = FindSendPropInfo("CTerrorPlayer", "m_healthBuffer");
	SetEntDataFloat(client, buffer, float(health), true);
	// 从本次起身开始衰减，避免沿用旧虚血的计时。
	SetEntPropFloat(client, Prop_Send, "m_healthBufferTime", GetGameTime());
	SetEntityHealth(client, 1);
}

void ReviveClientWithKit(int client)
{
	int reviveCount = FindSendPropInfo("CTerrorPlayer", "m_currentReviveCount");

	CheatCommand(client, "give", "health", "");
	SetEntData(client, reviveCount, 0, 1);

	int health = g_KitHealth.IntValue;
	if (g_KitTemp.IntValue == 1)
	{
		SetSelfHelpTempHealth(client, health);
		return;
	}

	int buffer = FindSendPropInfo("CTerrorPlayer", "m_healthBuffer");
	SetEntDataFloat(client, buffer, 0.0, true);
	SetEntityHealth(client, health);
	SetPlayerStatus(client);
}
