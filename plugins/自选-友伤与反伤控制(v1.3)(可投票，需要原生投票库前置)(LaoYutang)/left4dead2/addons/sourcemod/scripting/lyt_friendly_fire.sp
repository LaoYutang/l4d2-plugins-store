#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <l4d2_nativevote>

#pragma semicolon 1
#pragma newdecls required

#define PLUGIN_VERSION "1.3"

ConVar g_cvEnable;
ConVar g_cvReflectActive;
ConVar g_cvReflectRatio;
ConVar g_cvFFScale;
ConVar g_cvReflectExplosive;
ConVar g_cvReflectFire;
ConVar g_cvReflectMelee;
ConVar g_cvReflectImmune;
ConVar g_cvWakeUpProtectionTime;
ConVar g_cvPinEndProtectionTime;

float  g_fAccumulatedChatDamage[MAXPLAYERS + 1][MAXPLAYERS + 1];
float  g_fWakeUpTime[MAXPLAYERS + 1];
bool   g_bFrameRequested[MAXPLAYERS + 1];

// 全局变量，用于存储当前投票的操作类型
char   g_sCurrentVoteAction[32];
// 用于跨章节保存投票结果 (-1 表示未投票/默认)
int    g_iVoteReflectImmune = -1;
int    g_iVoteReflectActive = -1;

public Plugin myinfo =
{
  name        = "LYT Friendly Fire Control",
  author      = "LaoYutang",
  description = "控制玩家之间的友伤和反伤.",
  version     = PLUGIN_VERSION,
  url         = ""
};

public void OnPluginStart()
{
  // 创建控制台变量
  g_cvEnable               = CreateConVar("lyt_ff_enable", "1", "是否启用插件 (1: 开启, 0: 关闭)", FCVAR_NOTIFY);
  g_cvReflectImmune        = CreateConVar("lyt_ff_immune", "0", "是否开启友伤免疫 (1: 开启 - 受害者不掉血, 0: 关闭 - 受害者掉血)", FCVAR_NOTIFY);
  g_cvReflectActive        = CreateConVar("lyt_ff_reflect_active", "1", "是否开启反伤功能 (1: 开启, 0: 关闭 - 仅关闭反伤，不影响友伤免疫)", FCVAR_NOTIFY);
  g_cvReflectRatio         = CreateConVar("lyt_ff_reflect_ratio", "1.0", "反伤比例 (例如 1.0 表示 100% 反弹, 0.5 表示 50%)", FCVAR_NOTIFY);
  g_cvFFScale              = CreateConVar("lyt_ff_scale", "1.0", "友伤比例 (当友伤免疫关闭时，受害者受到的伤害比例，1.0为原伤害)", FCVAR_NOTIFY);
  g_cvReflectExplosive     = CreateConVar("lyt_ff_reflect_explosive", "1", "是否反弹爆炸伤害 (1: 是, 0: 否)", FCVAR_NOTIFY);
  g_cvReflectFire          = CreateConVar("lyt_ff_reflect_fire", "1", "是否反弹火焰伤害 (1: 是, 0: 否)", FCVAR_NOTIFY);
  g_cvReflectMelee         = CreateConVar("lyt_ff_reflect_melee", "1", "是否反弹近战伤害 (1: 是, 0: 否)", FCVAR_NOTIFY);
  g_cvWakeUpProtectionTime = CreateConVar("lyt_ff_wakeup_protection_time", "3.0", "倒地起身后的反伤保护时间(秒)", FCVAR_NOTIFY);
  g_cvPinEndProtectionTime = CreateConVar("lyt_ff_pin_end_protection_time", "1.0", "特感控制结束后的反伤保护时间(秒)", FCVAR_NOTIFY);

  // 自动生成配置文件
  AutoExecConfig(true, "lyt_friendly_fire");

  // 注册投票命令
  RegConsoleCmd("sm_ysvote", Command_VoteFF, "打开投票菜单");
  RegConsoleCmd("sm_yyvote", Command_VoteFF, "打开投票菜单");
  RegConsoleCmd("sm_ffvote", Command_VoteFF, "打开投票菜单");

  HookEvent("revive_success", Event_ReviveSuccess);
  HookEvent("defibrillator_used", Event_DefibrillatorUsed);
  HookEvent("player_spawn", Event_PlayerSpawn);

  // Hook 特感控制结束事件，用于给予短时间免伤
  HookEvent("pounce_end", Event_PinEnded);
  HookEvent("tongue_release", Event_PinEnded);
  HookEvent("jockey_ride_end", Event_PinEnded);
  HookEvent("charger_pummel_end", Event_PinEnded);

  // 为当前在线的玩家注册 Hook
  for (int i = 1; i <= MaxClients; i++)
  {
    if (IsClientInGame(i))
    {
      OnClientPutInServer(i);
    }
  }
}

