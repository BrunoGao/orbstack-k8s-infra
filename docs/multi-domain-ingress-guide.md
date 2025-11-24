# 多域名 Ingress 路由配置指南

## 架构概览

你的当前架构非常合理:

```
Internet (用户)
    ↓
Cloudflare (CDN + DDoS + SSL 终止)
    ↓ HTTPS
宿主机 Nginx (反向代理,处理 SSL)
    ↓ HTTP
K8s Ingress Controller (30080) - 域名路由器
    ├─ www.omniverseai.net → website namespace (官网)
    ├─ health.omniverseai.net → health namespace (健康平台)
    ├─ stock.omniverseai.net → stock namespace (股票推荐)
    ├─ learn.omniverseai.net → learn namespace (学习助手)
    ├─ ai.omniverseai.net → ai namespace (AI 服务)
    └─ monitor.omniverseai.net → observability namespace (Grafana)
```

## 当前状态

### ✅ 已配置的 Ingress

| Namespace | 域名 | Service | 状态 |
|-----------|------|---------|------|
| website | www.omniverseai.net, omniverseai.net | website:80 | ✅ 运行中 |
| observability | monitor.omniverseai.net | monitoring-grafana:80 | ✅ 运行中 |

### 🔍 Ingress 工作原理

K8s Ingress Controller 会检查 HTTP 请求的 `Host` 头,然后根据配置的规则路由到对应的 Service:

```
请求: GET /
Host: www.omniverseai.net
    ↓
Ingress Controller 匹配 Host
    ↓
路由到: website.website.svc.cluster.local:80
    ↓
转发到 Pod: 192.168.194.82:3000 或 192.168.194.83:3000
```

## 宿主机 Nginx 配置

你的宿主机 Nginx 应该这样配置:

### 方式 1: 通配符配置 (推荐)

```nginx
# /etc/nginx/sites-available/omniverseai.net
server {
    listen 80;
    listen [::]:80;
    server_name *.omniverseai.net omniverseai.net;

    location / {
        proxy_pass http://127.0.0.1:30080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $host;

        # WebSocket support (if needed)
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";

        # Timeouts
        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }
}

# HTTPS 配置 (如果宿主机处理 SSL)
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name *.omniverseai.net omniverseai.net;

    # SSL 证书配置
    ssl_certificate /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;

    # SSL 优化配置
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    location / {
        proxy_pass http://127.0.0.1:30080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-Host $host;

        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
```

### 方式 2: Cloudflare 模式 (更推荐)

如果使用 Cloudflare,宿主机 Nginx 只需要处理 HTTP:

```nginx
# /etc/nginx/sites-available/omniverseai.net
# Cloudflare 会终止 SSL,只发 HTTP 到宿主机
server {
    listen 80;
    listen [::]:80;
    server_name *.omniverseai.net omniverseai.net;

    # 只允许 Cloudflare IP (可选,提高安全性)
    # include /etc/nginx/cloudflare-ips.conf;
    # deny all;

    location / {
        proxy_pass http://127.0.0.1:30080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-Host $host;
    }
}
```

**验证和重启**:
```bash
# 测试配置
sudo nginx -t

# 重启 Nginx
sudo systemctl reload nginx
```

## K8s Ingress 配置示例

### 当前配置: Website

```yaml
# website namespace 的 Ingress
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: website
  namespace: website
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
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

### 新增配置示例: Health Namespace

创建 `health` namespace 的 Ingress:

```yaml
# k8s/health-ingress.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: health
  labels:
    name: health
---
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
  type: ClusterIP
  selector:
    app: health-api
  ports:
  - port: 80
    targetPort: 8080
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: health
  namespace: health
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
    # CORS 配置 (如需要)
    nginx.ingress.kubernetes.io/enable-cors: "true"
    nginx.ingress.kubernetes.io/cors-allow-origin: "https://www.omniverseai.net"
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
```

## 所有业务线的 Ingress 配置模板

### 1. Stock Namespace (股票推荐)

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: stock
  namespace: stock
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
spec:
  ingressClassName: nginx
  rules:
  - host: stock.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: stock-api
            port:
              number: 80
```

