## 简介

通过游戏内菜单添加或删除 `addons/sourcemod/configs/admins_simple.ini` 中的管理员。新增管理员获得 `99:z` 完整权限。
此版本更新，实现在面板的cfg改值模块修改密码，
-  `SteamId` 保留为 `STEAM_1:1:00000000`，对应的密码为通用密码，游客可凭借通用密码管理全部玩家
请不要将密码设为12345678，这个密码是默认失效密码
目前通用密码是laoyutang

## v2.4.11 配置位置

配置文件位于 `left4dead2/cfg/sourcemod/l4d2_admins_simple.cfg`。已有服务器若使用自定义密码或 SteamID，请将原 `left4dead2/addons/sourcemod/configs/l4d2_admins_simple.cfg` 中的设置迁至新位置。修改后在插件重新加载或换图时生效。

## 可用指令

-  `sm_root <password>` 打开菜单

