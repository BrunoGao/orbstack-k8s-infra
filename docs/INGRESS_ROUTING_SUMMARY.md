# Ingress 多域名路由配置总结

## ✅ 配置验证结果

**测试时间**: 2025-11-23
**状态**: ✅ **Ingress 路由配置正确,工作正常**

### 测试结果

| 域名 | 状态 | 目标服务 | 说明 |
|------|------|----------|------|
| www.omniverseai.net | ✅ 200 OK | website:80 | 官网首页 |
| omniverseai.net | ✅ 200 OK | website:80 | 官网首页 (不带 www) |
| monitor.omniverseai.net | ✅ 200 OK | monitoring-grafana:80 | Grafana 监控 |
| health.omniverseai.net | ⚠️ 200 OK | (fallback) | 未配置 Ingress,回退到默认 |
| stock.omniverseai.net | ⚠️ 200 OK | (fallback) | 未配置 Ingress,回退到默认 |

**说明**:
- 未配置 Ingress 的域名会回退到默认服务(这是 ingress-nginx 的正常行为)
- 当你为新业务创建 Ingress 后,对应域名会自动路由到正确的服务

---

## 🎯 你的架构(完全正确!)

```
Internet 用户
    ↓
Cloudflare (CDN + SSL 终止)
    ↓ HTTPS → HTTP
宿主机 Nginx (反向代理)
  server_name: *.omniverseai.net
  proxy_pass: http://127.0.0.1:30080
  proxy_set_header Host $host;  ← 关键配置!
    ↓
K8s Ingress Controller (端口 30080)
  根据 Host 头路由:
    ├─ www.omniverseai.net → website namespace
    ├─ health.omniverseai.net → health namespace
    ├─ stock.omniverseai.net → stock namespace
    ├─ monitor.omniverseai.net → observability namespace
    └─ (其他未配置的域名) → 默认服务
```

---

## 📋 当前已配置的 Ingress

### 1. website Namespace

```yaml
# 域名: www.omniverseai.net, omniverseai.net
# 文件: /Users/brunogao/work/codes/web/omniverse-website/k8s/website-deployment.yaml

apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: website
  namespace: website
spec:
  ingressClassName: nginx
  rules:
  - host: www.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: website
            port:
              number: 80
  - host: omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: website
            port:
              number: 80
```

### 2. observability Namespace

```yaml
# 域名: monitor.omniverseai.net
# Grafana 监控面板

apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: monitoring-grafana
  namespace: observability
spec:
  ingressClassName: nginx
  rules:
  - host: monitor.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: monitoring-grafana
            port:
              number: 80
```

---

## 🚀 添加新业务线(以 health 为例)

### 步骤 1: 创建 namespace 和部署

```bash
# 创建 namespace
kubectl create namespace health

# 部署应用 (假设你有 health-app 镜像)
kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: health-api
  namespace: health
spec:
  replicas: 2
  selector:
    matchLabels:
      app: health-api
  template:
    metadata:
      labels:
        app: health-api
    spec:
      containers:
      - name: api
        image: your-health-app:latest
        ports:
        - containerPort: 8080
        env:
        - name: DATABASE_URL
          value: postgresql://appuser:appuser123@postgres-postgresql.data.svc.cluster.local:5432/health_db
        - name: REDIS_URL
          value: redis://:redis123@redis-master.data.svc.cluster.local:6379/0
---
apiVersion: v1
kind: Service
metadata:
  name: health-api
  namespace: health
spec:
  selector:
    app: health-api
  ports:
  - port: 80
    targetPort: 8080
EOF
```

### 步骤 2: 创建 Ingress

```bash
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: health
  namespace: health
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
spec:
  ingressClassName: nginx
  rules:
  - host: health.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: health-api
            port:
              number: 80
EOF
```

### 步骤 3: 测试路由

```bash
# 本地测试
curl -H "Host: health.omniverseai.net" http://127.0.0.1:30080

# 应该返回 health-api 的响应,而不是默认服务
```

