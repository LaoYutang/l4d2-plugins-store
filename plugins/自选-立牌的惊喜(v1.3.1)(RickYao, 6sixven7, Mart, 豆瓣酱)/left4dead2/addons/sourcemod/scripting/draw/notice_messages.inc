// Format only the template. User-supplied names are inserted as plain strings.
void RenderNotice(const char[] channel, char[] result, int size, const char[] player,
    const char[] detail, const char[] extra, int count)
{
    g_Templates.GetString(channel, result, size);
    char number[16];
    IntToString(count, number, sizeof(number));
    ReplaceString(result, size, "{count}", number);
    ReplaceString(result, size, "{amount}", number);
    ReplaceString(result, size, "{credits}", detail);
    ReplaceString(result, size, "{boss}", detail);
    ReplaceString(result, size, "{target}", extra);
    ReplaceString(result, size, "{admin}", player);
    if (StrContains(result, "{duration}") >= 0 || StrContains(result, "{damage}") >= 0)
    {
        char hp[16], duration[16];
        IntToString(g_BurstDamage.IntValue, hp, sizeof(hp));
        IntToString(g_BurstDuration.IntValue, duration, sizeof(duration));
        ReplaceString(result, size, "{damage}", hp);
        ReplaceString(result, size, "{duration}", duration);
    }
    ReplaceString(result, size, "{seconds}", extra);
    ReplaceString(result, size, "{reason}", extra);
    ReplaceString(result, size, "{prize}", detail);
    ReplaceString(result, size, "{detail}", detail);
    ReplaceString(result, size, "{extra}", extra);
    ReplaceString(result, size, "{player}", player);
}

void Notice(int ev, int actor = 0, const char[] detail = "", const char[] extra = "", int count = 0,
    int channels = 7, const char[] groupName = "")
{
    if (!NoticeAllowed(ev)) return;
    int mask = NoticeChannels(ev) & channels;
    if (!mask || !g_Templates.JumpToKey(g_EventKeys[ev])) return;
    NoticeItem item;
    item.eventId = ev;
    item.mask = mask & 6;
    item.level = g_Templates.GetNum("priority");
    if (ev == Ev_BombStart || ev == Ev_JerkStart) item.expires = GetGameTime() + StringToFloat(extra);
    int audience = ev >= Ev_Chapter ? 0 : g_Templates.GetNum("audience");
    char name[96], chat[256], colored[112];
    if (groupName[0]) strcopy(name, sizeof(name), groupName);
    else if (actor > 0 && IsClientInGame(actor)) GetClientName(actor, name, sizeof(name));
    if (mask & 1)
    {
        if (g_Color.BoolValue && name[0]) Format(colored, sizeof(colored), "\x05%s\x01", name);
        else strcopy(colored, sizeof(colored), name);
        RenderNotice("chat", chat, sizeof(chat), colored, detail, extra, count);
    }
    if (mask & 2) RenderNotice("hint", item.hint, sizeof(item.hint), name, detail, extra, count);
    if (mask & 4) RenderNotice("center", item.center, sizeof(item.center), name, detail, extra, count);
    g_Templates.GoBack();
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!Human(i) || (audience == 0 && i != actor) || (audience == 2 && GetClientTeam(i) != 2)
            || (audience == 3 && GetUserAdmin(i) == INVALID_ADMIN_ID)) continue;
        if (mask & 1)
        {
            if (g_Color.BoolValue) PrintToChat(i, "\x04" ... CHAT_TAG ... "\x01%s", chat);
            else PrintToChat(i, CHAT_TAG ... "%s", chat);
        }
        if (item.mask) EnqueueNotice(i, item);
    }
}

bool PersonalNotice(int ev)
{
    if (!g_Templates.JumpToKey(g_EventKeys[ev])) return false;
    bool personal = g_Templates.GetNum("audience") == 0;
    g_Templates.GoBack();
    return personal;
}

