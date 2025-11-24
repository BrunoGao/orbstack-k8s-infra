#!/usr/bin/env bash
#
# OrbStack Kubernetes 基础设施初始化脚本
# 用途：在 OrbStack 自带的 k8s 上部署完整的基础层，包括：
#   L1: 核心层（ingress-nginx, StorageClass）
#   L2: 数据服务层（Postgres, Redis, MySQL 可选）
#   L3: 可观测性层（Prometheus + Grafana, Loki）
#
# 使用方法：
#   ./init-orbstack-k8s-infra.sh [--enable-mysql]
#
# 作者：Bruno Gao
# 日期：2025-01-22
#

set -euo pipefail

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 日志函数
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 分隔线
print_separator() {
    echo -e "${BLUE}========================================${NC}"
}

# 检查命令是否存在
check_command() {
    if ! command -v "$1" &> /dev/null; then
        log_error "$1 未安装，请先安装后再运行此脚本"
        exit 1
    fi
}

# 等待 Pod 就绪
wait_for_pods() {
    local namespace=$1
    local label=$2
    local timeout=${3:-300}

    log_info "等待 $namespace namespace 中 $label 的 Pod 就绪..."

    if ! kubectl wait --for=condition=ready pod \
        -l "$label" \
        -n "$namespace" \
        --timeout="${timeout}s" 2>/dev/null; then
        log_warn "部分 Pod 可能未就绪，请稍后检查"
    else
        log_success "$label Pod 已就绪"
    fi
}

# 解析参数
ENABLE_MYSQL=false

for arg in "$@"; do
    case $arg in
        --enable-mysql)
            ENABLE_MYSQL=true
            shift
            ;;
        --help|-h)
            echo "用法: $0 [--enable-mysql]"
            echo ""
            echo "选项:"
            echo "  --enable-mysql    启用 MySQL 安装（默认不安装）"
            echo "  --help, -h        显示此帮助信息"
            exit 0
            ;;
        *)
            log_error "未知参数: $arg"
            echo "使用 --help 查看帮助"
            exit 1
            ;;
    esac
done

# 脚本目录
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VALUES_DIR="$SCRIPT_DIR/values"

print_separator
log_info "开始初始化 OrbStack Kubernetes 基础设施"
print_separator

# ========================================
# 0. 检查依赖
# ========================================
log_info "检查依赖工具..."
check_command kubectl
check_command helm

# 检查 kubectl 是否可以连接到集群
if ! kubectl cluster-info &> /dev/null; then
    log_error "无法连接到 Kubernetes 集群，请检查 kubeconfig"
    exit 1
fi

log_success "依赖检查通过"

# 显示当前集群信息
log_info "当前 Kubernetes 集群信息："
kubectl cluster-info | head -n 1

# ========================================
# 1. 创建 Namespace
# ========================================
print_separator
log_info "创建基础 Namespace..."

for ns in infra data observability; do
    if kubectl get namespace "$ns" &> /dev/null; then
        log_warn "Namespace $ns 已存在，跳过创建"
    else
        kubectl create namespace "$ns"
        log_success "创建 Namespace: $ns"
    fi
done

# ========================================
# 2. 添加 Helm Repositories
# ========================================
print_separator
log_info "添加 Helm 仓库..."

helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts

log_info "跳过 Helm 仓库更新（仓库已添加，helm install 时会自动下载）"
# helm repo update 在某些网络环境下会超时，直接跳过
# helm repo update || log_warn "部分 Helm 仓库更新失败，但不影响部署"

log_success "Helm 仓库配置完成"

# ========================================
# 3. 部署 L1: 核心层 - ingress-nginx
# ========================================
print_separator
log_info "部署 L1 核心层: ingress-nginx"

if ! helm status ingress-nginx -n infra &> /dev/null; then
    helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
        -n infra \
        -f "$VALUES_DIR/ingress-nginx-values.yaml" \
        --wait --timeout 10m

    log_success "ingress-nginx 部署完成"
else
    log_warn "ingress-nginx 已存在，跳过部署"
fi

# 检查 ingress-nginx 是否监听 30080
log_info "检查 ingress-nginx 是否监听在 30080 端口..."
sleep 10  # 等待服务启动

if curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:30080 | grep -q "404"; then
    log_success "ingress-nginx 已在 30080 端口监听（返回 404 正常）"
else
    log_warn "无法访问 127.0.0.1:30080，请检查 ingress-nginx 配置"
fi

# ========================================
# 4. 部署 L2: 数据服务层
# ========================================
print_separator
log_info "部署 L2 数据服务层"

# 4.1 PostgreSQL
log_info "部署 PostgreSQL..."

if ! helm status postgres -n data &> /dev/null; then
    helm upgrade --install postgres bitnami/postgresql \
        -n data \
        -f "$VALUES_DIR/postgres-values.yaml" \
        --wait --timeout 10m

    log_success "PostgreSQL 部署完成"

    # 打印连接信息
    echo ""
    log_info "PostgreSQL 连接信息："
    echo "  主机: postgres-postgresql.data.svc.cluster.local"
    echo "  端口: 5432"
    echo "  管理员用户: postgres"
    echo "  应用用户: appuser"
    echo "  数据库: health_db, stock_db, learn_db, ai_db"
    echo ""
