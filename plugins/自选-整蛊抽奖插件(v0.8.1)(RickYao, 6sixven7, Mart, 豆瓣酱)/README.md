# 求生之路 2 双奖池抽奖 v0.8.1

本插件面向《求生之路 2》SourceMod 服务器。所有真人玩家都能领取普通抽奖次数，优先名单成员可通过开关安全门或引爆指定物品触发自动抽奖。服主也可以让击杀 Tank、Witch 直接发奖。普通奖池有 38 项，优先奖池有 17 项。

随包权重会启用处死、踢出房间、全员打胶和清场等奖项。`!drawpro`、`!drawnrm` 和 `!jerk off` 对普通玩家开放，并会实际执行奖项。前两个测试命令默认无冷却，可通过 `draw_test_cooldown` 限制调用频率。

## 安装与升级

服务器需要已能运行 SourceMod，且已安装匹配服务器版本的 SDKTools、SDKHooks 和 **Left 4 DHooks**。随包 `include/` 用于编译源码。安装服端运行文件时使用下表路径，路径均相对于服务器的 `left4dead2/`。

| 文件 | 放置位置 |
| --- | --- |
| `l4d2_dual_draw.smx` | `addons/sourcemod/plugins/` |
| 四个 `draw_*.cfg` | `cfg/sourcemod/` |
| `l4d2_dual_draw.sp`、`include/` | 自行编译时使用源码和配套 include，另需 SourceMod 标准 include |

1. 首次安装时，放入 SMX 和随包 CFG，在 `draw_priority_memberlist.cfg` 填入要启用的优先账号。
2. 从旧版升级时，用新版 SMX 替换旧版，保留自己的四个 CFG。插件加载时会为三个数值 CFG 追加缺失项，现有值继续有效。目录需要可写才能生成或追加配置。
3. 启动服务器或换图后，在服务器控制台执行 `sm plugins list`，确认插件已加载。配置完成时控制台会出现 `[Dual Draw] CFG loaded`，其中 `IDs` 是名单条目数，`priority total` 和 `normal total` 是当前奖池总权重。

旧版 Lucky Draw 也注册了 `!ldw`。如发现菜单重复，检查是否同时加载了两个版本或旧抽奖插件。

## 四个配置文件

| 文件 | 内容 |
| --- | --- |
| `draw_settings.cfg` | 总开关、次数、冷却、效果数值、门和爆炸物触发、Tank/Witch 击杀抽奖 |
| `draw_priority.cfg` | 17 个优先奖项的独立权重 |
| `draw_normal.cfg` | 38 个普通奖项的独立权重 |
| `draw_priority_memberlist.cfg` | 优先抽奖成员名单 |

插件启动和地图配置阶段依上表顺序执行四个文件。缺失的 CFG 会按类别生成。手动修改后，可在服务器控制台执行对应文件，无需重载插件。例如，修改普通奖池后执行 `exec sourcemod/draw_normal.cfg`。用 `sm_cvar draw_normal_weight_rifle_ak47 30` 可临时调权重，要在之后的地图继续使用该值，请同步修改 CFG。

v0.8.0 的源码与随包设置同步了提供的 44 项数值。默认每章 3 次普通机会，每次优先抽奖固定赠送 1 次，普通冰冻 15 秒，两类炸弹半径均为 200，定时炸弹中心伤害 99，个人加血和扣血的随机范围均为 1～99。数值调整以 `draw_settings.cfg` 为准。

## 玩家与管理员命令

| 聊天命令 | 玩家控制台命令 | 权限和行为 |
| --- | --- | --- |
| `!ldw`、`!draw` | `sm_ldw`、`sm_draw` | 真人查看余额和打开菜单。存活且站立的真人生还者可消费 1 次普通机会抽奖 |
| `!drawnrm` | `sm_drawnrm` | 存活且站立的真人生还者免费实际抽一次普通奖 |
| `!drawpro` | `sm_drawpro` | 存活且站立的真人生还者免费实际抽一次优先奖，无需在名单，照常公示和发放全员赠送 |
| `!jerk off` | `sm_jerk off` | 存活且站立的真人生还者直接启动 P13 效果，无需抽奖或消耗次数 |
| `!proadd STEAM_x:x:xxx` | `sm_proadd STEAM_x:x:xxx` | 通用管理员 `b` 权限，即时加入内存名单 |

