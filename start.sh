#!/bin/bash

# 检查是否是打包后的应用
if [ -d "/Applications/Command.app" ]; then
    APP_PATH="/Applications/Command.app"
else
    DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
    APP_PATH="$DIR/dist/Command.app"
fi

if [ "$EUID" -ne 0 ]; then
    echo "需要管理员权限运行..."
    sudo "$0" "$@"
    exit $?
fi

if [ -d "$APP_PATH" ]; then
    # 如果是打包后的应用，使用sudo open命令启动
    sudo /usr/bin/open "$APP_PATH" --args -sudo
else
    # 开发环境下直接运行 Python 脚本
    python3 "$DIR/main.py"
fi
