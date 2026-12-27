# KitMirror

在多台 Mac 之间选择性同步开发环境。菜单栏应用、命令行和 Codex Skill 共用一个引擎。每位用户拥有独立的 GitHub 私有配置仓库。软件仓库只包含代码、测试和使用说明。

**首版预览** · macOS 14+ · Apple Silicon 和 Intel · 界面语言为简体中文

## 第一次使用

准备 Apple Command Line Tools、Git、Python 3.9+、OpenSSH、[age 1.3+](https://github.com/FiloSottile/age) 和 [GitHub CLI](https://cli.github.com/)。用 Homebrew 可安装 `brew install age gh`。仅预览本机范围不需要登录 GitHub。构建需要带 Swift 5.9 或更高版本的 Xcode。

```sh
./script/package.sh
./script/install.sh
open "$HOME/Applications/KitMirror.app"
```

安装器会写入 `~/Applications/KitMirror.app`、`~/.local/bin/kitmirror` 和 `$CODEX_HOME/skills/kitmirror`（未设置时为 `~/.codex/skills/kitmirror`）。如果目标已存在会停止。升级前先退出应用并移开旧安装副本，保留 `~/.kitmirror`。应用为本地临时签名，无 Apple 公证。下载后请先核对来源和校验值。

### 在本机预览

打开「同步范围」，选择项目后点「预览本机文件」。这只列出相对路径。打开「软件清单 → 本机预览」查看软件及缓存中的插件名称。只有点击「重新盘点本机」并确认才生成本地清单。仓库连接、配对和上传都是独立操作。

```sh
kitmirror catalog
kitmirror inspect codex claude gemini
kitmirror inventory-preview
```

### 连接两台 Mac

1. 创建一个空的 GitHub **私有**仓库，不要生成 README。在两台设备登录有权限的 GitHub CLI 账号。使用 `gh auth status` 检查当前身份。请勿将访问令牌写入命令或仓库地址。
2. 首台设备在「设备与设置 → 第一台 Mac」输入 `OWNER/REPO`。选好同步范围并保存，预览实际路径、删除项和接收设备。确认后才会写入第一份加密快照。首次建议用虚构示例或一份低敏配置。
3. 第二台设备点击「获取本机配对码」。通过可信渠道交给主设备，在主设备确认新设备的公开配对码并批准。配对会为新成员重新加密当前快照。第二台设备在「加入已有设备」填入同一仓库和主设备的公开配对码。
4. 点击「比较」发现云端范围。勾选所需组并保存，再比较和拉取。定时拉取在菜单栏程序运行时生效，可选关闭、5、15、30、60 或 240 分钟。退出后停止。只有主动确认才会发布本机文件。

## 同步内容

| 组 | 范围 |
| --- | --- |
| `codex`、`claude`、`gemini` | 应用的全局设置、指令和配置中的插件声明。Claude 包括桌面端 MCP 配置 |
| `agents` | 共享 MCP 声明、全局规则 |
| `skill:名称` | 共享或工具独有的 Skill 文本和脚本。在另一台 Mac 重建同名共享引用 |
| `profile:名称` | `~/.config/kitmirror/profiles/<名称>/` 下的 JSON、TOML、YAML 和 conf 文件。适合放选出的可移植配置 |
| `tools` | Homebrew 软件清单、Codex 和 Claude 市场插件缓存名、Gemini 扩展名 |
| `shell` | 选定的 Zsh 启动文件和 `~/.config/kitmirror/env.sh`。这些文件可能含密钥及可执行内容 |
| `accounts` | **整份文件**，包括 `~/.agents/.account.yaml`、阿里云默认配置和腾讯云默认配置。混有公司信息时请保持关闭 |

所有组默认关闭。完整范围和文件类型以 [本机允许列表](kitmirror/catalog.py) 为准。只接受 UTF-8 普通文件，单个文件上限 2 MiB，整份序列化快照上限 96 MiB。不要假设某组只含公开数据。不要上传未获授权的组织资料。

用户主目录前缀会编码成可移植片段，在接收端以本机主目录还原。工具链接采用相对路径。Homebrew 目录、外部卷、自定义二进制位置和任意硬编码用户名不会自动猜测。浏览器数据、聊天历史、钥匙串、登录会话、服务商二次验证和完整应用数据库不在默认文件列表中。

软件清单中的缓存名不能证明插件启用状态。安装 Homebrew 软件、Codex 或 Claude 市场插件需要逐项确认，并依赖本机已配置的可信市场。Gemini 扩展仅展示名称。当前不锁定应用版本，不自动安装升级包，不同步可执行二进制文件。

## 命令行

```sh
kitmirror init OWNER/REPO
kitmirror select codex gemini skill:example    # 替换本机选择列表
kitmirror plan                                 # 比较，更新本机待办
kitmirror pull                                 # 备份后应用无冲突项
kitmirror preview                              # 查看待推送范围
kitmirror push --confirm PREVIEW_ID            # 仅在审核后使用
kitmirror interval 30                          # 设置菜单栏拉取周期
kitmirror events on                            # 选用加密的分设备事件分支
kitmirror status                               # 本地状态与近 100 条事件
```

其他命令见 `kitmirror --help`。主设备执行 `pair PUBLIC_CARD`、`revoke DEVICE_ID`。新设备执行 `init OWNER/REPO --owner OWNER_PUBLIC_CARD`。配对只交换公钥。请通过可信渠道核对公钥归属。

### 冲突和恢复

按路径比较上次共同版本、本机和云端摘要。只有云端改动时才自动应用。本机独有改动进入待推送。两端修改不同文件可以分别处理。双方改了同一文件时进入消息中心，不做字段级自动合并。推送时如果远端已变化，原预览失效，普通 Git 推送还会拒绝并发覆盖。

- `resolve ID cloud` 接受云端，先备份本机文件。
- `resolve ID local` 保留当前本机版本，进入待推送。手动合并后请先重新比较。
- `resolve ID skip` 跳过当前内容组合，任一端内容变化后重新提示。
- `resolve ID exclude` 停止同步此组，保留双方的文件。
- `resolve ID delete` 只接受一项已确认的云端删除。删除目录不受支持。
- `restore --confirm last` 恢复上次可恢复的加密备份。如果操作会移除新建文件、或备份后又发生编辑，将拒绝自动恢复。

### 信任边界

每台机器在 `~/.kitmirror` 中保存自己的 age 解密密钥和 OpenSSH 签名私钥，目录为用户私有，私钥只允许本人读取。请保护本机账号并另行安全备份主设备密钥。首版没有钥匙串集成，也没有云端密钥找回功能。不要将这个目录加入同步范围。

主设备签署成员列表，写入者签署内容。服务器保留密文、提交时间、大小和历史。启用事件同步并完成首次发布后，事件写入独立的设备分支。每个获准设备能读取加入后收到的完整快照，选择范围只控制本地应用和发布。移除设备会更新后续快照的收件人，不能抹掉对方保存的旧内容。若设备失窃，请同时撤销 GitHub 访问并轮换可能暴露的凭据。

只给可信设备配对。具有写权限的成员可以发布将来会被运行的脚本、Skill 或插件配置。首次拉取和开启自动拉取前确认来源。大规模历史会占用 Git 存储，当前按完整快照保存，不自动清理历史。

## 开发和验证

```sh
python3 -m unittest discover -s tests -v
./script/build_and_run.sh --verify
./script/test_app.sh
```

测试使用临时用户目录、独立 Git 仓库和虚构数据。Mac 测试启动已打包的应用，检查离线预览、安装及重复安装保护。软件仓库的 CI 不使用个人配置仓库或任何个人设备密钥。
