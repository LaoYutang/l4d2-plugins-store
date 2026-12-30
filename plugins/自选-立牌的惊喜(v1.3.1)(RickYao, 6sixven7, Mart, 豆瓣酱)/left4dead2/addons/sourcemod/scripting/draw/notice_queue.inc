// Each recipient has a bounded priority queue. Equal levels keep arrival order.
void EnqueueNotice(int client, const NoticeItem item)
{
    bool live = IsLiveTick(item.eventId);
    if (!g_Current[client].mask || (item.level == 4 && g_Current[client].level < 4)
        || (IsLiveTick(g_Current[client].eventId) && item.level >= g_Current[client].level)
        || (live && item.level > g_Current[client].level))
    {
        BeginNotice(client, item);
        return;
    }
    // A start message describes a live countdown and must never play after it ends.
    if (live || item.eventId == Ev_BombStart || item.eventId == Ev_JerkStart) return;
    if (g_Waiting[client] == null) g_Waiting[client] = new ArrayList(sizeof(NoticeItem));
    ArrayList queue = g_Waiting[client];
    NoticeItem other;
    int index, lowest = -1;
    for (int i = queue.Length - 1; i >= 0; i--)
    {
        queue.GetArray(i, other);
        if (other.expires <= GetGameTime()) queue.Erase(i);
    }
    if (queue.Length >= g_QueueLimit.IntValue)
    {
        queue.GetArray(queue.Length - 1, other);
        lowest = other.level;
        if (item.level < lowest) return;
        for (int i = 0; i < queue.Length; i++)
        {
            queue.GetArray(i, other);
            if (other.level == lowest) { queue.Erase(i); break; }
        }
    }
    while (index < queue.Length)
    {
        queue.GetArray(index, other);
        if (other.level < item.level) break;
        index++;
    }
    other = item;
    other.expires = GetGameTime() + g_QueueAge.FloatValue;
    if (index == queue.Length) queue.PushArray(other);
    else
    {
        queue.ShiftUp(index);
        queue.SetArray(index, other);
    }
}

// -1 clears all events, -2 clears only the lock module.
bool NoticeMatches(int ev, int filter)
{
    return filter == -1 || ev == filter || (filter == -2 && IsLockEvent(ev));
}

void ClearDrawNotices(int filter = -1)
{
    for (int ev = 0; ev < Ev_Count; ev++)
        if (NoticeMatches(ev, filter)) g_Batches[ev].total = 0;
    for (int i = 1; i <= MaxClients; i++)
    {
        if (g_Current[i].mask && NoticeMatches(g_Current[i].eventId, filter)) EndNotice(i);
        ArrayList queue = g_Waiting[i];
        if (queue == null) continue;
        if (filter == -1) { queue.Clear(); continue; }
        NoticeItem item;
        for (int j = queue.Length - 1; j >= 0; j--)
        {
            queue.GetArray(j, item);
            if (NoticeMatches(item.eventId, filter)) queue.Erase(j);
        }
    }
}

public Action RunNoticeQueues(Handle timer)
{
    float now = GetGameTime();
    for (int i = 1; i <= MaxClients; i++)
    {
        ArrayList queue = g_Waiting[i];
        if (!g_Current[i].mask && (queue == null || !queue.Length)) continue;
        if (!Human(i)) continue;
        if (g_Current[i].mask)
        {
            if (now >= g_Current[i].expires) EndNotice(i);
            else if ((g_Current[i].mask & 4) && now >= g_NextRefresh[i])
            {
                PrintCenterText(i, "%s", g_Current[i].center);

                g_NextRefresh[i] = now + 0.5;
            }
        }
        if (queue == null || g_Current[i].mask) continue;
        NoticeItem item;
        while (queue.Length)
        {
            queue.GetArray(0, item);
            queue.Erase(0);
            if (item.expires > now && NoticeAllowed(item.eventId))
            {
                BeginNotice(i, item);
                break;
            }
        }
    }
    return Plugin_Continue;
}