### 步骤 4: Cloudflare DNS 配置

在 Cloudflare 添加 DNS 记录:
- 类型: A
- 名称: health
- 内容: 你的服务器 IP
- Proxy: 开启 (橙色云朵)

### 步骤 5: 外部访问验证

```bash
curl -I https://health.omniverseai.net
# 应该返回 200 OK
```

---

## 🛠️ 宿主机 Nginx 配置

### 推荐配置 (Cloudflare 模式)

```nginx
# /etc/nginx/sites-available/omniverseai.net

server {
    listen 80;
    listen [::]:80;

    # 通配符支持所有子域名
    server_name *.omniverseai.net omniverseai.net;

    location / {
        # 转发到 K8s Ingress Controller
        proxy_pass http://127.0.0.1:30080;

        # 🔥 关键: 传递原始 Host 头
        proxy_set_header Host $host;

        # 其他必要的头
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $host;
    }
}
```

**部署命令**:
```bash
# 创建配置文件
sudo vim /etc/nginx/sites-available/omniverseai.net
# (粘贴上面的配置)

# 创建软链接
sudo ln -s /etc/nginx/sites-available/omniverseai.net /etc/nginx/sites-enabled/

# 测试配置
sudo nginx -t

# 重新加载
sudo systemctl reload nginx
```

---

## 🔍 工作原理详解

### 1. 请求流程

```
用户浏览器: GET https://health.omniverseai.net/api/users
    ↓
Cloudflare:
  - SSL 终止
  - DDoS 防护
  - CDN 缓存
    ↓ (转为 HTTP)
宿主机 Nginx:
  - 接收: GET http://health.omniverseai.net/api/users
  - Host 头: health.omniverseai.net
  - 转发到: http://127.0.0.1:30080
  - 保持 Host 头不变
    ↓
K8s Ingress Controller:
  - 检查 Host: health.omniverseai.net
  - 匹配 Ingress 规则 (health namespace)
  - 路由到: health-api.health.svc.cluster.local:80
    ↓
Service (health-api):
  - 负载均衡到 Pod
  - 轮询: Pod-1 或 Pod-2
    ↓
Pod 返回响应:
  - 返回: 200 OK + JSON 数据
    ↓
原路返回到用户浏览器
```

### 2. Host 头的重要性

**为什么必须传递 Host 头?**

Ingress Controller 完全依赖 `Host` 头来决定路由:

```
请求 1:
  Host: www.omniverseai.net
  → 匹配 website Ingress → website:80

请求 2:
  Host: health.omniverseai.net
  → 匹配 health Ingress → health-api:80

请求 3:
  Host: unknown.omniverseai.net
  → 没有匹配的 Ingress → 默认后端
```

如果宿主机 Nginx 不传递 `Host` 头:
- Ingress 会收到 `Host: 127.0.0.1:30080`
- 无法匹配任何规则
- 所有请求都会到默认后端 ❌

---

## 📊 Ingress 路由优先级

当多个规则可能匹配时,优先级如下:

1. **精确 Host + 精确路径** (最高)
2. **精确 Host + Prefix 路径**
3. **通配符 Host + 精确路径**
4. **通配符 Host + Prefix 路径**
5. **默认后端** (最低)

### 示例

```yaml
spec:
  rules:
  # 优先级 1: 精确匹配
  - host: api.omniverseai.net
    http:
      paths:
      - path: /v1/users
        pathType: Exact  # 只匹配 /v1/users

  # 优先级 2: 前缀匹配
  - host: api.omniverseai.net
    http:
      paths:
      - path: /v1
        pathType: Prefix  # 匹配 /v1/*

  # 优先级 3: 根路径
  - host: api.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix  # 匹配所有路径
```

---

## 🧪 测试工具

### 1. 使用提供的测试脚本

