#!/bin/bash

# 配置AWS CLI（如果尚未配置）
# aws configure set aws_access_key_id YOUR_ACCESS_KEY
# aws configure set aws_secret_access_key YOUR_SECRET_KEY
# aws configure set region YOUR_REGION

# 定义变量
SOURCE_BUCKET="staging-usdd-v2"  # 源S3桶名称
LOCAL_DIR="$(pwd)"  # 使用当前工作目录作为本地目录
S3_FILE_PATH="s3://$SOURCE_BUCKET/"  # 源S3文件路径
LOCAL_FILE_PATH="$LOCAL_DIR/"  # 本地文件路径

# 从S3拉取文件到本地
echo "从S3拉取文件：$S3_FILE_PATH 到本地路径：$LOCAL_FILE_PATH"
aws s3 sync "$S3_FILE_PATH" "$LOCAL_FILE_PATH"

# 检查拉取是否成功
if [ $? -eq 0 ]; then
    echo "文件拉取成功！"
else
    echo "文件拉取失败，请检查S3路径和权限。"
    exit 1
fi