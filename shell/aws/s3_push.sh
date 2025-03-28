#!/bin/bash

if [ -z "$1" ]; then
    echo "Usage：$0 <Regular expression>"
    exit 1
fi

DEST_BUCKET="staging-usdd-v2"
LOCAL_DIR="$(pwd)"
PATTERN="$1"

echo "find '$PATTERN' ..."
MATCHED_FILES=$(find "$LOCAL_DIR" -type f -regex ".*$PATTERN.*")

if [ -z "$MATCHED_FILES" ]; then
    echo "no fileds found"
    exit 1
fi

echo "pusing $DEST_BUCKET"
for FILE in $MATCHED_FILES; do
    LOCAL_FILE_PATH="$FILE"
    echo "uploading $LOCAL_FILE_PATH"
    aws s3 cp "$LOCAL_FILE_PATH" "s3://$DEST_BUCKET/$(basename "$LOCAL_FILE_PATH")"

    if [ $? -eq 0 ]; then
        echo "succeede $LOCAL_FILE_PATH"
    else
        echo "failed $LOCAL_FILE_PATH"
    fi
done

echo "all done"