```bash
# 运行测试脚本
/Users/brunogao/work/k8s/orbstack-k8s-infra/scripts/test-ingress-routing.sh

# 输出会显示:
# - 每个域名的 HTTP 状态码
# - 响应内容片段
# - Ingress 配置列表
# - Ingress Controller 状态
```

### 2. 手动测试命令

```bash
# 测试单个域名
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080

# 测试并显示 HTTP 状态码
curl -H "Host: health.omniverseai.net" http://127.0.0.1:30080 -I

# 批量测试
for domain in www health stock monitor; do
  echo "Testing $domain.omniverseai.net:"
  curl -H "Host: $domain.omniverseai.net" http://127.0.0.1:30080 -I | head -1
done
```

### 3. 查看 Ingress 日志

```bash
# 实时查看 Ingress Controller 日志
kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx -f

# 过滤特定域名的请求
kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx | grep "health.omniverseai.net"
```

---

## 🔧 故障排查

### 问题 1: 404 Not Found

**可能原因**:
1. Ingress 规则未创建
2. Host 配置错误
3. Service 不存在

**排查步骤**:
```bash
# 1. 检查 Ingress 是否存在
kubectl get ingress -A

# 2. 检查 Ingress 详情
kubectl describe ingress <name> -n <namespace>

# 3. 检查 Service
kubectl get svc -n <namespace>
```

### 问题 2: 503 Service Unavailable

**可能原因**:
1. Backend Pod 未就绪
2. Service Endpoints 为空
3. Pod 健康检查失败

**排查步骤**:
```bash
# 1. 检查 Pod 状态
kubectl get pods -n <namespace>

# 2. 检查 Endpoints
kubectl get endpoints -n <namespace>

# 3. 查看 Pod 日志
kubectl logs -n <namespace> <pod-name>
```

### 问题 3: 路由到错误的服务

**可能原因**:
1. Host 头未正确传递
2. Ingress 规则冲突
3. 默认后端配置

**排查步骤**:
```bash
# 1. 检查宿主机 Nginx 配置
grep "proxy_set_header Host" /etc/nginx/sites-enabled/*

# 2. 测试 Host 头传递
curl -H "Host: test.omniverseai.net" http://127.0.0.1:30080 -v

# 3. 查看 Ingress Controller 配置
kubectl exec -n infra <ingress-pod> -- cat /etc/nginx/nginx.conf | grep server_name
```

---

## 📚 模板文件

已为你创建了以下模板:

1. **Ingress 配置模板**
   - 路径: `templates/ingress-template.yaml`
   - 用途: 快速创建新业务的 Ingress

2. **宿主机 Nginx 配置**
   - 路径: `templates/nginx-host-config.conf`
   - 用途: 宿主机 Nginx 完整配置参考

3. **测试脚本**
   - 路径: `scripts/test-ingress-routing.sh`
   - 用途: 自动化测试所有域名路由

---

## ✅ 总结

你的 Ingress 配置**完全正确**,架构设计**非常合理**:

### ✓ 已验证的功能

- ✅ 宿主机 Nginx → K8s Ingress 转发正常
- ✅ Host 头正确传递
- ✅ www.omniverseai.net 路由到 website namespace
- ✅ monitor.omniverseai.net 路由到 Grafana
- ✅ Ingress Controller 运行正常
- ✅ 支持动态添加新域名

### 🚀 下一步

1. **添加新业务时**:
   - 创建 Deployment + Service
   - 创建 Ingress (指定子域名)
   - 在 Cloudflare 添加 DNS 记录
   - 完成! 🎉

2. **宿主机 Nginx 配置**:
   - 使用 `templates/nginx-host-config.conf` 作为参考
   - 确保 `proxy_set_header Host $host;` 存在
   - 支持通配符 `*.omniverseai.net`

3. **监控和维护**:
   - 定期运行测试脚本验证路由
   - 在 Grafana 中监控 Ingress 指标
   - 查看 Ingress Controller 日志排查问题

**你的多域名 Ingress 架构已经完美配置,可以开始部署各个业务线了! 🎊**
