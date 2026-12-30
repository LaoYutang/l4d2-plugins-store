#define NOTICE_FILE "cfg/sourcemod/draw_notice_messages.cfg"

bool ReadNoticeMessages()
{
    KeyValues kv = new KeyValues("DrawNoticeMessages");
    kv.SetEscapeSequences(true);
    if (!kv.ImportFromFile(NOTICE_FILE))
    {
        delete kv;
        return false;
    }
    char buf[512];
    for (int ev = 0; ev < Ev_Count; ev++)
    {
        bool ok = kv.JumpToKey(g_EventKeys[ev]);
        int who = kv.GetNum("audience", -1), level = kv.GetNum("priority", -1);
        ok = ok && who >= 0 && who <= 3 && level >= 0 && level <= 4;
        kv.GetString("chat", buf, sizeof(buf));
        ok = ok && buf[0] != 0;
        kv.GetString("hint", buf, sizeof(buf));
        ok = ok && buf[0] != 0;
        kv.GetString("center", buf, sizeof(buf));
        ok = ok && buf[0] != 0;
        if (ok && (ev == Ev_PriorityMembers || ev == Ev_LockMembers))
        {
            kv.GetString("summary_count", buf, sizeof(buf));
            ok = ok && buf[0] != 0;
            kv.GetString("status_on", buf, sizeof(buf));
            ok = ok && buf[0] != 0;
            kv.GetString("status_off", buf, sizeof(buf));
            ok = ok && buf[0] != 0;
            if (ev == Ev_LockMembers)
            {
                kv.GetString("summary_sync", buf, sizeof(buf));
                ok = ok && buf[0] != 0;
            }
        }
        if (!ok)
        {
            LogError("Invalid notice template: %s", g_EventKeys[ev]);
            delete kv;
            return false;
        }
        kv.GoBack();
    }
    delete g_Templates;
    g_Templates = kv;
    return true;
}

void RegisterNoticeSettings()
{
    g_NoticeEnable = CV("draw_notice_enable", "公共播报总开关，0 关闭，1 开启。不影响私人操作反馈和实际结算", 0.0, 1.0);
    g_ChatOn = CV("draw_notice_chat_enable", "聊天框渠道，0 关闭，1 开启", 0.0, 1.0);
    g_HintOn = CV("draw_notice_hint_enable", "下方提示框渠道，0 关闭，1 开启", 0.0, 1.0);
    g_CenterOn = CV("draw_notice_center_enable", "准星附近中心文字渠道，0 关闭，1 开启", 0.0, 1.0);
    g_QueueLimit = CV("draw_notice_queue_limit", "屏幕队列最多等待条数，1～64，满时优先淘汰低优先级旧消息", 1.0, 64.0);
    g_QueueAge = CV("draw_notice_queue_expire_seconds", "屏幕消息最长排队秒数，1～300，超时丢弃", 1.0, 300.0);
    g_NormalTime = CV("draw_notice_duration_seconds", "普通播报屏幕显示秒数，0.5～30", 0.5, 30.0);
    g_ImportantTime = CV("draw_notice_important_duration_seconds", "重要及紧急播报屏幕显示秒数，0.5～30", 0.5, 30.0);
    g_LastSeconds = CV("draw_notice_countdown_last_seconds", "倒计时仅显示最后几秒，0 不显示中间读秒，最多 3600 秒，开始及结算独立控制", 0.0, 3600.0);
    g_Merge = CV("draw_notice_countdown_merge_enable", "0 分开播报，1 合并同时发生的打胶开始、读秒和普通结果，个人接收模式不合并", 0.0, 1.0);
    g_Color = CV("draw_notice_color_enable", "聊天前缀和玩家姓名高亮，0 关闭，1 开启", 0.0, 1.0);
    char key[96], description[128];
    for (int ev = 0; ev < Ev_Count; ev++)
    {
        Format(key, sizeof(key), "draw_notice_%s", g_EventKeys[ev]);
        Format(description, sizeof(description), "%s：1聊天、2提示框、4中心，可组合", g_EventTitles[ev]);
        g_EventMask[ev] = CV(key, description, 0.0, 7.0);
        g_EventMask[ev].AddChangeHook(NoticeSettingChanged);
    }
    g_NoticeEnable.AddChangeHook(NoticeSettingChanged);
    g_HintOn.AddChangeHook(NoticeSettingChanged);
    g_CenterOn.AddChangeHook(NoticeSettingChanged);
    g_QueueLimit.AddChangeHook(NoticeSettingChanged);
    g_QueueAge.AddChangeHook(NoticeSettingChanged);
    if (!ReadNoticeMessages()) SetFailState("Check " ... NOTICE_FILE);
    CreateTimer(0.1, RunNoticeQueues, _, TIMER_REPEAT);
}

public void NoticeSettingChanged(ConVar cvar, const char[] oldValue, const char[] newValue)
{
    for (int ev = 0; ev < Ev_Count; ev++)
    {
        if (cvar == g_EventMask[ev])
        {
            ClearDrawNotices(ev);
            return;
        }
    }
    ClearDrawNotices();
}