### 2. Learn Namespace (学习助手)

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: learn
  namespace: learn
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
spec:
  ingressClassName: nginx
  rules:
  - host: learn.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: learn-api
            port:
              number: 80
```

### 3. AI Namespace (AI 服务)

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: ai
  namespace: ai
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "100m"  # AI 服务可能需要更大
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
    nginx.ingress.kubernetes.io/proxy-read-timeout: "300"  # AI 推理可能需要更长时间
spec:
  ingressClassName: nginx
  rules:
  - host: ai.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: ai-api
            port:
              number: 80
```

## Ingress 路由测试

### 本地测试 (通过 Host 头)

```bash
# 测试 website
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080

# 测试 health (部署后)
curl -H "Host: health.omniverseai.net" http://127.0.0.1:30080

# 测试 monitor (Grafana)
curl -H "Host: monitor.omniverseai.net" http://127.0.0.1:30080
```

### 通过宿主机 Nginx 测试

```bash
# 从宿主机测试
curl -H "Host: www.omniverseai.net" http://localhost

# 如果宿主机 Nginx 配置了 HTTPS
curl -H "Host: www.omniverseai.net" https://localhost -k
```

### 从外部测试 (Cloudflare 配置后)

```bash
# 测试各个子域名
curl -I https://www.omniverseai.net
curl -I https://health.omniverseai.net
curl -I https://stock.omniverseai.net
curl -I https://monitor.omniverseai.net
```

## Cloudflare DNS 配置

在 Cloudflare 中为所有子域名添加 DNS 记录:

| 类型 | 名称 | 内容 | Proxy | TTL |
|------|------|------|-------|-----|
| A | @ | 你的服务器 IP | ✅ 开启 | Auto |
| A | www | 你的服务器 IP | ✅ 开启 | Auto |
| A | health | 你的服务器 IP | ✅ 开启 | Auto |
| A | stock | 你的服务器 IP | ✅ 开启 | Auto |
| A | learn | 你的服务器 IP | ✅ 开启 | Auto |
| A | ai | 你的服务器 IP | ✅ 开启 | Auto |
| A | monitor | 你的服务器 IP | ✅ 开启 | Auto |

**或者使用通配符**:

| 类型 | 名称 | 内容 | Proxy | TTL |
|------|------|------|-------|-----|
| A | * | 你的服务器 IP | ✅ 开启 | Auto |
| A | @ | 你的服务器 IP | ✅ 开启 | Auto |

## 常见 Ingress 注解说明

```yaml
annotations:
  # SSL 重定向 (Cloudflare 已处理时设为 false)
  nginx.ingress.kubernetes.io/ssl-redirect: "false"

  # 最大请求体大小
  nginx.ingress.kubernetes.io/proxy-body-size: "50m"

  # 超时设置
  nginx.ingress.kubernetes.io/proxy-connect-timeout: "60"
  nginx.ingress.kubernetes.io/proxy-send-timeout: "60"
  nginx.ingress.kubernetes.io/proxy-read-timeout: "60"

  # CORS 支持
  nginx.ingress.kubernetes.io/enable-cors: "true"
  nginx.ingress.kubernetes.io/cors-allow-methods: "GET, POST, PUT, DELETE, OPTIONS"
  nginx.ingress.kubernetes.io/cors-allow-origin: "*"

  # WebSocket 支持
  nginx.ingress.kubernetes.io/websocket-services: "service-name"

  # 限流
  nginx.ingress.kubernetes.io/limit-rps: "100"

  # 重写路径
  nginx.ingress.kubernetes.io/rewrite-target: /$2

  # 自定义错误页面
  nginx.ingress.kubernetes.io/custom-http-errors: "404,503"
  nginx.ingress.kubernetes.io/default-backend: "error-page-service"
```

## 路由优先级和冲突处理

### 规则优先级

1. **精确主机名** > 通配符主机名
2. **最长路径匹配** > 较短路径
3. **Prefix 类型** vs **Exact 类型**

