# 传送生还者 Bot 到身边（Warp Survivor Bots 1.3）

在 L4D2 中，生还者 Bot 卡住或掉队时，有权限的玩家可以一次把它们传到自己脚下。插件不限制游戏模式，也不会自动传送。

**所有符合条件的 Bot 都落在同一点，不会另找安全位置。** 请先站在平坦空旷处，远离悬崖和障碍物。发令者可以是旁观者、感染者或已死亡的玩家，全员开放前请考虑对战平衡。

- 只移动生还者 Bot，包括代管闲置玩家的 Bot。真人和感染者 Bot 不会被传送。
- 存活、倒地或挂边的 Bot 都会被选中。挂边时先解除挂边标记，倒地时不会自动扶起。传送保留原朝向和速度。

## 安装与确认

服务端需要 `Metamod:Source`、SourceMod 和随平台提供的 SDKTools。本包用 SourceMod 1.11.0.6968 编译，客户端无需安装资源。

1. 在面板中启用插件平台，再从插件商店安装本条目。手动安装时，先备份同名文件，再将包内 `left4dead2/` 与服务器同名目录合并。
2. 换图后，在服务器控制台执行 `sm plugins list`，确认 `Warp Survivor Bots` 1.3 已加载。
3. 有生还者 Bot 时，用具备 `f` 权限的账号在聊天框输入 `!wbs`。每个被传送的 Bot 都有一条提示。没有符合条件的 Bot 时会收到未找到 Bot 的提示。

## 命令与权限

两个命令无需参数，默认要求 `f`（Slay）。使用 SourceMod 默认聊天前缀时，可按下表操作。

| 执行位置 | 原命令 | 简写 |
| --- | --- | --- |
| 玩家控制台 | `sm_warpbots` | `sm_wbs` |
| 聊天框 | `!warpbots` 或 `!sm_warpbots` | `!wbs` 或 `!sm_wbs` |
| 聊天框静默执行 | `/warpbots` 或 `/sm_warpbots` | `/wbs` 或 `/sm_wbs` |

服务器控制台和 RCON 不能发起传送。只有已经进入游戏的玩家可以使用。

权限写在 [`left4dead2/cfg/sourcemod/sm_warpbots.cfg`](left4dead2/cfg/sourcemod/sm_warpbots.cfg)，设置示例见文件注释。安装包已附默认配置，缺失时 SourceMod 会自动生成。保存后在服务器控制台执行 `exec sourcemod/sm_warpbots.cfg`，下一次发令就按新权限检查，也可等下次换图自动读取。

如果权限与预期不符，请检查以下位置（均相对服务器 `left4dead2/addons/sourcemod/`）。

- `configs/admin_levels.cfg` 决定权限字母的含义。空格、未定义的字母或超长值会触发错误日志，默认收紧至 Root。修正后重新执行配置，日志见 `logs/errors_*.log`。
- 两个入口都遵守 `sm_warpbots` 的手动权限覆盖。请检查 `configs/admin_overrides.cfg` 和 `configs/admin_groups.cfg`，包括插件组 `@sm_warpbots.smx`。单独限制 `sm_wbs` 可能额外拦截简写，建议统一在原命令上设置。

## 来源与许可

[原帖 v1.2](https://forums.alliedmods.net/showthread.php?nojs=1&p=2834929) 由 dotfl0w 发布，并注明代码来自 [Darkness_ 和 DeathChaos25](https://forums.alliedmods.net/showthread.php?t=244917)。本版基于 [Nodzimo/L4L-Server 收录的源码](https://github.com/Nodzimo/L4L-Server/blob/84ffa12c93eab02a80821d43fe3a2c96ef0cf1fb/Source/Plugins/Warp%20survivor%20bots%20to%20current%20player%20survivor%201.2/scripting/sm_warpbots.sp)。2026-12-15，laoyutang 在 1.3 中增加可配置权限和 `sm_wbs` 简写，保留原传送规则。

本插件按 [GNU GPL v3](LICENSE) 分发，保留 [SourceMod 链接例外](https://github.com/alliedmodders/sourcemod/blob/1.11-dev/licenses/LICENSE.txt)。包内含[对应源码](left4dead2/addons/sourcemod/scripting/sm_warpbots.sp)。
