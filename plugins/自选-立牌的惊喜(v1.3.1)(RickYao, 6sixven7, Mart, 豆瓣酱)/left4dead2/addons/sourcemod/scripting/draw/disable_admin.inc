// 禁抽管理与 /drawadm 使用同一权限。菜单保存 Steam2 ID，防止重连后误操作同槽位玩家。
enum BlockAction
{
    Block_View,
    Block_Set,
    Block_Remove,
    Block_AddTime,
    Block_SubTime,
    Block_SetAll,
    Block_RemoveAll,
    Block_Clear
};

void ShowBlockAdmin(int client)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(BlockAdminHandler);
    char left[48];
    float everyone = GlobalBlockRemaining();
    FormatBlockTime(everyone, left, sizeof(left));
    menu.SetTitle("禁抽管理 · 全员禁抽：%s", left);
    menu.AddItem("0", "查看当前禁抽名单");
    menu.AddItem("1", "添加个人禁抽");
    menu.AddItem("2", "解除个人禁抽");
    menu.AddItem("3", "增加个人禁抽时间");
    menu.AddItem("4", "减少个人禁抽时间");
    menu.AddItem("5", everyone == 0.0 ? "添加全员禁抽" : "重设全员禁抽");
    menu.AddItem("6", "解除全员禁抽", everyone == 0.0 ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
    menu.AddItem("7", "清空所有禁抽状态");
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int BlockAdminHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) DisplayDrawAdmin(client);
    if (action != MenuAction_Select || !CanManageMembers(client)) return 0;

    char key[8];
    menu.GetItem(selection, key, sizeof(key));
    BlockAction op = view_as<BlockAction>(StringToInt(key));
    if (op == Block_SetAll) ShowBlockDuration(client, op, "all");
    else if (op == Block_RemoveAll || op == Block_Clear)
    {
        Menu confirm = new Menu(BlockConfirmHandler);
        confirm.SetTitle(op == Block_Clear ? "清空全员及所有个人禁抽？" : "仅解除全员禁抽，保留个人禁抽？");
        confirm.AddItem("cancel", "取消");
        confirm.AddItem(key, "确认解除");
        confirm.ExitBackButton = true;
        confirm.Display(client, MENU_TIME_FOREVER);
    }
    else ShowBlockPlayers(client, op);
    return 0;
}

public int BlockConfirmHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) ShowBlockAdmin(client);
    if (action != MenuAction_Select || !CanManageMembers(client)) return 0;

    char key[8];
    menu.GetItem(selection, key, sizeof(key));
    if (!StrEqual(key, "cancel"))
    {
        bool clear = StringToInt(key) == view_as<int>(Block_Clear);
        SetGlobalBlockUntil(0.0);
        if (clear) g_DisabledUntil.Clear();
        NoticePrivate(client, clear ? "已清空全员及所有个人禁抽。" : "已解除全员禁抽，个人禁抽保留。");
    }
    ShowBlockAdmin(client);
    return 0;
}

void BlockPlayerName(const char[] id, char[] name, int size)
{
    int player = FindOnlineMember(id);
    if (player) GetClientName(player, name, size);
    else Format(name, size, "离线 %s", id);
}

void AddBlockPlayer(Menu menu, BlockAction op, const char[] id, int player)
{
    float personal = PersonalBlockRemaining(id);
    float left = op == Block_View ? EffectiveBlockRemaining(id) : personal;
    if (op != Block_Set && left == 0.0) return;
    if ((op == Block_AddTime || op == Block_SubTime) && left < 0.0) return;

    char name[80], label[160], duration[48], key[80];
    if (player) GetClientName(player, name, sizeof(name));
    else Format(name, sizeof(name), "离线 %s", id);
    FormatBlockTime(left, duration, sizeof(duration));
    Format(label, sizeof(label), "%s · %s", name, duration);
    Format(key, sizeof(key), "%d|%s", op, id);
    menu.AddItem(key, label, op == Block_View ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
}

void ShowBlockPlayers(int client, BlockAction op)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(BlockPlayerHandler);
    char duration[48], id[64];
    FormatBlockTime(GlobalBlockRemaining(), duration, sizeof(duration));
    switch (op)
    {
        case Block_View:
        {
            menu.SetTitle("当前禁抽名单 · 预计剩余时间\n全员禁抽：%s", duration);
            menu.AddItem("refresh", "刷新名单");
        }
        case Block_Set: menu.SetTitle("添加个人禁抽 · 当前个人剩余时间\n已有个人禁抽将按所选时长重设");
        case Block_Remove: menu.SetTitle("解除个人禁抽 · 不影响全员禁抽");
        case Block_AddTime: menu.SetTitle("增加个人禁抽时间 · 仅限时记录");
        case Block_SubTime: menu.SetTitle("减少个人禁抽时间 · 扣至 0 即解除");
    }
    int initial = menu.ItemCount;
    if (op == Block_Set || op == Block_View)
    {
        for (int i = 1; i <= MaxClients; i++)
            if (Auth(i, id, sizeof(id)) && !IsClientInKickQueue(i)) AddBlockPlayer(menu, op, id, i);
    }
    if (op != Block_Set)
    {
        StringMapSnapshot ids = g_DisabledUntil.Snapshot();
        for (int i = 0; i < ids.Length; i++)
        {
            ids.GetKey(i, id, sizeof(id));
            if (PersonalBlockRemaining(id) == 0.0) continue;
            int player = FindOnlineMember(id);
            if (op != Block_View || !player) AddBlockPlayer(menu, op, id, player);
        }
        delete ids;
    }
    if (menu.ItemCount == initial) menu.AddItem("empty", "暂无符合条件的玩家", ITEMDRAW_DISABLED);
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int BlockPlayerHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack) ShowBlockAdmin(client);
    if (action != MenuAction_Select || !CanManageMembers(client)) return 0;

    char key[80], fields[2][64];
    menu.GetItem(selection, key, sizeof(key));
    if (StrEqual(key, "refresh")) { ShowBlockPlayers(client, Block_View); return 0; }
    if (ExplodeString(key, "|", fields, sizeof(fields), sizeof(fields[])) != 2) return 0;
    BlockAction op = view_as<BlockAction>(StringToInt(fields[0]));
    if (op == Block_Remove)
    {
        char name[80];
        BlockPlayerName(fields[1], name, sizeof(name));
        SetPersonalBlock(fields[1], 0.0);
        NoticePrivate(client, "已解除 %s 的个人禁抽，全员禁抽不变。", name);
        ShowBlockPlayers(client, op);
    }
    else ShowBlockDuration(client, op, fields[1]);
    return 0;
}

