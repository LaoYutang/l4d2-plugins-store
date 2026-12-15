# 榴弹发射器拾取弹药（v1.0）

让《求生之路 2》的幸存者能从弹药堆为榴弹发射器补充弹药。插件不限定游戏模式，没有独立配置文件或操作命令。可以单独安装，不依赖 M60 插件。

> **旧合包不会自动迁移。** 旧合包和新条目共用原来的 SMX、源码和 M60 配置路径。先装新包再移除旧包，可能误删新包文件。
>
> 1. 先备份自定义的 `left4dead2/cfg/sourcemod/l4d2_M60_NoDrop_AmmoPile_patch.cfg`。
> 2. 通过面板停用或卸载 Lux 的 M60 与榴弹发射器旧合包。
> 3. 安装本条目。要保留两项功能，还需单独安装「M60 正常化」（v1.0.7），再按备份恢复 M60 设置。只有 M60 包含这份配置。

## 安装与检查

1. 服务器需要 Metamod:Source 和 SourceMod，并启用 SDKTools、SDKHooks 扩展。客户端无需安装 VPK。
2. 在面板的插件商店安装「榴弹发射器拾取弹药」。手动安装时，先备份会被覆盖的文件，再将包内 `left4dead2/` 与服务器同名目录合并。
3. 首次安装后重启服务器，在服务器控制台执行 `sm plugins list`，确认 `[L4D2]GrenadeLauncher_AmmoPile_patch` 已加载。进游戏后，持有后备弹药不足的榴弹发射器使用弹药堆，确认弹药数量增加。

若插件加载失败或无法补充弹药，请用 `sm exts list` 检查扩展，确认[榴弹发射器专用 Gamedata](left4dead2/addons/sourcemod/gamedata/l4d2_GrenadeLauncher_AmmoPile_patch.txt) 已按原路径安装。包内含 Windows 和 Linux 数据。若游戏更新后 `left4dead2/addons/sourcemod/logs/` 出现签名或偏移错误，请先停用本插件，等待匹配当前游戏版本的数据。

原作者为 [Lux（LuxLuma）](https://github.com/LuxLuma)。[随包源码](left4dead2/addons/sourcemod/scripting/l4d2_GrenadeLauncher_AmmoPile_patch.sp)采用 [GPL v3 或更高版本](https://www.gnu.org/licenses/gpl-3.0.html)。本商店将旧合包拆分发行，沿用原插件版本。
