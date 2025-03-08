#!/bin/bash

# aws configure set aws_access_key_id YOUR_ACCESS_KEY
# aws configure set aws_secret_access_key YOUR_SECRET_KEY
# aws configure set region YOUR_REGION

# 定义变量
SOURCE_BUCKET="staging-usdd-v2"
LOCAL_DIR="$(pwd)"
S3_FILE_PATH="s3://$SOURCE_BUCKET/"
LOCAL_FILE_PATH="$LOCAL_DIR/"

echo "pull $S3_FILE_PATH to $LOCAL_FILE_PATH"
aws s3 sync "$S3_FILE_PATH" "$LOCAL_FILE_PATH"

if [ $? -eq 0 ]; then
    echo "succeeded!"
else
    echo "failed!"
    exit 1
fi