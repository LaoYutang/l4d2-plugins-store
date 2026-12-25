# L4D2 插件商店仓库
本仓库是 [l4d2-server-next](https://github.com/LaoYutang/l4d2-server-next) 服务器面板的插件商店数据源，收录适用于L4D2专用服务器的各类**备选插件**，其他常用插件已包含在的面板中。
## 简介
面板会从本仓库读取插件列表，让服务器管理员可以通过图形界面浏览、安装和管理服务器插件，无需手动上传文件。
每个插件以独立文件夹的形式存放，文件夹内包含完整的 `left4dead2/` 目录树，可直接覆盖到服务器根目录使用。
## 目录结构
```
l4d2-plugins-store/
├── plugins/
│   ├── 插件名称(版本号)(作者)/
│   │   └── left4dead2/
│   │       ├── addons/sourcemod/
│   │       │   ├── plugins/        # 编译好的 .smx 插件文件
│   │       │   ├── scripting/      # .sp 源代码文件
│   │       │   ├── configs/        # 插件配置文件
│   │       │   └── translations/   # 翻译文件（含中文 chi/ 目录）
│   │       ├── cfg/sourcemod/      # ConVar 配置文件 (.cfg)
│   │       ├── scripts/vscripts/   # VScript 插件源码及加载入口 (.nut)
│   │       └── ems/                # VScript 使用的配置和数据
│   └── ...
└── LICENSE
```

## 下载当前插件

[最新清单 plugins.json](https://github.com/LaoYutang/l4d2-plugins-store/releases/latest/download/plugins.json) 列出当前 `plugins/` 下的全部插件目录，每个目录对应一个 ZIP。`name` 保留完整目录名。`readmeUrl` 指向本次提交的说明，缺少说明时为 `null`。请使用 `downloadUrl` 下载，未变更的 ZIP 可能位于更早的 Release。附件按目录路径哈希命名，可用 `sha256` 和 `size` 校验下载内容。删除目录后，下一份清单不再列出该项。

Release 正文按提交记录列出插件变更。PR 只做试打包，合入 `master` 后的发布条件和本地验证方式见[发布说明](tools/store/README.md)。

## 如何贡献插件

新增或更新插件时，请先阅读[仓库维护规范](AGENTS.md)。Fork 本仓库，按以下要求整理后发起 Pull Request。

1. 新增普通备选插件使用 `plugins/自选-插件功能描述(版本号)(作者)/`。运行文件按服务器目录结构放入 `left4dead2/`，配齐所需资源。ConVar 配置通常放在 `left4dead2/cfg/sourcemod/`。
2. 在插件目录根部同步编写 `README.md`，与 `left4dead2/` 同级。依次使用“简介、可用指令、前置依赖、配置、来源与许可、更新日志”六个二级标题，不加插件名大标题。无内容的章节写 `无`。“配置”只列配置文件相对插件目录的路径，每个文件一条。
3. **SourceMod 插件**须在 `left4dead2/addons/sourcemod/plugins/` 提供可运行的 `.smx`。使用 SourceMod 1.11 的 `spcomp` 和配套 include 编译，不依赖仅 1.12 或更高版本支持的 API。未经验证不得声称兼容。
4. 除另有保密要求外，建议在 `left4dead2/addons/sourcemod/scripting/` 附上对应的 `.sp`。随包的 `.inc` 仅限本插件专用头文件。通用头文件从对应插件、扩展或平台获取，不重复上传或覆盖。在“前置依赖”中写明提供方和必要版本，区分编译依赖和运行依赖。
5. **VScript 插件**须在 `left4dead2/scripts/vscripts/` 提供 `.nut` 和加载入口，无需 `.smx`。使用 `director_base_addon.nut` 等共享文件时，在简介中说明如何合并加载项，保留其他插件的内容。

## 相关项目
- **服务器面板**：[l4d2-server-next](https://github.com/LaoYutang/l4d2-server-next) - 使用本仓库作为插件商店数据源的 L4D2 服务器管理面板
## 许可证
本仓库以 [Apache License 2.0](LICENSE) 开源，各插件的版权归原作者所有。
