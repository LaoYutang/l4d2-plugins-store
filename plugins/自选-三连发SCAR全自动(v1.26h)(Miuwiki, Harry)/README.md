## 简介

真人生还者可将 SCAR 三连发步枪切换为全自动，默认开启全自动。

**全自动模式强制使用本插件设定的固定射击间隔，其他插件对 SCAR 的射速设置或倍率可能无效。**

## 可用指令

无需指令，手持 SCAR 按开镜键（默认鼠标中键）切换三连发和全自动。

## 前置依赖

Metamod:Source、SourceMod（SDKTools、SDKHooks、DHooks）、Left 4 DHooks、WeaponHandling。

## 配置

[`left4dead2/cfg/sourcemod/miuwiki_autoscar.cfg`](left4dead2/cfg/sourcemod/miuwiki_autoscar.cfg)，修改后换图生效。

| 配置项 | 随包默认值 | 说明 |
| --- | --- | --- |
| `miuwiki_autoscar_default` | `1` | 初始模式，`1` 全自动，`0` 三连发 |
| `miuwiki_autoscar_cycletime` | `0.0925` | 全自动射击间隔（秒），最小 `0.03` |
| `miuwiki_autoscar_notify` | `0` | 文字提示，`0` 关闭，`1` 开启 |
| `miuwiki_autoscar_buttons` | `524288` | 切换按键，默认鼠标中键 |

## 来源与许可

原作者 [Miuwiki（LinLinLin）](https://forums.alliedmods.net/showthread.php?t=349202)，[Harry 改版](https://github.com/fbef0102/L4D1_2-Plugins/blob/master/miuwiki_autoscar/readme.md)。本包由随附源码重新编译，不含 SteamID 踢人黑名单。

上游采用 [GPLv3](LICENSE)，`.inc` 声明 GPLv3 或更高版本。`1.26h-2026/08/21` 的具体改版来源及再分发授权待确认。
