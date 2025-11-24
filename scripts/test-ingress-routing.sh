#!/bin/bash
# ============================================================================
# Ingress 路由测试脚本
# 用于验证多域名路由是否正常工作
# ============================================================================

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Ingress Controller 地址
INGRESS_HOST="127.0.0.1"
INGRESS_PORT="30080"

echo -e "${BLUE}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║         K8s Ingress 路由测试工具                             ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""

# 测试函数
test_domain() {
    local domain=$1
    local expected_namespace=$2
    local description=$3

    echo -e "${YELLOW}测试: ${domain}${NC}"
    echo -e "  预期: ${description}"

    # 发送请求
    response=$(curl -s -H "Host: ${domain}" \
                    -w "\n%{http_code}" \
                    -o /tmp/ingress-test-body.txt \
                    "http://${INGRESS_HOST}:${INGRESS_PORT}/" 2>&1)

    http_code=$(echo "$response" | tail -1)

    # 检查状态码
    if [ "$http_code" = "200" ]; then
        echo -e "  状态: ${GREEN}✓ 200 OK${NC}"
    elif [ "$http_code" = "404" ]; then
        echo -e "  状态: ${YELLOW}⚠ 404 Not Found (Ingress 规则可能未配置)${NC}"
    elif [ "$http_code" = "503" ]; then
        echo -e "  状态: ${RED}✗ 503 Service Unavailable (Backend 服务未就绪)${NC}"
    else
        echo -e "  状态: ${RED}✗ ${http_code}${NC}"
    fi

    # 显示响应内容片段
    if [ -f /tmp/ingress-test-body.txt ]; then
        content=$(head -c 100 /tmp/ingress-test-body.txt)
        if [ ! -z "$content" ]; then
            echo -e "  内容: ${content}..."
        fi
    fi

    echo ""
}

echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLUE}测试已配置的域名${NC}"
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# 测试已配置的域名
test_domain "www.omniverseai.net" "website" "OmniVerse 官网"
test_domain "omniverseai.net" "website" "OmniVerse 官网 (不带 www)"
test_domain "monitor.omniverseai.net" "observability" "Grafana 监控面板"

echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLUE}测试未配置的域名 (预期 404)${NC}"
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# 测试未配置的域名
test_domain "health.omniverseai.net" "health" "健康平台 (未部署)"
test_domain "stock.omniverseai.net" "stock" "股票推荐 (未部署)"
test_domain "learn.omniverseai.net" "learn" "学习助手 (未部署)"
test_domain "ai.omniverseai.net" "ai" "AI 服务 (未部署)"

echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLUE}检查 Ingress 配置${NC}"
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

echo -e "${YELLOW}当前所有 Ingress:${NC}"
kubectl get ingress -A --no-headers | while read line; do
    namespace=$(echo "$line" | awk '{print $1}')
    name=$(echo "$line" | awk '{print $2}')
    hosts=$(echo "$line" | awk '{print $4}')
    echo -e "  ${GREEN}✓${NC} ${namespace}/${name} → ${hosts}"
done

echo ""
echo -e "${YELLOW}Ingress Controller 状态:${NC}"
if kubectl get pods -n infra -l app.kubernetes.io/name=ingress-nginx &>/dev/null; then
    controller_status=$(kubectl get pods -n infra -l app.kubernetes.io/name=ingress-nginx -o jsonpath='{.items[0].status.phase}')
    if [ "$controller_status" = "Running" ]; then
        echo -e "  ${GREEN}✓${NC} Ingress Controller 运行中"
    else
        echo -e "  ${RED}✗${NC} Ingress Controller 状态: ${controller_status}"
    fi
else
    echo -e "  ${RED}✗${NC} Ingress Controller 未找到"
fi

echo ""
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLUE}测试完成${NC}"
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

echo -e "${YELLOW}使用建议:${NC}"
echo -e "  1. ${GREEN}200 OK${NC} - 路由正常,服务可访问"
echo -e "  2. ${YELLOW}404 Not Found${NC} - Ingress 规则未配置,需要创建对应的 Ingress"
echo -e "  3. ${RED}503 Service Unavailable${NC} - Ingress 已配置但后端服务未就绪"
echo ""
echo -e "${YELLOW}下一步操作:${NC}"
echo -e "  - 查看 Ingress 详情: ${GREEN}kubectl describe ingress <name> -n <namespace>${NC}"
echo -e "  - 查看 Pod 状态: ${GREEN}kubectl get pods -n <namespace>${NC}"
echo -e "  - 查看 Ingress 日志: ${GREEN}kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx${NC}"
echo ""

# 清理临时文件
rm -f /tmp/ingress-test-body.txt
