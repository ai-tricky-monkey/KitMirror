# PeaceRelay

在多台 Mac 之间选择性同步开发环境。菜单栏应用、命令行和 Codex Skill 共用一个引擎。每位用户拥有独立的 GitHub 私有配置仓库。软件仓库只包含代码、测试和使用说明。

**0.4.0 · macOS 14+ · Apple Silicon 和 Intel · 简体中文**

[下载 Mac 版](https://github.com/ai-tricky-monkey/PeaceRelay/releases/latest/download/PeaceRelay-macOS.zip) · [查看发布记录](https://github.com/ai-tricky-monkey/PeaceRelay/releases) · [核对同步范围](#同步内容)

## 从发布包开始

从 [GitHub Releases](https://github.com/ai-tricky-monkey/PeaceRelay/releases) 下载 `PeaceRelay-macOS.zip` 和 `SHA256SUMS.txt`，在同一目录用 `shasum -a 256 -c SHA256SUMS.txt` 核对。解压后可打开 `PeaceRelay.app`，或在解压后的 PeaceRelay 目录用 `./script/install.sh` 安装客户端、命令行与 Codex Skill。也可使用内附的 `Install.command` 交互安装。构建使用临时签名，未做 Apple 公证。请核对下载来源，遵循所在设备的安全管理策略。

需要 Apple 命令行工具、Git、Python 3.9+、OpenSSH、[age 1.3+](https://github.com/FiloSottile/age) 和 [GitHub CLI](https://cli.github.com/)。离线预览和保存只需要 Python。设备设置页可检查常用工具路径，并在确认后用现有 Homebrew 安装缺少的 gh 或 age。若只装了 Apple 命令行工具，请在 Terminal 运行 `python3 --version` 核对版本。构建源代码另需 Swift 5.9 或更高版本。

安装器使用 `~/Applications/PeaceRelay.app`、`~/.local/bin/peacerelay` 和 `$CODEX_HOME/skills/peacerelay`（未设置时为 `~/.codex/skills/peacerelay`）。退出菜单栏中的旧版后，运行 `./script/install.sh --upgrade`，上一版会在 `~/Library/Application Support/PeaceRelay/Previous` 下保留。如果检测到自定义 CLI 或 Skill，升级会停止。新旧命令 `peacerelay` 和 `kitmirror` 均启动同一版本，原有状态、设备密钥 `~/.kitmirror` 及可移植文件 `~/.config/kitmirror` 原地保留。旧版单一选择会作为两份范围的初始值，首次使用请分别审查。两台 Mac 请先升级到相同版本，再开始同步。

## 外观与操作

在侧栏点「外观」或按 ⌘,，选择跟随系统、浅色或深色。强调色、标准或紧凑列表和减少动态效果都立即生效，只保存在这台 Mac。macOS 已开启「减少动态效果」时，应用也会减少动画。「恢复默认外观」只重置外观偏好。

概览展示本机已有内容，并按当前状态提供下一步操作。上传与下载分别记住搜索、展开项和滚动位置。筛选改变时回到匹配结果开头。列表右上角的撤销和重做箭头只影响当前方向，批量选择算一步。「取消更改」会放弃两个方向尚未保存的选择。保存期间继续修改的项目仍在草稿里，需再次保存。

## 选择同步范围

在侧栏直接打开「应用配置」「软件清单」「Skills」或「Profiles」。窗口顶部切换方向，每个方向和分类各自记住本次使用的筛选条件。勾选结果先留在草稿，页脚会注明哪一个方向尚未保存。点「保存范围」后才写入本机。上传和下载分别预览、确认。在同步范围页，云朵只显示当前方向的核验状态。

| 快捷键 | 操作 |
| --- | --- |
| ⌘1 / ⌘2 | 切到上传 / 下载范围 |
| ⌘, | 打开外观设置 |
| ⌘F | 聚焦当前列表的搜索框，也可在多文件预览中搜索路径 |
| ⌘S | 一起保存两个方向的草稿 |
| ⇧⌘P / ⌘R | 预览上传 / 下载 |

## 场景一 · 首台 Mac 上传

1. 在「概览」点「先预览本机」。在「应用配置」中选「上传到云端」，展开应用可逐个勾选文件。点击眼睛图标，在预览窗口左侧选择文件、右侧审阅文本，常见敏感行会隐藏。账号和 Shell 文件仅显示路径。过滤可能遗漏非标准格式，请在私密环境中审阅。
2. 在「同步范围 → 软件清单」点「预览本机软件」。分批读取时可继续勾选、搜索和切换方向。可直接查看已适配应用的桌面端与 CLI 版本，展开选择配置文件。选择已适配的 Homebrew 软件会带上相关配置。在草稿中取消该软件会撤销自动勾选，已独立选择或保存的配置会保留。在「Skills」可按前缀或关键词搜索。比如搜 `mz-` 后点「选中匹配项」，再搜 `bytedance` 并点「取消匹配项」。批量操作只影响当前方向的匹配项。只选中当前已有的项目，新增同前缀项目需重新审阅。
3. 点击「保存范围」。保存只更新本机选择，未登录也会在重启后保留。未保存时暂停同步。取消勾选不会删除云端或本机文件。
4. 在「设备与设置」登录 GitHub，或使用本机 GitHub CLI 账号。核对当前账号后，选择已有空私库，或点「新建私库…」后确认创建。默认名称为 `PeaceRelay-vault`，同名的个人私库会优先选中，真实仓库名会在连接前显示。点「连接空私库」完成设备登记。创建、连接和发布分开执行。
5. 点击「预览上传」，展开每一组核对纳入、未选和缺失的配置，检查软件版本、删除项及设备。确认「加密并上传」后，客户端会重新读取 Git 快照、验证签名、比对配置并显示结果。右上角绿色云朵只代表该方向上一次核验的快照。没有可上传变更时可直接使用「核验结果 → 核验上传」。

## 场景二 · 在另一台 Mac 恢复

1. 安装相同的发布包，使用有权访问同一私库的 GitHub 账号。选择「另一台 Mac」，在「设备配对」获取本机设备 ID 和公开配对码。
2. 通过可信渠道把新设备配对码交给主设备，主设备核对后批准，并把主设备公开配对码交回新设备。批准会向新设备重新加密当前快照。设备 ID 由本机密钥确定，不使用硬件序列号。仅登录 GitHub 无法解密快照。
3. 新设备选择同一私库，输入主设备配对码。验证成员、签名和仓库后，会列出云端项目。新配对且尚未选择上传内容的 Mac，重新打开应用后仍会优先展示「下载到本机」。选择要恢复的范围并保存。可用「比较」刷新远端目录。
4. 点击「预览下载」检查本机和云端版本、缺失项及文件差异。点击「确认下载并核验」后，备份并写入无冲突配置。冲突和远端删除进入消息中心，版本变化、清单和登录状态在核验结果中单独列出。
5. 缺失的软件需确认安装。在核验结果中安装指定版本后会自动复核整个下载范围。手动安装或完成服务商登录后，点击「核验下载」。需要人工核对的应用保留提示。定时下载仅在菜单栏程序运行时生效，范围与上传独立。软件安装、配对、上传、接受删除始终需要单独操作。

## 同步内容

| 组 | 范围 |
| --- | --- |
| `codex`、`claude`、`gemini` | 应用的全局设置、指令和配置中的插件声明。Claude 包括桌面端 MCP 配置 |
| `peaceclaude` | PeaceClaude 的外观、语言和档案下的 Claude 设置、快捷键、MCP 及规则。保留本机网络、代理、活动档案、设备指纹和会话 |
| `agents` | 共享 MCP 声明、全局规则 |
| `skill:名称` | 共享或工具独有的 Skill 文本和脚本。在另一台 Mac 重建同名共享引用 |
| `profile:名称` | `~/.config/kitmirror/profiles/<名称>/` 下的 JSON、TOML、YAML 和 conf 文件。适合放选出的可移植配置 |
| `package:来源/名称` | Homebrew 软件和插件可逐项选择。清单按名称合并，保留未选项目。`tools` 兼容旧版整份清单 |
| `shell` | 选定的 Zsh 启动文件和 `~/.config/kitmirror/env.sh`。这些文件可能含密钥及可执行内容 |
| `accounts` | **整份文件**，包括 `~/.agents/.account.yaml`、阿里云默认配置和腾讯云默认配置。混有公司信息时请保持关闭 |

所有组默认关闭。选择整个应用组时，按来源端实际存在的可迁移配置核验。逐文件选择时，缺少任何一个显式选中的文件都会保留提示。旧版整份清单只有名称，需改成逐项选择才能核验版本。完整范围和文件类型以 [本机允许列表](kitmirror/catalog.py) 为准。只接受 UTF-8 普通文件，单个文件上限 2 MiB，整份序列化快照上限 96 MiB。不要假设某组只含公开数据。不要上传未获授权的组织资料。

用户主目录前缀会编码成可移植片段，在接收端以本机主目录还原。工具链接采用相对路径。Homebrew 目录、外部卷、自定义二进制位置和任意硬编码用户名不会自动猜测。浏览器数据、聊天历史、钥匙串、登录会话、服务商二次验证和完整应用数据库不在默认文件列表中。

### 版本、配置和身份

应用版本查询、账号核对和插件安装会优先使用 `~/.local/bin`、`~/.agents/bin` 和 `~/.nvm/versions/node` 下的命令，再使用系统路径。此顺序只对 PeaceRelay 启动的相关进程生效。请先核对这些目录中的命令来自可信来源。

- Claude、Codex、Gemini 和 PeaceClaude 分别适配实际配置路径。桌面端通过应用标识识别，CLI 通过本机版本命令识别。其他 Homebrew 包可识别 `~/.config/<软件名>/` 下命名为 config 或 settings 的 JSON、TOML、YAML、INI、conf 文件。未发现配置时会提示缺失。该规则无法覆盖任意软件的数据库、偏好 plist 和自定义路径。
- 核验比较可移植配置内容、可执行位和共享 Skill 引用。版本按已记录值精确比较。支持从 npm 在缺失或可安全升级时安装三款 CLI 指定版本。Homebrew 安装要求当前提供版本匹配。不会自动降级、替换其他渠道管理的命令或运行未知下载链接。桌面应用可从原发布页安装，若原作者不再提供对应版本，保留差异提示。
- 软件清单中的插件缓存不代表插件启用。安装 Codex 或 Claude 市场插件依赖本机已配置的可信市场。Gemini 扩展仅展示和检查。下载清单本身不会执行安装脚本。
- 「核对账号」默认关闭。开启后，PeaceRelay 可调用本机 Claude Code 登录状态和 PeaceClaude 档案列表，生成仓库专用的账号标识摘要供已配对设备比较。摘要仅随确认后的加密快照发布，可用于关联同一账号，不能用于登录。关闭选项不清空已有摘要。Codex、Gemini 等无法核对身份的场景保留手动检查提示。若服务商要求登录、授权或二次验证，仍需在官方应用操作。PeaceRelay 不搬运浏览器 Cookie、系统钥匙串或整个登录目录。
- 浏览器登录使用独立 GitHub CLI 配置目录，凭据由 [GitHub CLI 管理](https://cli.github.com/manual/gh_auth_login)。钥匙串不可用时可能回退到本地配置文件。若选择复用本机账号，账号改变后同步会暂停。GitHub 账号、PeaceRelay 设备授权和各软件登录分开核对。

## 命令行

```sh
peacerelay inspect codex claude gemini          # 仅路径
peacerelay inventory-preview                    # 仅软件名称，不保存
peacerelay inventory-preview --stream           # 分批读取本机清单，不占同步锁
peacerelay inventory-preview --versions         # 同时核对已适配的桌面端和 CLI 版本，不检查登录信息
peacerelay scope --upload claude skill:demo --download gemini
peacerelay scope --download file:.codex/AGENTS.md   # 只替换下载范围
peacerelay scope --upload                       # 清空上传，保留下载
peacerelay login                                # 在浏览器中完成 GitHub 登录
peacerelay repositories --source app            # 只读私库列表
peacerelay init OWNER/REPO --source app         # 首台设备连接空私库
peacerelay plan                                 # 比较并更新本机待办
peacerelay preview                              # 审查上传
peacerelay push --confirm PREVIEW_ID            # 仅在确认后上传
peacerelay download-preview                     # 审查下载
peacerelay pull --confirm PREVIEW_ID            # 仅应用已核对下载
peacerelay verify download                      # 重新比对当前下载范围
peacerelay interval 30                          # 设置菜单栏下载周期
peacerelay events on                            # 可选加密事件分支
peacerelay status                               # 两份范围和最近活动
```

只指定一个方向时，另一份选择保持不变。兼容命令 `select` 会同时覆盖两个方向。无参数 `pull` 会直接应用无冲突项，供用户已授权的定时下载使用。命令行默认使用当前 GitHub CLI 账号，`--source app` 使用 PeaceRelay 的独立登录。

其他命令见 `peacerelay --help`。主设备执行 `pair PUBLIC_CARD`、`revoke DEVICE_ID`。新设备执行 `init OWNER/REPO --owner OWNER_PUBLIC_CARD`。配对只交换公钥。请通过可信渠道核对公钥归属。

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
swift test -j 2
./script/package.sh
./script/test_app.sh
```

测试使用临时用户目录、独立 Git 仓库和虚构数据。Mac 测试启动已打包的应用，检查离线预览、安装、升级和已修改文件保护。界面测试在两个独立目录之间执行加密传输，使用模拟的软件版本，检查下载预览与核验结果。软件仓库的 CI 不使用个人配置仓库或任何个人设备密钥。
