#!/bin/bash
#用于撤销最近的操作，按照栈的顺序处理最近的一次操作。

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'
history_file="$recyclebin""/."'history'

# 初始化历史记录文件
if [ ! -f "$history_file" ]; then
    touch "$history_file"
fi

# 显示并执行最近的操作
if [ ! -s "$history_file" ]; then
    echo "没有可撤销的操作"
    exit 0
fi

# 获取最后一批操作的时间戳
last_batch_time=$(tail -n 1 "$history_file" | cut -d'|' -f4)
# 获取该批次的所有操作
operations=$(awk -F'|' -v time="$last_batch_time" '$4 == time {print $0}' "$history_file")

# 显示将要撤销的操作
echo "准备撤销以下操作:"
echo "$operations" | while IFS='|' read -r op_type timestamp filepath batch_time; do
    echo "- $op_type: $filepath"
done

# 确认撤销
read -p "确定要撤销这些操作吗？(y/n) " choice
if [ "$choice" != "y" ]; then
    echo "已取消撤销操作"
    exit 0
fi

# 执行撤销（倒序处理）
# 先将所有操作保存到临时文件
temp_file=$(mktemp)
echo "$operations" | tac > "$temp_file"

# 读取并处理每个操作
while IFS='|' read -r op_type timestamp filepath batch_time; do
    if [ "$op_type" = "remove" ]; then
        echo "正在撤销删除操作: $filepath"
        if [ -e "$recyclebin/.$timestamp" ]; then
            # 每次操作前重新读取并排序 subindex 文件
            sorted_index=$(cat "$subindex" | sort -k2,2 -r)
            index=$(echo "$sorted_index" | awk -v ts="$timestamp" '$1 == ts {print NR; exit}')
            if [ ! -z "$index" ]; then
                # 重定向标准输出到 /dev/null，只保留错误输出
                yes "y" | $(dirname $0)/recover.sh "$index" > /dev/null
            fi
        else
            echo "错误: 文件已不在回收站中: $filepath"
        fi
    fi
done < "$temp_file"

# 清理临时文件
rm -f "$temp_file"

# 删除这批历史记录
sed -i '' "/$last_batch_time/d" "$history_file"