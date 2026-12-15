# 当前插件快照

[工作流](../../.github/workflows/plugin-store.yml) 在针对 `master` 的 PR 中只运行离线测试和全量试打包。推送至 `master` 时，插件目录、LFS 规则、打包工具或该工作流变化才触发正式发布。单改仓库根部说明不会触发。

每次从当前 `master` 的 Git 文件树生成完整快照。`plugins/` 每个一级目录对应一个 ZIP，保留随包说明、许可证和 `left4dead2/` 层次，排除条目根部 `AGENTS.md`。只检查当前提交，既有并存条目全部保留。移除旧目录后，新清单里不再列出旧条目。工具不解析版本、作者或短名，也不删除以前的 Release 或资产。

首次正式发布后，可从 [plugins.json](https://github.com/LaoYutang/l4d2-plugins-store/releases/latest/download/plugins.json) 获取当前清单。`commit` 是来源提交。`plugins` 内每条仅有完整目录名 `name`、固定指向本次 Release 的 `downloadUrl`、ZIP 的 `sha256` 和字节数 `size`。附件名取完整相对目录路径的 SHA-256，仅用于避免附件重名。

发布任务串行执行，使用限定在该任务内的 `contents: write` 权限。工作流检查路径、Git LFS 数据的长度和摘要、肉鸽允许清单及实际 ZIP。先上传全部包，再上传清单，分页核对草稿中每个附件的状态、大小及摘要，确认标签和分支后才公开为 Latest。失败时原 Latest 保持不变。重跑可复用同一提交草稿中校验通过的文件，遇到不一致会停止，已经发布的提交会跳过。

Release 正文按提交记录列出上一次公开商店快照至本次提交之间涉及 `plugins/` 的改动，仅显示提交标题和短 SHA 链接。合并提交本身略过，列出分支中的原始提交。首发显示当前总数，范围从触发推送前的提交开始。缺少有效起点时会明确说明，不追溯整个仓库。提交记录只用于发布说明，不影响打包和清单。

本地需 Git、已下载的 LFS 对象和 Go 1.25 或更高版本。以下命令在仓库根目录运行，不需要发布凭据。默认读取已提交的 `HEAD`，运行完清除临时包。

```sh
go -C tools/store test ./...
go -C tools/store run .
```

需要检查输出时，指定 `-out` 加一个尚不存在的目录。只读试打包还可用 `-commit` 指定本地已有的完整提交 SHA。试打包链接仅在相应 Release 正式公开后可用。
