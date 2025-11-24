#!/bin/bash
# OrbStack 自动启动脚本
# 用于 macOS 登录时自动启动 OrbStack 和检查 Kubernetes 集群

set -e

LOG_FILE="$HOME/.orbstack-auto-start.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

log "=========================================="
log "开始 OrbStack 自动启动流程"
log "=========================================="

# 1. 检查 OrbStack 是否已经运行
if pgrep -x "OrbStack" > /dev/null; then
    log "✓ OrbStack 已经在运行"
else
    log "→ 启动 OrbStack..."
    open -a OrbStack

    # 等待 OrbStack 启动（最多等待 60 秒）
    for i in {1..60}; do
        if pgrep -x "OrbStack" > /dev/null; then
            log "✓ OrbStack 启动成功（耗时 ${i} 秒）"
            break
        fi
        sleep 1
    done

    if ! pgrep -x "OrbStack" > /dev/null; then
        log "✗ OrbStack 启动失败"
        exit 1
    fi
fi

# 2. 等待 Kubernetes 就绪
log "→ 等待 Kubernetes 就绪..."
sleep 10

for i in {1..30}; do
    if kubectl cluster-info &>/dev/null; then
        log "✓ Kubernetes 集群就绪（耗时 ${i}0 秒）"
        break
    fi
    sleep 10
done

if ! kubectl cluster-info &>/dev/null; then
    log "✗ Kubernetes 集群未就绪"
    exit 1
fi

# 3. 检查关键 Pod 状态
log "→ 检查关键服务状态..."

check_namespace() {
    local ns=$1
    local pod_count=$(kubectl get pods -n "$ns" --no-headers 2>/dev/null | wc -l)
    local ready_count=$(kubectl get pods -n "$ns" --no-headers 2>/dev/null | grep "Running" | wc -l)

    log "  - Namespace: $ns | Total: $pod_count | Running: $ready_count"
}

check_namespace "infra"
check_namespace "data"
check_namespace "observability"

log "=========================================="
log "OrbStack 自动启动完成"
log "=========================================="
