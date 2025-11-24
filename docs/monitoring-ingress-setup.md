# 监控服务 Ingress 配置说明

## 📋 概述

本配置实现了 `monitor.omniverseai.net` 域名下的基于路径的路由，将不同路径映射到不同的监控服务。

## 🌐 路由配置

| 路径 | 目标服务 | 说明 |
|------|---------|------|
| `/` | Grafana | 自动重定向到 `/grafana/` |
| `/grafana` | Grafana | Grafana 监控仪表板 |
| `/prometheus` | Prometheus | Prometheus 查询界面 |
| `/alertmanager` | Alertmanager | Alertmanager 告警管理 |
| `/login`, `/api/*` 等 | Grafana | 通过 catch-all 规则路由 |

## 🔧 部署的 Ingress 资源

### 1. monitoring-root
- **文件**: `monitoring-ingress-root.yaml`
- **用途**: 处理根路径 `/` 的访问
- **行为**: 重定向到 `/grafana/`

### 2. monitoring-grafana-rewrite
- **文件**: `monitoring-ingress-final.yaml`
- **用途**: 处理 `/grafana` 路径
- **行为**: 使用 `rewrite-target` 移除 `/grafana` 前缀

### 3. monitoring-prometheus-rewrite
- **文件**: `monitoring-ingress-final.yaml`
- **用途**: 处理 `/prometheus` 路径
- **行为**: 使用 `rewrite-target` 移除 `/prometheus` 前缀

### 4. monitoring-alertmanager-rewrite
- **文件**: `monitoring-ingress-final.yaml`
- **用途**: 处理 `/alertmanager` 路径
- **行为**: 使用 `rewrite-target` 移除 `/alertmanager` 前缀

### 5. monitoring-catchall
- **文件**: `monitoring-ingress-catchall.yaml`
- **用途**: 捕获其他所有路径（如 `/login`, `/api/*`）
- **行为**: 添加 `/grafana` 前缀并转发到 Grafana

## ⚙️ 服务配置

### Grafana 配置
在 `kube-prometheus-stack-values-optimized.yaml` 中配置了子路径支持：

```yaml
grafana:
  grafana.ini:
    server:
      root_url: "https://monitor.omniverseai.net/grafana"
      serve_from_sub_path: true
```

**注意**: 配置需要通过直接修补 ConfigMap 来生效：
```bash
kubectl patch configmap monitoring-grafana -n observability --type merge -p '{"data":{"grafana.ini":"..."}}'
kubectl rollout restart deployment monitoring-grafana -n observability
```

### Prometheus 配置
```yaml
prometheus:
  prometheusSpec:
    externalUrl: "https://monitor.omniverseai.net/prometheus"
    routePrefix: /
```

### Alertmanager 配置
```yaml
alertmanager:
  alertmanagerSpec:
    externalUrl: "https://monitor.omniverseai.net/alertmanager"
    routePrefix: /
```

## 🧪 测试

运行测试脚本：
```bash
./scripts/test-monitoring-routes.sh
```

测试各个路径：
```bash
# 根路径（应重定向到 /grafana/）
curl -I http://192.168.194.177/ -H "Host: monitor.omniverseai.net"

# Grafana
curl -I http://192.168.194.177/grafana/ -H "Host: monitor.omniverseai.net"
curl -I http://192.168.194.177/login -H "Host: monitor.omniverseai.net"

# Prometheus
curl -I http://192.168.194.177/prometheus/ -H "Host: monitor.omniverseai.net"

# Alertmanager
curl -I http://192.168.194.177/alertmanager/ -H "Host: monitor.omniverseai.net"
```

## 📝 重要注意事项

1. **SSL 证书**: 使用 cert-manager 自动管理 Let's Encrypt 证书（`monitor-tls`）

2. **路径优先级**: Nginx Ingress 按照以下顺序匹配路径：
   - 精确匹配（Exact）
   - 前缀匹配（Prefix）
   - 实现特定匹配（ImplementationSpecific）
   - catch-all 规则优先级最低

3. **Grafana 子路径**: 必须配置 `serve_from_sub_path: true` 才能正确处理子路径访问

4. **超时设置**: 所有服务配置了 300 秒超时，适合长时间查询

## 🔄 更新配置

### 更新 Helm 部署
```bash
helm upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n observability \
  -f values/kube-prometheus-stack-values-optimized.yaml
```

### 更新 Ingress 配置
```bash
kubectl apply -f monitoring-ingress-final.yaml
kubectl apply -f monitoring-ingress-root.yaml
kubectl apply -f monitoring-ingress-catchall.yaml
```

### 验证部署
```bash
kubectl get ingress -n observability
kubectl get pods -n observability
./scripts/test-monitoring-routes.sh
```

## 🐛 故障排查

### 检查 Ingress 配置
```bash
kubectl describe ingress -n observability
```

### 查看 Ingress Controller 日志
```bash
kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx --tail=100
```

### 查看服务日志
```bash
kubectl logs -n observability deployment/monitoring-grafana -c grafana
kubectl logs -n observability statefulset/prometheus-monitoring-kube-prometheus-prometheus
kubectl logs -n observability statefulset/alertmanager-monitoring-kube-prometheus-alertmanager
```

## 📊 访问地址

- **Grafana**: https://monitor.omniverseai.net/grafana
  - 默认账号: admin
  - 密码: `kubectl get secret monitoring-grafana -n observability -o jsonpath="{.data.admin-password}" | base64 -d`

- **Prometheus**: https://monitor.omniverseai.net/prometheus

- **Alertmanager**: https://monitor.omniverseai.net/alertmanager