void AddBlockDuration(Menu menu, BlockAction op, const char[] id, int seconds, const char[] label)
{
    char key[96];
    Format(key, sizeof(key), "%d|%s|%d", op, id, seconds);
    menu.AddItem(key, label);
}

void ShowBlockDuration(int client, BlockAction op, const char[] id)
{
    if (!CanManageMembers(client)) return;
    Menu menu = new Menu(BlockDurationHandler);
    char name[80], label[96];
    if (op != Block_SetAll) BlockPlayerName(id, name, sizeof(name));
    switch (op)
    {
        case Block_Set: menu.SetTitle("设置个人禁抽 · %s", name);
        case Block_SetAll: menu.SetTitle("设置全员禁抽 · 按禁抽模式处理个人记录");
        case Block_AddTime: menu.SetTitle("增加个人禁抽时间 · %s", name);
        case Block_SubTime: menu.SetTitle("减少个人禁抽时间 · %s", name);
    }
    bool setting = op == Block_Set || op == Block_SetAll;
    float configured;
    if (setting)
    {
        configured = op == Block_SetAll ? g_DisableAll.FloatValue : g_DisableSelf.FloatValue;
        if (configured > 0.0)
        {
            Format(label, sizeof(label), "按配置时长（%.1f 秒）", configured);
            AddBlockDuration(menu, op, id, -1, label);
        }
    }
    int choices[] = {5, 10, 30, 60, 120, 300};
    for (int i = 0; i < sizeof(choices); i++)
    {
        if (configured == float(choices[i])) continue;
        Format(label, sizeof(label), "%d 秒", choices[i]);
        AddBlockDuration(menu, op, id, choices[i], label);
    }
    if (setting) AddBlockDuration(menu, op, id, 0, "至本回合结束");
    menu.ExitBackButton = true;
    menu.Display(client, MENU_TIME_FOREVER);
}

public int BlockDurationHandler(Menu menu, MenuAction action, int client, int selection)
{
    if (action == MenuAction_End) { delete menu; return 0; }
    bool back = action == MenuAction_Cancel && selection == MenuCancel_ExitBack;
    if ((!back && action != MenuAction_Select) || !CanManageMembers(client)) return 0;

    char key[96], fields[3][64];
    menu.GetItem(back ? 0 : selection, key, sizeof(key));
    if (ExplodeString(key, "|", fields, sizeof(fields), sizeof(fields[])) != 3) return 0;
    BlockAction op = view_as<BlockAction>(StringToInt(fields[0]));
    if (back)
    {
        if (op == Block_SetAll) ShowBlockAdmin(client);
        else ShowBlockPlayers(client, op);
        return 0;
    }

    float seconds = StringToFloat(fields[2]);
    if (seconds < 0.0) seconds = op == Block_SetAll ? g_DisableAll.FloatValue : g_DisableSelf.FloatValue;
    char duration[48], name[80];
    if (op == Block_SetAll)
    {
        SetGlobalBlockUntil(seconds > 0.0 ? GetGameTime() + seconds : -1.0);
        FormatBlockTime(GlobalBlockRemaining(), duration, sizeof(duration));
        NoticePrivate(client, "已设置全员禁抽：%s。", duration);
        ShowBlockAdmin(client);
        return 0;
    }

    BlockPlayerName(fields[1], name, sizeof(name));
    if (op == Block_Set)
    {
        if (seconds == 0.0) seconds = -1.0;
    }
    else
    {
        float current = PersonalBlockRemaining(fields[1]);
        if (current <= 0.0)
        {
            NoticePrivate(client, "%s 当前没有可调整的限时个人禁抽。", name);
            ShowBlockPlayers(client, op);
            return 0;
        }
        seconds = op == Block_AddTime ? current + seconds : current - seconds;
        if (seconds < 0.0) seconds = 0.0;
    }
    SetPersonalBlock(fields[1], seconds);
    FormatBlockTime(PersonalBlockRemaining(fields[1]), duration, sizeof(duration));
    NoticePrivate(client, "%s 的个人禁抽：%s。", name, duration);
    ShowBlockPlayers(client, op);
    return 0;
}
