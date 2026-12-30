void ShowNoticeAdmin(int client)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(NoticeAdminHandler);
    menu.SetTitle("播报管理 · 修改即时生效");
    menu.AddItem("all", g_NoticeEnable.BoolValue ? "公共播报：开" : "公共播报：关");
    menu.AddItem("chat", g_ChatOn.BoolValue ? "聊天框：开" : "聊天框：关");
    menu.AddItem("hint", g_HintOn.BoolValue ? "提示框：开" : "提示框：关");
    menu.AddItem("center", g_CenterOn.BoolValue ? "中心文字：开" : "中心文字：关");
    menu.AddItem("events", "按事件调整渠道");
    menu.AddItem("queue", "查看与清理屏幕队列");
    menu.AddItem("preview", "仅本人预览三种渠道");
    menu.AddItem("reload", "执行 draw_notice.cfg");
    menu.AddItem("messages", "重新读取播报文案");
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

void ShowNoticeEvents(int client, int page = 0)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(NoticeEventHandler);
    menu.SetTitle("点击循环 0～7 · 1聊天 2提示 4中心");
    char key[12], text[128];
    for (int ev = 0; ev < Ev_Count; ev++)
    {
        IntToString(ev, key, sizeof(key));
        Format(text, sizeof(text), "[%d] %s", g_EventMask[ev].IntValue, g_EventTitles[ev]);
        menu.AddItem(key, text);
    }
    menu.ExitBackButton = true;
    menu.DisplayAt(client, page, MENU_TIME_FOREVER);
}

public int NoticeEventHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) ShowNoticeAdmin(client);
    else if (action == MenuAction_Select && CanManageMembers(client))
    {
        char key[12];
        menu.GetItem(selection, key, sizeof(key));
        int ev = StringToInt(key);
        if (ev >= 0 && ev < Ev_Count) g_EventMask[ev].IntValue = (g_EventMask[ev].IntValue + 1) % 8;
        ShowNoticeEvents(client, GetMenuSelectionPosition());
    }
    return 0;
}

void ShowNoticeQueue(int client)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(NoticeQueueHandler);
    int pending = g_Waiting[client] == null ? 0 : g_Waiting[client].Length;
    menu.SetTitle("本人屏幕：%s · 等待 %d 条\\n以下操作影响全服",
        g_Current[client].mask ? g_EventTitles[g_Current[client].eventId] : "空闲", pending);
    menu.AddItem("refresh", "刷新");
    menu.AddItem("skip", "跳过当前");
    menu.AddItem("clear", "全部清空");
    menu.AddItem("locks", "清空贞操锁播报");
    menu.AddItem("jerk", "清空打胶播报");
    menu.AddItem("bomb", "清空炸弹播报");
    menu.AddItem("draw", "清空抽奖和名单播报");
    menu.AddItem("personal", "清空个人提醒");
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int NoticeQueueHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) delete menu;
    else if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) ShowNoticeAdmin(client);
    else if (action == MenuAction_Select && CanManageMembers(client))
    {
        char key[16];
        menu.GetItem(selection, key, sizeof(key));
        if (StrEqual(key, "clear")) ClearDrawNotices();
        else if (StrEqual(key, "locks")) ClearDrawNotices(-2);
        else if (StrEqual(key, "personal"))
        {
            for (int ev = Ev_Chapter; ev < Ev_Count; ev++) ClearDrawNotices(ev);
        }
        else if (StrEqual(key, "skip"))
        {
            for (int i = 1; i <= MaxClients; i++) EndNotice(i);
        }
        else if (!StrEqual(key, "refresh"))
        {
            int first = StrEqual(key, "jerk") ? Ev_JerkStart : (StrEqual(key, "bomb") ? Ev_BombStart : Ev_Normal);
            int last = first == Ev_JerkStart ? Ev_LockMembers : (first == Ev_BombStart ? Ev_JerkStart : Ev_BombStart);
            for (int ev = first; ev < last; ev++) ClearDrawNotices(ev);
        }
        ShowNoticeQueue(client);
    }
    return 0;
}

public void RefreshNoticeMenu(any userid)
{
    int client = GetClientOfUserId(userid);
    if (client > 0) ShowNoticeAdmin(client);
}

public int NoticeAdminHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) DisplayDrawAdmin(client);
    if (action != MenuAction_Select || !CanManageMembers(client)) return 0;
    char key[16];
    menu.GetItem(selection, key, sizeof(key));
    if (StrEqual(key, "events")) { ShowNoticeEvents(client); return 0; }
    if (StrEqual(key, "queue")) { ShowNoticeQueue(client); return 0; }
    if (StrEqual(key, "all")) g_NoticeEnable.BoolValue = !g_NoticeEnable.BoolValue;
    else if (StrEqual(key, "chat")) g_ChatOn.BoolValue = !g_ChatOn.BoolValue;
    else if (StrEqual(key, "hint")) g_HintOn.BoolValue = !g_HintOn.BoolValue;
    else if (StrEqual(key, "center")) g_CenterOn.BoolValue = !g_CenterOn.BoolValue;
    else if (StrEqual(key, "messages"))
    {
        if (ReadNoticeMessages()) { ClearDrawNotices(); NoticePrivate(client, "已更新播报文案。"); }
        else NoticePrivate(client, "读取失败，保留原文案。");
    }
    else if (StrEqual(key, "reload"))
    {
        ServerCommand("exec sourcemod/draw_notice.cfg");
        RequestFrame(RefreshNoticeMenu, GetClientUserId(client));
        return 0;
    }
    else if (StrEqual(key, "preview"))
    {
        NoticePrivate(client, "预览 · 聊天框（仅自己可见）");
        NoticeItem item;
        item.mask = 6;
        item.eventId = Ev_Normal;
        strcopy(item.hint, sizeof(item.hint), "预览 · 下方提示框");
        strcopy(item.center, sizeof(item.center), "预览 · 中心文字");
        BeginNotice(client, item);
    }
    ShowNoticeAdmin(client);
    return 0;
}
