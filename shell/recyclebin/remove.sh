#!/bin/bash

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'

# 生成批次时间戳
batch_timestamp=$(gdate '+%s%N')

# 初始化回收站
if [ ! -d "$recyclebin" ]; then
    mkdir -p "$recyclebin"
fi

if [ ! -f "$subindex" ]; then
    touch "$subindex"
fi

# 参数检查
if [ $# -eq 0 ]; then
    echo "错误: 请指定要删除的文件或目录"
    echo "用法: $(basename $0) [-f] file1 [file2 ...]"
    echo "选项:"
    echo "  -f    强制删除目录，不进行确认"
    exit 1
fi

# 处理选项
force_mode=0
files=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -f)
            force_mode=1
            shift
            ;;
        *)
            # 展开通配符
            for match in $1; do
                if [ -e "$match" ]; then
                    files+=("$match")
                else
                    echo "警告: 找不到匹配的文件: $1"
                fi
            done
            shift
            ;;
    esac
done

# 如果没有找到任何匹配的文件
if [ ${#files[@]} -eq 0 ]; then
    echo "错误: 没有找到任何匹配的文件"
    exit 1
fi

function rmv() {
    local file="$1"
    
    # 检查文件是否存在
    if [ ! -e "$file" ]; then
        echo "错误: '$file' 不存在"
        return 1
    fi

    # 获取文件的绝对路径
    local realpath=$(greadlink -f "$file")
    
    # 生成时间戳
    local cur_timestamp=$(gdate '+%s%N')
    local currentTime=$(date "+%Y-%m-%d %H:%M:%S")
    
    # 创建目标目录
    local binpath="$recyclebin/.${cur_timestamp}/${file}"
    if ! mkdir -p "$(dirname "$binpath")"; then
        echo "错误: 无法创建目标目录"
        return 1
    fi
    
    # 记录文件信息并移动文件
    echo "$cur_timestamp $currentTime $(du -sh "$realpath")" >> "$subindex"
    if mv "$realpath" "$binpath"; then
        echo "已移动到回收站: $realpath"
        # 记录操作历史
        echo "remove|$cur_timestamp|$realpath|$batch_timestamp" >> "$recyclebin/.history"
        return 0
    else
        echo "错误: 移动失败: $realpath"
        return 1
    fi
}

# 处理每个文件
for file in "${files[@]}"; do
    if [ -d "$file" ]; then
        # 检查是否为根目录或一级目录
        test=$(greadlink -f "$file" | grep ^/ | grep -o / | grep -c /)
        if [ $test -le 1 ]; then
            echo "错误: 不允许删除根目录和一级目录"
            continue
        fi
        
        if [ $force_mode -eq 1 ]; then
            rmv "$file"
        else
            read -p "'$file' 是一个目录，确定要删除吗？(y/n) " choice
            if [ "$choice" = "y" ]; then
                rmv "$file"
            else
                echo "已跳过: $file"
            fi
        fi
    elif [ -f "$file" ]; then
        rmv "$file"
    else
        echo "错误: '$file' 不是普通文件或目录"
    fi
done
