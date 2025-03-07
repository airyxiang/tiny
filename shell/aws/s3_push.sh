#!/bin/bash

# 检查是否提供了正则表达式
if [ -z "$1" ]; then
    echo "用法：$0 <正则表达式>"
    exit 1
fi

# 定义变量
DEST_BUCKET="staging-usdd-v2"  # 目标S3桶名称
LOCAL_DIR="$(pwd)"  # 使用当前工作目录作为本地目录
PATTERN="$1"  # 从命令行参数获取正则表达式

# 使用正则表达式匹配当前目录下的文件
echo "正在查找匹配正则表达式 '$PATTERN' 的文件..."
MATCHED_FILES=$(find "$LOCAL_DIR" -type f -regex ".*$PATTERN.*")

# 检查是否有匹配的文件
if [ -z "$MATCHED_FILES" ]; then
    echo "没有找到匹配的文件。"
    exit 1
fi

# 遍历匹配的文件并上传到S3
echo "将匹配的文件上传到S3桶：$DEST_BUCKET"
for FILE in $MATCHED_FILES; do
    LOCAL_FILE_PATH="$FILE"
    echo "正在上传文件：$LOCAL_FILE_PATH"
    aws s3 cp "$LOCAL_FILE_PATH" "s3://$DEST_BUCKET/$(basename "$LOCAL_FILE_PATH")"

    # 检查上传是否成功
    if [ $? -eq 0 ]; then
        echo "文件上传成功：$LOCAL_FILE_PATH"
    else
        echo "文件上传失败：$LOCAL_FILE_PATH"
    fi
done

echo "所有匹配的文件已上传完成！"