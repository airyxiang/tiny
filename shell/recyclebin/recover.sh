#!/bin/bash
# 用于恢复回收站中的文件，传入的参数是 list.sh 列出的编号。恢复前需要确认交互。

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

find_source_path() {
    local stamp="$1"
    local realpath="$2"
    local entry_root="${recyclebin}/.${stamp}"
    local expected_path="${entry_root}${realpath}"

    if [ -e "$expected_path" ]; then
        printf '%s\n' "$expected_path"
        return 0
    fi

    find "$entry_root" -mindepth 1 -name "$(basename "$realpath")" 2>/dev/null | head -n 1
}

restore_directory_contents() {
    local source_dir="$1"
    local target_dir="$2"

    shopt -s dotglob nullglob
    local entries=("${source_dir}"/*)
    shopt -u dotglob nullglob

    if [ ${#entries[@]} -eq 0 ]; then
        return 0
    fi

    mv "${entries[@]}" "$target_dir"/
}

# 参数检查
if [ $# -eq 0 ]; then
    echo "错误: 请指定要恢复的文件编号"
    echo "用法: $(basename "$0") <编号>"
    exit 1
fi

tline=$(normalize_index | sort -t $'\t' -k1,1nr | awk -F'\t' -v row="$1" 'NR == row {print; exit}')

if [ -z "$tline" ]; then
    echo "错误: 未找到编号为 $1 的记录"
    exit 1
fi

IFS=$'\t' read -r stamp _ _ realpath <<< "$tline"
binpath="${recyclebin}/.${stamp}"
source_path=$(find_source_path "$stamp" "$realpath")

if [ -z "$source_path" ] || [ ! -e "$source_path" ]; then
    echo "错误: 回收站中的文件不存在"
    remove_index_entry "$stamp"
    exit 1
fi

read -p "是否恢复文件 '$realpath'? (y/n) " choice
if [ "$choice" != "y" ]; then
    echo "已取消恢复操作"
    exit 0
fi

target_dir=$(dirname "$realpath")
if [ ! -d "$target_dir" ]; then
    mkdir -p "$target_dir"
fi

if [ -e "$realpath" ]; then
    if [ -d "$realpath" ] && [ -d "$source_path" ]; then
        if [ "$(ls -A "$realpath" 2>/dev/null)" ]; then
            read -p "'$realpath' 目录不为空，是否保留两者？(y/n) " choice
            if [ "$choice" = "y" ]; then
                mv "$source_path" "${realpath}_${stamp}"
                echo "已恢复到: ${realpath}_${stamp}"
            else
                echo "已跳过恢复"
                exit 0
            fi
        else
            if restore_directory_contents "$source_path" "$realpath"; then
                rmdir "$source_path" 2>/dev/null || true
                echo "已恢复到: $realpath"
            else
                echo "错误: 恢复失败"
                exit 1
            fi
        fi
    else
        read -p "'$realpath' 已存在，选择操作 [替换(r)/保留两者(k)/跳过(s)]? " choice
        case "$choice" in
            r)
                rm -rf "$realpath"
                mv "$source_path" "$realpath"
                echo "已替换: $realpath"
                ;;
            k)
                mv "$source_path" "${realpath}_${stamp}"
                echo "已恢复到: ${realpath}_${stamp}"
                ;;
            *)
                echo "已跳过恢复"
                exit 0
                ;;
        esac
    fi
else
    if mv "$source_path" "$realpath"; then
        echo "已恢复到: $realpath"
    else
        echo "错误: 恢复失败"
        exit 1
    fi
fi

if [ -d "$binpath" ] && [ -z "$(find "$binpath" -mindepth 1 -print -quit 2>/dev/null)" ]; then
    rmdir "$binpath" 2>/dev/null || true
fi

remove_index_entry "$stamp"
"$(dirname "$0")/list.sh"
