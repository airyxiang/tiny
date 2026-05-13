#!/bin/bash
# 清空回收站，支持单个清空或者全部清空，清空前需要确认交互。参数同样是编号或者-all

recyclebin="${HOME}/.recyclebin"
subindex="${recyclebin}/.subindex"

normalize_index() {
    if [ ! -f "$subindex" ]; then
        return
    fi

    while IFS= read -r line || [ -n "$line" ]; do
        [ -z "$line" ] && continue

        local stamp=""
        local deleted_at=""
        local size_bytes=""
        local realpath=""

        if [[ "$line" == *$'\t'* ]]; then
            IFS=$'\t' read -r stamp deleted_at size_bytes realpath <<< "$line"
        else
            stamp=$(printf '%s\n' "$line" | awk '{print $1}')
            deleted_at=$(printf '%s\n' "$line" | awk '{print $2" "$3}')
            realpath=$(printf '%s\n' "$line" | awk '{$1=$2=$3=$4=""; sub(/^[ \t]+/, ""); print}')
            size_bytes=0
        fi

        printf '%s\t%s\t%s\t%s\n' "$stamp" "$deleted_at" "$size_bytes" "$realpath"
    done < "$subindex"
}

remove_index_entry() {
    local stamp="$1"
    local temp_file
    temp_file=$(mktemp)

    awk -v stamp="$stamp" '
        BEGIN {
            removed = 0
        }
        {
            if (index($0, "\t") > 0) {
                split($0, fields, "\t")
            } else {
                split($0, fields, /[[:space:]]+/)
            }

            if (fields[1] == stamp && removed == 0) {
                removed = 1
                next
            }

            print
        }
    ' "$subindex" > "$temp_file"

    mv "$temp_file" "$subindex"
}

# 参数检查
if [ $# -eq 0 ]; then
    echo "错误: 请指定要清理的文件编号或使用 -all 清空回收站"
    echo "用法: $(basename "$0") <编号 | -all>"
    exit 1
fi

if [ ! -f "$subindex" ]; then
    echo "回收站已经是空的"
    exit 0
fi

if [ "$1" = "-all" ]; then
    read -p "确定要清空回收站吗？(y/n) " choice
    if [ "$choice" = "y" ]; then
        if [ -s "$subindex" ]; then
            while IFS=$'\t' read -r stamp _; do
                rm -rf "${recyclebin}/.${stamp}"
            done < <(normalize_index)
            : > "$subindex"
            echo "回收站已清空"
        else
            echo "回收站已经是空的"
        fi
    else
        echo "已取消清空操作"
    fi
    exit 0
fi

tline=$(normalize_index | sort -t $'\t' -k1,1nr | awk -F'\t' -v row="$1" 'NR == row {print; exit}')

if [ -z "$tline" ]; then
    echo "错误: 未找到编号为 $1 的记录"
    exit 1
fi

IFS=$'\t' read -r stamp _ _ realpath <<< "$tline"

read -p "确定要从回收站中删除 '$realpath' 吗？(y/n) " choice
if [ "$choice" = "y" ]; then
    if rm -rf "${recyclebin}/.${stamp}"; then
        remove_index_entry "$stamp"
        echo "已删除: $realpath"
        "$(dirname "$0")/list.sh"
    else
        echo "错误: 删除失败"
        exit 1
    fi
else
    echo "已取消删除操作"
fi
