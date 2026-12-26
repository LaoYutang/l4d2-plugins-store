## 简介

牛冲锋转向（Charger Steering）让《求生之路 2》的 Charger 在冲锋途中改变路线，适用于战役、生存、对抗和清道夫等模式。生还者即使避开了最初的冲锋路线，仍可能被转弯追来的 Charger 撞中。

真人玩家可以移动鼠标转弯，也可以在着地时按左移或右移键（通常为 `A` / `D`）横移。Bot 可以转向，但不会像玩家一样按键横移。启用转向时，Charger 在冲锋中不能挥拳，冲锋结束约 1 秒后才能再次挥拳。

在服务器面板的插件商店安装“牛冲锋转向”，换图后在服务器控制台执行 `sm plugins list`，确认 `[L4D2] Charger Steering` 显示为 `1.10` 且没有加载错误。手动安装时，先备份会被覆盖的文件，再将包内 `left4dead2/` 与服务器同名目录合并。

想确认效果，可在对抗模式扮演 Charger，找一段开阔的直路发起冲锋，先移动鼠标转弯，再按左右移动键观察路线变化。操作提示只发给正在冲锋的玩家，提示次数用完后仍可转向。

- 插件未加载时，用服务器控制台的 `sm exts list` 检查 SDKTools，并查看 `left4dead2/addons/sourcemod/logs/errors_*.log`。
- 能冲锋却无法转向时，先确认当前模式和玩家权限允许使用，再检查是否有其他插件同时改变冲锋动作。与同类插件叠加的效果未验证。
- 提示仍为英文时，检查 SourceMod 是否将玩家语言识别为简体中文（`chi`），并确认 `left4dead2/addons/sourcemod/translations/chi/chargersteering.phrases.txt` 已安装。

## 可用指令

无

## 前置依赖

- 服务端需要 Metamod:Source、SourceMod 和随 SourceMod 提供的 SDKTools 扩展。上游注明需要 SourceMod 1.8 或更高版本，商店版使用 1.11 编译。
- `sourcemod.inc` 和 `sdktools.inc` 由 SourceMod 提供，仅编译时需要。安装包已含插件和翻译，客户端无需安装 VPK 或其他资源。

## 配置

`left4dead2/cfg/sourcemod/l4d2_charger_steering.cfg`

## 来源与许可

原作者 SilverShot（Silvers）。参见 [AlliedModders 发布帖](https://forums.alliedmods.net/showthread.php?t=179034) 和 [作者的 v1.10 源码及翻译](https://github.com/SilvDev/Charger_Steering/tree/38400bdd6fc1ed579f751b7b4159c13866f15fa2)。插件按 [GNU GPL 第 3 版或更高版本](LICENSE) 分发。

保留上游英文、德文（Dont Fear The Reaper）和俄文（disawar1）翻译，商店版补充简体中文提示和中文配置注释。

## 更新日志

- **v1.10 商店版** 增加鼠标转向、左右横移和组合操作的简体中文提示。
- **v1.10（2024-04-03）** 服主可以按 SourceMod 管理员权限限制谁能在冲锋时改变方向。
