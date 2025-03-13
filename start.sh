#!/bin/bash

APP_PATH="/Applications/DevBox.app"

if [ ! -d "$APP_PATH" ]; then
    echo "错误: 应用程序未找到"
    echo "请将 DevBox.app 放置在 /Applications 目录下后重试"
    exit 1
fi

sudo /usr/bin/open "$APP_PATH" --args -sudo

