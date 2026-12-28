## 简介

**坦克投出的石头有机会爆炸，对附近目标造成额外伤害和击退。** 即使石头没有直接命中生还者，站在爆点附近也有危险。真人和 BOT 控制的坦克都能触发，插件不限制游戏模式。

着火的坦克可以投出燃烧的石头。石头落地、撞击或在空中被打碎时，按它消失时是否仍在燃烧判定爆炸。普通石头也可能爆炸。爆炸本身和额外的范围伤害可以叠加，实际掉血量还受游戏和其他插件影响。多个坦克同时投石时，仍可能只有一颗石头参与判定。

**面板启用时会覆盖同名配置。** 如有自定义配置，请先备份。

在服务器面板的插件商店安装并启用“坦克投石燃烧与爆炸”，有备份的服主可核对并恢复自定义值。手动安装时，先备份会被覆盖的文件，再将包内 `left4dead2/` 与服务器同名目录合并。

换图后在服务器控制台执行 `sm plugins list`，确认 `tank's burning rock` 显示为 `1.1` 且没有加载错误。可在开阔地带观察着火坦克连续投石，留意石头上的火焰和爆炸效果。单次没爆炸属于正常情况。

- 插件未加载时，在服务器控制台用 `sm exts list` 检查 SDKHooks 和 SDKTools，并查看 `left4dead2/addons/sourcemod/logs/errors_*.log`。
- 效果异常时，检查是否同时启用了旧版或其他会改变投石、火焰和爆炸的插件。与同类插件叠加的效果未验证，建议单独启用本插件排查。

## 可用指令

无

## 前置依赖

- 《求生之路 2》服务端需要 Metamod:Source、SourceMod 及其 SDKHooks、SDKTools 扩展。商店版使用 SourceMod 1.11 编译，无需额外安装 Left 4 DHooks 或专用 Gamedata。
- `sourcemod.inc`、`sdkhooks.inc`、`sdktools.inc` 和 `sdktools_functions.inc` 由 SourceMod 提供，仅编译时需要。客户端无需额外安装 VPK。

## 配置

`left4dead2/cfg/sourcemod/l4d_tankrock.cfg`

## 来源与许可

原作者 Pan Xiaohai，参见 [Tank's Burning Rock 发布帖](https://forums.alliedmods.net/showthread.php?t=139691)。laoyutang 基于标注为 v1.0 的源码修订。该副本未附独立许可声明，尚未确认与原帖附件完全一致。

v1.1 按 [GNU GPL 第 3 版](LICENSE) 分发，适用 [SourceMod 的链接例外](https://github.com/alliedmodders/sourcemod/blob/master/licenses/LICENSE.txt)。随包提供[本版本对应的源码](left4dead2/addons/sourcemod/scripting/l4d_tankrock.sp)。

## 更新日志

- **v1.1（2026-12-28）** 修复石头或爆炸效果提前消失时可能出现的报错，避免误删后来生成的效果。修复切图清场时仍尝试引爆旧石头的问题。沿用 v1.0 的配置文件、参数和玩法。
- **v1.0** 支持坦克投出燃烧的石头，普通石头和燃烧石头均可触发爆炸、范围伤害及击退。