// Queue just the event. Resolve the personal state when shown, after any intervening !lock or admin action.
void QueueRosterSummary(int ev)
{
    ClearDrawNotices(ev);
    if (!NoticeAllowed(ev)) return;
    NoticeItem item;
    item.eventId = ev;
    item.mask = NoticeChannels(ev) & 6;
    if (!item.mask || !g_Templates.JumpToKey(g_EventKeys[ev])) return;
    item.level = g_Templates.GetNum("priority");
    int audience = g_Templates.GetNum("audience");
    g_Templates.GoBack();
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!Human(i) || IsClientInKickQueue(i)) continue;
        if (audience == 0 && !IsRosterMember(ev, i)) continue;
        if (audience == 2 && GetClientTeam(i) != 2) continue;
        if (audience == 3 && GetUserAdmin(i) == INVALID_ADMIN_ID) continue;
        EnqueueNotice(i, item);
    }
}

void RenderRosterSummary(int client, NoticeItem item)
{
    int ev = item.eventId;
    if (!g_Templates.JumpToKey(g_EventKeys[ev])) return;
    bool selected = IsRosterMember(ev, client);
    bool synced = ev == Ev_LockMembers && g_SyncLocks;
    char summary[96], status[96], number[16];
    g_Templates.GetString(selected ? "status_on" : "status_off", status, sizeof(status));
    g_Templates.GetString(synced ? "summary_sync" : "summary_count", summary, sizeof(summary));
    if (!synced)
    {
        IntToString(RosterSize(ev), number, sizeof(number));
        ReplaceString(summary, sizeof(summary), "{count}", number);
    }
    if (item.mask & 2)
    {
        g_Templates.GetString("hint", item.hint, sizeof(item.hint));
        ReplaceString(item.hint, sizeof(item.hint), "{summary}", summary);
        ReplaceString(item.hint, sizeof(item.hint), "{status}", status);
    }
    if (item.mask & 4)
    {
        g_Templates.GetString("center", item.center, sizeof(item.center));
        ReplaceString(item.center, sizeof(item.center), "{summary}", summary);
        ReplaceString(item.center, sizeof(item.center), "{status}", status);
    }
    g_Templates.GoBack();
}

// Combine only identical public events triggered within the same frame.
enum struct NoticeBatch
{
    int total;
    int userid;
    char seconds[24];
}
NoticeBatch g_Batches[Ev_Count];

public void EmitNoticeBatch(any ev)
{
    int count = g_Batches[ev].total;
    if (!count) return;
    g_Batches[ev].total = 0;
    int client = GetClientOfUserId(g_Batches[ev].userid);
    if (count == 1 && !client) return;
    char label[48];
    if (count > 1) Format(label, sizeof(label), "%d 人", count);
    Notice(ev, client, "打胶", g_Batches[ev].seconds, count, 7, label);
}

void JerkNotice(int ev, int client, const char[] seconds = "")
{
    if (!NoticeAllowed(ev) || !NoticeChannels(ev)) return;
    if (!g_Merge.BoolValue || PersonalNotice(ev))
    {
        Notice(ev, client, "打胶", seconds);
        return;
    }
    if (g_Batches[ev].total && !StrEqual(seconds, g_Batches[ev].seconds)) EmitNoticeBatch(ev);
    if (!g_Batches[ev].total)
    {
        g_Batches[ev].userid = GetClientUserId(client);
        strcopy(g_Batches[ev].seconds, sizeof(g_Batches[].seconds), seconds);
        RequestFrame(EmitNoticeBatch, ev);
    }
    g_Batches[ev].total++;
}

void CountdownNotice(int client, DrawCountdown kind, float seconds, bool start)
{
    if (!start && (g_LastSeconds.IntValue == 0 || seconds > g_LastSeconds.FloatValue + 0.01)) return;
    char value[24];
    Format(value, sizeof(value), "%.1f", seconds);
    if (kind == Countdown_Jerk) JerkNotice(start ? Ev_JerkStart : Ev_JerkCountdown, client, value);
    else Notice(start ? Ev_BombStart : Ev_BombCountdown, client, g_CountdownNames[kind], value);
}
