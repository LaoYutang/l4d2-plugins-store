## 简介

真人生还者可将 SCAR 三连发步枪切换为全自动。随包默认开启全自动，BOT 不受影响。

**全自动模式使用固定射击间隔，其他插件对 SCAR 的射速设置或倍率可能无效。**

## 可用指令

无需输入指令。手持 SCAR 时，按开镜键（默认鼠标中键）切换全自动和三连发。

- 全自动模式下按住左键连续射击，点按 `R` 换弹，无需松开左键。
- 换弹期间可以切换模式，装填完成后按所选模式开火。换枪或重新捡起 SCAR 时保留自己的选择。

## 前置依赖

服务端需要 Metamod:Source、SourceMod（SDKTools、SDKHooks、DHooks）、Left 4 DHooks 和 WeaponHandling。客户端无需安装额外资源。

在面板启用上述依赖后，从插件商店安装并启用本插件。换图后，在服务器控制台执行 `sm plugins info miuwiki_autoscar.smx`，确认版本为 `1.26.1`。若加载失败，请检查依赖和 `left4dead2/addons/sourcemod/logs/errors_*.log`。

## 配置

随包提供 [`left4dead2/cfg/sourcemod/miuwiki_autoscar.cfg`](left4dead2/cfg/sourcemod/miuwiki_autoscar.cfg)，修改后换图生效。默认模式对新连接的玩家生效。建议将切换键与换弹键分开。

## 来源与许可

原作者 [Miuwiki（LinLinLin）](https://forums.alliedmods.net/showthread.php?t=349202)，[Harry 改版](https://github.com/fbef0102/L4D1_2-Plugins/blob/master/miuwiki_autoscar/readme.md)。laoyutang 于 2026-12-25 在 `1.26.1` 中修复全自动模式下偶发无法换弹，以及切枪、丢枪或交接武器后仍受上一把枪冷却影响的问题。

上游采用 [GPLv3](LICENSE)，接口文件声明 GPLv3 或更高版本。`1.26h-2026/08/21` 改版的具体来源及再分发授权仍待确认。
