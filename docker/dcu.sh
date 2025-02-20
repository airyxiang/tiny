#!/bin/bash

# 接收作为参数传递的服务名称
service_name=$1

# 检查参数是否为空
if [ -z "$service_name" ]; then
    echo "Usage: $0 <service_name>"
    exit 1
fi

# 使用传递进来的服务名称运行docker-compose up命令
docker-compose up -d $service_name

# `-d` 参数表示在后台运行（detach模式）
# 如果你想在前台运行并看到服务输出，可以去掉 `-d`

# 检查命令执行是否成功
if [ $? -ne 0 ]; then
    echo "Error starting the service: $service_name"
else
    echo "Service $service_name has been started."
fi
