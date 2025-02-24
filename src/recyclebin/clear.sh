#!/bin/bash
#清空回收站，支持单个清空或者全部清空，清空前需要确认交互。参数同样是编号或者-all

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'

# 参数检查
if [ $# -eq 0 ]; then
    echo "错误: 请指定要清理的文件编号或使用 -all 清空回收站"
    echo "用法: $(basename $0) <编号 | -all>"
    exit 1
fi

if [ "$1" == '-all' ]; then
    read -p "确定要清空回收站吗？(y/n) " choice
    if [ "$choice" == "y" ]; then
        if [ -s "$subindex" ]; then
            while read line; do
                stamp=$(echo $line | awk '{print $1}')
                rm -rf "$recyclebin/.$stamp"
                sed -i '' "/$stamp/d" "$subindex"
            done < "$subindex"
            echo "回收站已清空"
        else
            echo "回收站已经是空的"
        fi
    else
        echo "已取消清空操作"
    fi
    exit 0
fi

# 获取目标行（使用与 list.sh 相同的排序逻辑）
tline=$(cat "$subindex" | sort -k2,2 -r | awk "NR==$1")

if [ -z "$tline" ]; then
    echo "错误: 未找到编号为 $1 的记录"
    exit 1
fi

realpath=$(echo "$tline" | awk '{print $5}')
stamp=$(echo "$tline" | awk '{print $1}')

read -p "确定要从回收站中删除 '$realpath' 吗？(y/n) " choice
if [ "$choice" == "y" ]; then
    if rm -rf "$recyclebin/.$stamp"; then
        sed -i '' "/$stamp/d" "$subindex"
        echo "已删除: $realpath"
        # 显示更新后的列表
        $(dirname $0)/list.sh
    else
        echo "错误: 删除失败"
        exit 1
    fi
else
    echo "已取消删除操作"
fi
