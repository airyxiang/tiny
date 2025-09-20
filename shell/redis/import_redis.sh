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
    echo "  -n, --db       Redis数据库编号 (默认: 0)"
    echo "  -f, --file     输入文件路径 (必须)"
    echo "  -r, --replace  覆盖已存在Key"
    echo "  --help         显示帮助信息"
    exit 1
}

# 默认参数
HOST="127.0.0.1"
PORT="6379"
AUTH=""
DB=0
FILE=""
REPLACE=false

# 解析参数
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--host) HOST="$2"; shift 2 ;;
        -p|--port) PORT="$2"; shift 2 ;;
        -a|--auth) AUTH="$2"; shift 2 ;;
        -n|--db)   DB="$2";   shift 2 ;;
        -f|--file) FILE="$2"; shift 2 ;;
        -r|--replace) REPLACE=true; shift ;;
        --help) usage ;;
        *) echo "未知选项: $1"; usage ;;
    esac
done

# 检查必要参数
[[ -z "$FILE" ]] && { echo "错误: 必须指定输入文件"; usage; }
[[ ! -f "$FILE" ]] && { echo "错误: 文件 $FILE 不存在"; exit 1; }

# 构建Redis连接参数
REDIS_CLI="redis-cli -h $HOST -p $PORT -n $DB"
[[ -n "$AUTH" ]] && REDIS_CLI="$REDIS_CLI -a $AUTH"

# 测试Redis连接
check_redis_connection() {
    if ! $REDIS_CLI ping 2>/dev/null | grep -q "PONG"; then
        echo "错误: 无法连接到Redis DB $DB"
        exit 1
    fi
}

echo "🔌 测试Redis连接 (DB=$DB)..."
check_redis_connection
echo "✅ 连接测试成功"

# 导入函数
import_keys() {
    local total=0 success=0 skipped=0 errors=0
    local start_time=$(date +%s)

    echo "🚀 开始从 $FILE 导入Keys到 DB $DB ..."

    while IFS="|" read -r key ttl value; do
        total=$((total + 1))

        # 跳过空行
        [[ -z "$key" || -z "$ttl" ]] && { skipped=$((skipped + 1)); continue; }

        # TTL 处理
        [[ "$ttl" -lt 0 ]] && ttl=0

        # 覆盖模式
        $REPLACE && $REDIS_CLI DEL "$key" >/dev/null 2>&1

        if $REDIS_CLI SET "$key" "$value" >/dev/null 2>&1; then
            [[ "$ttl" -gt 0 ]] && $REDIS_CLI EXPIRE "$key" "$ttl" >/dev/null 2>&1
            success=$((success + 1))
        else
            echo "❌ 导入失败: $key"
            errors=$((errors + 1))
        fi

        # 进度显示
        [[ $((total % 100)) -eq 0 ]] && \
            echo "📦 已处理 $total 行, 成功: $success, 错误: $errors"
    done < "$FILE"

    local elapsed=$(($(date +%s) - start_time))
    echo -e "\n🎉 导入完成!"
    echo "================================="
    echo "目标数据库: $DB"
    echo "总计处理: $total"
    echo "成功导入: $success"
    echo "跳过条目: $skipped"
    echo "错误条目: $errors"
    echo "耗时: ${elapsed} 秒"
    echo "================================="
}

import_keys