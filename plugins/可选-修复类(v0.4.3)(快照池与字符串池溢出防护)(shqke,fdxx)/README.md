# L4D2 快照池与字符串池溢出防护（cutlrbtreefix）

这个扩展处理两种不同的溢出问题：

1. **修复换图时的快照池溢出。** 游戏服务器切换地图时，扩展会先安全清理旧地图的网络实体快照，避免清理过程中因快照池溢出而崩服。
2. **防止对局中的字符串池溢出。** 当池中已有超过 65,000 个字符串、游戏又要加入一个新字符串时，扩展会自动重载当前地图来避免崩服。**这会中断当前对局，但不会重启服务端进程。**

## 安装与确认

本包是可选的 **SourceMod 1.11 纯扩展**，适用于 Linux 和 Windows 的 32 位（x86）L4D2 服务端。使用面板默认的 1.11.0.6968 平台即可。其他 SourceMod 分支请从[上游发布页](https://github.com/fdxx/cutlrbtreefix/releases/tag/v0.3.2)选择对应构建，勿混装。客户端无需安装资源。

1. 在面板的「未启用」中打开「插件商店」，搜索 `cutlrbtreefix` 并下载。下载后默认未启用。
2. 在「未启用」列表点击普通「启用」，然后重启游戏服务器。包内没有 `.smx`，面板的 SMX 热加载操作不适用。无需另配 CFG。
3. 在服务器控制台执行 `sm exts list`，确认 `CUtlRBTree overflow fix` 已加载且无报错。上游发布号为 **v0.3.2**，两端扩展均显示 **0.3.1**。

若加载失败，先用 `sm version` 核对平台，再检查 `left4dead2/addons/sourcemod/extensions/` 中是否有 `cutlrbtreefix.autoload` 和对应系统的 `cutlrbtreefix.ext.2.l4d2.so` 或 `cutlrbtreefix.ext.2.l4d2.dll`，并确认 `left4dead2/addons/sourcemod/gamedata/cutlrbtreefix.txt` 随包安装。要确认是否触发了自动重载，可查看 `left4dead2/addons/sourcemod/logs/cutlrbtreefix.log`。

## 来源与许可

作者为 Evgeniy “shqke” Kazakov 和 fdxx。本包收录社区扩展的原版 L4D2 构建，换图修复源自 [sourcetvsupport](https://github.com/shqke/sourcetvsupport)。

[下载对应源码及构建脚本](https://github.com/fdxx/cutlrbtreefix/archive/2dfd340a10fcde9b1ad5ada92c87e06138b18ae3.zip) · [在线查看源码](https://github.com/fdxx/cutlrbtreefix/tree/2dfd340a10fcde9b1ad5ada92c87e06138b18ae3) · [GPLv3](https://github.com/fdxx/cutlrbtreefix/blob/2dfd340a10fcde9b1ad5ada92c87e06138b18ae3/LICENSE)
