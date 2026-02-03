#!/bin/bash
set -e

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
    local cursor=0 total=0 start_time=$(date +%s)
    echo "🚀 开始导出匹配模式 '$PATTERN' 的 Keys（DB=$DB）到 $FILE ..."
    > "$FILE"

    while true; do
        local scan_result=$($REDIS_CLI SCAN $cursor MATCH "$PATTERN" COUNT 100 2>/dev/null)
        cursor=$(echo "$scan_result" | head -n 1)
        local keys=$(echo "$scan_result" | tail -n +2)

        [[ -z "$keys" && "$cursor" -eq 0 ]] && { echo "✅ 未找到匹配的Keys"; break; }
        [[ -z "$keys" ]] && continue

        local current_batch=$(echo "$keys" | wc -w)
        total=$((total + current_batch))
        echo "🔍 发现批次 [$((total - current_batch + 1))-$total] Keys, 导出中..."

        for key in $keys; do
            local key_type=$($REDIS_CLI TYPE "$key" 2>/dev/null)
            if [[ "$key_type" == "string" ]]; then
                local ttl=$($REDIS_CLI TTL "$key" 2>/dev/null)
                local value=$($REDIS_CLI GET "$key" 2>/dev/null)
                [[ -n "$value" ]] && echo "${key}|${ttl}|${value}" >> "$FILE"
            else
                echo "⚠️ 跳过非字符串Key: $key (类型: $key_type)"
            fi
        done

        [[ "$cursor" -eq 0 ]] && break
    done

    local elapsed=$(($(date +%s) - start_time))
    echo -e "\n🎉 导出完成! 总计导出 $total Keys, 耗时 ${elapsed} 秒"
    echo "💾 数据文件: $FILE"
    echo "格式示例:"
    head -n 3 "$FILE" | while read line; do echo "  $line"; done
}

export_keys