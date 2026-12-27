#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
echo '将 PeaceRelay、命令行与 Codex Skill 安装到你的用户目录，不会连接仓库或同步配置。'
if [[ -e "$HOME/Applications/PeaceRelay.app" || -e "$HOME/Applications/KitMirror.app" ]]; then
    echo '已安装旧版本。升级会先备份旧应用、CLI 和 Skill。请先在菜单栏退出当前版本。'
    read -r -p '输入 upgrade 继续升级，直接回车取消。' choice
    [[ "$choice" == "upgrade" ]] || exit 0
    ./script/install.sh --upgrade
else
    read -r -p '输入 install 继续安装，直接回车取消。' choice
    [[ "$choice" == "install" ]] || exit 0
    ./script/install.sh
fi
open "$HOME/Applications/PeaceRelay.app"
