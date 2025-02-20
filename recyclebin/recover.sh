#!/bin/bash
#用于恢复回收站中的文件，传入的参数是list.sh列出的编号，回复前需要确认交互，当原路径存在相同文件的时候，可以跳过或者加上时间戳以保留两个目录。

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'

# 参数检查
if [ $# -eq 0 ]; then
    echo "错误: 请指定要恢复的文件编号"
    echo "用法: $(basename $0) <编号>"
    exit 1
fi

# 获取目标行（使用与 list.sh 相同的排序逻辑）
tline=$(cat "$subindex" | sort -k2,2 -r | awk "NR==$1")

if [ -z "$tline" ]; then
    echo "错误: 未找到编号为 $1 的记录"
    exit 1
fi

# 解析文件信息
realpath=$(echo $tline | awk '{print $5}')
stamp=$(echo $tline | awk '{print $1}')
binpath=$recyclebin"/."$stamp

# 检查源文件是否存在
if [ ! -e "$binpath" ]; then
    echo "错误: 回收站中的文件不存在"
    sed -i '' "/$stamp/d" $subindex
    exit 1
fi

# 确认恢复
read -p "是否恢复文件 '$realpath'? (y/n) " choice
if [ "$choice" != "y" ]; then
    echo "已取消恢复操作"
    exit 0
fi

# 创建目标目录（如果不存在）
target_dir=$(dirname "$realpath")
if [ ! -d "$target_dir" ]; then
    mkdir -p "$target_dir"
fi

# 处理文件恢复
if [ -e "$realpath" ]; then
    if [ -d "$realpath" ]; then
        if [ "$(ls -A "$realpath" 2>/dev/null)" ]; then
            read -p "'$realpath' 目录不为空，是否保留两者？(y/n) " choice
            if [ "$choice" = "y" ]; then
                mv "$binpath"/* "$realpath"_"$stamp"
                echo "已恢复到: $realpath"_"$stamp"
            else
                echo "已跳过恢复"
                exit 0
            fi
        else
            mv "$binpath"/* "$realpath"
            echo "已恢复到: $realpath"
        fi
    else
        read -p "'$realpath' 已存在，选择操作 [替换(r)/保留两者(k)/跳过(s)]? " choice
        case "$choice" in
            r)
                mv "$binpath"/* "$realpath"
                echo "已替换: $realpath"
                ;;
            k)
                mv "$binpath"/* "$realpath"_"$stamp"
                echo "已恢复到: $realpath"_"$stamp"
                ;;
            *)
                echo "已跳过恢复"
                exit 0
                ;;
        esac
    fi
else
    mv "$binpath"/* "$realpath"
    echo "已恢复到: $realpath"
fi

# 清理回收站
if [ -d "$binpath" ] && [ ! "$(ls -A "$binpath")" ]; then
    rm -rf "$binpath"
    sed -i '' "/$stamp/d" $subindex
fi

# 显示更新后的列表
$(dirname $0)/list.sh
