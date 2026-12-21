# 倒地药物自救 1.1.0

生还者倒地、挂边或被特感控制时，默认等待 1 秒，**按住 Ctrl（蹲下）或 E（使用）约 3 秒**即可自救。松键会中断，接管机器人后需重新长按。无需输入指令。

默认优先消耗止痛药或肾上腺素，其次使用医疗包。医疗包会清零倒地计数。**默认允许在对抗模式中自救，成功时会击杀控制自己的特感。**

## 安装与确认

服务端需要 Metamod:Source、SourceMod 和 SDKTools，客户端无需额外资源。在面板启用插件平台后安装本条目。手动安装时先备份同名文件，再将包内 `left4dead2/` 与服务器同名目录合并。

**从旧版升级时**，停用 `l4d_selfhelp_en.smx`，只加载 `l4d_selfhelp.smx`。如有 `l4d_selfhelp_en.cfg`，先备份，再把自定义值手动迁入同目录的 `l4d_selfhelp.cfg`。插件不会自动迁移、覆盖或删除旧配置。

换图后在服务器控制台执行 `sm plugins info l4d_selfhelp.smx`，确认已加载 1.1.0。

## 配置

随包提供 [`left4dead2/cfg/sourcemod/l4d_selfhelp.cfg`](left4dead2/cfg/sourcemod/l4d_selfhelp.cfg)，缺失时自动生成，已有文件不会被改写。修改后换图或在服务器控制台执行 `exec sourcemod/l4d_selfhelp.cfg`。

### 触发条件

以下六项默认均为 `3`。设为 `0` 禁用，`1` 仅限止痛药或肾上腺素，`2` 仅限医疗包，`3` 两类均可。

| 状态 | 参数 | 状态 | 参数 |
| --- | --- | --- | --- |
| 倒地 | `l4d_selfhelp_incap` | 挂边 | `l4d_selfhelp_edgegrab` |
| 烟鬼拉住 | `l4d_selfhelp_grab` | 猎人扑倒 | `l4d_selfhelp_pounce` |
| 骑师骑住 | `l4d_selfhelp_ride` | 大牛捶打 | `l4d_selfhelp_pummel` |

### 开关

以下四项默认均为 `1`（启用），设为 `0` 禁用。

- `l4d_selfhelp_eachother` 允许倒地的生还者互救。
- `l4d_selfhelp_pickup` 允许倒地时按住蹲下键拾取附近物品。
- `l4d_selfhelp_kill` 自救成功时击杀控制自己的特感。
- `l4d_selfhelp_versus` 允许在对抗和清道夫模式中自救。

### 时间

- `l4d_selfhelp_delay` 开始接受按键前的等待时间，默认 1 秒。
- `l4d_selfhelp_hintdelay` 自救提示延迟，默认 2 秒。
- `l4d_selfhelp_durtaion` 自救或互救的长按时间，默认 3 秒。

### 回血

- `l4d_selfhelp_kit_temp` 默认 `0` 回复实血并清空虚血，设为 `1` 回复虚血并另留 1 点实血。
- `l4d_selfhelp_kit_health` 医疗包回血量，默认 80 点，范围 1～100。
- `l4d_selfhelp_pills_health` 止痛药和肾上腺素共用的虚血量，默认 50 点，范围 0～100。另留 1 点实血，设为 0 时不补虚血。

## 出处与项目修改

原作者为 Pan Xiaohai，见 [AlliedModders 原帖](https://forums.alliedmods.net/showthread.php?t=129444)。本版基于[插件商店收录的 1.0.1](https://github.com/LaoYutang/l4d2-plugins-store/tree/3c3d405c5b0c3709d177b63ad02a7ac080a9c798/plugins/自选-倒地药物自救%281.0.1%29%28Pan%20Xiaohai%29) 继续开发。

laoyutang 修复了闲置接管后按键失效的问题。接管后的下一帧检查角色状态，必要时在接管满 0.5 秒时复查一次。

laoyutang 还加入了自动配置，随包附默认 cfg。医疗包可选实血或虚血，默认回复 80 点实血。止痛药和肾上腺素默认回复 50 点虚血，另留 1 点实血。自救回血量独立设置，不影响正常治疗和倒地互救。
