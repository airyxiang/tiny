#!/bin/bash
# 用于列出回收站中的文件列表，并且显示回收站的总大小和记录数，支持排序。

recyclebin="${HOME}/.recyclebin"
subindex="${recyclebin}/.subindex"

# 默认按时间排序
sort_field="time"
sort_order="desc"

while [[ $# -gt 0 ]]; do
    case "$1" in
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

get_entry_size_bytes() {
    local stamp="$1"
    local entry_root="${recyclebin}/.${stamp}"

    du -sk "$entry_root" 2>/dev/null | awk '{print $1 * 1024}'
}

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
            size_bytes=$(get_entry_size_bytes "$stamp")
        fi

        [ -z "$size_bytes" ] && size_bytes=0
        printf '%s\t%s\t%s\t%s\n' "$stamp" "$deleted_at" "$size_bytes" "$realpath"
    done < "$subindex"
}

format_size() {
    local size="$1"
    local units=("B" "KB" "MB" "GB" "TB")
    local unit_index=0
    local value="$size"

    while [ "$value" -ge 1024 ] && [ "$unit_index" -lt 4 ]; do
        value=$((value / 1024))
        unit_index=$((unit_index + 1))
    done

    printf '%s%s' "$value" "${units[$unit_index]}"
}

normalized_file=$(mktemp)
normalize_index > "$normalized_file"

total_records=$(wc -l < "$normalized_file")
total_size_bytes=$(awk -F'\t' '{sum += $3} END {print sum + 0}' "$normalized_file")
total_size=$(format_size "$total_size_bytes")

printf "Recyclebin: Total %d Objects，Size %s\n" "$total_records" "$total_size"
printf '%2s \e[1;34m%-19s\e[m \e[1;32m%-19s\e[m \e[1;33m%-10s\e[m \e[1;33m%-50s\e[m\n' ' ' 'index' 'delete time' 'size' 'origin path'

case "$sort_field" in
    time)
        sort_key=(-k1,1n)
        ;;
    size)
        sort_key=(-k3,3n)
        ;;
    path)
        sort_key=(-k4,4)
        ;;
    *)
        sort_key=(-k1,1n)
        ;;
esac

if [ "$sort_order" = "desc" ]; then
    sort_direction=(-r)
else
    sort_direction=()
fi

content=$(
    sort -t $'\t' "${sort_key[@]}" "${sort_direction[@]}" "$normalized_file" |
    while IFS=$'\t' read -r stamp deleted_at size_bytes realpath; do
        size_display=$(format_size "$size_bytes")
        printf "\033[33m%-19s \033[32m%-19s \033[35m%-10s \033[32m%-50s\033[0m\n" \
            "$stamp" \
            "$deleted_at" \
            "$size_display" \
            "$realpath"
    done
)

rm -f "$normalized_file"
nl <<< "$content"
