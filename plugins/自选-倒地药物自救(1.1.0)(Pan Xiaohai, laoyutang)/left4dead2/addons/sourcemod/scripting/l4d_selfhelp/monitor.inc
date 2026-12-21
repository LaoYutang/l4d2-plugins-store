// 每次交接都从零开始。帧请求按 userid 和代次识别，定时器还要核对当前句柄。
int Generation[MAXPLAYERS+1];
int LastBotUserId[MAXPLAYERS+1];
bool HumanInControl[MAXPLAYERS+1];
Handle RetryTimers[MAXPLAYERS+1];
Handle WatchTimers[MAXPLAYERS+1];
Handle HintTimers[MAXPLAYERS+1];
Handle Timers[MAXPLAYERS+1];

bool IsLiveSurvivor(int client)
{
	return IsClientInGame(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

bool IsLiveAttacker(int attacker)
{
	return attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker)
		&& GetClientTeam(attacker) == 3 && IsPlayerAlive(attacker);
}

int GetPinType(int client, int &attacker)
{
	attacker = GetEntPropEnt(client, Prop_Send, "m_tongueOwner");
	if (IsLiveAttacker(attacker)) return INCAP_GRAB;
	attacker = GetEntPropEnt(client, Prop_Send, "m_pounceAttacker");
	if (IsLiveAttacker(attacker)) return INCAP_POUNCE;
	if (L4D2Version)
	{
		attacker = GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker");
		if (IsLiveAttacker(attacker)) return INCAP_RIDE;
		attacker = GetEntPropEnt(client, Prop_Send, "m_pummelAttacker");
		if (IsLiveAttacker(attacker)) return INCAP_PUMMEL;
	}
	attacker = 0;
	return 0;
}

int CurrentHelpType(int client, int &attacker)
{
	// 挂边也有倒地标记。倒地时保留仍在控制本人的特感。
	int pin = GetPinType(client, attacker);
	if (IsPlayerGrapEdge(client)) return INCAP_EDGEGRAB;
	if (IsPlayerIncapped(client)) return INCAP;
	return pin;
}

bool BotNeededHelp(int bot)
{
	if (!bot || !IsClientInGame(bot) || !IsFakeClient(bot)) return false;
	int attacker;
	if (CurrentHelpType(bot, attacker)) return true;

	// 交接事件到来时 Bot 可能已经退场，属性已被清空。只认仍在等待或监听的异常事件。
	if (IsLiveSurvivor(bot) || (WatchTimers[bot] == null && Timers[bot] == null)) return false;
	return IncapType[bot] == INCAP || IncapType[bot] == INCAP_EDGEGRAB || IsLiveAttacker(Attacker[bot]);
}

public void Event_Replace(Handle event, const char[] name, bool dontBroadcast)
{
	int userid = GetEventInt(event, "player");
	int player = GetClientOfUserId(userid);
	int botId = GetEventInt(event, "bot");
	int bot = GetClientOfUserId(botId);
	bool takeover = StrEqual(name, "bot_player_replace");
	// 同一对玩家、相同方向的重复通知，不能重置刚收到的事件或读条。
	if (player && botId && LastBotUserId[player] == botId && HumanInControl[player] == takeover) return;

	bool retry = player && takeover && BotNeededHelp(bot);
	if (bot) ResetHelp(bot);
	if (!player) return;
	ResetHelp(player);
	LastBotUserId[player] = botId;
	HumanInControl[player] = takeover;
	if (!takeover) return;

	DataPack request = new DataPack();
	request.WriteCell(userid);
	request.WriteCell(Generation[player]);
	request.WriteFloat(retry ? GetGameTime() + 0.5 : 0.0);
	RequestFrame(RestoreHelp, request);
}

public void RestoreHelp(DataPack request)
{
	request.Reset();
	int userid = request.ReadCell();
	int generation = request.ReadCell();
	float deadline = request.ReadFloat();
	delete request;

	int client = GetClientOfUserId(userid);
	if (client && Generation[client] == generation)
		CheckTakeover(client, userid, deadline);
}

public Action RetryHelp(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (!client || RetryTimers[client] != timer) return Plugin_Stop;
	RetryTimers[client] = null;
	CheckTakeover(client, userid, 0.0);
	return Plugin_Stop;
}

// 仅当真人有效、属性尚未同步时允许复查。Bot 的状态不能直接开启监听。
void CheckTakeover(int client, int userid, float deadline)
{
	if (!IsLiveSurvivor(client) || IsFakeClient(client)) return;
	if (GameMode == 2 && !GetConVarInt(l4d_selfhelp_versus)) return;
	int attacker;
	int type = CurrentHelpType(client, attacker);
	if (!type)
	{
		float remaining = deadline - GetGameTime();
		if (remaining > 0.0)
			RetryTimers[client] = CreateTimer(remaining, RetryHelp, userid, TIMER_FLAG_NO_MAPCHANGE);
		return;
	}

	Attacker[client] = attacker;
	IncapType[client] = type;
	QueueHelp(client);
}

void CancelRestore(int client)
{
	Generation[client]++;
	delete RetryTimers[client];
}

void QueueHelp(int client)
{
	// 常规事件若先到达，就由该事件按原延时启动，避免交接回调再次排队。
	CancelRestore(client);
	Handle setting;
	switch (IncapType[client])
	{
		case INCAP: setting = l4d_selfhelp_incap;
		case INCAP_EDGEGRAB: setting = l4d_selfhelp_edgegrab;
		case INCAP_GRAB: setting = l4d_selfhelp_grab;
		case INCAP_POUNCE: setting = l4d_selfhelp_pounce;
		case INCAP_RIDE: setting = l4d_selfhelp_ride;
		case INCAP_PUMMEL: setting = l4d_selfhelp_pummel;
		default: return;
	}
	if (GetConVarInt(setting) <= 0) return;

	int userid = GetClientUserId(client);
	if (WatchTimers[client] == null)
		WatchTimers[client] = CreateTimer(GetConVarFloat(l4d_selfhelp_delay), WatchPlayer, userid, TIMER_FLAG_NO_MAPCHANGE);
	if (HintTimers[client] == null)
		HintTimers[client] = CreateTimer(GetConVarFloat(l4d_selfhelp_hintdelay), AdvertisePills, userid, TIMER_FLAG_NO_MAPCHANGE);
}

bool NeedsHelp(int client)
{
	if (!IsLiveSurvivor(client)) return false;
	if (Attacker[client] != 0)
	{
		int attacker;
		GetPinType(client, attacker);
		if (attacker != Attacker[client]) Attacker[client] = 0;
	}
	return IsPlayerIncapped(client) || IsPlayerGrapEdge(client) || Attacker[client] != 0;
}

public Action WatchPlayer(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (!client || WatchTimers[client] != timer) return Plugin_Stop;
	WatchTimers[client] = null;
	if (Timers[client] != null || !NeedsHelp(client)) return Plugin_Stop;
	HelpOhterState[client] = HelpState[client] = STATE_NONE;
	Timers[client] = CreateTimer(1.0/TICKS, PlayerTimer, userid, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	return Plugin_Stop;
}

public Action AdvertisePills(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (!client || HintTimers[client] != timer) return Plugin_Stop;
	HintTimers[client] = null;
	if (NeedsHelp(client) && CanSelfHelp(client))
		PrintHintText(client, "[提示] 按住 Ctrl 键,使用药物自救.");
	return Plugin_Stop;
}

void ResetProgress(int client)
{
	if (L4D2Version && (HelpState[client] == STATE_SELFHELP || HelpOhterState[client] == STATE_SELFHELP)
		&& IsClientInGame(client))
		KillProgressBar(client);
	HelpOhterState[client] = HelpState[client] = STATE_NONE;
	HelpStartTime[client] = 0.0;
}

void ResetHelp(int client)
{
	CancelRestore(client);
	LastBotUserId[client] = 0;
	delete WatchTimers[client];
	delete HintTimers[client];
	delete Timers[client];
	Attacker[client] = 0;
	IncapType[client] = 0;
	ResetProgress(client);
}

public void Event_Revived(Handle event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "subject"));
	if (!client) return;
	if (IncapType[client] == INCAP || IncapType[client] == INCAP_EDGEGRAB)
		ResetHelp(client);
	else
		CancelRestore(client);
}

public void Event_Death(Handle event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	if (client) ResetHelp(client);
}

public void OnClientDisconnect(int client)
{
	ResetHelp(client);
}

public void OnMapEnd()
{
	reset();
}

void reset()
{
	for (int client = 1; client <= MaxClients; client++)
		ResetHelp(client);
}