`!drawpro` 与 `!drawnrm` 都使用 `draw_test_cooldown`，分别计时。`!jerk off` 使用 `draw_jerk_test_cooldown`。冷却值单位为秒，支持小数，`0` 表示无冷却。

服务器控制台可执行 `draw_priority_clear` 清空内存名单，或执行 `draw_priority_add "STEAM_1:0:12345678"` 添加一人。管理员命令与服务器控制台命令都只更新运行中的名单。需要跨换图或重载保留时，请更新名单文件。

## 普通次数与优先名单

- 普通次数按 Steam2 ID 在内存中记录。每章首次进入时领取初始次数，中途首次加入也可领取一次。
- 同一章节内，死亡、转队、断线重连和失败重开保留余额。正常过关或换图清空旧账本，插件重载和服务器重启也会丢失内存余额。
- 每次成功抽出一个优先奖项，所有当前在线且能读取 SteamID 的真人都收到固定赠送，包括抽奖者本人、死者和旁观者。抽到空奖也发放。P15 在固定赠送之外额外增加次数。
- 普通抽奖在奖池全零时不扣次数。若奖项返回执行失败，手动抽奖会退还该次机会。游戏物品生成命令的实际结果仍受游戏和地图状态影响。
- 名单文件首行保留 `draw_priority_clear`，后面每行填写一个 `draw_priority_add` 命令。重新执行名单文件会先清空内存名单，再加载文件里的账号。Steam2 ID 必须与游戏服务器返回的字符串一致，`STEAM_0` 和 `STEAM_1` 不互换。

```cfg
draw_priority_clear
draw_priority_add "STEAM_1:0:12345678"
draw_priority_add "STEAM_1:1:23456789"
```

## 自动抽奖

**安全门。** 名单内的真人生还者实际开关 `checkpoint` 安全门时，开门、关门分别计数。`draw_door_limit "1"` 表示同一方向第 2 次有效动作尝试抽奖，成功后清空该方向计数。`draw_door_progress "1"` 在本章首次有效操作时对本人提示一次。门没有实际动作的按键不计数。若另装了 `l4d2_saferoomdoor`，它自身的门操作间隔和处罚仍生效。需要取消该插件的门间隔时，在它的配置中设置 `l4d2_enabled_safeRoomDoor_f "0"`。

**引燃和引爆。** 识别汽油桶、白色大油桶、煤气罐、氧气瓶、路障油桶、汽油泵、烟花盒、爆炸大油桶。`draw_explosion_enable` 控制总开关，各 `draw_trigger_*` 控制物品类型。成功归属到名单玩家时尝试优先抽奖，同一物品的重复信号合并处理。`draw_explosion_cooldown` 按玩家和物品类型计时。与旧 Explosion Announcer 同时加载时，可能看到两套引燃提示。

**结算。** 优先结果通过全服聊天和屏幕提示即时展示，快速触发时屏幕可能只看见最新一条。`draw_hud_seconds` 是旧配置兼容项。普通抽奖结果通过聊天展示。普通抽奖、玩门和引爆分别由 `draw_normal_cooldown`、`draw_door_cooldown` 和 `draw_explosion_cooldown` 控制，随包均为 `0`。

### Tank 与 Witch 击杀抽奖

Tank 和 Witch 各有一套参数。`tank` 可替换成 `witch`。两者默认均关闭。

| 参数后缀 | 默认 | 取值 |
| --- | --- | --- |
| `_kill_pool` | `0` | `0` 关闭、`1` 普通池、`2` 优先池 |
| `_kill_weapon` | `3` | `1` 枪杀、`2` 近战、`3` 两者均可 |
| `_kill_target` | `1` | `1` 击杀者、`2` 随机指定人数、`3` 全体合资格生还者 |
| `_kill_count` | `1` | 仅随机模式使用。无放回抽选，候选人数不足时按实际人数发奖 |

例如，将以下内容写入 `draw_settings.cfg`，可启用枪杀或近战击杀 Tank 后随机给最多两名合资格生还者抽优先奖。

```cfg
draw_tank_kill_pool "2"
draw_tank_kill_weapon "3"
draw_tank_kill_target "2"
draw_tank_kill_count "2"
```

