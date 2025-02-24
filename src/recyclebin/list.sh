#!/bin/bash
#用于列出回收站中的文件列表，并且显示回收站的总大小和记录数，支持排序。

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'

# 默认按时间排序
sort_field="time"
sort_order="desc"

# 处理排序参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--sort)
            sort_field="$2"
            shift 2
            ;;
        -o|--order)
            sort_order="$2"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

# 根据不同字段排序
case $sort_field in
    "time")
        sort_cmd="sort -k2,2"
        ;;
    "size")
        sort_cmd="sort -k4,4h"
        ;;
    "path")
        sort_cmd="sort -k5,5"
        ;;
    *)
        sort_cmd="sort -k2,2"
        ;;
esac

# 添加排序方向
if [ "$sort_order" = "desc" ]; then
    sort_cmd="$sort_cmd -r"
fi

# 计算总记录数和总大小
total_records=$(wc -l < "$subindex")
# total_size=$(du -sh "$recyclebin" | cut -f1)
total_size=$(find "$recyclebin" -type f ! -name ".subindex" -exec du -sh {} + | awk '{ sum += $1 } END { print sum "B" }')

# 显示统计信息
printf "Recyclebin: Total %d Objects，Size %s\n" "$total_records" "$total_size"

# 显示表头
printf '%2s \e[1;34m%-10s\e[m \e[1;32m%-14s\e[m \e[1;33m%-10s\e[m \e[1;33m%-50s\e[m\n' ' ' 'index' 'delete time' 'size' 'origin path'

# 获取并显示数据
content=$(cat "$subindex" | eval "$sort_cmd" | \
    awk '{printf "\033[33m%10s \033[33m%8s \033[35m%5s  \033[32m%-10s\033[0m\n", $2, $3, $4, $5;}')

nl <<<"$content"
