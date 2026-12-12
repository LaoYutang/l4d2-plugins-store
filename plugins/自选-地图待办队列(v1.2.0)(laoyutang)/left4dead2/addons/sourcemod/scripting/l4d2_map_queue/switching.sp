// Runtime lifecycle and fallback handlers for l4d2_map_queue.sp.

int GetFinaleChangeType()
{
	// Reject partial numbers and overflow instead of truncating e.g. "8.5" to 8.
	char value[32];
	g_cvFinaleChangeType.GetString(value, sizeof(value));
	if (strlen(value) == sizeof(value) - 1)
		return FINALE_ALL;
	TrimString(value);
	int mask;
	for (int i = 0; value[i]; i++)
	{
		if (value[i] < '0' || value[i] > '9')
			return FINALE_ALL;
		mask = mask * 10 + (value[i] - '0');
		if (mask > FINALE_ALL)
			return FINALE_ALL;
	}
	return mask ? mask : FINALE_ALL;
}

void RecordFinaleSignal(int signal)
{
	// Only victory events and sent stats are replayable by a late runafter.
	// A lobby notification is a one-shot opportunity while it is intercepted.
	if (signal != FINALE_LOBBY)
		g_FinaleSignals |= signal;
	if (!g_FinaleTrigger && (GetFinaleChangeType() & signal))
	{
		g_FinaleTrigger = signal;
		LogMessage("[MapQueue] selected finale trigger=%d map_serial=%d op=%d", signal, g_MapSerial, g_OperationSerial);
	}
}

void ObserveFinaleEvent(const char[] source, int signal)
{
	if (g_MapChanging || !IsSupportedMode() || !L4D_IsMissionFinalMap())
		return;
	if (!(g_FinaleSignals & signal))
		LogMessage("[MapQueue] finale signal: source=%s map_serial=%d op=%d", source, g_MapSerial, g_OperationSerial);
	RecordFinaleSignal(signal);
	// Stats won earlier in this frame. Its deferred callback owns the switch.
	if (g_FinaleTrigger == FINALE_STATS && g_State != QueueState_Paused)
		QueueCompletionFrame();
	else
		ProcessFinale();
}

Action Message_Stats(UserMsg id, BfRead message, const int[] players, int count, bool reliable, bool init)
{
	if (!g_MapChanging && IsSupportedMode() && L4D_IsMissionFinalMap())
	{
		if (!g_StatsSeen)
			LogMessage("[MapQueue] stats observed: map_serial=%d op=%d", g_MapSerial, g_OperationSerial);
		g_StatsSeen = true;
	}
	return Plugin_Continue;
}

void Message_StatsPost(UserMsg id, bool sent)
{
	if (sent && g_StatsSeen && !g_MapChanging)
	{
		RecordFinaleSignal(FINALE_STATS);
		// Paused queues release map_changer. Its post hook may unload the map
		// before our deferred frame; persist this completion quietly now.
		// There is no target to prepare, SDK call, or outbound usermessage.
		if (g_State == QueueState_Paused)
		{
			TryCompleteCampaign(true);
			return;
		}
		if (IsAutomationActive())
			QueueCompletionFrame();
	}
}

void QueueCompletionFrame()
{
	DataPack pack = new DataPack();
	pack.WriteCell(g_MapSerial);
	pack.WriteCell(g_OperationSerial);
	RequestFrame(Frame_CompleteCampaign, pack);
}

void Frame_CompleteCampaign(any data)
{
	DataPack pack = view_as<DataPack>(data);
	pack.Reset();
	int mapSerial = pack.ReadCell();
	int operationSerial = pack.ReadCell();
	delete pack;
	if (mapSerial != g_MapSerial || operationSerial != g_OperationSerial || g_MapChanging || g_ShuttingDown)
		return;
	ProcessFinale(true);
}