public void OnConfigsExecuted()
{
  // 每一关开始(换图)时，SourceMod 会重新执行 Config
  // 为了防止投票结果被 Config 覆盖，这里重新应用投票结果
  if (g_iVoteReflectImmune != -1)
  {
    g_cvReflectImmune.SetInt(g_iVoteReflectImmune);
  }
  if (g_iVoteReflectActive != -1)
  {
    g_cvReflectActive.SetInt(g_iVoteReflectActive);
  }
}

public void OnClientPutInServer(int client)
{
  g_bFrameRequested[client] = false;
  g_fWakeUpTime[client]     = 0.0;
  for (int i = 1; i <= MaxClients; i++)
  {
    g_fAccumulatedChatDamage[client][i] = 0.0;
  }

  // 当玩家进入服务器时，Hook 受伤事件
  SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
}

public void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
  int client = GetClientOfUserId(event.GetInt("subject"));
  if (client > 0 && client <= MaxClients)
  {
    float protectionTime = GetGameTime() + g_cvWakeUpProtectionTime.FloatValue;
    if (protectionTime > g_fWakeUpTime[client])
    {
      g_fWakeUpTime[client] = protectionTime;
    }
  }
}

public void Event_DefibrillatorUsed(Event event, const char[] name, bool dontBroadcast)
{
  int client = GetClientOfUserId(event.GetInt("subject"));
  if (client > 0 && client <= MaxClients)
  {
    float protectionTime = GetGameTime() + g_cvWakeUpProtectionTime.FloatValue;
    if (protectionTime > g_fWakeUpTime[client])
    {
      g_fWakeUpTime[client] = protectionTime;
    }
  }
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
  int client = GetClientOfUserId(event.GetInt("userid"));
  if (client > 0 && client <= MaxClients)
  {
    float protectionTime = GetGameTime() + g_cvWakeUpProtectionTime.FloatValue;
    if (protectionTime > g_fWakeUpTime[client])
    {
      g_fWakeUpTime[client] = protectionTime;
    }
  }
}

public void Event_PinEnded(Event event, const char[] name, bool dontBroadcast)
{
  int client = GetClientOfUserId(event.GetInt("victim"));
  if (client > 0 && client <= MaxClients && IsClientInGame(client))
  {
    float protectionTime = GetGameTime() + g_cvPinEndProtectionTime.FloatValue;
    if (protectionTime > g_fWakeUpTime[client])
    {
      g_fWakeUpTime[client] = protectionTime;
    }
  }
}

