#!/bin/bash
set -e
set -o pipefail

usage() {
    echo "Redis明文导出工具"
    echo "用法: $0 [选项]"
    echo "选项:"
    echo "  -h, --host     Redis地址 (默认: 127.0.0.1)"
    echo "  -p, --port     Redis端口 (默认: 6379)"
    echo "  -a, --auth     Redis密码"
    echo "  -n, --db       Redis数据库编号 (默认: 0)"
    echo "  -k, --pattern  Key匹配模式 (默认: '*')"
    echo "  -f, --file     输出文件路径 (默认: redis_export_[日期].txt)"
    echo "  --help         显示帮助信息"
    exit 1
}

HOST="127.0.0.1"
PORT="6379"
AUTH=""
DB=0
PATTERN="*"
FILE="redis_export_$(date +%Y%m%d_%H%M%S).txt"

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--host) HOST="$2"; shift 2 ;;
        -p|--port) PORT="$2"; shift 2 ;;
        -a|--auth) AUTH="$2"; shift 2 ;;
        -n|--db)   DB="$2";   shift 2 ;;
        -k|--pattern) PATTERN="$2"; shift 2 ;;
        -f|--file) FILE="$2"; shift 2 ;;
        --help) usage ;;
        *) echo "未知选项: $1"; usage ;;
    esac
done

REDIS_CLI="redis-cli -h $HOST -p $PORT -n $DB"
[[ -n "$AUTH" ]] && REDIS_CLI="$REDIS_CLI -a $AUTH"

encode_base64() {
    python3 -c 'import base64, sys; sys.stdout.write(base64.b64encode(sys.stdin.buffer.read()).decode())'
}

encode_redis_value() {
    python3 -c '
import base64
import sys

data = sys.stdin.buffer.read()
if data.endswith(b"\n"):
    data = data[:-1]
sys.stdout.write(base64.b64encode(data).decode())
'
}

check_redis_connection() {
    if ! $REDIS_CLI ping 2>/dev/null | grep -q "PONG"; then
        echo "错误: 无法连接到Redis DB $DB"
        exit 1
    fi
}

echo "🔌 测试Redis连接 (DB=$DB)..."
check_redis_connection
echo "✅ 连接测试成功"

export_keys() {
    local total=0 exported=0 skipped=0 start_time=$(date +%s)
    echo "🚀 开始导出匹配模式 '$PATTERN' 的 Keys（DB=$DB）到 $FILE ..."
    > "$FILE"

    while IFS= read -r key || [ -n "$key" ]; do
        [ -z "$key" ] && continue

        total=$((total + 1))
        key_type=$($REDIS_CLI --raw TYPE "$key" 2>/dev/null)

        if [[ "$key_type" != "string" ]]; then
            skipped=$((skipped + 1))
            echo "⚠️ 跳过非字符串Key: $key (类型: $key_type)"
            continue
        fi

        ttl=$($REDIS_CLI --raw TTL "$key" 2>/dev/null)
        key_b64=$(printf '%s' "$key" | encode_base64)
        value_b64=$($REDIS_CLI --raw GET "$key" 2>/dev/null | encode_redis_value)
        printf 'B64|%s|%s|%s\n' "$ttl" "$key_b64" "$value_b64" >> "$FILE"
        exported=$((exported + 1))

        if [ $((total % 100)) -eq 0 ]; then
            echo "📦 已扫描 $total 个 Keys, 已导出: $exported, 已跳过: $skipped"
        fi
    done < <($REDIS_CLI --raw --scan --pattern "$PATTERN" 2>/dev/null)

    local elapsed=$(($(date +%s) - start_time))
    echo -e "\n🎉 导出完成! 已扫描 $total 个 Keys, 成功导出 $exported 个, 跳过 $skipped 个, 耗时 ${elapsed} 秒"
    echo "💾 数据文件: $FILE"
}

export_keys
