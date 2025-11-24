#!/bin/bash
# Kubernetes 集群健康检查和自动恢复脚本
# 定期检查所有关键服务的健康状态，发现问题自动尝试修复

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
LOG_FILE="$HOME/.k8s-health-check.log"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

log_info() {
    log "${BLUE}[INFO]${NC} $1"
}

log_success() {
    log "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    log "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    log "${RED}[ERROR]${NC} $1"
}

# 检查 Kubernetes 集群是否可访问
check_cluster() {
    log_info "检查 Kubernetes 集群连接..."

    if ! kubectl cluster-info &>/dev/null; then
        log_error "无法连接到 Kubernetes 集群"
        return 1
    fi

    log_success "Kubernetes 集群连接正常"
    return 0
}

# 检查 namespace 是否存在
check_namespace() {
    local ns=$1

    if ! kubectl get namespace "$ns" &>/dev/null; then
        log_warn "Namespace $ns 不存在"
        return 1
    fi

    return 0
}

# 检查 Pod 健康状态
check_pods() {
    local ns=$1
    local app_label=$2
    local min_ready=${3:-1}

    log_info "检查 Namespace: $ns, Label: $app_label"

    # 获取 Pod 数量
    local total=$(kubectl get pods -n "$ns" -l "$app_label" --no-headers 2>/dev/null | wc -l | tr -d ' ')
    local running=$(kubectl get pods -n "$ns" -l "$app_label" --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l | tr -d ' ')
    local ready=$(kubectl get pods -n "$ns" -l "$app_label" -o json 2>/dev/null | jq '[.items[] | select(.status.containerStatuses != null) | select(all(.status.containerStatuses[]; .ready == true))] | length')

    log "  Total: $total | Running: $running | Ready: $ready"

    if [ "$ready" -lt "$min_ready" ]; then
        log_warn "就绪 Pod 数量不足（需要至少 $min_ready 个）"

        # 显示有问题的 Pod
        kubectl get pods -n "$ns" -l "$app_label" --field-selector=status.phase!=Running 2>/dev/null || true

        return 1
    fi

    log_success "Pod 健康状态正常"
    return 0
}

# 检查 Service
check_service() {
    local ns=$1
    local svc=$2

    if ! kubectl get svc -n "$ns" "$svc" &>/dev/null; then
        log_warn "Service $ns/$svc 不存在"
        return 1
    fi

    log_success "Service $ns/$svc 存在"
    return 0
}

# 检查 Ingress
check_ingress() {
    local ns=$1
    local ingress=$2

    if ! kubectl get ingress -n "$ns" "$ingress" &>/dev/null; then
        log_warn "Ingress $ns/$ingress 不存在"
        return 1
    fi

    # 检查 Ingress 是否有 ADDRESS
    local address=$(kubectl get ingress -n "$ns" "$ingress" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)

    if [ -z "$address" ]; then
        log_warn "Ingress $ns/$ingress 未分配 IP 地址"
        return 1
    fi

    log_success "Ingress $ns/$ingress 正常（IP: $address）"
    return 0
}

# 尝试重启有问题的 Pod
restart_pod() {
    local ns=$1
    local app_label=$2

    log_info "尝试重启 $ns 中标签为 $app_label 的 Pod..."

    # 获取 deployment 名称
    local deployment=$(kubectl get deployment -n "$ns" -l "$app_label" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)

    if [ -n "$deployment" ]; then
        kubectl rollout restart deployment "$deployment" -n "$ns"
        log_success "已触发 Deployment $deployment 重启"
        return 0
    fi

    # 如果不是 Deployment，尝试 StatefulSet
    local statefulset=$(kubectl get statefulset -n "$ns" -l "$app_label" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)

    if [ -n "$statefulset" ]; then
        kubectl rollout restart statefulset "$statefulset" -n "$ns"
        log_success "已触发 StatefulSet $statefulset 重启"
        return 0
    fi

    log_warn "未找到可重启的 Deployment 或 StatefulSet"
    return 1
}

# 主检查流程
main() {
    log "=========================================="
    log "开始 Kubernetes 集群健康检查"
    log "=========================================="

    # 1. 检查集群连接
    if ! check_cluster; then
        log_error "集群连接失败，退出检查"
        exit 1
    fi

    # 2. 检查核心层（infra namespace）
    log_info "========== L1: 核心层 =========="

    if check_namespace "infra"; then
        check_pods "infra" "app.kubernetes.io/name=ingress-nginx" 1 || restart_pod "infra" "app.kubernetes.io/name=ingress-nginx"
    fi

    # 3. 检查数据服务层（data namespace）
    log_info "========== L2: 数据服务层 =========="

    if check_namespace "data"; then
        check_pods "data" "app.kubernetes.io/name=postgresql" 1 || restart_pod "data" "app.kubernetes.io/name=postgresql"
        check_service "data" "postgres-postgresql"

        check_pods "data" "app.kubernetes.io/name=redis" 1 || restart_pod "data" "app.kubernetes.io/name=redis"
        check_service "data" "redis-master"
    fi

    # 4. 检查可观测性层（observability namespace）
    log_info "========== L3: 可观测性层 =========="

    if check_namespace "observability"; then
        check_pods "observability" "app.kubernetes.io/name=grafana" 1 || restart_pod "observability" "app.kubernetes.io/name=grafana"
        check_service "observability" "monitoring-grafana"

        check_pods "observability" "app=prometheus" 1
        check_service "observability" "monitoring-kube-prometheus-prometheus"

        check_pods "observability" "app.kubernetes.io/name=alertmanager" 1
        check_service "observability" "monitoring-kube-prometheus-alertmanager"

        # 检查 Ingress
        check_ingress "observability" "monitoring-grafana-rewrite"
        check_ingress "observability" "monitoring-prometheus-rewrite"
        check_ingress "observability" "monitoring-alertmanager-rewrite"
        check_ingress "observability" "monitoring-root"
        check_ingress "observability" "monitoring-catchall"
    fi

    log "=========================================="
    log "Kubernetes 集群健康检查完成"
    log "=========================================="
}

# 运行主流程
main "$@"
