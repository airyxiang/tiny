#!/bin/bash
# 用于撤销最近的操作，按照栈的顺序处理最近的一次操作。

recyclebin="${HOME}/.recyclebin"
subindex="${recyclebin}/.subindex"
history_file="${recyclebin}/.history"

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

if [ ! -f "$history_file" ]; then
    touch "$history_file"
fi

if [ ! -s "$history_file" ]; then
    echo "没有可撤销的操作"
    exit 0
fi

last_batch_time=$(tail -n 1 "$history_file" | cut -d'|' -f4)
operations=$(awk -F'|' -v time="$last_batch_time" '$4 == time {print $0}' "$history_file")

echo "准备撤销以下操作:"
echo "$operations" | while IFS='|' read -r op_type timestamp filepath batch_time; do
    echo "- $op_type: $filepath"
done

read -p "确定要撤销这些操作吗？(y/n) " choice
if [ "$choice" != "y" ]; then
    echo "已取消撤销操作"
    exit 0
fi

temp_file=$(mktemp)
echo "$operations" | tac > "$temp_file"

while IFS='|' read -r op_type timestamp filepath batch_time; do
    if [ "$op_type" = "remove" ]; then
        echo "正在撤销删除操作: $filepath"
        if [ -e "${recyclebin}/.${timestamp}" ]; then
            sorted_index=$(normalize_index | sort -t $'\t' -k1,1nr)
            index=$(echo "$sorted_index" | awk -F'\t' -v ts="$timestamp" '$1 == ts {print NR; exit}')
            if [ -n "$index" ]; then
                yes "y" | "$(dirname "$0")/recover.sh" "$index" > /dev/null
            fi
        else
            echo "错误: 文件已不在回收站中: $filepath"
        fi
    fi
done < "$temp_file"

rm -f "$temp_file"
sed -i '' "/$last_batch_time/d" "$history_file"
