#!/bin/bash

# Redis明文导入工具
# 导入格式: key|ttl|value

set -e

usage() {
    echo "Redis明文导入工具"
    echo "用法: $0 [选项]"
    echo "选项:"
    echo "  -h, --host     Redis地址 (默认: 127.0.0.1)"
    echo "  -p, --port     Redis端口 (默认: 6379)"
    echo "  -a, --auth     Redis密码"
    echo "  -f, --file     输入文件路径 (必须)"
    echo "  -r, --replace  覆盖已存在Key"
    echo "  --help         显示帮助信息"
    exit 1
}

# 默认参数
HOST="127.0.0.1"
PORT="6379"
AUTH=""
FILE=""
REPLACE=false

# 解析参数
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--host)
            HOST="$2"
            shift 2
            ;;
        -p|--port)
            PORT="$2"
            shift 2
            ;;
        -a|--auth)
            AUTH="$2"
            shift 2
            ;;
        -f|--file)
            FILE="$2"
            shift 2
            ;;
        -r|--replace)
            REPLACE=true
            shift
            ;;
        --help)
            usage
            ;;
        *)
            echo "未知选项: $1"
            usage
            ;;
    esac
done

# 检查必要参数
if [[ -z "$FILE" ]]; then
    echo "错误: 必须指定输入文件"
    usage
fi

if [[ ! -f "$FILE" ]]; then
    echo "错误: 文件 $FILE 不存在"
    exit 1
fi

# 构建Redis连接参数
REDIS_CLI="redis-cli -h $HOST -p $PORT"
if [[ -n "$AUTH" ]]; then
    REDIS_CLI="$REDIS_CLI -a $AUTH"
fi

# 测试Redis连接
check_redis_connection() {
    if ! $REDIS_CLI ping 2>/dev/null | grep -q "PONG"; then
        echo "错误: 无法连接到Redis"
        exit 1
    fi
}

echo "🔌 测试Redis连接..."
check_redis_connection
echo "✅ 连接测试成功"

# 导入函数
import_keys() {
    local total=0
    local success=0
    local skipped=0
    local errors=0
    local start_time=$(date +%s)
    
    echo "🚀 开始从 $FILE 导入Keys..."
    
    while IFS="|" read -r key ttl value; do
        total=$((total + 1))
        
        # 跳过空行
        if [[ -z "$key" || -z "$ttl" ]]; then
            skipped=$((skipped + 1))
            continue
        fi
        
        # 处理TTL
        if [[ "$ttl" -lt 0 ]]; then
            ttl=0
        fi
        
        # 导入Key
        if $REPLACE; then
            # 先删除已存在Key
            $REDIS_CLI DEL "$key" >/dev/null 2>&1
        fi
        
        if $REDIS_CLI SET "$key" "$value" >/dev/null 2>&1; then
            # 设置TTL
            if [[ "$ttl" -gt 0 ]]; then
                $REDIS_CLI EXPIRE "$key" "$ttl" >/dev/null 2>&1
            fi
            success=$((success + 1))
        else
            echo "❌ 导入失败: $key"
            errors=$((errors + 1))
        fi
        
        # 进度显示
        if [[ $((total % 100)) -eq 0 ]]; then
            echo "📦 已处理 $total 行, 成功: $success, 错误: $errors"
        fi
    done < "$FILE"
    
    local end_time=$(date +%s)
    local elapsed=$((end_time - start_time))
    echo -e "\n🎉 导入完成!"
    echo "================================="
    echo "总计处理: $total"
    echo "成功导入: $success"
    echo "跳过条目: $skipped"
    echo "错误条目: $errors"
    echo "耗时: ${elapsed} 秒"
    echo "================================="
}

# 执行导入
import_keys
