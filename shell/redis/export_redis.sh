#!/bin/bash

# Redis明文导出工具
# 直接以可读格式导出数据（仅支持字符串类型）

set -e

usage() {
    echo "Redis明文导出工具"
    echo "用法: $0 [选项]"
    echo "选项:"
    echo "  -h, --host     Redis地址 (默认: 127.0.0.1)"
    echo "  -p, --port     Redis端口 (默认: 6379)"
    echo "  -a, --auth     Redis密码"
    echo "  -k, --pattern  Key匹配模式 (默认: '*')"
    echo "  -f, --file     输出文件路径 (默认: redis_export_[日期].txt)"
    echo "  --help         显示帮助信息"
    exit 1
}

# 默认参数
HOST="127.0.0.1"
PORT="6379"
AUTH=""
PATTERN="*"
FILE="redis_export_$(date +%Y%m%d_%H%M%S).txt"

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
        -k|--pattern)
            PATTERN="$2"
            shift 2
            ;;
        -f|--file)
            FILE="$2"
            shift 2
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

# 导出函数
export_keys() {
    local cursor=0
    local total=0
    local start_time=$(date +%s)
    
    echo "🚀 开始导出匹配模式 '$PATTERN' 的Keys到 $FILE ..."
    > "$FILE" # 清空文件
    
    while true; do
        # 使用SCAN获取一批Key
        local scan_result=$($REDIS_CLI SCAN $cursor MATCH "$PATTERN" COUNT 100 2>/dev/null)
        cursor=$(echo "$scan_result" | head -n 1)
        local keys=$(echo "$scan_result" | tail -n +2)
        
        if [[ -z "$keys" ]]; then
            if [[ "$cursor" -eq 0 ]]; then
                echo "✅ 未找到匹配的Keys"
                break
            fi
            continue
        fi
        
        # 统计当前批次
        local current_batch=$(echo "$keys" | wc -w)
        total=$((total + current_batch))
        echo "🔍 发现批次 [$((total - current_batch + 1))-$total] Keys, 导出中..."
        
        # 逐个Key处理
        for key in $keys; do
            # 获取Key类型
            local key_type=$($REDIS_CLI TYPE "$key" 2>/dev/null)
            
            # 只处理字符串类型
            if [[ "$key_type" == "string" ]]; then
                # 获取TTL和值
                local ttl=$($REDIS_CLI TTL "$key" 2>/dev/null)
                local value=$($REDIS_CLI GET "$key" 2>/dev/null)
                
                # 写入文件（格式: key|ttl|value）
                if [[ -n "$value" ]]; then
                    echo "${key}|${ttl}|${value}" >> "$FILE"
                fi
            else
                echo "⚠️ 跳过非字符串Key: $key (类型: $key_type)"
            fi
        done
        
        if [[ "$cursor" -eq 0 ]]; then
            break
        fi
    done
    
    local end_time=$(date +%s)
    local elapsed=$((end_time - start_time))
    echo -e "\n🎉 导出完成! 总计导出 $total Keys, 耗时 ${elapsed} 秒"
    echo "💾 数据文件: $FILE"
    echo "格式示例:"
    head -n 3 "$FILE" | while read line; do echo "  $line"; done
}

# 执行导出
export_keys
