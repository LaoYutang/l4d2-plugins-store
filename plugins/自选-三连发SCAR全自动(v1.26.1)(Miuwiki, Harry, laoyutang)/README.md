# 三连发 SCAR 全自动 v1.26.1

真人生还者手持 SCAR 时，按开镜键（默认鼠标中键）可在**全自动**和**原生三连发**之间切换。随包默认全自动，按住左键连续射击，点按 `R` 换弹。换弹时也可以切换模式，装填结束后按所选模式开火。切枪、丢枪或换一把 SCAR 后，玩家保留自己选的模式。BOT 不受影响。

**全自动使用固定射击间隔**，其他插件设置的 SCAR 射速或倍率可能无效。弹匣容量、备弹和装填时间由游戏及服务器已有设置决定。

## 1.26.1 的变化

- 修复全自动射击、推击或切枪后点按 `R` 可能没有反应的问题。按住左键时也能点按 `R` 请求换弹。
- 修复换枪、丢枪重捡或把 SCAR 交给其他玩家后，旧枪的换弹请求或攻击冷却可能影响后续操作的问题。
- 沿用原有配置和依赖。旧版可能在手持的 SCAR 上留下较长的攻击冷却，建议换图后再验证。

## 安装与检查

服务端需要 Metamod:Source、SourceMod（SDKTools、SDKHooks、DHooks）、Left 4 DHooks 和 WeaponHandling。玩家无需另装客户端资源。

在面板插件商店搜索“三连发SCAR全自动”，下载并启用。手动安装时，先备份同名文件，再将包内 `left4dead2/` 与服务器同名目录合并。已有自定义配置时请保留原文件。确保服务器只加载一份 `miuwiki_autoscar.smx`。

换图后，在服务器控制台执行 `sm plugins info miuwiki_autoscar.smx`，确认版本为 `1.26.1`。也可查询 `miuwiki_autoscar_version`。手持 SCAR 打出几发，在有备弹时点按 `R`，确认装填后能继续全自动射击，再用中键切回三连发。

## 配置与排查

随包提供 [`left4dead2/cfg/sourcemod/miuwiki_autoscar.cfg`](left4dead2/cfg/sourcemod/miuwiki_autoscar.cfg)。修改后换图，或在服务器控制台执行 `exec sourcemod/miuwiki_autoscar.cfg`。默认模式适用于新连接的玩家，已在游戏内的玩家可用切换键自行选择。

- **无法切换或换弹**时，先检查切换键是否也绑定了 `R`，建议将两者分开。若同时使用修改 SCAR 的插件，可在测试服只保留本插件和依赖进行对照。
- **插件未加载**时，用 `sm plugins list` 核对依赖，检查 `left4dead2/addons/sourcemod/gamedata/miuwiki_autoscar.txt` 是否存在，并查看 `left4dead2/addons/sourcemod/logs/errors_*.log`。

## 作者与许可

原作者 [Miuwiki（LinLinLin）](https://forums.alliedmods.net/showthread.php?t=349202)，[Harry 改版](https://github.com/fbef0102/L4D1_2-Plugins/blob/master/miuwiki_autoscar/readme.md)。laoyutang 于 2026-12-25 基于商店 `1.26h-2026/08/21` 修复换弹和武器交接问题，版本为 `1.26.1`。

随包提供对应的 [SourcePawn 源码](left4dead2/addons/sourcemod/scripting/miuwiki_autoscar.sp) 和 [接口文件](left4dead2/addons/sourcemod/scripting/include/miuwiki_autoscar.inc)。上游采用 [GPLv3](LICENSE)，接口文件声明 GPLv3 或更高版本。沿用旧版说明，`1.26h-2026/08/21` 改版的具体来源及再分发授权仍待确认。
