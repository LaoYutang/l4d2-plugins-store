void EndNotice(int client)
{
    int mask = g_Current[client].mask;
    g_Current[client].mask = 0;
    if (!mask || !IsClientInGame(client)) return;
    if (mask & 2) PrintHintText(client, " ");
    if (mask & 4) PrintCenterText(client, " ");
}

void BeginNotice(int client, const NoticeItem item)
{
    EndNotice(client);
    g_Current[client] = item;
    if (item.eventId == Ev_LockMembers || item.eventId == Ev_PriorityMembers)
        RenderRosterSummary(client, g_Current[client]);
    float duration = item.level >= 3 ? g_ImportantTime.FloatValue : g_NormalTime.FloatValue;
    if (IsLiveTick(item.eventId)) duration = 0.9;
    g_Current[client].expires = GetGameTime() + duration;
    if ((item.eventId == Ev_BombStart || item.eventId == Ev_JerkStart) && item.expires < g_Current[client].expires)
        g_Current[client].expires = item.expires;
    if (item.mask & 2) PrintHintText(client, "%s", g_Current[client].hint);
    if (item.mask & 4) PrintCenterText(client, "%s", g_Current[client].center);
    g_NextRefresh[client] = GetGameTime() + 0.5;
}