Action Message_VotePass(UserMsg id, BfRead message, const int[] players, int count, bool reliable, bool init)
{
	// VotePass carries team, success token and parameter. DisconnectToLobby
	// itself provides no dependable reason. Neither callvote nor a generic
	// successful vote proves that players chose to leave.
	if (g_MapChanging || g_ShuttingDown || !g_Initialized || BfGetNumBytesLeft(message) < 2)
		return Plugin_Continue;
	BfReadByte(message);
	char token[64];
	if (BfReadString(message, token, sizeof(token)) < 0 || !StrEqual(token, "#L4D_vote_passed_return_to_lobby"))
		return Plugin_Continue;

	g_LobbyVotePassed = true;
	// A vote can precede the stats frame or even victory. In the latter case
	// preserve the unfinished campaign itself, and release map_changer too.
	if (!g_FinaleHandled && !g_SwitchPending && g_FinaleSignals)
		TryCompleteCampaign(true);
	if (IsAutomationActive())
		StopAndRequeueActive("回大厅投票通过，后续待办已保留。", true);
	return Plugin_Continue;
}

Action Message_Lobby(UserMsg id, BfRead message, const int[] players, int count, bool reliable, bool init)
{
	if (!g_Initialized || !g_cvEnable.BoolValue || g_MapChanging || g_ShuttingDown || !IsAutomationActive()
		|| g_LobbyVotePassed || !IsSupportedMode() || !L4D_IsMissionFinalMap() || (!g_FinaleSignals && !g_StatsSeen))
		return Plugin_Continue;
	// Protect an already reserved switch (including run/skip) or a stats
	// trigger still waiting for its frame. Only bit 8 can initiate a lobby
	// fallback or end an event delay early.
	if (!g_SwitchPending && g_FinaleTrigger != FINALE_STATS && !(GetFinaleChangeType() & FINALE_LOBBY))
	{
		if (!g_FinaleTrigger && g_FinaleSignals && g_State != QueueState_Paused)
		{
			if (!g_FinaleHandled)
				TryCompleteCampaign(true);
			if (g_State == QueueState_Delay)
				StopAndRequeueActive("回厅前未收到选定的换图信号，后续待办已保留。", true);
		}
		return Plugin_Continue;
	}
	// Preserve the complete bitbuffer byte payload, without assuming a reason
	// string format. Oversized messages pass through rather than being damaged.
	int length = BfGetNumBytesLeft(message);
	if (length < 0 || length > LOBBY_PAYLOAD_LENGTH || g_LobbyNotices.Length >= MAX_LOBBY_NOTICES)
	{
		LogError("[MapQueue] lobby fallback declined: payload=%d buffered=%d", length, g_LobbyNotices.Length);
		return Plugin_Continue;
	}
	LobbyNotice notice;
	notice.length = length;
	notice.mapSerial = g_MapSerial;
	notice.flags = (reliable ? USERMSG_RELIABLE : 0) | (init ? USERMSG_INITMSG : 0);
	for (int i = 0; i < count && notice.count < sizeof(notice.serials); i++)
	{
		int client = players[i];
		if (client > 0 && client <= MaxClients && IsClientConnected(client) && !IsFakeClient(client))
			notice.serials[notice.count++] = GetClientSerial(client);
	}
	if (notice.count == 0)
		return Plugin_Continue;
	for (int i = 0; i < length; i++)
		notice.bytes[i] = BfReadByte(message);

	// Validate against the existing catalog here; mission SDK calls and all
	// notifications/level changes are deferred until the message hook exits.
	if (!g_SwitchPending)
	{
		if (!g_FinaleTrigger)
			RecordFinaleSignal(FINALE_LOBBY);
		if (!g_FinaleHandled && !TryCompleteCampaign(true))
			return Plugin_Continue;
	}
	if (g_State == QueueState_Delay && !AdvanceQueue(true, true))
	{
		// We cannot hold a lobby notice until the mode becomes ready.
		if (g_State == QueueState_Delay && !g_WaitingForHumans)
			StopAndRequeueActive("回厅时游戏模式尚未就绪，后续待办已保留。", true);
		return Plugin_Continue;
	}
	if (g_State != QueueState_Running || !g_HasActive || !g_SwitchPending)
		return Plugin_Continue;
	MapEntry resolved;
	char error[256];
	if (!ResolveMapEntry(g_Active.map, resolved, error, sizeof(error)))
	{
		LogError("[MapQueue] lobby fallback invalid target: %s", error);
		return Plugin_Continue;
	}
	g_LobbyNotices.PushArray(notice);
	LogMessage("[MapQueue] lobby held: target=%s attempt=%d map_serial=%d op=%d", g_ExpectedMap, g_SwitchAttempts, g_MapSerial, g_OperationSerial);
	return Plugin_Handled;
}

