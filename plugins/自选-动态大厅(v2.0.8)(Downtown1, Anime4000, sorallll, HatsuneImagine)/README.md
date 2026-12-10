# 动态大厅 2.0.8

用于 L4D2 专用服。真人连接数达到大厅阈值时，插件会释放 Steam 大厅对服务器的预留，让玩家可按服务器的实际容量和访问设置尝试直连。可加入的人数由服务器的槽位设置决定。

## 安装与配置

在装有 SourceMod 和 Left 4 DHooks 的服务器上，通过面板插件商店安装「动态大厅」。Left 4 DHooks 由商店单独提供，商店提供 SourceMod 1.11 平台包和 Left 4 DHooks v1.155、v1.168。客户端无需安装资源。

随包配置为 `left4dead2/cfg/sourcemod/l4d2_unreservelobby.cfg`，在地图加载并执行配置时生效。商店版默认 `l4d_unreserve_mode "1"`，有玩家离开、真人数低于阈值且服内仍有人时，会尝试恢复之前记录的大厅。默认 `l4d_unreserve_trigger "0"` 保留原有阈值，对抗和清道夫为 8 人，其他模式为 4 人。人数按真人连接数计算。

可选的 `l4d_unreserve_mode "2"` 在释放预留后停止自动恢复。Steam 大厅记录失效后，快速匹配可能无法为进行中的对局补人。直连仍取决于服务器容量和访问设置。

### 从 2.0.4 迁移配置

在原有的 `server.cfg` 或自定义配置中检查 `l4d_unreserve_full`。2.0.8 改用 `l4d_unreserve_mode`，旧设置不会迁移。原来使用 `1` 的服主保留随包设置即可。原来使用 `0` 的服主可改用模式 `0` 关闭随玩家进出和定时器发生的自动切换。上游仍会在地图配置执行完毕时检查阈值，达到阈值时可能释放预留。

2.0.8 在模式 `1` 下会在最后一名真人离开时清除之前记录的大厅，并将 `sv_allow_lobby_connect_only` 设回 `1`。释放预留时，该设置会改为 `0`。插件加载时会将 `sv_reservation_timeout` 设为 `10`。

## 可用指令

服务器控制台、RCON 或具有 SourceMod 封禁权限标记 `d` 的管理员玩家控制台可执行以下命令。

- `sm_unreserve` 手动释放当前大厅预留。
- `sm_reserve` 尝试恢复插件记录的大厅预留。

在服务器控制台执行 `sm plugins info l4d2_unreservelobby.smx`，应显示版本 `2.0.8`。加载失败时，先确认 Left 4 DHooks 已加载，再查看 `left4dead2/addons/sourcemod/logs/` 下对应日期的错误日志。

## 来源

原作者 Downtown1、Anime4000，后续修改 sorallll、HatsuneImagine。商店调整了随包配置。随包附有对应源码和 [GPL-3.0 许可证](LICENSE)。 [原发布帖](https://forums.alliedmods.net/showthread.php?t=94415) · [上游 2.0.8](https://github.com/Hatsune-Imagine/l4d2-plugins/tree/4c98f0403f57002310977422e9b9607045f11803/l4d2_unreservelobby)