else
    log_warn "PostgreSQL 已存在，跳过部署"
fi

# 4.2 Redis
log_info "部署 Redis..."

if ! helm status redis -n data &> /dev/null; then
    helm upgrade --install redis bitnami/redis \
        -n data \
        -f "$VALUES_DIR/redis-values.yaml" \
        --wait --timeout 10m

    log_success "Redis 部署完成"

    # 打印连接信息
    echo ""
    log_info "Redis 连接信息："
    echo "  主机: redis-master.data.svc.cluster.local"
    echo "  端口: 6379"
    echo "  DB 分配："
    echo "    DB 0: 健康平台 (health)"
    echo "    DB 1: 股票推荐 (stock)"
    echo "    DB 2: 学习助手 (learn)"
    echo "    DB 3: AI 服务 (ai)"
    echo ""
else
    log_warn "Redis 已存在，跳过部署"
fi

# 4.3 MySQL（可选）
if [ "$ENABLE_MYSQL" = true ]; then
    log_info "部署 MySQL（可选）..."

    if ! helm status mysql -n data &> /dev/null; then
        helm upgrade --install mysql bitnami/mysql \
            -n data \
            -f "$VALUES_DIR/mysql-values.yaml" \
            --wait --timeout 10m

        log_success "MySQL 部署完成"

        # 打印连接信息
        echo ""
        log_info "MySQL 连接信息："
        echo "  主机: mysql.data.svc.cluster.local"
        echo "  端口: 3306"
        echo "  用户: appuser"
        echo ""
    else
        log_warn "MySQL 已存在，跳过部署"
    fi
else
    log_info "跳过 MySQL 部署（使用 --enable-mysql 启用）"
fi

# ========================================
# 5. 部署 L3: 可观测性层
# ========================================
print_separator
log_info "部署 L3 可观测性层"

# 5.1 kube-prometheus-stack
log_info "部署 kube-prometheus-stack（Prometheus + Grafana）..."

if ! helm status monitoring -n observability &> /dev/null; then
    helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
        -n observability \
        -f "$VALUES_DIR/kube-prometheus-stack-values.yaml" \
        --wait --timeout 15m

    log_success "kube-prometheus-stack 部署完成"

    # 打印访问信息
    echo ""
    log_info "Grafana 访问信息："
    echo "  域名: https://monitor.omniverseai.net"
    echo "  用户名: admin"
    echo "  密码: admin123（请在生产环境修改）"
    echo ""
    log_info "或通过端口转发访问："
    echo "  kubectl port-forward -n observability svc/monitoring-grafana 3000:80"
    echo "  访问: http://localhost:3000"
    echo ""
else
    log_warn "kube-prometheus-stack 已存在，跳过部署"
fi

# 5.2 Loki
log_info "部署 Loki（日志采集）..."

if ! helm status loki -n observability &> /dev/null; then
    helm upgrade --install loki grafana/loki-stack \
        -n observability \
        -f "$VALUES_DIR/loki-values.yaml" \
        --wait --timeout 10m

    log_success "Loki 部署完成"

    # 打印访问信息
    echo ""
    log_info "Loki 访问信息："
    echo "  内部地址: http://loki.observability.svc.cluster.local:3100"
    echo "  已自动配置到 Grafana 数据源"
    echo ""
else
    log_warn "Loki 已存在，跳过部署"
fi

# ========================================
# 6. 验证部署
# ========================================
print_separator
log_info "验证部署状态..."

echo ""
log_info "所有 Namespace 的 Pod 状态："
kubectl get pods -n infra
echo ""
kubectl get pods -n data
echo ""
kubectl get pods -n observability

# ========================================
# 7. 完成
# ========================================
print_separator
log_success "OrbStack Kubernetes 基础设施初始化完成！"
print_separator

echo ""
log_info "快速访问指南："
echo ""
echo "1. Grafana 监控面板:"
echo "   https://monitor.omniverseai.net (需配置 DNS 和 TLS)"
echo "   或 kubectl port-forward -n observability svc/monitoring-grafana 3000:80"
echo ""
echo "2. 数据库连接信息:"
echo "   PostgreSQL: postgres-postgresql.data.svc.cluster.local:5432"
echo "   Redis: redis-master.data.svc.cluster.local:6379"
if [ "$ENABLE_MYSQL" = true ]; then
    echo "   MySQL: mysql.data.svc.cluster.local:3306"
fi
echo ""
echo "3. 查看所有服务:"
echo "   kubectl get svc -A"
echo ""
echo "4. 查看 Ingress:"
echo "   kubectl get ingress -A"
echo ""

log_info "详细文档请查看: $SCRIPT_DIR/docs/README.md"

print_separator