void QueueLobbyRestore()
{
	if (g_LobbyNotices == null || g_LobbyNotices.Length == 0 || g_LobbyRestoreQueued || g_MapChanging)
		return;
	g_LobbyRestoreQueued = true;
	RequestFrame(Frame_RestoreLobby);
}

void Frame_RestoreLobby(any data)
{
	g_LobbyRestoreQueued = false;
	// A replacement run/skip can take over the same held notice before this
	// frame executes. Do not send players to the lobby during its new request.
	if (!g_SwitchPending)
		RestoreLobbyNotices();
}

void RestoreLobbyNotices()
{
	if (g_LobbyNotices == null)
		return;
	LobbyNotice notice;
	int players[MAXPLAYERS + 1];
	for (int n = 0; n < g_LobbyNotices.Length; n++)
	{
		g_LobbyNotices.GetArray(n, notice);
		if (notice.mapSerial != g_MapSerial || g_MapChanging)
			continue;
		int count;
		for (int i = 0; i < notice.count; i++)
		{
			int client = GetClientFromSerial(notice.serials[i]);
			if (client > 0 && IsClientConnected(client) && !IsFakeClient(client))
				players[count++] = client;
		}
		if (count == 0)
			continue;
		Handle output = StartMessageEx(g_umLobby, players, count, notice.flags | USERMSG_BLOCKHOOKS);
		if (output != null)
		{
			for (int i = 0; i < notice.length; i++)
				BfWriteByte(output, notice.bytes[i]);
			EndMessage();
			LogMessage("[MapQueue] held lobby restored: recipients=%d bytes=%d map_serial=%d", count, notice.length, g_MapSerial);
		}
	}
	DiscardLobbyNotices();
}

void DiscardLobbyNotices()
{
	if (g_LobbyNotices != null)
		g_LobbyNotices.Clear();
	g_LobbyRestoreQueued = false;
}

Action Timer_ConfirmSwitch(Handle timer, any data)
{
	if (timer != g_hConfirmTimer || data != g_OperationSerial)
		return Plugin_Stop;
	if (g_SwitchDeadline != 0 && GetTime() >= g_SwitchDeadline)
	{
		// The current callback closes its own timer; a retry creates a new one.
		g_hConfirmTimer = null;
		CheckSwitchRequest();
		return Plugin_Stop;
	}
	return Plugin_Continue;
}

void CheckSwitchRequest()
{
	if (g_ShuttingDown || g_MapChanging || !g_SwitchPending || g_SwitchAttempts == 0
		|| g_SwitchDeadline == 0 || GetTime() < g_SwitchDeadline)
		return;
	if (g_State != QueueState_Running || !g_HasActive || !g_cvEnable.BoolValue)
	{
		CancelAllTimers(true);
		return;
	}
	if (g_SwitchAttempts < 2)
	{
		LogMessage("[MapQueue] switch not started; trying fallback: target=%s map_serial=%d op=%d", g_ExpectedMap, g_MapSerial, g_OperationSerial);
		SwitchToActiveMap(g_SwitchAllowEmpty, true);
	}
	else
		StopAndRequeueActive("切图请求未生效，队列已停止；尚未进入的项目已放回队首。");
}

void ConfirmLoadedMap()
{
	if (g_SwitchPending)
	{
		char actual[MAP_NAME_LENGTH];
		GetCurrentMap(actual, sizeof(actual));
		if (StrEqual(actual, g_ExpectedMap, false))
			LogMessage("[MapQueue] target loaded: target=%s attempt=%d map_serial=%d op=%d", actual, g_SwitchAttempts, g_MapSerial, g_OperationSerial);
		else
			LogMessage("[MapQueue] external map change cancelled confirmation: expected=%s actual=%s; keeping existing queue rules", g_ExpectedMap, actual);
	}
	CancelAllTimers();
	DiscardLobbyNotices();
}

int CountConnectedHumans()
{
	int count;
	for (int client = 1; client <= MaxClients; client++)
		if (IsClientConnected(client) && !IsFakeClient(client))
			count++;
	return count;
}