public Action OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
  // 如果插件未开启，直接返回
  if (!g_cvEnable.BoolValue) return Plugin_Continue;

  // 忽略0伤害
  if (damage <= 0.0) return Plugin_Continue;

  // 验证受害者是否有效
  if (victim < 1 || victim > MaxClients || !IsClientInGame(victim)) return Plugin_Continue;

  // 验证攻击者是否有效 (必须是玩家)
  if (attacker < 1 || attacker > MaxClients || !IsClientInGame(attacker)) return Plugin_Continue;

  // 必须是幸存者攻击幸存者 (L4D2 中幸存者 Team ID 通常为 2)
  if (GetClientTeam(victim) != 2 || GetClientTeam(attacker) != 2) return Plugin_Continue;

  // 存储原始伤害，用于计算反伤
  float originalDamage = damage;
  bool  bChanged       = false;

  // 如果开启了友伤免疫，则免除伤害
  if (g_cvReflectImmune.BoolValue)
  {
    damage   = 0.0;
    bChanged = true;
  }
  else
  {
    // 如果没有开启友伤免疫，应用友伤比例
    float ffScale = g_cvFFScale.FloatValue;
    if (ffScale != 1.0)
    {
      damage   = originalDamage * ffScale;
      bChanged = true;
    }
  }

  // 如果受害者处于倒地状态或挂边状态，或者处于起身保护期，或者正在救人，或者被特感控制，则不触发反伤，并免除伤害
  if (IsSurvivorIncapacitatedOrHanging(victim) || IsSurvivorReviving(victim) || IsSurvivorPinned(victim) || GetGameTime() < g_fWakeUpTime[victim])
  {
    damage = 0.0;
    return Plugin_Changed;
  }

  // 如果没有开启反伤功能，直接返回 (注意如果伤害被修改过，需要返回 Plugin_Changed)
  if (!g_cvReflectActive.BoolValue) return bChanged ? Plugin_Changed : Plugin_Continue;

  // 不能是自伤
  if (victim == attacker) return bChanged ? Plugin_Changed : Plugin_Continue;

  // 如果是爆炸伤害且设置不反弹，则忽略
  bool isExplosive = (damagetype & DMG_BLAST) != 0;
  if (isExplosive && !g_cvReflectExplosive.BoolValue) return bChanged ? Plugin_Changed : Plugin_Continue;

  // 如果是火焰伤害且设置不反弹，则忽略
  bool isFire = (damagetype & DMG_BURN) != 0;
  if (isFire && !g_cvReflectFire.BoolValue) return bChanged ? Plugin_Changed : Plugin_Continue;

  // 如果是近战伤害且设置不反弹，则忽略
  bool isMelee = (damagetype & DMG_SLASH) != 0 || (damagetype & DMG_CLUB) != 0;
  if (isMelee && !g_cvReflectMelee.BoolValue) return bChanged ? Plugin_Changed : Plugin_Continue;

  // 计算反伤数值 (基于原始伤害)
  float reflectDamage = originalDamage * g_cvReflectRatio.FloatValue;

  // 如果反伤数值大于0，则反弹
  if (reflectDamage > 0.0)
  {
    // 对攻击者造成伤害
    SDKHooks_TakeDamage(attacker, 0, 0, reflectDamage, damagetype);

    // 累积伤害并延迟显示
    g_fAccumulatedChatDamage[attacker][victim] += reflectDamage;

    if (!g_bFrameRequested[attacker])
    {
      g_bFrameRequested[attacker] = true;
      RequestFrame(OnReflectFrame, GetClientUserId(attacker));
    }
  }

  return bChanged ? Plugin_Changed : Plugin_Continue;
}

public void OnReflectFrame(int userId)
{
  int attacker = GetClientOfUserId(userId);
  if (attacker == 0 || !IsClientInGame(attacker)) return;

  g_bFrameRequested[attacker] = false;

  char attackerName[MAX_NAME_LENGTH];
  GetClientName(attacker, attackerName, sizeof(attackerName));

  float totalReflectDamage = 0.0;

  for (int i = 1; i <= MaxClients; i++)
  {
    if (g_fAccumulatedChatDamage[attacker][i] > 0.0)
    {
      totalReflectDamage += g_fAccumulatedChatDamage[attacker][i];
      if (IsClientInGame(i))
      {
        // 在聊天框提示受害者
        PrintToChat(i, "\x04[友伤]\x01 持枪特感 \x03%s\x01 受到了 \x05%d\x01 点反伤。", attackerName, RoundToNearest(g_fAccumulatedChatDamage[attacker][i]));
      }
      g_fAccumulatedChatDamage[attacker][i] = 0.0;
    }
  }

  if (totalReflectDamage > 0.0)
  {
    // 在屏幕中间提示攻击者
    PrintHintText(attacker, "受到反伤 %d", RoundToNearest(totalReflectDamage));
  }
}

bool IsSurvivorPinned(int client)
{
  if (GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0) return true;
  if (GetEntPropEnt(client, Prop_Send, "m_tongueOwner") > 0) return true;
  if (GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0) return true;
  if (GetEntPropEnt(client, Prop_Send, "m_carryAttacker") > 0) return true;
  if (GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0) return true;
  return false;
}

bool IsSurvivorIncapacitatedOrHanging(int client)
{
  if (GetEntProp(client, Prop_Send, "m_isIncapacitated")) return true;
  if (GetEntProp(client, Prop_Send, "m_isHangingFromLedge")) return true;
  return false;
}

bool IsSurvivorReviving(int client)
{
  return GetEntPropEnt(client, Prop_Send, "m_reviveTarget") > 0;
}

