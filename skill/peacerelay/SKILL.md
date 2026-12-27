---
name: peacerelay
description: 使用 PeaceRelay 在个人 Mac 之间检查、配对和同步已选的应用设置、Skills、软件清单和加密账号配置。适用于新 Mac 初始化、同步预览、处理冲突、定时拉取和恢复。不会自动上传整个主目录、登录会话或项目文件。
---

# PeaceRelay

优先调用已安装的 `peacerelay`。旧命令 `kitmirror` 仍可使用。如果找不到，检查 `~/Applications/PeaceRelay.app/Contents/Resources/script/peacerelay` 或 `/Applications/PeaceRelay.app/Contents/Resources/script/peacerelay`。先运行 `--version` 和 `status`。只向用户概述计数、已选组和待办，勿输出完整配置、凭据、配对码或原始日志。

## 接入

- 首台 Mac 可先离线勾选并保存。用户在「设备与设置」自行完成 GitHub 登录，选择已有空私库或确认创建新私库。已登录 PeaceRelay 的命令行可使用 `repositories --source app`，只展示相关仓库，不公开完整清单。使用全局 GitHub CLI 账号时省略该参数。核对账号和仓库后才执行 `init OWNER/REPO`。已有加密快照需主设备配对，只在设备面板交换公钥，禁止代替用户批准新设备。
- 用 `catalog` 盘点，`inspect GROUP...` 预览本机相对路径，`inspect --remote GROUP...` 查看上次比较的云端目录。`inventory-preview` 仅列软件名，加 `--versions` 同时读取已适配应用的桌面端与 CLI 版本。文件正文请用户在客户端侧栏自行审阅。账号文件、Shell、会话和代理资料不得回显。
- 用 `scope --upload GROUP...` 或 `scope --download GROUP...` 分别替换一个方向。先读取当前范围并合并用户需要的增减，保存后回读两份范围。不要用旧命令 `select` 覆盖两个方向。选择软件时同时说明关联的配置，使用 Skills 前缀筛选时只更改匹配项。保存不会自动传输。
- `plan` 比较本机待办。先运行 `download-preview`，概述缺失、升级、配置差异和冲突。确认后执行 `pull --confirm PREVIEW_ID`，再用 `verify download` 核对结果。首次应用脚本、插件声明和环境设置前确认来源可信。菜单栏应用只定时下载，`interval 0` 切回手动。

## 发布和冲突

- 必须先运行 `preview`。报告仓库、文件范围、删除项、敏感组和设备数。首次上传等用户对这份范围明确确认。确认前不执行推送，包括演示命令。保留预览号，在确认后调用 `push --confirm PREVIEW_ID`。如果预览失效、推送失败或远端有新改动，停止并重新比较，不能强推。
- 冲突只暂停对应文件。由用户选择 `resolve ID cloud` 接受云端，`local` 保留本地待推送，`skip` 跳过当前内容，或 `exclude` 停同步该组。合并由用户在本机完成后重新比较。单项删除、恢复、安装软件和移除设备必须另行确认。
- 不在聊天里展示配置差异的原始值。只报告受影响的应用和变更类型。遇到签名、权限、身份或仓库隐私检查失败立即停止。
- 上传后运行 `verify upload`。分开报告配置内容、软件版本和账号状态。尚未验证的登录、缺失的配置、不可安装的指定版本都要标为待处理。不要替用户完成登录，禁止复制会话凭据或更改 PeaceClaude 代理和设备标识。