void WaitForQueuePlayers(bool fallback)
{
	delete g_hAdvanceTimer;
	if (g_WaitingForHumans)
		return;
	g_WaitingForHumans = true;
	g_WaitingFallback = fallback;
	LogMessage("[MapQueue] waiting for players: active=%s pending=%d map_serial=%d op=%d connected=%d ingame=%d",
		g_HasActive ? g_Active.map : "-", g_Queue.Length, g_MapSerial, g_OperationSerial, CountConnectedHumans(), CountHumanPlayers());
}

void QueuePlayerResume()
{
	if (!g_WaitingForHumans || g_PlayerResumeQueued || !g_Initialized || !g_cvEnable.BoolValue
		|| g_ShuttingDown || g_MapChanging || !g_ModeReady || CountHumanPlayers() == 0)
		return;
	g_PlayerResumeQueued = true;
	DataPack pack = new DataPack();
	pack.WriteCell(g_MapSerial);
	pack.WriteCell(g_OperationSerial);
	RequestFrame(Frame_ResumeQueueForPlayers, pack);
}

void Frame_ResumeQueueForPlayers(any data)
{
	DataPack pack = view_as<DataPack>(data);
	pack.Reset();
	int mapSerial = pack.ReadCell();
	int operationSerial = pack.ReadCell();
	delete pack;
	if (mapSerial != g_MapSerial || operationSerial != g_OperationSerial)
		return;
	g_PlayerResumeQueued = false;
	if (!g_WaitingForHumans || !g_Initialized || !g_cvEnable.BoolValue || g_ShuttingDown
		|| g_MapChanging || !g_ModeReady || CountHumanPlayers() == 0)
		return;
	LogMessage("[MapQueue] players returned: map_serial=%d op=%d connected=%d ingame=%d",
		g_MapSerial, g_OperationSerial, CountConnectedHumans(), CountHumanPlayers());
	if (g_State == QueueState_Delay)
		AdvanceQueue(g_WaitingFallback);
	else if (g_State == QueueState_Running && g_SwitchPending && g_SwitchAttempts == 0)
		SwitchToActiveMap(g_SwitchAllowEmpty, g_SwitchFallback);
}

void LogQueueStop(const char[] reason)
{
	char map[MAP_NAME_LENGTH];
	char state[16];
	GetCurrentMap(map, sizeof(map));
	GetQueueStateName(g_State, state, sizeof(state));
	LogMessage("[MapQueue] stop: reason=%s state=%s active=%s pending=%d map=%s map_serial=%d op=%d connected=%d ingame=%d",
		reason, state, g_HasActive ? g_Active.map : "-", g_Queue.Length, map, g_MapSerial, g_OperationSerial, CountConnectedHumans(), CountHumanPlayers());
}

void ResetFinaleContext()
{
	g_FinaleSignals = 0;
	g_FinaleTrigger = 0;
	g_StatsSeen = false;
	g_LobbyVotePassed = false;
	g_FinaleHandled = false;
	g_IgnoreFinaleUntilMapStart = false;
}

Action Event_QueueRoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	g_RoundEnded = true;
	return Plugin_Continue;
}

void ResetQueueRoundContext(bool preEntity = false)
{
	if (g_FirstRound || (!preEntity && !g_RoundEnded) || g_MapChanging)
		return;
	g_RoundEnded = false;
	if (g_State == QueueState_Delay || g_SwitchPending)
	{
		if (g_SwitchPending)
			RequeueActiveInMemory();
		g_State = g_Queue.Length > 0 ? QueueState_Armed : QueueState_Stopped;
		CancelAllTimers();
		DiscardLobbyNotices();
		if (!SaveQueueState())
			StopAndRequeueActive("原地重开后的队列保存失败，队列已停止。");
	}
	else
		g_OperationSerial++;
	ResetFinaleContext();
	SyncMapChangerControl();
}

Action Event_QueueRoundStartPre(Event event, const char[] name, bool dontBroadcast)
{
	ResetQueueRoundContext(true);
	return Plugin_Continue;
}

Action Event_QueueRoundStart(Event event, const char[] name, bool dontBroadcast)
{
	ResetQueueRoundContext();
	g_FirstRound = false;
	g_RoundEnded = false;
	return Plugin_Continue;
}

bool IsSafeCommandMap(const char[] map)
{
	if (!map[0])
		return false;
	for (int i = 0; map[i]; i++)
	{
		int c = map[i];
		if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.'))
			return false;
	}
	return true;
}
