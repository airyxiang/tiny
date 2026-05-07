#!/bin/bash
# Redis明文导入工具
# 导入格式: key|ttl|value
set -e
set -o pipefail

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

decode_base64_to_text() {
    python3 -c '
import base64
import sys

sys.stdout.write(base64.b64decode(sys.stdin.read()).decode())
'
}

decode_base64_to_stdout() {
    python3 -c '
import base64
import sys

sys.stdout.buffer.write(base64.b64decode(sys.stdin.read()))
'
}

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

set_key() {
    local key="$1"
    local ttl="$2"

    if [ "$ttl" -lt 0 ]; then
        ttl=0
    fi

    $REPLACE && $REDIS_CLI DEL "$key" >/dev/null 2>&1

    if [ "$3" = "b64" ]; then
        printf '%s' "$4" | decode_base64_to_stdout | $REDIS_CLI -x SET "$key" >/dev/null 2>&1
    else
        printf '%s' "$4" | $REDIS_CLI -x SET "$key" >/dev/null 2>&1
    fi

    if [ $? -ne 0 ]; then
        return 1
    fi

    if [ "$ttl" -gt 0 ]; then
        $REDIS_CLI EXPIRE "$key" "$ttl" >/dev/null 2>&1
    fi
}

# 导入函数
import_keys() {
    local total=0 success=0 skipped=0 errors=0
    local start_time=$(date +%s)

    echo "🚀 开始从 $FILE 导入Keys到 DB $DB ..."

    while IFS= read -r line || [ -n "$line" ]; do
        total=$((total + 1))

        # 跳过空行
        [[ -z "$line" ]] && { skipped=$((skipped + 1)); continue; }

        if [[ "$line" == B64\|* ]]; then
            IFS='|' read -r format ttl key_b64 value_b64 <<< "$line"

            if [[ -z "$ttl" || -z "$key_b64" ]]; then
                skipped=$((skipped + 1))
                continue
            fi

            if ! key=$(printf '%s' "$key_b64" | decode_base64_to_text); then
                echo "❌ 解码失败: $line"
                errors=$((errors + 1))
                continue
            fi

            if set_key "$key" "$ttl" "b64" "$value_b64"; then
                success=$((success + 1))
            else
                echo "❌ 导入失败: $key"
                errors=$((errors + 1))
            fi
        else
            IFS='|' read -r key ttl value <<< "$line"

            if [[ -z "$key" || -z "$ttl" ]]; then
                skipped=$((skipped + 1))
                continue
            fi

            if set_key "$key" "$ttl" "plain" "$value"; then
                success=$((success + 1))
            else
                echo "❌ 导入失败: $key"
                errors=$((errors + 1))
            fi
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