public Action Command_VoteFF(int client, int args)
{
  if (client == 0)
  {
    ReplyToCommand(client, "请在游戏中使用此命令。");
    return Plugin_Handled;
  }

  if (IsVoteInProgress())
  {
    ReplyToCommand(client, "[友伤] 投票正在进行中，请稍后再试。");
    return Plugin_Handled;
  }

  Menu menu = new Menu(Handler_VoteSelection);
  menu.SetTitle("友伤/反伤 投票菜单");

  if (g_cvReflectImmune.BoolValue)
  {
    menu.AddItem("enable_ff", "开启友伤 (Enable FF)");
  }
  else
  {
    menu.AddItem("disable_ff", "关闭友伤 (Disable FF)");
  }

  if (g_cvReflectActive.BoolValue)
  {
    menu.AddItem("disable_reflect", "关闭反伤 (Disable Reflect)");
  }
  else
  {
    menu.AddItem("enable_reflect", "开启反伤 (Enable Reflect)");
  }

  menu.Display(client, 20);
  return Plugin_Handled;
}

public int Handler_VoteSelection(Menu menu, MenuAction action, int param1, int param2)
{
  if (action == MenuAction_Select)
  {
    int  client = param1;
    char info[32];
    menu.GetItem(param2, info, sizeof(info));

    if (!L4D2NativeVote_IsAllowNewVote())
    {
      PrintToChat(client, "\x04[友伤]\x01 投票正在进行中，请稍后再试。");
      return 0;
    }

    strcopy(g_sCurrentVoteAction, sizeof(g_sCurrentVoteAction), info);

    L4D2NativeVote vote = L4D2NativeVote(Handler_NativeVote);

    char           sVoteTitle[128];
    if (StrEqual(info, "enable_ff"))
      Format(sVoteTitle, sizeof(sVoteTitle), "发起投票: 开启友伤 (Enable FF)?");
    else if (StrEqual(info, "disable_ff"))
      Format(sVoteTitle, sizeof(sVoteTitle), "发起投票: 关闭友伤 (Disable FF)?");
    else if (StrEqual(info, "enable_reflect"))
      Format(sVoteTitle, sizeof(sVoteTitle), "发起投票: 开启反伤 (Enable Reflect)?");
    else if (StrEqual(info, "disable_reflect"))
      Format(sVoteTitle, sizeof(sVoteTitle), "发起投票: 关闭反伤 (Disable Reflect)?");

    vote.SetDisplayText(sVoteTitle);
    vote.Initiator = client;

    int[] clients  = new int[MaxClients];
    int numClients = 0;
    for (int i = 1; i <= MaxClients; i++)
    {
      if (IsClientInGame(i) && !IsFakeClient(i))
      {
        clients[numClients++] = i;
      }
    }

    if (!vote.DisplayVote(clients, numClients, 20))
    {
      PrintToChat(client, "\x04[友伤]\x01 发起投票失败。");
    }
  }
  else if (action == MenuAction_End)
  {
    delete menu;
  }
  return 0;
}

public void Handler_NativeVote(L4D2NativeVote vote, VoteAction action, int param1, int param2)
{
  switch (action)
  {
    case VoteAction_End:
    {
      int yes = vote.YesCount;
      int no  = vote.NoCount;

      if (yes > no)
      {
        vote.SetPass("投票通过 (Vote Passed)");

        if (StrEqual(g_sCurrentVoteAction, "enable_ff"))
        {
          g_cvReflectImmune.SetInt(0);
          g_iVoteReflectImmune = 0;  // 记录状态
          PrintToChatAll("\x04[友伤]\x01 投票通过! 友伤已 \x03开启\x01。");
        }
        else if (StrEqual(g_sCurrentVoteAction, "disable_ff"))
        {
          g_cvReflectImmune.SetInt(1);
          g_iVoteReflectImmune = 1;  // 记录状态
          PrintToChatAll("\x04[友伤]\x01 投票通过! 友伤已 \x03关闭\x01 (免疫伤害)。");
        }
        else if (StrEqual(g_sCurrentVoteAction, "enable_reflect"))
        {
          g_cvReflectActive.SetInt(1);
          g_iVoteReflectActive = 1;  // 记录状态
          PrintToChatAll("\x04[友伤]\x01 投票通过! 反伤已 \x03开启\x01。");
        }
        else if (StrEqual(g_sCurrentVoteAction, "disable_reflect"))
        {
          g_cvReflectActive.SetInt(0);
          g_iVoteReflectActive = 0;  // 记录状态
          PrintToChatAll("\x04[友伤]\x01 投票通过! 反伤已 \x03关闭\x01。");
        }
      }
      else
      {
        vote.SetFail();
        PrintToChatAll("\x04[友伤]\x01 投票失败 (Yes:%d, No:%d)。", yes, no);
      }
    }
  }
}
