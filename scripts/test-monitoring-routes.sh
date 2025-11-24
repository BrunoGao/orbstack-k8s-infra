#!/bin/bash
# 测试监控服务的所有路由路径

HOST="monitor.omniverseai.net"
IP="192.168.194.177"

echo "==================================="
echo "测试监控服务路由配置"
echo "==================================="
echo ""

echo "1. 测试根路径 (/) - 应该重定向到 /grafana/"
curl -s -I -H "Host: $HOST" "http://$IP/" | grep -E "HTTP|Location"
echo ""

echo "2. 测试 Grafana (/grafana/) - 应该返回 Grafana 页面"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: $HOST" "http://$IP/grafana/")
echo "HTTP Status: $STATUS"
curl -s -H "Host: $HOST" "http://$IP/grafana/api/health" | head -2
echo ""

echo "3. 测试 Prometheus (/prometheus/) - 应该返回 Prometheus 页面"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: $HOST" "http://$IP/prometheus/")
echo "HTTP Status: $STATUS"
curl -s -H "Host: $HOST" "http://$IP/prometheus/api/v1/status/config" | grep -o '"status":"[^"]*"' | head -1
echo ""

echo "4. 测试 Alertmanager (/alertmanager/) - 应该返回 Alertmanager 页面"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: $HOST" "http://$IP/alertmanager/")
echo "HTTP Status: $STATUS"
curl -s -H "Host: $HOST" "http://$IP/alertmanager/" | grep -o "<title>[^<]*</title>" | head -1
echo ""

echo "==================================="
echo "所有路由测试完成！"
echo "==================================="
echo ""
echo "访问地址："
echo "  - 根路径: https://$HOST/"
echo "  - Grafana: https://$HOST/grafana"
echo "  - Prometheus: https://$HOST/prometheus"
echo "  - Alertmanager: https://$HOST/alertmanager"