最后一击须归属真人生还者。枪类包括榴弹发射器，近战包括电锯。燃烧、环境和奖项清场不在触发范围。发奖时的候选是在线、存活且站立的真人生还者。每名选中者各抽一次，不扣普通次数。链接优先奖池时，发奖对象无需在优先名单，每次优先抽奖照常向在线真人发固定赠送。

## 奖池与权重

各项概率等于该项权重除以同池权重之和。权重用非负整数，设为 `0` 即排除。两池独立计算，全部为零时暂停该池抽取。随包所有奖项均为 `10`，优先单项约 **5.88%**，普通单项约 **2.63%**。例如，仅保留两项，权重分别为 `30`、`40`，概率分别为 `30/70`、`40/70`。

### 优先奖池（17 项）

权重前缀为 `draw_priority_weight_`。

| 编号 | 奖项 | 权重后缀 | 效果与随包默认值 |
| --- | --- | --- | --- |
| P01 | 空奖 | `none` | 仍发固定全员次数 |
| P02 | 个人中毒 | `drug` | 本人视角晃动 30 秒 |
| P03 | 冰冻炸弹 | `freeze_bomb` | 默认 8 秒后引爆，半径 200 内的存活生还者冻结 15 秒 |
| P04 | 定时炸弹 | `time_bomb` | 默认 8 秒后处死携带者，并对半径 200 内其他存活生还者造成衰减伤害，中心伤害 99 |
| P05 | 生成 Tank | `tank` | 尝试在本人位置生成 Tank |
| P06 | 生成 Witch | `witch` | 尝试在本人位置生成 Witch |
| P07 | 限时个人低重力 | `moon` | 本人重力倍率 `0.1`，持续 180 秒 |
| P08 | 个人高重力 | `heavy` | 本人重力倍率 `3`，死亡、转队或回合结束等情况解除 |
| P09 | 个人处死 | `kill` | 处死抽奖者 |
| P10 | 个人加血 | `heal` | 随机增加 1～99 实血，受最大实血限制 |
| P11 | 个人扣血 | `hurt` | 随机扣除 1～99 实血，至少保留 1 实血 |
| P12 | 个人缴械 | `disarm` | 移除本人的武器和随身物品 |
| P13 | 打胶 | `jerk` | 倒计时后扣本人实血并产生范围效果，详见下文 |
| P14 | 全员指定虚血 | `temp_health_all` | 站立生还者含 BOT，按指定总血量改为 1 实血加剩余虚血，默认 1 实血＋99 虚血 |
| P15 | 全员增加普通抽奖指定次数 | `normal_credits_all` | 在线真人默认额外获得 3 次，与固定 1 次赠送叠加 |
| P16 | 全员打胶 | `jerk_all` | 所有存活生还者含 BOT、倒地者，各自启动 P13 的倒计时与效果 |
| P17 | 踢出房间 | `kick` | 踢出抽中者，可以立即重新加入。同章普通余额保留 |

### 普通奖池（38 项）

权重前缀为 `draw_normal_weight_`。单件武器、药品或道具各自占一个权重。

| 编号 | 奖项 | 权重后缀 |
| --- | --- | --- |
| N01 | 全体站立生还者补满实血 | `heal_all` |
| N02 | 清除普通感染者 | `clear_common` |
| N03 | 清除普感、踢出非 Tank 特感 BOT、处死 Tank 和 Witch | `kill_infected` |
| N04 | M16 | `rifle` |
| N05 | AK47 | `rifle_ak47` |
| N06 | 军用连狙 | `sniper_military` |
| N07 | 猎枪 | `hunting_rifle` |
| N08 | 自动霰弹枪 | `autoshotgun` |
| N09 | SPAS | `shotgun_spas` |
| N10 | 铬合金霰弹枪 | `shotgun_chrome` |
| N11 | 泵动霰弹枪 | `pumpshotgun` |
| N12 | 沙漠步枪 | `rifle_desert` |
| N13 | 榴弹发射器 | `grenade_launcher` |
| N14 | 乌兹 | `smg` |
| N15 | 消音冲锋枪 | `smg_silenced` |
| N16 | Scout | `sniper_scout` |
| N17 | AWP | `sniper_awp` |
| N18 | 医疗包 | `first_aid_kit` |
| N19 | 止痛药 | `pain_pills` |
| N20 | 肾上腺素 | `adrenaline` |
| N21 | 电击器 | `defibrillator` |
| N22 | 马格南 | `pistol_magnum` |
| N23 | 棒球棒 | `baseball_bat` |
| N24 | 土制炸弹 | `pipe_bomb` |
| N25 | 燃烧瓶 | `molotov` |
| N26 | 胆汁 | `vomitjar` |
| N27 | 燃烧弹升级包 | `upgradepack_incendiary` |
| N28 | 高爆弹升级包 | `upgradepack_explosive` |
| N29 | 煤气罐 | `propanetank` |
| N30 | 汽油桶 | `gascan` |
| N31 | 氧气罐 | `oxygentank` |
| N32 | 召唤 Witch | `witch` |
| N33 | 连续两次请求游戏生成尸潮 | `mob` |
| N34 | 个人冰冻，默认 15 秒 | `freeze` |
| N35 | 打胶，共用 P13 的参数 | `jerk` |
| N36 | 免费执行一次优先抽奖，含公示和固定全员赠送 | `priority_draw` |
| N37 | 限时个人低重力，共用 P07 的参数 | `moon` |
| N38 | 个人高重力，共用 P08 的参数 | `heavy` |

