# L4D2 立牌的惊喜 v1.3.1 · 手写指南

首先感谢steam用户“宅男始终瞒我一部”，没有你日复一日的玩门，就不会有这个插件

感谢各位前人的插件

感谢YY服的大家，你们的积极游玩与测试让这个插件从单纯的玩门炸油桶抽奖，成长到如今

感谢Super李派大神的赐名

——[github.com/6sixven7](http://github.com/6sixven7)



这个插件大概就是普通抽奖，优先抽奖，打胶及其附属，随机抽取倒霉蛋，和配套管理员菜单。

普通抽奖的核心是主动抽取各种武器物品，普通奖池以福利为主。优先抽奖的核心是玩门和点燃爆炸物时（molotov不算）让优先名单上的人进行倒霉抽奖，对应奖池里面都是各种坏东西。

优先名单分为：临时名单、长期名单。临时名单可以每局出门前随机抽取倒霉蛋，长期名单在对应cfg文件里永久添加，让喜欢玩门点油桶的人固定成为服务器最靓的仔。



玩法参考 L4D2 Lucky Draw、L4D2 Tank Draw、Saferoom Door 与 Explosion Announcer。

Tank draw: https://github.com/rick-yao/L4d2-plugin

检索出Lucky drawv: https://github.com/9-BAKA/sourcemod

安全门和爆炸物检测出自豆瓣酱整合包  
普感与 Witch 的踉跄判定参考 [AlliedModders 的 Airstrike 实现讨论](https://forums.alliedmods.net/printthread.php?page=3&pp=40&t=187567)。



- [CFG文件列表](#cfg文件列表)
- [常用指令](#常用指令)
- [管理员菜单](#管理员菜单)
- [优先名单与抽奖](#优先名单与抽奖)
- [完整奖池与权重](#完整奖池与权重)
- [打胶及其附属模块](#打胶及其附属模块)
- [全部设置与特殊取值](#全部设置与特殊取值)
- [实用配置示例](#实用配置示例)
- [问题排查与兼容性](#问题排查与兼容性)



## CFG文件列表

| 文件 | 负责什么 |
|-|-|
| `draw_settings.cfg` | 总开关、次数、安全门、爆炸物及通用奖品参数 |
| `draw_jerk.cfg` | 打胶、贞操锁与炸膛 |
| `draw_boss.cfg` | Tank / Witch 击杀抽奖和生成间隔 |
| `draw_others.cfg` | 临时优先名单随机人数 |
| `draw_priority.cfg` | 优先奖池概率权重 |
| `draw_normal.cfg` | 普通奖池概率权重 |
| `draw_notice.cfg` | 公共渠道、队列、读秒与 34 类事件的播报设置 |
| `draw_priority_memberlist.cfg` | 长期优先名单 |
| `draw_notice_messages.cfg` | KeyValues 播报文案、接收人及优先级，仅供插件读取 |

除了draw_notice_messages.cfg里是keyvalues形式，其他cfg文件内都是cvar形式，强烈建议腐竹过一遍所有cfg，对抽奖概率和各项参数有了解。



## 常用指令

| 聊天输入 | 控制台输入 | 权限和结果 |
|-|-|-|
| `!ldw` | `sm_ldw` | 也可输入 `/ldw`。第 1 项普通抽奖，第 2 项戴上或摘下贞操锁，模块关闭时置灰。第 3 项「管理员面板」有管理权限时进入管理面板，禁抽时标题另显示本人预计解禁时间 |
| `!draw` | `sm_draw` | 游客消耗 1 次机会直接抽普通奖 |
| `!drawnrm` | `sm_drawnrm` | 通用管理员 `b` 权限，测试一次普通抽奖，不消耗次数 |
| `!drawpro` | `sm_drawpro` | 通用管理员 `b` 权限，测试一次免费抽一次优先奖，照常公示及发放固定赠送 |
| `!lock` | `sm_lock` | 游客切换自己是否佩戴贞操锁 |
| `!jerk off` | `sm_jerk off` | 游客命令，直接开始个人打胶倒计时，不受抽奖限制 |
| `!proadd "STEAM_x:x:xxx"` | `sm_proadd "STEAM_x:x:xxx"` | 通用管理员 `b` 权限，立即添加运行名单 |
| `!drawadm` | `sm_drawadm` | 管理员 `b` 权限，打开抽奖管理菜单 |
| `!proaddrnd` | `sm_proaddrnd` | 通用管理员 `b` 权限，重新抽取本局临时优先名单 |
| 服务器控制台 | `draw_priority_add "STEAM_x:x:xxx"` | 添加一个运行名单成员，可写进名单 CFG |
| 服务器控制台 | `draw_priority_clear` | 清空文件或手动命令维护的运行名单，临时随机名单由 `!proaddrnd` 和回合生命周期管理 |

**倒地的真人生还者也能抽奖和打胶**

**普通抽奖次数**按 Steam2 ID 存在内存中。每人**默认 3 次**，中途首次加入也能领。同一地图章节内死亡、切队、失败重开、断线重连都保留余额。**过关换图**、服务器重启或重载插件会**重置**。

每次有人成功进行**优先抽奖**，**所有真人**各获普通次数，**默认 1 次**。包括抽奖者、死者和旁观者，抽到空奖也发放。普通奖通过聊天公示，优先奖另有屏幕提示。聊天统一使用 **[立牌的惊喜]** 前缀。



### 禁用抽奖

普通奖池和优先奖池内包含**禁用本人**和**全员禁用抽奖**的奖项。

个人禁抽按 Steam2 ID 记录，退出重连仍然生效。全员禁抽覆盖中途加入者。

个人禁抽和全员禁抽同时发生时，插件按 `draw_disable_mode` 处理时长是叠加还是覆盖。

管理员菜单直选，tank和witch击杀抽奖，可以在cfg里由对应cvar控制是否受禁用抽奖的影响。

`/ldw` 可以查看本人的剩余禁抽时间。



### 播报系统

在 `draw_notice.cfg` 中可以对播报渠道总开关，调节队列淘汰和时间，以及给每项事件选渠道。聊天框为 1、准星下方的提示框为 2、中心文字为 4，数值不重复相加。7 表示全部显示，0 关闭这项。一般默认即可。

在 `draw_notice_messages.cfg` 设置 chat聊天框、hint提示框、center中心文字 三个播报区域的文案。audience 设 0 当事人，1 全体真人，2 生还者，3 管理员。命令错误、禁抽剩余时间和管理菜单操作只回复本人。

在 `!drawadm → 播报管理` 也可以修改以上的cvar值



下列为 45 项播报配置

| Cvar | 随包值 | 功能 |
|-|-|-|
| `draw_notice_enable` | 1 | 公共播报总开关，0 关闭，1 开启。不影响私人操作反馈和实际结算 |
| `draw_notice_chat_enable` | 1 | 聊天框渠道，0 关闭，1 开启 |
| `draw_notice_hint_enable` | 1 | 下方提示框渠道，0 关闭，1 开启 |
| `draw_notice_center_enable` | 1 | 准星附近中心文字渠道，0 关闭，1 开启 |
| `draw_notice_queue_limit` | 20 | 屏幕队列最多等待条数，1～64，满时优先淘汰低优先级旧消息 |
| `draw_notice_queue_expire_seconds` | 15 | 屏幕消息最长排队秒数，1～300，超时丢弃 |
| `draw_notice_duration_seconds` | 3 | 普通播报屏幕显示秒数，0.5～30 |
| `draw_notice_important_duration_seconds` | 5 | 重要及紧急播报屏幕显示秒数，0.5～30 |
| `draw_notice_countdown_last_seconds` | 3 | 倒计时仅显示最后几秒，0 不显示中间读秒，最多 3600 秒，开始及结算独立控制 |
| `draw_notice_countdown_merge_enable` | 1 | 0 分开播报，1 合并同时发生的打胶开始、读秒和普通结果，个人接收模式不合并 |
| `draw_notice_color_enable` | 1 | 聊天前缀和玩家姓名高亮，0 关闭，1 开启 |
| `draw_notice_normal` | 1 | 普通抽奖的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_priority` | 3 | 优先抽奖的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_priority_grant` | 1 | 优先奖励次数的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_priority_fail` | 1 | 优先奖未生效的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_disable_self` | 3 | 禁用本人抽奖的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_disable_all` | 3 | 全员禁用抽奖的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_black_white` | 1 | 随机黑白的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_boss_reward` | 1 | 击杀奖励汇总的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_spawn_fail` | 1 | 生成失败或队列满的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_explosion` | 1 | 引燃和引爆的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_priority_members` | 3 | 临时优先名单的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_bomb_start` | 3 | 炸弹启动的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_bomb_countdown` | 1 | 炸弹倒计时的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_bomb_explode` | 3 | 炸弹引爆的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_bomb_cancel` | 1 | 炸弹取消的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_jerk_start` | 1 | 打胶开始的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_jerk_countdown` | 1 | 打胶倒计时的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_jerk_cancel` | 1 | 打胶取消的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_jerk_success` | 1 | 打胶成功的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_jerk_incap` | 7 | 打胶倒地的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_jerk_death` | 7 | 打胶死亡的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_members` | 3 | 贞操锁分发的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_toggle` | 1 | 本人切换贞操锁的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_admin` | 1 | 管理员切换佩戴的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_failure` | 1 | 佩戴后打胶失败的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_burst` | 7 | 炸膛的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_burst_incap` | 7 | 炸膛倒地的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_burst_death` | 7 | 炸膛死亡的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_lock_burst_cancel` | 1 | 炸膛扣血取消的播报渠道，0～7，按文件顶部说明组合 |
| `draw_notice_chapter` | 1 | 章节初始次数，仅本人，0～7 按文件顶部说明组合 |
| `draw_notice_no_credit` | 1 | 抽奖次数不足，仅本人，0～7 按文件顶部说明组合 |
| `draw_notice_cooldown` | 1 | 冷却提示，仅本人，0～7 按文件顶部说明组合 |
| `draw_notice_refund` | 1 | 普通奖失败退款，仅本人，0～7 按文件顶部说明组合 |
| `draw_notice_door_hint` | 1 | 安全门首次提示，仅本人，0～7 按文件顶部说明组合 |



## 管理员菜单

在 `/ldw` 中选择第 3 项「管理员面板」、或者聊天框输入 `/drawadm` ，均可打开同一管理菜单。使用 `sm_drawadm` 的权限默认需要通用管理员 `b` 权限。

| 菜单项 | 行为 |
|-|-|
| 普通奖池 | 管理员本人强制选择N奖项，即普通抽奖 |
| 优先奖池 | 管理员本人强制选择P奖项，即优先抽奖，照常公示并发放全员普通次数 |
| 普通权重 | 只把所选 N 奖项的运行权重设为 0 |
| 优先权重 | 只把所选 P 奖项的运行权重设为 0 |
| 读取默认cfg权重 | 重新读取服务器上两份奖池对应的 CFG文件。 |
| 临时优先名单管理 | 查看、添加或删除本局的临时优先成员 |
| 一般优先名单管理 | 查看一般名单，菜单添加和删除会同步到 `draw_priority_memberlist.cfg` |
| 贞操锁管理 | 切换模块总开关，查看每位在线真人的佩戴状态，可管理单人或者全员 |
| 播报管理 | 播报渠道、查看和清理队列、预览、重新执行播报配置 |
| 禁抽管理 | 查看受限玩家、管理个人和全员禁抽、增减个人时长或清空全部禁抽 |



### 禁抽管理

在 `/drawadm → 禁抽管理` 操作。子菜单沿用 `sm_drawadm` 权限，修改即时生效，仅影响本回合。操作回执只发给管理员本人。

| 菜单项 | 操作说明 |
|-|-|
| 查看当前禁抽名单 | 显示全员禁抽剩余时间和每位受限玩家的预计剩余时间，可刷新。保留离线玩家的有效个人记录 |
| 添加个人禁抽 | 选在线真人和时长。若已有个人禁抽，按选择的时长重新计时 |
| 解除个人禁抽 | 移除该玩家的个人记录。全员禁抽仍生效 |
| 增加个人禁抽时间 | 给限时个人记录增加所选秒数 |
| 减少个人禁抽时间 | 从限时个人记录扣减所选秒数，减至 0 即解除个人禁抽 |
| 添加或重设全员禁抽 | 按选择的时长重新计时，用当前 `draw_disable_mode` 处理个人记录 |
| 解除全员禁抽 | 确认后仅解除全员禁抽。叠加模式下暂停的个人计时随即恢复 |
| 清空所有禁抽状态 | 确认后清除全员和所有个人记录，包括整回合禁抽与离线玩家的记录 |

可选 5、10、30、60、120、300 秒。列表中增减的是个人剩余秒数，实际解禁时间受全员禁抽影响。



## 优先名单与抽奖

### 抽奖

抽奖分为优先抽奖和普通抽奖

使用`!ldw`打开抽奖综合面板，可进行普通抽奖和其他功能。使用`!draw`则直接进行普通抽奖。

优先抽奖一般不可手动触发，只有在优先名单上的人，才会因为玩门和点爆炸物自动优先抽奖。优先名单分为临时名单和长期名单。

默认情况下，一个人进行了**优先抽奖**，所有真人**获得1次**普通抽奖的次数

### 临时优先名单

临时优先名单，是在出门前自动随机抽取的，默认3人。管理员从 `!drawadm` 进入后可管理名单。

| 操作 | 候选人与结果 |
|-|-|
| 查看 | 列出当前名单，在线显示「名字 (SteamID2)」，离线显示「离线 (SteamID2)」 |
| 添加 | 列出能读取 SteamID2 且尚未进入该名单的在线真人。选中一人立即添加，刷新后可继续选择 |
| 删除 | 列出该名单的全部成员，可按 SteamID2 移除离线账号。同一名单内重复的该 ID 会一起移除 |

管理员可用 `!proaddrnd` 对临时名单重新抽取。

### 一般优先名单

即长期名单，写在 `draw_priority_memberlist.cfg` 中，按服务器内的实际 Steam2 ID 填写。

```Plaintext
draw_priority_clear
draw_priority_add "STEAM_1:0:12345678"
draw_priority_add "STEAM_1:1:23456789"
```

将示例替换成真实账号id即可。在局内管理员可以用 `!proadd "STEAM_1:0:12345798"` 来加入优先名单，不过不会写入cfg，所以还是建议用cfg来调控。

### 安全门与爆炸物

- **安全门：**在优先名单中门次数达到阈值会触发优先抽奖，章节结算会重置，默认1下为上限，所以开始出门和结束进门也需要小心。
- **引燃和引爆：**针对可手持的红色黄色油桶、白色大油桶、煤气罐、氧气瓶、路障油桶、烟花盒。只要被点燃引爆，都会计入优先抽奖判定
- 开关判定：`draw_settings.cfg`内可单独开关各个爆炸物点燃是否触发和玩门次数阈值



###  Tank 或 Witch 击杀抽奖

杀克杀妹也可以进行抽奖，且这些抽奖不受名单和抽奖次数的约束。默认必须刀克才抽奖且为优先抽奖，默认杀妹就进行普通抽奖，具体见下方`draw_boss.cfg`。

| Tank Cvar | Witch Cvar | 默认值 Tank / Witch | 含义 |
|-|-|-|-|
| `draw_tank_kill_pool` | `draw_witch_kill_pool` | 1 / 1 | `0` 关闭、`1` 普通奖池、`2` 优先奖池 |
| `draw_tank_kill_weapon_mode` | `draw_witch_kill_weapon_mode` | 2 / 3 | `1` 枪械、`2` 近战、`3` 两者。 |
| `draw_tank_kill_recipients` | `draw_witch_kill_recipients` | -3 / -3 | -3 击杀者，-2 全体，-1 随机人数，0 关闭，正数N为随机选 N 位不同玩家 |

| 生成 Cvar | 默认（秒） | 含义 |
|-|-|-|
| `draw_special_spawn_interval_seconds` | 0.25 | 抽奖导致生成 Tank/Witch 的最短间隔 |

抽奖生成的tank或witch的各种参数受游戏内原版系统的影响

## 完整奖池与权重

单项概率 = **该项权重数值 ÷ 本奖池所有权重数值之和**。权重请设为非负整数。

例如默认配置：优先奖池的个人处死——权重为5，优先的所有权重合计为170，故优先抽奖的抽到个人处死的概率为5/170

### 优先奖池 · 20 项

| 编号 | 奖项 | 权重 Cvar | 默认 | 效果 |
|-|-|-|-|-|
| P01 | 空奖 | `draw_priority_weight_none` | 10 | 无角色效果 |
| P02 | 个人中毒 | `draw_priority_weight_drug` | 10 | 本人视角侧倾、晃动，默认 30 秒。 |
| P03 | 冰冻炸弹 | `draw_priority_weight_freeze_bomb` | 10 | 携带冰冻炸弹，默认 8 秒后冻结 200 范围内生还，默认冻结 15 秒。 |
| P04 | 定时炸弹 | `draw_priority_weight_time_bomb` | 10 | 携带炸弹，默认 8 秒后对 200 范围内生还和敌怪造成比例距衰伤害。 |
| P05 | 生成Tank | `draw_priority_weight_tank` | 5 | 原地刷出一个克。 |
| P06 | 生成Witch | `draw_priority_weight_witch` | 5 | 原地刷出一个妹。 |
| P07 | 个人低重力 | `draw_priority_weight_moon` | 10 | 本人重力倍率默认 0.1，持续 180 秒。 |
| P08 | 个人高重力 | `draw_priority_weight_heavy` | 10 | 本人重力倍率默认 3，在死亡、转队或回合清理等时机解除。 |
| P09 | 个人处死 | `draw_priority_weight_kill` | 10 | 处死抽奖者。 |
| P10 | 个人加血 | `draw_priority_weight_heal` | 10 | 随机增加 1～99 实血，受角色最大实血限制。 |
| P11 | 个人扣血 | `draw_priority_weight_hurt` | 10 | 随机扣除 1～99 实血，至少保留 1 实血。 |
| P12 | 个人缴械 | `draw_priority_weight_disarm` | 10 | 移除本人武器、投掷物和随身道具。 |
| P13 | 打胶 | `draw_priority_weight_jerk` | 10 | 本人在倒计时后打胶。 |
| P14 | 全员虚血 | `draw_priority_weight_temp_health_all` | 10 | 所有站立生还者含 BOT，默认变为 1 实血＋99 虚血，可选附加黑白。 |
| P15 | 全员加次数 | `draw_priority_weight_normal_credits_all` | 10 | 全体真人再获得普通抽奖机会，默认3次，和默认1次独立。 |
| P16 | 全员打胶 | `draw_priority_weight_jerk_all` | 5 | 所有存活生还者含 BOT、倒地者，各自启动一次打胶。 |
| P17 | 踢出房间 | `draw_priority_weight_kick` | 10 | 立刻将抽中者踢出服务器，允许立即重进。 |
| P18 | 随机黑白 | `draw_priority_weight_black_white` | 5 | 从存活真人生还者中随机选择，默认最多选 3 人施加最后黑白效果。 |
| P19 | 禁用本人抽奖 | `draw_priority_weight_disable_self` | 5 | 本人暂停两池抽奖。 |
| P20 | 全员禁用抽奖 | `draw_priority_weight_disable_all` | 5 | 所有人暂停两池抽奖。 |

### 普通奖池 · 42 项

| 编号 | 奖项 | 权重 Cvar | 默认 | 效果 |
|-|-|-|-|-|
| N01 | 全员满血 | `draw_normal_weight_heal_all` | 10 | 给站立生还者补满实血，可含 BOT。 |
| N02 | 清空小丧尸 | `draw_normal_weight_clear_common` | 10 | 清除当前地图的普通感染者。 |
| N03 | 清空敌怪 | `draw_normal_weight_kill_infected` | 10 | 清除普感、踢出特感 、处死 Tank 和 Witch。 |
| N04 | m16 | `draw_normal_weight_rifle` | 10 | 发放 M16 步枪。 |
| N05 | ak | `draw_normal_weight_rifle_ak47` | 10 | 发放 AK-47 步枪。 |
| N06 | 30连 | `draw_normal_weight_sniper_military` | 10 | 发放军用连狙。 |
| N07 | 15连 | `draw_normal_weight_hunting_rifle` | 10 | 发放猎枪。 |
| N08 | 一代连喷 | `draw_normal_weight_autoshotgun` | 10 | 发放一代自动霰弹枪。 |
| N09 | 二代连喷 | `draw_normal_weight_shotgun_spas` | 10 | 发放 SPAS。 |
| N10 | 铁喷 | `draw_normal_weight_shotgun_chrome` | 10 | 发放铬合金霰弹枪。 |
| N11 | 木喷 | `draw_normal_weight_pumpshotgun` | 10 | 发放泵动霰弹枪。 |
| N12 | 三连发 | `draw_normal_weight_rifle_desert` | 10 | 发放三连发步枪。 |
| N13 | 榴弹发射器 | `draw_normal_weight_grenade_launcher` | 10 | 发放榴弹发射器。 |
| N14 | uzi | `draw_normal_weight_smg` | 10 | 发放乌兹冲锋枪。 |
| N15 | mac10 | `draw_normal_weight_smg_silenced` | 10 | 发放消音冲锋枪。 |
| N16 | Scout | `draw_normal_weight_sniper_scout` | 10 | 发放 Scout 狙击枪。 |
| N17 | AWP | `draw_normal_weight_sniper_awp` | 10 | 发放 AWP 狙击枪。 |
| N18 | 医疗包 | `draw_normal_weight_first_aid_kit` | 10 | 发放一个医疗包。 |
| N19 | 止痛药 | `draw_normal_weight_pain_pills` | 10 | 发放一瓶止痛药。 |
| N20 | 肾上腺素 | `draw_normal_weight_adrenaline` | 10 | 发放一支可使用的肾上腺素。 |
| N21 | 电击器 | `draw_normal_weight_defibrillator` | 10 | 发放一个电击器。 |
| N22 | 马格南 | `draw_normal_weight_pistol_magnum` | 10 | 发放马格南手枪。 |
| N23 | 棒球棒 | `draw_normal_weight_baseball_bat` | 10 | 发放棒球棒。 |
| N24 | 土制炸弹 | `draw_normal_weight_pipe_bomb` | 10 | 发放一枚土制炸弹。 |
| N25 | 燃烧瓶 | `draw_normal_weight_molotov` | 10 | 发放一枚燃烧瓶。 |
| N26 | 胆汁 | `draw_normal_weight_vomitjar` | 10 | 发放一瓶胆汁。 |
| N27 | 燃烧弹升级包 | `draw_normal_weight_upgradepack_incendiary` | 10 | 发放燃烧弹升级包。 |
| N28 | 高爆弹升级包 | `draw_normal_weight_upgradepack_explosive` | 10 | 发放高爆弹升级包。 |
| N29 | 煤气罐 | `draw_normal_weight_propanetank` | 10 | 发放煤气罐。 |
| N30 | 汽油桶 | `draw_normal_weight_gascan` | 10 | 发放汽油桶。 |
| N31 | 氧气罐 | `draw_normal_weight_oxygentank` | 10 | 发放氧气罐。 |
| N32 | 召唤Witch | `draw_normal_weight_witch` | 5 | 原地刷一个妹。 |
| N33 | 连续两次尸潮 | `draw_normal_weight_mob` | 10 | 连续两次向游戏请求生成尸潮。 |
| N34 | 个人冰冻 | `draw_normal_weight_freeze` | 10 | 冻结抽奖者，默认 15 秒。 |
| N35 | 打胶 | `draw_normal_weight_jerk` | 10 | 本人在倒计时结束后打胶。 |
| N36 | 进行一次优先抽奖 | `draw_normal_weight_priority_draw` | 10 | 立即对本人进行一次优先奖。 |
| N37 | 个人低重力 | `draw_normal_weight_moon` | 10 | 本人限时低重力，与 P07 共用倍率和时长。 |
| N38 | 个人高重力 | `draw_normal_weight_heavy` | 10 | 本人高重力，与 P08 共用倍率。 |
| N39 | 补齐子弹 | `draw_normal_weight_refill_ammo` | 15 | 补齐枪械弹匣与主武器备弹。 |
| N40 | 兴奋效果 | `draw_normal_weight_adrenaline_effect` | 20 | 立即获得肾上腺素效果，默认 15 秒，不发物品或增加虚血。 |
| N41 | 禁用本人抽奖 | `draw_normal_weight_disable_self` | 5 | 本人暂停两池抽奖。 |
| N42 | 全员禁用抽奖 | `draw_normal_weight_disable_all` | 5 | 所有人暂停两池抽奖。 |

## 打胶及其附属模块 

使用`!jerk off`即可尝试打胶，倒计时后进行判定。打胶是本插件功能最丰富的模块

### 打胶

打胶成功的主效果为固定让本人扣血并公告，并对范围内的其他实体造成如下影响：队友回血，范围胆汁效果，范围煤气罐踉跄，范围百分比伤敌。默认配置只有范围内敌方踉跄和伤敌效果

打胶本人扣血的机制为**先扣实血**，不够扣的情况下**比例转换为虚血**，还不够扣就倒地

单章节打胶**次数过多**本身有**倒地和直接处死**机制，与是否黑白是否打包无关

以下为打胶效果参数和开关默认值，在`draw_jerk.cfg`中。

| Cvar | 默认 | 含义 |
|-|-|-|
| `draw_jerk_countdown_seconds` | 5 | 打胶完成前的倒计时秒数 |
| `draw_jerk_self_damage_hp` | 20 | 自身基础扣血，`0` 跳过这部分扣血 |
| `draw_jerk_temp_damage_ratio` | 2 | 实血用完后，剩余扣血按该倍率折成虚血扣除量 |
| `draw_jerk_round_incap_count` | 5 | 本局完成第几次时尝试强制倒地，`0` 关闭此次数条件 |
| `draw_jerk_round_death_count` | 8 | 达到该次数起处死，`0` 关闭此次数条件 |
| `draw_jerk_infected_damage_radius` | 100 | 对感染者的伤害半径 |
| `draw_jerk_infected_damage_enable` | 1 | 是否结算范围内感染者伤害 |
| `draw_jerk_infected_damage_percent` | 50 | 特感、Tank、Witch 的伤害百分比，可超过 100%。普感在伤害范围内固定清除 |
| `draw_jerk_bile_stagger_radius` | 100 | 胆汁和击退半径 |
| `draw_jerk_bile_survivors_enable` | 0 | 是否对生还者施加胆汁 |
| `draw_jerk_bile_infected_enable` | 1 | 是否对感染者施加胆汁效果 |
| `draw_jerk_stagger_survivors_enable` | 1 | 是否对打胶者以外的周围生还者施加爆炸式踉跄击退 |
| `draw_jerk_stagger_infected_enable` | 1 | 是否对周围普感、特感、Tank 和 Witch 施加爆炸式踉跄击退 |
| `draw_jerk_test_cooldown_seconds` | 0 | `!jerk off` 的冷却秒数 |
| `draw_jerk_team_heal_enable` | 1 | 打胶完成时治疗周围队友，0关闭，1开启 |
| `draw_jerk_team_heal_radius` | 200 | 队友治疗半径，独立于胆汁、击退和伤害 |
| `draw_jerk_team_heal_real_hp` | 10 | 站立队友恢复实血，0关闭实血治疗 |
| `draw_jerk_team_heal_temp_hp` | 10 | 站立队友额外恢复虚血，0关闭虚血治疗 |
| `draw_jerk_team_heal_bots_enable` | 1 | 队友治疗包含BOT，0仅真人，1含BOT |
| `draw_jerk_team_heal_incap_hp` | 50 | 倒地队友恢复倒地血量，0关闭，不自动扶起 |

### 贞操锁与炸膛

贞操锁可自由佩戴，用 `!ldw` 查看和切换佩戴状态，用 `!lock` 直接戴上或摘下。佩戴后免疫打胶产生的踉跄击退和加血效果。管理员默认自动佩戴。

贞操锁佩戴后，自身打胶变为概率成功，默认配置为1%。如果成功则记为**炸膛**，除了打胶本身的效果外，还有额外的持续流血效果，**单次扣血机制引用打胶本身的扣血机制和虚血转换比例。**

每局临时名单分发或 `!proaddrnd` 重抽时，**贞操锁也会随机分发**。默认为同步临时名单

以下为贞操锁效果参数和默认配置，在`draw_jerk.cfg`中

| Cvar | 默认 | 作用 |
|-|-|-|
| `draw_lock_enable` | 1 | 贞操锁模块总开关，0 关闭，1 开启 |
| `draw_lock_admin_enable` | 1 | SourceMod 管理员自动佩戴。关闭后仍可通过名单佩戴 |
| `draw_lock_random_member_count` | -3 | -3 跟随临时优先名单及其手动增删，-2 全体，-1 随机人数，0 停止名单分发，正数指定随机人数上限。独立抽选时自动佩戴者不占名额 |
| `draw_lock_success_percent` | 1 | 成功率，整数 0～100，0 必失败，100 必炸膛 |
| `draw_lock_burst_damage_hp` | 2 | 每秒额外扣血量，0 关闭持续扣血 |
| `draw_lock_burst_duration_seconds` | 10 | 持续整数秒数，0 关闭持续扣血 |

## 全部设置与特殊取值

下表列出 v1.3.1 其他模块参数。具体说明请见各自cfg源文件。

### 总开关、次数与冷却

| Cvar | 默认 | 含义 |
|-|-|-|
| `draw_enable` | 1 | 抽奖总开关 |
| `draw_disable_self_seconds` | 60 | 两池共用的个人禁抽秒数，0 持续到回合结束 |
| `draw_disable_all_seconds` | 30 | 两池共用的全员禁抽秒数，0 持续到回合结束 |
| `draw_disable_mode` | 2 | 个人禁抽期间触发全员禁抽时，1 叠加，2 取长覆盖，3 替换 |
| `draw_disable_admin` | 1 | 管理员面板直选普通或优先奖项，1 受禁抽限制，0 忽略禁抽。测试命令仍受限 |
| `draw_disable_tank` | 1 | Tank 击杀抽奖，1 受禁抽限制，0 忽略禁抽 |
| `draw_disable_witch` | 1 | Witch 击杀抽奖，1 受禁抽限制，0 忽略禁抽 |
| `draw_normal_chapter_credits` | 3 | 每章节真人初始普通机会，`0` 不送 |
| `draw_normal_credits_per_priority_draw` | 1 | 每次优先抽奖给在线真人的固定普通次数，`0` 不送 |
| `draw_normal_cooldown_seconds` | 0 | 每人普通抽奖冷却秒数 |
| `draw_test_cooldown_seconds` | 0 | `!drawpro`、`!drawnrm` 冷却秒数，两条命令各自计时 |
| `draw_priority_random_member_count` | 3 | 每局临时优先人数，`-2` 全体候选、`-1` 从 1 至总人数随机、`0` 关闭、正整数为最多选几人 |
| `draw_debug_enable` | 0 | 开启后写入触发诊断日志 |

抽奖测试需要管理员 `b` 权限。`draw_test_cooldown_seconds` 和 `draw_jerk_test_cooldown_seconds` 可限制使用频率。

### 安全门与爆炸物开关与参数

| Cvar | 默认 | 含义 |
|-|-|-|
| `draw_door_enable` | 1 | 安全门抽奖开关 |
| `draw_door_trigger_threshold` | 1 | 开、关分别累计，超过该值触发。设 `0` 表示任一有效动作尝试抽奖 |
| `draw_door_cooldown_seconds` | 0 | 每人玩门抽奖冷却秒数，开关共用冷却 |
| `draw_door_progress_hint_enable` | 1 | 本章首次有效门操作提示 |
| `draw_explosion_enable` | 1 | 引燃和引爆模块总开关 |
| `draw_explosion_cooldown_seconds` | 0 | 同一真人同一物品类型的优先抽奖冷却秒数 |
| `draw_explosion_gascan_enable` | 1 | 汽油桶 |
| `draw_explosion_fuelbarrel_enable` | 1 | 白色大油桶 |
| `draw_explosion_propane_enable` | 1 | 煤气罐 |
| `draw_explosion_oxygen_enable` | 1 | 氧气瓶 |
| `draw_explosion_barricade_enable` | 1 | 路障油桶 |
| `draw_explosion_gaspump_enable` | 1 | 汽油泵 |
| `draw_explosion_fireworks_enable` | 1 | 烟花盒 |
| `draw_explosion_oildrum_enable` | 1 | 爆炸大油桶 |

### 冰冻炸弹、定时炸弹参数

| Cvar | 默认 | 含义 |
|-|-|-|
| `draw_normal_freeze_duration_seconds` | 15 | 普通个人冰冻秒数 |
| `draw_priority_freeze_bomb_duration_seconds` | 15 | 冰冻炸弹施加的冻结秒数 |
| `draw_priority_freeze_bomb_countdown_seconds` | 8 | 冰冻炸弹引爆倒计时 |
| `draw_priority_freeze_bomb_radius` | 200 | 冰冻炸弹半径 |
| `draw_priority_time_bomb_countdown_seconds` | 8 | 定时炸弹引爆倒计时 |
| `draw_priority_time_bomb_radius` | 200 | 定时炸弹半径 |
| `draw_priority_time_bomb_center_damage_percent` | 80 | 中心伤害，占目标最大实血的百分比 |
| `draw_priority_time_bomb_edge_damage_percent` | 0 | 边缘伤害百分比 |
| `draw_priority_time_bomb_carrier_mode` | 1 | 携带者结算，`0` 处死，`1` 尝试强制倒地，`2` 按中心伤害正常结算 |
| `draw_countdown_keep_on_idle` | 0 | 闲置旁观重进后，`0` 取消打胶和两种炸弹，`1` 随角色继续原倒计时 |

定时炸弹伤害覆盖范围内的生还者、小丧尸、特感、Tank 和 Witch。半径内伤害按中心到边缘线性计算，两端都能超过 100%，也允许边缘高过中心。例如中心 `50`、边缘 `150`，则半径中点为目标最大实血的 `100%`。

打胶和炸弹默认在开始及最后 3 秒播报。再次抽中同一类炸弹完全重置

### 黑白、重力、加扣血和物资

| Cvar | 默认 | 含义 |
|-|-|-|
| `draw_priority_drug_duration_seconds` | 30 | 中毒奖项的视角晃动秒数 |
| `draw_gravity_low_multiplier` | 0.1 | P07 和 N37 的低重力倍率 |
| `draw_gravity_low_duration_seconds` | 180 | P07 和 N37 的低重力持续秒数 |
| `draw_gravity_high_multiplier` | 3 | P08 和 N38 的高重力倍率 |
| `draw_priority_heal_min_hp` | 1 | 随机加实血下限 |
| `draw_priority_heal_max_hp` | 99 | 随机加实血上限 |
| `draw_priority_hurt_min_hp` | 1 | 随机扣实血下限 |
| `draw_priority_hurt_max_hp` | 99 | 随机扣实血上限 |
| `draw_priority_all_temp_health_total_hp` | 100 | P14 的指定总血量，例 `100` = 1 实血＋99 虚血 |
| `draw_priority_all_temp_health_black_white_enable` | 0 | P14 是否给受影响角色附加黑白 |
| `draw_priority_bonus_normal_credits` | 3 | P15 的额外普通次数，另计优先奖固定赠送 |
| `draw_priority_black_white_count` | 3 | P18 选中人数，`-2` 全体候选、`-1` 随机人数、`0` 不施加、正值为上限 |
| `draw_normal_adrenaline_effect_seconds` | 15 | N40 直接肾上腺素的持续秒数 |

重力倍率 `1` 是正常重力。重力改变效果会在死亡、切队或章节结算时解除。P18 候选为存活的真人生还者，可含倒地者。P14 只对站立生还者生效，可含 BOT。黑白按游戏的最后一命状态施加。



## 实用配置示例

默认的cfg值是一套通用的配套6-8人的配置。比较轻量友好，喜欢重度整蛊娱乐的腐竹可以提高witch tank生成概率权重。



## 问题排查与兼容性

| 现象 | 检查方法 |
|-|-|
| 命令无反应、插件未加载 | 看 `sm plugins list` 和 `addons/sourcemod/logs/`，核对 SMX 位置及 Left 4 DHooks 运行环境 |
| `!drawpro` 正常，但开门或点桶没抽奖 | 测试命令绕过名单。查运行名单、Steam2 ID、总开关、对应触发开关、冷却和奖池总权重 |
| 门动了几次仍未触发 | 开和关分别累计，默认各第 2 次。检查参考安全门插件的操作间隔与限制。可用 `sm_cvar draw_debug_enable 1` 观察 `[Door]` |
| 爆炸物没有抽奖 | 打开诊断看 `[Explosion]` 是否识别了物品、真人归属和名单。连锁爆炸或自定义模型需要在目标地图验证 |
| Tank/Witch 最后一击未发奖 | 检查相应奖池、武器模式、发奖对象模式 和发奖时的角色状态。`[TankDraw]` 中 `finisher=1` 是枪械、`2` 是近战、`0` 是未识别 |
| 我修改了 CFG，值却没生效 | 确认修改的是正在运行的服务器目录。用 `exec sourcemod/对应文件.cfg` 重新执行，再用 `sm_cvar 参数名` 查询 |
| 聊天提示或抽奖菜单重复 | 检查是否重复加载旧抽奖插件，或同时加载了独立爆炸提示插件 |
| 换图后余额少了，或名单成员不见了 | 余额按章节重置。`!proadd` 只改内存，一般名单菜单会写回 `draw_priority_memberlist.cfg` |
#（注：内容由AI生成）