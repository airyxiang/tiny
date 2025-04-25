#!/bin/bash

if [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
    echo "格式: $0 <文件名模式> -m <tag>"
    exit 0
fi

DEST_BUCKET="staging-usdd-v2"
LOCAL_DIR="$(pwd)"
declare -a PATTERNS
TAG_MESSAGE=""

# 处理所有参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -m|--message)
            if [ -z "$2" ]; then
                echo "错误：-m 指定tag"
                exit 1
            fi
            TAG_MESSAGE="$2"
            shift 2
            ;;
        -*)
            echo "参数错误: $1"
            exit 1
            ;;
        *)
            PATTERNS+=("$1")
            shift
            ;;
    esac
done

if [ ${#PATTERNS[@]} -eq 0 ]; then
    echo "文件名不能为空"
    exit 1
fi

if [ -z "$TAG_MESSAGE" ]; then
    echo "缺少标签"
    exit 1
fi

declare -a MATCHED_FILES

for pattern in "${PATTERNS[@]}"; do
    while IFS= read -r -d '' file; do
        filename=$(basename "$file")
        if echo "$filename" | grep -q "$pattern"; then
            echo "匹配: $filename"
            MATCHED_FILES+=("$file")
        fi
    done < <(find "$LOCAL_DIR" -type f -print0)
done

if [ ${#MATCHED_FILES[@]} -eq 0 ]; then
    echo "未找到匹配的文件"
    exit 1
fi

read -p "上传? (y/n) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "取消操作"
    exit 1
fi

echo "pushing to $DEST_BUCKET"
for FILE in "${MATCHED_FILES[@]}"; do
    LOCAL_FILE_PATH="$FILE"
    BASENAME=$(basename "$LOCAL_FILE_PATH")
    
    if ! aws s3 cp "$LOCAL_FILE_PATH" "s3://$DEST_BUCKET/$BASENAME" > /dev/null 2>&1; then
        echo "上传文件 $LOCAL_FILE_PATH 失败"
        exit 1
    fi
    
    # 添加tag信息并检查错误
    if ! aws s3api put-object-tagging \
        --bucket "$DEST_BUCKET" \
        --key "$BASENAME" \
        --tagging "TagSet=[{Key=message,Value=$TAG_MESSAGE}]" > /dev/null 2>&1; then
        echo "$BASENAME 添加标签失败"
        exit 1
    fi
    
    echo "上传成功: $LOCAL_FILE_PATH (tag: $TAG_MESSAGE)"
done

echo "全部完成"