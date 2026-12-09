# L4D2 双奖池抽奖 v0.9.4 · 服主手册

这个 SourceMod 插件提供两套独立奖池。普通池有 **40 项**，包括武器、物资、队伍效果和惩罚。优先池有 **18 项**，包括空奖、个人或全队效果、生成特殊感染者以及踢出房间。抽到的奖项会实际改变游戏状态，测试命令也会结算奖品。

- [安装与首次开服](#setup)
- [指令、权限与抽奖次数](#commands)
- [管理员抽奖菜单](#admin-menu)
- [优先名单与自动抽奖](#triggers)
- [完整奖池与权重](#pools)
- [全部设置与特殊取值](#cvars)
- [实用配置示例](#examples)
- [问题排查与兼容性](#troubleshooting)

<a id="setup"></a>
## 安装与首次开服

服务器需要可用的 **SourceMod、SDKTools、SDKHooks 和 Left 4 DHooks**，包括匹配服务器版本的运行插件和 gamedata。安装包里的 Left 4 DHooks `include/` 是编译用头文件，部署时仍需要 Left 4 DHooks 运行环境。

| 文件或目录 | 相对于服务器的安装位置 |
| --- | --- |
| `l4d2_dual_draw.smx` | `left4dead2/addons/sourcemod/plugins/` |
| 四份 `draw_*.cfg` | `left4dead2/cfg/sourcemod/` |
| 可选的 `l4d2_dual_draw.sp` | `left4dead2/addons/sourcemod/scripting/` |
| 可选的 Left 4 DHooks 编译头文件 | 使用包内 `left4dead2/addons/sourcemod/include/`，编译时同时提供 SourceMod 标准 include |

1. 首次安装可合并包内 `left4dead2/`。已有服先备份并保留自己的 CFG，替换 SMX 即可。插件加载时生成缺失文件，并向已有的三个数值 CFG 追加缺失 Cvar。
2. 启服或在服务器控制台执行 `sm plugins load l4d2_dual_draw`。已运行旧版并替换 SMX 时可执行 `sm plugins reload l4d2_dual_draw`。重载会重置当前章节的内存余额。
3. 用 `sm plugins list` 确认加载。初始配置执行完毕时，控制台会输出 `[Dual Draw] CFG loaded`，包含名单条目数以及两个奖池的总权重。
4. 让站立的真人生还者用 `!ldw` 查看普通次数。首次实测可以只启用确定效果的奖项，做法见[配置示例](#examples)。

| 文件 | 负责什么 |
| --- | --- |
| `draw_settings.cfg` | 总开关、次数、冷却、敌怪触发条件和奖品参数 |
| `draw_priority.cfg` | 优先奖池权重 |
| `draw_normal.cfg` | 普通奖池权重 |
| `draw_priority_memberlist.cfg` | 长期优先名单 |

每次配置加载按上表顺序执行。手动改完 CFG 后，在**服务器控制台**执行对应文件即可生效，无需重载 SMX。

已有服务器会继续读取原 CFG 中的值。要采用随包默认值，可按本手册的表格核对和修改自己的 CFG。优先名单文件随包提供空白模板，已有名单请沿用。

```text
exec sourcemod/draw_settings.cfg
exec sourcemod/draw_priority.cfg
exec sourcemod/draw_normal.cfg
exec sourcemod/draw_priority_memberlist.cfg
```

<a id="commands"></a>
## 指令、权限与抽奖次数

| 聊天输入 | 控制台输入 | 权限和结果 |
| --- | --- | --- |
| `!ldw` | `sm_ldw` | 真人查看余额、打开普通抽奖菜单。选择抽奖后自动刷新菜单，可手动关闭 |
| `!draw` | `sm_draw` | 真人消耗 1 次机会直接抽普通奖 |
| `!drawnrm` | `sm_drawnrm` | 游客命令，免费实际抽一次普通奖 |
| `!drawpro` | `sm_drawpro` | 游客命令，免费抽一次优先奖，照常公示及发放固定赠送 |
| `!jerk off` | `sm_jerk off` | 游客命令，直接开始个人打胶倒计时，无需抽奖或消耗次数 |
| `!proadd STEAM_x:x:xxx` | `sm_proadd STEAM_x:x:xxx` | 通用管理员 `b` 权限，立即添加运行名单 |
| `!drawadm` | `sm_drawadm` | 管理员 `b` 权限，打开抽奖管理菜单 |
| `!proaddrnd` | `sm_proaddrnd` | 通用管理员 `b` 权限，重新抽取本局临时优先名单 |
| 服务器控制台 | `draw_priority_add STEAM_x:x:xxx` | 添加一个运行名单成员，可写进名单 CFG |
| 服务器控制台 | `draw_priority_clear` | 清空文件或手动命令维护的运行名单，临时随机名单由 `!proaddrnd` 和回合生命周期管理 |

手动抽奖及游客测试效果要求**存活且站立的真人生还者**。旁观者、死者和倒地者可保有普通余额，恢复资格后再消费。游客测试和 Boss 击杀抽奖不消耗余额。手动普通池总权重为 0 时不扣次数，奖品同步执行失败会退回这次机会。已送入队列的 Tank/Witch 生成奖项随后失败时，聊天会提示生成失败。

普通余额按 Steam2 ID 存在内存中。每章首次进入默认领 **3 次**，中途首次加入也能领。同一地图章节内死亡、切队、失败重开、断线重连都保留余额。过关换图、服务器重启或重载插件会清空旧余额。

每次成功选出优先奖项，所有在线且可读取 SteamID 的真人各获普通次数，默认 **1 次**。包括抽奖者、死者和旁观者，抽到空奖也发放。P15 另外赠送默认 **3 次**，因此默认合计每人 **4 次**。普通奖通过聊天公示，优先奖另有屏幕提示。

<a id="admin-menu"></a>
## 管理员抽奖菜单

拥有通用管理员 `b` 权限的真人在游戏中输入 `!drawadm` 或玩家控制台 `sm_drawadm`。子菜单按已有 N/P 编号和简短奖名列出，返回可回到主菜单。

| 菜单项 | 行为 |
| --- | --- |
| 普通奖池 | 给操作的管理员本人结算指定 N 奖项，无需消耗普通机会，可选权重为 0 的奖品 |
| 优先奖池 | 给操作的管理员本人结算指定 P 奖项，照常公示并发放全员普通次数 |
| 普通权重 | 只把所选 N 奖项的运行权重设为 0 |
| 优先权重 | 只把所选 P 奖项的运行权重设为 0 |
| 读取默认cfg权重 | 重新读取服务器上实际保存的两份奖池 CFG。缺少的条目取源码默认权重，两份读取均成功才应用 |

直接选择奖品需要正在进行的章节，且管理员是存活、站立的生还者。权重归零只影响运行中的随机抽取，无需编辑文件，换图或重新执行奖池 CFG 会读取磁盘中的值。重读权重只处理奖池 Cvar 的直接赋值行，允许带引号的整数，读取失败会保留当时的权重。

<a id="triggers"></a>
## 优先名单与自动抽奖

### 名单

长期名单写在 `draw_priority_memberlist.cfg` 中，按服务器实际返回的 Steam2 ID 填写。代码按完整字符串匹配，`STEAM_0:…` 和 `STEAM_1:…` 需要分别核对。

```cfg
draw_priority_clear
draw_priority_add "STEAM_1:0:12345678"
draw_priority_add "STEAM_1:1:23456789"
```

将示例替换成真实账号。再次执行文件时，首行会清理旧运行名单，再读入文件里的成员。因此 `!proadd` 加入的人如需跨重载或换图保留，应写回文件。

每局还有一份**临时优先名单**。开始走出安全区域时或配置就绪后的 10 秒补选，默认从能读取 SteamID 的在线真人中随机选最多 3 人，和长期名单合并生效。`!proaddrnd` 用当前人数设置重抽，下一局临时名单重置。

### 安全门与爆炸物

- **安全门**仅计入真人生还者对检查点门的有效动作，开、关独立累计。默认门槛 `1`，所以同一个方向第 **2** 次才抽，成功抽后清该方向计数。`0` 表示每次有效操作尝试抽奖。每章节首次有效动作可向本人提示。别的插件拦下使用导致门没动时，按键不计数。
- **引燃和引爆**要求事件能归属到真人。名单命中才尝试优先抽奖。按物品种类分别配置和计冷却。同一实体的重复事件只处理一次。支持汽油桶、白色大油桶、煤气罐、氧气瓶、路障油桶、汽油泵、烟花盒和爆炸大油桶。

### 击杀 Tank 或 Witch

两种敌怪各有一套独立设置，**默认关闭**。符合武器筛选的最后一击须归属真人生还者，归属不明、环境击杀和奖项清场不计。发奖对象从存活且站立的真人生还者中选择，多人模式每人各抽一次。抽到 N36 或触发击杀优先池均无需名单资格，优先奖仍发全员固定赠送。

<a id="pools"></a>
## 完整奖池与权重

单项概率 = **该项权重 ÷ 本奖池所有权重之和**。两池独立，每次抽一个奖项。权重使用非负整数，`0` 排除该项，全池为 `0` 时暂停该池。随包每项权重都是 `10`，因此优先池单项约 **5.56%**，普通池约 **2.50%**。

### 优先奖池 · 18 项

| 编号 | 奖项 | 权重 Cvar | 默认 | 效果 |
| --- | --- | --- | --- | --- |
| P01 | 空奖 | `draw_priority_weight_none` | 10 | 无角色效果，照常发固定普通次数。 |
| P02 | 个人中毒 | `draw_priority_weight_drug` | 10 | 本人视角侧倾、晃动，默认 30 秒。 |
| P03 | 冰冻炸弹 | `draw_priority_weight_freeze_bomb` | 10 | 当事人携带炸弹，默认 8 秒后冻结 200 范围内存活生还者，默认冻结 15 秒。 |
| P04 | 定时炸弹 | `draw_priority_weight_time_bomb` | 10 | 当事人携带炸弹，默认 8 秒后对 200 范围内生还者和敌怪造成比例伤害。 |
| P05 | 生成Tank | `draw_priority_weight_tank` | 10 | 将 Tank 生成请求加入队列，位置取抽奖者当时的位置。 |
| P06 | 生成Witch | `draw_priority_weight_witch` | 10 | 将 Witch 生成请求加入队列，位置取抽奖者当时的位置。 |
| P07 | 个人低重力 | `draw_priority_weight_moon` | 10 | 本人重力倍率默认 0.1，持续 180 秒。 |
| P08 | 个人高重力 | `draw_priority_weight_heavy` | 10 | 本人重力倍率默认 3，在死亡、转队或回合清理等时机解除。 |
| P09 | 个人处死 | `draw_priority_weight_kill` | 10 | 处死抽奖者。 |
| P10 | 个人加血 | `draw_priority_weight_heal` | 10 | 随机增加 1～99 实血，受角色最大实血限制。 |
| P11 | 个人扣血 | `draw_priority_weight_hurt` | 10 | 随机扣除 1～99 实血，至少保留 1 实血。 |
| P12 | 个人缴械 | `draw_priority_weight_disarm` | 10 | 移除本人武器、投掷物和随身道具。 |
| P13 | 打胶 | `draw_priority_weight_jerk` | 10 | 本人开始打胶倒计时，完成后结算自身扣血及范围效果。 |
| P14 | 全员虚血 | `draw_priority_weight_temp_health_all` | 10 | 站立生还者含 BOT，默认变为 1 实血＋99 虚血，可选附加黑白。 |
| P15 | 全员加次数 | `draw_priority_weight_normal_credits_all` | 10 | 全体在线真人默认额外获 3 次普通机会，与固定赠送叠加。 |
| P16 | 全员打胶 | `draw_priority_weight_jerk_all` | 10 | 所有存活生还者含 BOT、倒地者，各自启动一次打胶。 |
| P17 | 踢出房间 | `draw_priority_weight_kick` | 10 | 踢出抽中者，允许立即重新加入，同章节余额仍保留。 |
| P18 | 随机黑白 | `draw_priority_weight_black_white` | 10 | 从存活真人生还者中随机选择，默认最多选 3 人施加最后一命黑白。 |

### 普通奖池 · 40 项

| 编号 | 奖项 | 权重 Cvar | 默认 | 效果 |
| --- | --- | --- | --- | --- |
| N01 | 全员满血 | `draw_normal_weight_heal_all` | 10 | 给站立生还者补满实血，可含 BOT。 |
| N02 | 清空小丧尸 | `draw_normal_weight_clear_common` | 10 | 清除当前地图的普通感染者。 |
| N03 | 清空敌怪 | `draw_normal_weight_kill_infected` | 10 | 清除普感、踢出非 Tank 特感 BOT、处死 Tank 和 Witch。 |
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
| N32 | 召唤Witch | `draw_normal_weight_witch` | 10 | 将 Witch 生成请求加入队列。 |
| N33 | 连续两次尸潮 | `draw_normal_weight_mob` | 10 | 连续两次向游戏请求生成尸潮。 |
| N34 | 个人冰冻 | `draw_normal_weight_freeze` | 10 | 冻结抽奖者，默认 15 秒。 |
| N35 | 打胶 | `draw_normal_weight_jerk` | 10 | 本人打胶，与 P13 共用效果配置。 |
| N36 | 进行一次优先抽奖 | `draw_normal_weight_priority_draw` | 10 | 立即无名单资格要求地实际抽一次优先奖，照常发全员固定赠送。 |
| N37 | 个人低重力 | `draw_normal_weight_moon` | 10 | 本人限时低重力，与 P07 共用倍率和时长。 |
| N38 | 个人高重力 | `draw_normal_weight_heavy` | 10 | 本人高重力，与 P08 共用倍率。 |
| N39 | 补齐子弹 | `draw_normal_weight_refill_ammo` | 10 | 补齐枪械弹匣与主武器备弹。 |
| N40 | 兴奋效果 | `draw_normal_weight_adrenaline_effect` | 10 | 立即获得肾上腺素效果，默认 15 秒，不发物品或增加虚血。 |

<a id="cvars"></a>
## 全部设置与特殊取值

下表是 v0.9.4 随包 `draw_settings.cfg` 的实际默认值。秒数和倍率在支持小数的项目可填写小数。距离使用游戏坐标单位。带开关的字段一般是 `0` 关闭、`1` 开启，下面单独说明其他取值。

### 总开关、次数与冷却

| Cvar | 默认 | 含义 |
| --- | --- | --- |
| `draw_enable` | 1 | 抽奖总开关 |
| `draw_normal_chapter_credits` | 3 | 每章节真人初始普通机会，`0` 不送 |
| `draw_normal_credits_per_priority_draw` | 1 | 每次优先抽奖给在线真人的固定普通次数，`0` 不送 |
| `draw_normal_cooldown_seconds` | 0 | 每人普通抽奖冷却秒数 |
| `draw_test_cooldown_seconds` | 0 | `!drawpro`、`!drawnrm` 冷却秒数，两条命令各自计时 |
| `draw_priority_random_member_count` | 3 | 每局临时优先人数，`-2` 全体候选、`-1` 从 1 至总人数随机、`0` 关闭、正整数为最多选几人 |
| `draw_debug_enable` | 0 | 开启后写入触发诊断日志 |

所有冷却的 `0` 都表示无冷却。测试命令默认对游客开放，`draw_test_cooldown_seconds` 和 `draw_jerk_test_cooldown_seconds` 可限制使用频率。

### 安全门与爆炸物

| Cvar | 默认 | 含义 |
| --- | --- | --- |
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

### 冰冻、炸弹与角色交接

| Cvar | 默认 | 含义 |
| --- | --- | --- |
| `draw_normal_freeze_duration_seconds` | 15 | 普通个人冰冻秒数 |
| `draw_priority_freeze_bomb_duration_seconds` | 15 | 冰冻炸弹施加的冻结秒数 |
| `draw_priority_freeze_bomb_countdown_seconds` | 8 | 冰冻炸弹引爆倒计时 |
| `draw_priority_freeze_bomb_radius` | 200 | 冰冻炸弹半径 |
| `draw_priority_time_bomb_countdown_seconds` | 8 | 定时炸弹引爆倒计时 |
| `draw_priority_time_bomb_radius` | 200 | 定时炸弹半径 |
| `draw_priority_time_bomb_center_damage_percent` | 80 | 中心伤害，占目标最大实血的百分比 |
| `draw_priority_time_bomb_edge_damage_percent` | 0 | 边缘伤害百分比 |
| `draw_priority_time_bomb_carrier_mode` | 1 | 携带者结算，`0` 处死，`1` 尝试强制倒地，`2` 按中心伤害正常结算 |
| `draw_countdown_keep_on_idle` | 0 | 真人与 BOT 交接时，`0` 取消打胶和炸弹，`1` 随角色继续原倒计时 |

定时炸弹伤害覆盖范围内的生还者、普感、特感、Tank 和 Witch。半径内按中心到边缘线性插值，两端都能超过 100%，也允许边缘高过中心。例如中心 `50`、边缘 `150`，半径中点为目标最大实血的 `100%`。无可用最大血量的实体以当前实血作为基数。携带者模式只影响本人，其他目标仍按距离结算。模式禁用倒地或其他插件拦截伤害时，强制倒地可能无法生效。

打胶和炸弹倒计时都在聊天播报。再次抽中同一类炸弹会取消该炸弹。死亡、断线或回合清理会结束对应计时。

### 打胶

| Cvar | 默认 | 含义 |
| --- | --- | --- |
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

扣光实血且还有虚血会尝试倒地，总血量耗尽会处死。纯虚血角色用于保活的 1 点实血按虚血状态判断。触发次数处死时优先处死。再次开始打胶会刷新当事人的倒计时，本局次数在效果完成时累计。P16 会给每名存活生还者分别运行相同结算。Witch 使用临时绿色标记表示胆汁，原生胆汁的引怪行为适用于有对应游戏接口的感染者。踉跄击退模拟煤气罐爆炸。生还者、特感和 Tank 会沿远离中心的方向踉跄，额外推力随距离减弱，普感和 Witch 则使用游戏的踉跄判定。击退与范围伤害分别结算。

打胶直接造成倒地或处死时，聊天框立即播报，屏幕中央每条固定显示 5 秒。多条同时触发时，中央提示按顺序播放。

### 黑白、重力、加扣血和物资

| Cvar | 默认 | 含义 |
| --- | --- | --- |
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

重力倍率 `1` 是正常重力。高重力效果会在死亡、切队或回合清理等时机解除。P18 候选为存活的真人生还者，可含倒地者。P14 只对站立生还者生效，可含 BOT。黑白按游戏的最后一命状态施加。

### Tank/Witch 击杀与召唤

| Tank Cvar | Witch Cvar | 默认 | 含义 |
| --- | --- | --- | --- |
| `draw_tank_kill_pool` | `draw_witch_kill_pool` | 0 | `0` 关闭、`1` 普通奖池、`2` 优先奖池 |
| `draw_tank_kill_weapon_mode` | `draw_witch_kill_weapon_mode` | 3 | `1` 枪械、`2` 近战、`3` 两者。榴弹发射器计为枪械，电锯计为近战 |
| `draw_tank_kill_recipient_mode` | `draw_witch_kill_recipient_mode` | 1 | `1` 最后一击者、`2` 随机人数、`3` 全体合资格生还者 |
| `draw_tank_kill_random_count` | `draw_witch_kill_random_count` | 1 | 仅目标模式 `2` 使用。以可选人数为上限，不重复选人 |

| 生成 Cvar | 默认（秒） | 含义 |
| --- | --- | --- |
| `draw_special_spawn_interval_seconds` | 0.25 | 抽奖生成 Tank/Witch 的最短间隔 |

队列最多容纳 32 个生成请求，回合清理时取消待生成请求。生成地点、实体数量和模式限制由游戏决定。

<a id="examples"></a>
## 实用配置示例

**第一次验服。** 将普通池其它权重设为 `0`，只保留 `draw_normal_weight_rifle_ak47 "10"`，执行普通池 CFG。用 `!ldw` 抽一次应得到 ak，普通余额扣 1。也可以用 `!drawnrm` 测试效果而保留余额。结束后恢复自己想要的权重。

**让近战击杀 Tank 给最后一击者抽一次优先奖。** 写入 `draw_settings.cfg` 并执行它。若希望随机选两名生还者，把 `draw_tank_kill_recipient_mode` 改为 `2`，`draw_tank_kill_random_count` 改为 `2`。

```cfg
draw_tank_kill_pool "2"
draw_tank_kill_weapon_mode "2"
draw_tank_kill_recipient_mode "1"
draw_tank_kill_random_count "1"
```

**只用手动添加的优先名单。** 将 `draw_priority_random_member_count` 设为 `0`。当局已经抽过临时名单时，再执行一次管理员命令 `!proaddrnd` 使名单按新人数重建。长期名单仍按文件配置。

<a id="troubleshooting"></a>
## 问题排查与兼容性

| 现象 | 检查方法 |
| --- | --- |
| 命令无反应、插件未加载 | 看 `sm plugins list` 和 `addons/sourcemod/logs/`，核对 SMX 位置及 Left 4 DHooks 运行环境 |
| `!drawpro` 正常，但开门或点桶没抽奖 | 测试命令绕过名单。查运行名单、Steam2 ID、总开关、对应触发开关、冷却和奖池总权重 |
| 门动了几次仍未触发 | 开和关分别累计，默认各第 2 次。检查参考安全门插件的操作间隔与限制。可用 `sm_cvar draw_debug_enable 1` 观察 `[Door]` |
| 爆炸物没有抽奖 | 打开诊断看 `[Explosion]` 是否识别了物品、真人归属和名单。连锁爆炸或自定义模型需要在目标地图验证 |
| Tank/Witch 最后一击未发奖 | 检查相应奖池、武器模式、发奖对象模式 和发奖时的角色状态。`[TankDraw]` 中 `finisher=1` 是枪械、`2` 是近战、`0` 是未识别 |
| 我修改了 CFG，值却没生效 | 确认修改的是正在运行的服务器目录。用 `exec sourcemod/对应文件.cfg` 重新执行，再用 `sm_cvar 参数名` 查询 |
| 聊天提示或抽奖菜单重复 | 检查是否重复加载旧抽奖插件，或同时加载了独立爆炸提示插件 |
| 换图后余额少了，或名单成员不见了 | 余额按章节重置，手动添加名单只在内存。长期名单写回 `draw_priority_memberlist.cfg` |

### 从旧配置迁移

启动时会迁移 `draw_settings.cfg` 中直接写入的旧 Cvar 名称。原值会带到新键，如果同文件同时存在新旧键，以新键为准。原文件备份在同目录的 `draw_settings.cfg.pre-0.9.3.bak`（有同名备份时追加编号）。长行或写入失败时，插件会记录报错并停止加载，请检查配置目录的写权限或手动改名后重试。

其他文件或管理脚本使用旧名时，可按下表更新。`draw_hud_seconds` 已删除，优先抽奖 HUD 依旧即时显示。奖池权重的键、N/P 编号和名单命令可继续沿用。

<details>
<summary>旧 Cvar 对照表</summary>

| 旧名 | 新名 |
| --- | --- |
| `draw_door_limit` | `draw_door_trigger_threshold` |
| `draw_door_cooldown` | `draw_door_cooldown_seconds` |
| `draw_door_progress` | `draw_door_progress_hint_enable` |
| `draw_explosion_cooldown` | `draw_explosion_cooldown_seconds` |
| `draw_normal_grant_on_priority` | `draw_normal_credits_per_priority_draw` |
| `draw_normal_grant_on_chapter` | `draw_normal_chapter_credits` |
| `draw_normal_cooldown` | `draw_normal_cooldown_seconds` |
| `draw_test_cooldown` | `draw_test_cooldown_seconds` |
| `draw_debug` | `draw_debug_enable` |
| `draw_priority_random_count` | `draw_priority_random_member_count` |
| `draw_priority_freeze_duration` | `draw_priority_freeze_bomb_duration_seconds` |
| `draw_priority_freeze_bomb_countdown` | `draw_priority_freeze_bomb_countdown_seconds` |
| `draw_priority_time_bomb_countdown` | `draw_priority_time_bomb_countdown_seconds` |
| `draw_priority_time_bomb_damage` | `draw_priority_time_bomb_center_damage_percent` |
| `draw_priority_time_bomb_edge_percent` | `draw_priority_time_bomb_edge_damage_percent` |
| `draw_jerk_countdown` | `draw_jerk_countdown_seconds` |
| `draw_jerk_damage` | `draw_jerk_self_damage_hp` |
| `draw_jerk_radius` | `draw_jerk_infected_damage_radius` |
| `draw_jerk_kill_infected` | `draw_jerk_infected_damage_enable` |
| `draw_jerk_bile_enable` | `draw_jerk_bile_survivors_enable` |
| `draw_jerk_bile_infected` | `draw_jerk_bile_infected_enable` |
| `draw_jerk_stagger_survivors` | `draw_jerk_stagger_survivors_enable` |
| `draw_jerk_stagger_infected` | `draw_jerk_stagger_infected_enable` |
| `draw_jerk_bile_radius` | `draw_jerk_bile_stagger_radius` |
| `draw_jerk_test_cooldown` | `draw_jerk_test_cooldown_seconds` |
| `draw_priority_all_temp_health` | `draw_priority_all_temp_health_total_hp` |
| `draw_priority_all_normal_credits` | `draw_priority_bonus_normal_credits` |
| `draw_priority_temp_health_black_white` | `draw_priority_all_temp_health_black_white_enable` |
| `draw_normal_freeze_duration` | `draw_normal_freeze_duration_seconds` |
| `draw_priority_drug_duration` | `draw_priority_drug_duration_seconds` |
| `draw_priority_moon_gravity` | `draw_gravity_low_multiplier` |
| `draw_priority_moon_duration` | `draw_gravity_low_duration_seconds` |
| `draw_priority_heavy_gravity` | `draw_gravity_high_multiplier` |
| `draw_priority_heal_min` | `draw_priority_heal_min_hp` |
| `draw_priority_heal_max` | `draw_priority_heal_max_hp` |
| `draw_priority_hurt_min` | `draw_priority_hurt_min_hp` |
| `draw_priority_hurt_max` | `draw_priority_hurt_max_hp` |
| `draw_special_spawn_interval` | `draw_special_spawn_interval_seconds` |
| `draw_tank_kill_target` | `draw_tank_kill_recipient_mode` |
| `draw_witch_kill_target` | `draw_witch_kill_recipient_mode` |
| `draw_tank_kill_weapon` | `draw_tank_kill_weapon_mode` |
| `draw_witch_kill_weapon` | `draw_witch_kill_weapon_mode` |
| `draw_tank_kill_count` | `draw_tank_kill_random_count` |
| `draw_witch_kill_count` | `draw_witch_kill_random_count` |
| `draw_trigger_gascan` | `draw_explosion_gascan_enable` |
| `draw_trigger_fuelbarrel` | `draw_explosion_fuelbarrel_enable` |
| `draw_trigger_propane` | `draw_explosion_propane_enable` |
| `draw_trigger_oxygen` | `draw_explosion_oxygen_enable` |
| `draw_trigger_barricade` | `draw_explosion_barricade_enable` |
| `draw_trigger_gaspump` | `draw_explosion_gaspump_enable` |
| `draw_trigger_fireworks` | `draw_explosion_fireworks_enable` |
| `draw_trigger_oildrum` | `draw_explosion_oildrum_enable` |

</details>

玩法参考 L4D2 Lucky Draw、L4D2 Tank Draw、Saferoom Door 与 Explosion Announcer。
普感与 Witch 的踉跄判定参考 [AlliedModders 的 Airstrike 实现讨论](https://forums.alliedmods.net/printthread.php?page=3&pp=40&t=187567)。