N03 沿用旧权重键 `draw_normal_weight_kill_infected`。真人非 Tank 特感不在该奖项的踢除范围内。P07、P08、N37、N38 的抽中概率各自独立，效果数值用 `draw_priority_moon_gravity`、`draw_priority_moon_duration` 和 `draw_priority_heavy_gravity` 调整。

### 打胶与全员奖项

P13 和 N35 对抽奖者启动倒计时，P16 对每名存活生还者各启动一次。默认 5 秒后公屏显示完成，本人扣 20 实血，血量不足会死亡。效果以完成时的位置为中心，半径默认 500，对范围内存活生还者施加 Boomer 喷吐，并清除范围内普感、特感、Tank 与 Witch。`draw_jerk_*` 可设置倒计时、扣血、半径，以及是否喷吐或清除感染者。重复触发刷新该人的倒计时。断线、死亡、转队或回合结束会取消相关计时。

`draw_priority_all_temp_health` 调整 P14 的目标总血量，初始值是 100，虚血随后按游戏规则衰减。`draw_priority_all_normal_credits` 调整 P15 的额外次数，`draw_normal_grant_on_priority` 调整每次优先抽奖的固定赠送。默认抽到 P15 时每位在线真人合计获得 4 次普通机会。

## 常见问题

| 现象 | 检查方法 |
| --- | --- |
| 插件没有加载 | 查看 `sm plugins list` 和 `addons/sourcemod/logs/` 下的错误日志，核对 Left 4 DHooks 运行环境与 SMX 位置 |
| `!drawpro` 正常，门和爆炸物都不触发 | 查看启动输出的 `IDs`，检查名单有无被注释、是否执行了正确的文件、Steam2 ID 前缀是否一致。`!drawpro` 跳过名单检查 |
| 玩门始终不触发 | 检查 `draw_door_enable`、`draw_door_limit` 和旧安全门插件的门操作间隔。用实际发生的开门或关门计算对应方向次数 |
| 个别爆炸物不触发 | 检查 `draw_explosion_enable`、该物品的 `draw_trigger_*` 和玩家归属。自定义模型或连锁爆炸可能与标准物品不同 |
| 击杀 Tank 或 Witch 没发奖 | 两者默认关闭。确认对应 `_kill_pool` 非零，最后一击武器符合 `_kill_weapon`，有符合资格的发奖对象，所选奖池总权重大于 0 |
| 看起来改了权重但概率没变 | 执行对应的奖池 CFG，检查修改的是优先还是普通后缀。总权重包含同池所有大于零的项 |
| 开关正常但仍漏发 | 执行 `sm_cvar draw_debug 1`，复现后在 SourceMod 日志查 `[Door]`、`[Explosion]` 和 `[Cooldown]`。其中 `priority=0` 表示当次玩家未通过名单检查 |

v0.8.0 已通过 SourcePawn 1.11 编译，并核对配置键、奖池和三种击杀发奖对象模式。不同地图与插件组合下的最后一击识别、武器生成及清场效果仍需以游戏内表现为准。

玩法参考 `L4D2_Lucky_Drawv`、Rick Yao 的 L4D2 Tank Draw、豆瓣酱な的 `l4d2_saferoomdoor`，以及 Mart 的 Explosion Announcer。在sp文件源代码中有url