### 示例:

```yaml
# 优先级从高到低
spec:
  rules:
  # 1. 精确匹配 + 精确路径 (最高优先级)
  - host: api.omniverseai.net
    http:
      paths:
      - path: /v1/users
        pathType: Exact

  # 2. 精确匹配 + 前缀路径
  - host: api.omniverseai.net
    http:
      paths:
      - path: /v1
        pathType: Prefix

  # 3. 精确匹配 + 根路径
  - host: api.omniverseai.net
    http:
      paths:
      - path: /
        pathType: Prefix
```

## 多路径路由示例

如果一个域名需要路由到多个服务:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: api-gateway
  namespace: default
spec:
  ingressClassName: nginx
  rules:
  - host: api.omniverseai.net
    http:
      paths:
      # /api/health -> health-api service
      - path: /api/health
        pathType: Prefix
        backend:
          service:
            name: health-api
            port:
              number: 80

      # /api/stock -> stock-api service
      - path: /api/stock
        pathType: Prefix
        backend:
          service:
            name: stock-api
            port:
              number: 80

      # /api/ai -> ai-api service
      - path: /api/ai
        pathType: Prefix
        backend:
          service:
            name: ai-api
            port:
              number: 80

      # / -> 默认服务
      - path: /
        pathType: Prefix
        backend:
          service:
            name: default-backend
            port:
              number: 80
```

## 监控和调试

### 查看 Ingress 状态

```bash
# 查看所有 Ingress
kubectl get ingress -A

# 查看详细信息
kubectl describe ingress website -n website

# 查看 Ingress Controller 日志
kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx -f

# 查看路由规则
kubectl get ingress -A -o yaml
```

### 测试路由

```bash
# 测试脚本
for domain in www.omniverseai.net health.omniverseai.net stock.omniverseai.net; do
  echo "Testing $domain:"
  curl -H "Host: $domain" http://127.0.0.1:30080 -I | head -1
  echo "---"
done
```

### 常见问题排查

#### 1. 404 Not Found

```bash
# 检查 Ingress 是否正确配置
kubectl get ingress -A

# 检查 Service 是否存在
kubectl get svc -n website

# 检查 Backend Pods
kubectl get pods -n website
```

#### 2. 502 Bad Gateway

```bash
# 检查 Pod 是否就绪
kubectl get pods -n website

# 检查 Service Endpoints
kubectl get endpoints -n website

# 查看 Pod 日志
kubectl logs -n website <pod-name>
```

#### 3. 路由到错误的服务

```bash
# 检查 Ingress 规则
kubectl describe ingress -n website

# 查看 Ingress Controller 配置
kubectl exec -it -n infra <ingress-controller-pod> -- cat /etc/nginx/nginx.conf | grep server_name
```

## 完整部署检查清单

- [ ] 宿主机 Nginx 配置通配符转发到 30080
- [ ] K8s Ingress Controller 运行正常
- [ ] 每个 namespace 的 Ingress 资源已创建
- [ ] Ingress 规则配置正确 (host + path)
- [ ] Service 存在且有 Endpoints
- [ ] Pods 运行正常
- [ ] Cloudflare DNS 记录已添加
- [ ] 本地测试通过 (curl -H "Host: ...")
- [ ] 外部访问测试通过

## 总结

你的当前架构非常好:

✅ **宿主机 Nginx** - 处理 SSL 和统一入口
✅ **K8s Ingress** - 根据域名智能路由
✅ **多 Namespace** - 业务隔离

**关键配置**:
1. 宿主机 Nginx: 通配符 `*.omniverseai.net` → `127.0.0.1:30080`
2. K8s Ingress: 每个 namespace 配置自己的 Ingress,指定 host
3. Cloudflare: 所有子域名都指向你的服务器 IP

这样你可以轻松添加新的业务线,只需:
1. 创建新 namespace
2. 部署应用和 Service
3. 创建 Ingress 指定子域名
4. Cloudflare 添加 DNS 记录

**一切都已就绪,可以开始部署其他业务线了! 🚀**
