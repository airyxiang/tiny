#!/bin/bash

# 检查是否有提供关键词参数
if [ -z "$1" ]; then
    echo "Usage: $0 <keyword>"
    exit 1
fi

highlight_color="\033[31m" # 设置红色高亮
reset_color="\033[0m"

# 找到包含关键词的进程PID和相关信息
process_info=$(pgrep -f "$1" | xargs ps -fp)

if [ -z "$process_info" ]; then
    echo "No processes found containing keyword '$1'."
else
    echo "The following processes will be terminated if you choose to proceed:"
    echo "$process_info" | sed "s/$1/$highlight_color$1$reset_color/g"

    # 第一次确认
    read -p "Are you sure you want to terminate these processes? [y/n]: " confirm1
    if [[ $confirm1 != [yY] ]]; then
        echo "Aborted by user."
        exit 0
    fi

    # 第二次确认
    read -p "Please confirm again, this action is IRREVERSIBLE! [y/n]: " confirm2
    if [[ $confirm2 == [yY] ]]; then
        process_pids=$(pgrep -f "$1")
        echo "Terminating processes..."
        echo "$process_pids" | xargs -r kill -9
        echo "Processes containing keyword '$1' have been terminated."
    else
        echo "Aborted. No processes were terminated."
    fi
fi
