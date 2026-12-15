# 当前插件快照

[工作流](../../.github/workflows/plugin-store.yml) 在针对 `master` 的 PR 中只运行离线测试和全量试打包。推送至 `master` 时，插件目录、LFS 规则、打包工具或该工作流变化才触发正式发布。单改仓库根部说明不会触发。

每次从当前 `master` 的 Git 文件树生成完整快照。`plugins/` 每个一级目录对应一个 ZIP，保留随包说明、许可证和 `left4dead2/` 层次，排除条目根部 `AGENTS.md`。只检查当前提交，既有并存条目全部保留。移除旧目录后，新清单里不再列出旧条目。工具不解析版本、作者或短名，也不删除以前的 Release 或资产。

## 读取清单

首次正式发布后，可从 [plugins.json](https://github.com/LaoYutang/l4d2-plugins-store/releases/latest/download/plugins.json) 获取当前清单。`commit` 是来源提交的完整 SHA。`plugins` 按完整目录名升序排列。

| 字段 | 含义 |
| --- | --- |
| `name` | 插件的完整目录名。客户端需要同名文件时，可将下载内容保存为 `<name>.zip`。 |
| `readmeUrl` | 指向 `raw.githubusercontent.com` 的 Markdown 原文，固定到本次提交。仅使用 ZIP 收录的顶层 `README.md`，保留实际大小写，缺少时为 `null`。查看说明无需下载 ZIP。 |
| `downloadUrl` | 正式清单使用本次发布的正式标签和 GitHub 确认保存的附件名。离线预览为 `null`。 |
| `sha256`、`size` | ZIP 的 SHA-256 摘要和字节数。 |

## 打包与发布

Git 按目录顺序读取。不同目录可并行压缩和复核，默认并发数取 `GOMAXPROCS` 和 4 中的较小值。工作流检查路径、Git LFS 数据的长度和摘要、肉鸽允许清单及实际 ZIP。日志分别记录本地打包、上传和草稿复核的耗时。

发布任务串行执行，使用限定在该任务内的 `contents: write` 权限。按清单顺序逐个上传 ZIP，文件名和附件标签均使用完整目录名加 `.zip`。[GitHub 可能改写特殊字符](https://docs.github.com/en/rest/releases/assets#upload-a-release-asset)。仅在 GitHub 明确报告附件名冲突、过长或无效时，用确定的哈希文件名重试一次，保留原标签。请直接使用清单中的链接，避免按目录名拼接下载地址。

草稿中的附件链接有时带有临时的 `untagged-…` 路径。工具只接受当前草稿页面对应的临时路径或本次发布的正式路径。所有 ZIP 校验通过后，才生成并上传清单。清单统一使用 `store-<完整提交 SHA>`，保留 GitHub 实际保存的文件名和网址转义。

随后分页核对草稿中的附件数量、名称、标签、链接、状态、大小及摘要，确认 Git 标签和分支后才公开为 Latest。公开前校验失败时原 Latest 保持不变。重跑可按原始标签复用同一提交草稿中校验通过的 ZIP，即使两个包内容相同也能区分。遇到无法匹配的附件会停止，已经发布的提交会跳过。

Release 正文按提交记录列出上一次公开商店快照至本次提交之间涉及 `plugins/` 的改动，仅显示提交标题和短 SHA 链接。合并提交本身略过，列出分支中的原始提交。首发显示当前总数，范围从触发推送前的提交开始。缺少有效起点时会明确说明，不追溯整个仓库。提交记录只用于发布说明，不影响打包和清单。

## 本地验证

本地需 Git、已下载的 LFS 对象和 Go 1.25 或更高版本。以下命令在仓库根目录运行，不需要发布凭据。默认读取已提交的 `HEAD`，运行完清除临时包。

```sh
go -C tools/store test ./...
go -C tools/store run .
```

使用 `go -C tools/store run . -workers 1` 做串行对照。需要检查输出时，指定 `-out` 加一个尚不存在的目录，只有成功时才保留 ZIP 和预览清单。只读试打包还可用 `-commit` 指定本地已有的完整提交 SHA。预览清单中的说明地址需要该提交在 GitHub 上可访问。
