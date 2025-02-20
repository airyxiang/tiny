#!/bin/bash

# 如果提供了容器ID参数，直接使用
if [ ! -z "$1" ]; then
    container_id=$1
else
    # 否则，获取当前运行的第一个容器ID
    container_id=$(docker ps -q --no-trunc --filter "status=running" | head -n 1)
fi

if [ -z "$container_id" ]; then
    echo "No running containers found or unable to determine the first one."
    exit 1
fi

dbash="docker exec -it $container_id bash"

# 登录到容器
$dbash
