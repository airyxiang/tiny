#!/bin/bash

SOURCE_BUCKET="staging-usdd-v2"
LOCAL_DIR="$(pwd)"
S3_FILE_PATH="s3://$SOURCE_BUCKET/"

echo "Downloading from $SOURCE_BUCKET..."
echo

if ! objects=$(aws s3 ls "$S3_FILE_PATH" --recursive 2>/dev/null | awk '{print $1" "$2" "$4}'); then
    echo "✗ Failed to list objects from $SOURCE_BUCKET"
    exit 1
fi

if [ -z "$objects" ]; then
    echo "✓ Download completed successfully"
    exit 0
fi

download_failed=0

while IFS= read -r line; do
    [ -z "$line" ] && continue
    
    date=$(echo "$line" | cut -d' ' -f1)
    time=$(echo "$line" | cut -d' ' -f2)
    obj=$(echo "$line" | cut -d' ' -f3)
    
    if aws s3 cp "s3://$SOURCE_BUCKET/$obj" "$LOCAL_DIR/$obj" > /dev/null 2>&1; then
        tag_info=$(aws s3api get-object-tagging --bucket "$SOURCE_BUCKET" --key "$obj" 2>/dev/null)
        message=$(echo "$tag_info" | grep -o '"Value": "[^"]*"' | cut -d'"' -f4)
        
        if [ ! -z "$message" ]; then
            printf "    %s -> [%s %s] %s\n" "$obj" "$date" "$time" "$message"
        else
            printf "    %s -> [%s %s] (no tag)\n" "$obj" "$date" "$time"
        fi
    else
        printf "failed to download: %s\n" "$obj"
        download_failed=1
    fi
done <<< "$objects"

if [ "$download_failed" -ne 0 ]; then
    echo "✗ Download failed"
    exit 1
fi

echo "✓ Download completed successfully"
