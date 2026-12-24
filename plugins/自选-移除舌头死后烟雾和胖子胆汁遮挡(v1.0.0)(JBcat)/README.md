## 简介

移除《求生之路 2》中舌头（Smoker）死亡后的烟雾，隐藏胖子（Boomer）喷吐或自爆造成的胆汁遮挡。两项默认开启，用于改善视野，不以提升服务器性能为目标。

**胆汁状态和尸潮仍会保留。** 真人接管沾有胆汁的 BOT，或扮演特感被胆汁罐命中时，也会隐藏胆汁遮挡。其他插件额外添加的遮罩仍可能出现。

## 可用指令

无需玩家指令，客户端无需安装资源。

## 前置依赖与安装

在面板启用 Metamod:Source、SourceMod（含 SDKTools、SDKHooks、DHooks）和 Left 4 DHooks，再安装本插件。换图后在服务器控制台执行 `sm plugins list`，确认 `left4dhooks` 和 `l4d2_screen_optimize` 均已加载。

首次加载会自动生成 `left4dead2/addons/sourcemod/gamedata/l4d2_screen_optimize.txt`。若加载失败，请检查该目录的写入权限和 `left4dead2/addons/sourcemod/logs/` 下的错误日志。

## 配置

插件不自动读取独立 CFG。要保留设置，先备份现有的 `left4dead2/cfg/sourcemod/sourcemod.cfg`，再将以下设置追加到文件末尾，换图后生效。设为 `1` 隐藏，设为 `0` 保留原效果。

```cfg
l4d2_screen_optimize_smoke_enable "1"  // 舌头死后烟雾
l4d2_screen_optimize_vomit_enable "1"  // 胆汁遮挡
```

## 来源与许可

原作者 [JBcat](https://space.bilibili.com/13824918)，版本 `1.0.0`。原包未附许可证，再分发授权待确认。
