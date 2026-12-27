---
name: kitmirror
description: 使用 KitMirror 在个人 Mac 之间检查、配对和同步已选的应用设置、Skills、软件清单和加密账号配置。适用于新 Mac 初始化、同步预览、处理冲突、定时拉取和恢复。不会自动上传整个主目录、登录会话或项目文件。
---

# KitMirror

优先调用已安装的 `kitmirror`。如果找不到，检查 `~/Applications/KitMirror.app/Contents/Resources/script/kitmirror` 或 `/Applications/KitMirror.app/Contents/Resources/script/kitmirror`。先运行 `--version` 和 `status`。只向用户概述计数、已选组和待办，勿输出完整配置、凭据、配对码或原始日志。

## 接入

- 第一台 Mac 由用户指定空的 GitHub 私有仓库。确认仓库后运行 `kitmirror init OWNER/REPO`。已有仓库使用主设备配对码。只在设备面板展示、复制和核对公钥，禁止代替用户批准新设备。
- 用 `catalog` 盘点，未接入时用 `inspect GROUP...` 预览相对路径，`inventory-preview` 仅列本机软件名。`select` 接受的是完整选择列表，会替换原范围。保留用户原有选择，增减前给出差异。云账号选项包含整份文件，先说明风险。不要读取账号明文。不要把公司受限资料放进个人仓库。
- `plan` 只比较并更新本机待办，不应用文件。`pull` 会改写选中且没有本地变更的文件。首次应用脚本、插件声明和环境设置前确认来源可信。用户授权的定时拉取由菜单栏应用执行，`interval 0` 切回手动。

## 发布和冲突

- 必须先运行 `preview`。报告仓库、文件范围、删除项、敏感组和设备数。首次上传等用户对这份范围明确确认。确认前不执行推送，包括演示命令。保留预览号，在确认后调用 `push --confirm PREVIEW_ID`。如果预览失效、推送失败或远端有新改动，停止并重新比较，不能强推。
- 冲突只暂停对应文件。由用户选择 `resolve ID cloud` 接受云端，`local` 保留本地待推送，`skip` 跳过当前内容，或 `exclude` 停同步该组。合并由用户在本机完成后重新比较。单项删除、恢复、安装软件和移除设备必须另行确认。
- 不在聊天里展示配置差异的原始值。只报告受影响的应用和变更类型。遇到签名、权限、身份或仓库隐私检查失败立即停止。
