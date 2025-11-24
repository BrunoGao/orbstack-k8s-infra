# OmniVerse Website 部署指南

**部署日期**: 2025-11-23
**状态**: ✅ 部署成功

---

## 部署摘要

OmniVerse 网站已成功部署到 Kubernetes 集群的 `website` namespace,并通过 Ingress 暴露服务。

### 访问信息

| 项目 | 信息 |
|------|------|
| **域名** | https://www.omniverseai.net, https://omniverseai.net |
| **Namespace** | website |
| **副本数** | 2 |
| **容器端口** | 3000 |
| **Service 端口** | 80 |
| **Ingress 端口** | 30080 (HTTP), 30443 (HTTPS) |

### Cloudflare 配置

- DNS: `*.omniverseai.net` -> 你的服务器 IP
- SSL/TLS: Full (Cloudflare 处理 HTTPS)
- Proxy: 开启 (橙色云朵)

**流量路径**:
```
用户浏览器 (HTTPS)
    ↓
Cloudflare (SSL 终止)
    ↓
你的服务器 (HTTP)
    ↓
K8s Ingress (30080)
    ↓
website Service (80)
    ↓
website Pods (3000)
```

---

## 部署步骤回顾

### 1. 创建 Namespace
```bash
kubectl create namespace website
```

### 2. 构建 Docker 镜像
```bash
cd /Users/brunogao/work/codes/web/omniverse-website
docker build -t omniverse-website:latest -f Dockerfile .
```

**镜像信息**:
- 基础镜像: node:18-alpine
- 构建方式: 多阶段构建 (builder + production)
- 服务器: serve (静态文件服务)
- 镜像大小: ~优化后

### 3. 部署到 K8s
```bash
kubectl apply -f k8s/website-deployment.yaml
```

**部署的资源**:
- ✅ Namespace: website
- ✅ Deployment: website (2 replicas)
- ✅ Service: website (ClusterIP, port 80)
- ✅ Ingress: website (nginx, www.omniverseai.net)

### 4. 验证部署
```bash
# 检查 Pod 状态
kubectl get pods -n website

# 检查服务
kubectl get svc -n website

# 检查 Ingress
kubectl get ingress -n website

# 测试访问
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080
```

---

## 部署配置详解

### Deployment 配置

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: website
  namespace: website
spec:
  replicas: 2  # 2个副本,高可用
  strategy:
    type: RollingUpdate  # 滚动更新,零停机
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  template:
    spec:
      containers:
      - name: website
        image: omniverse-website:latest
        imagePullPolicy: IfNotPresent  # 使用本地镜像
        ports:
        - containerPort: 3000
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 500m
            memory: 512Mi
        # 健康检查
        livenessProbe:
          httpGet:
            path: /
            port: 3000
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /
            port: 3000
          initialDelaySeconds: 10
          periodSeconds: 5
```

**关键配置说明**:
- `replicas: 2` - 运行2个实例,提供冗余和负载均衡
- `RollingUpdate` - 更新时逐个替换 Pod,保证服务不中断
- `IfNotPresent` - 优先使用本地镜像,加快部署速度
- `livenessProbe` - 检测 Pod 是否存活,失败则重启
- `readinessProbe` - 检测 Pod 是否就绪,未就绪则不转发流量

### Service 配置

```yaml
apiVersion: v1
kind: Service
metadata:
  name: website
  namespace: website
spec:
  type: ClusterIP  # 集群内部访问
  selector:
    app: website
  ports:
  - port: 80
    targetPort: 3000  # 转发到容器的 3000 端口
```

### Ingress 配置

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: website
  namespace: website
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/ssl-redirect: "false"  # Cloudflare 已处理 SSL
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
  - host: omniverseai.net  # 同时支持不带 www 的域名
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

**Ingress 注解说明**:
- `proxy-body-size: "50m"` - 允许上传最大 50MB 的文件
- `ssl-redirect: "false"` - 不在 Ingress 层做 HTTPS 重定向(Cloudflare 已处理)

---

## 监控和日志

### 查看 Pod 状态
```bash
kubectl get pods -n website

# 预期输出:
# NAME                       READY   STATUS    RESTARTS   AGE
# website-6f4449fc55-pfxrc   1/1     Running   0          5m
# website-6f4449fc55-w5s97   1/1     Running   0          5m
```

### 查看日志
```bash
# 查看所有 Pod 日志
kubectl logs -n website -l app=website --tail=50

# 查看特定 Pod 日志
kubectl logs -n website website-6f4449fc55-pfxrc

# 实时查看日志
kubectl logs -n website -l app=website -f
```

### Grafana 监控

Grafana 已暴露在 `http://localhost:3000`:
- 用户名: admin
- 密码: admin123

**监控指标**:
- Pod CPU/内存使用率
- HTTP 请求数和响应时间
- Pod 重启次数
- 网络流量

**查看网站指标**:
1. 访问 http://localhost:3000
2. 导航到 Explore
3. 选择 Prometheus 数据源
4. 查询示例:
   ```promql
   # Pod CPU 使用率
   rate(container_cpu_usage_seconds_total{namespace="website"}[5m])

   # Pod 内存使用
   container_memory_usage_bytes{namespace="website"}

   # HTTP 请求率
   rate(nginx_ingress_controller_requests{exported_namespace="website"}[5m])
   ```

### Loki 日志查询

在 Grafana Explore 中选择 Loki 数据源:

```logql
# 查看所有 website 日志
{namespace="website"}

# 查看特定 Pod 日志
{namespace="website", pod="website-6f4449fc55-pfxrc"}

# 查看错误日志
{namespace="website"} |= "error"

# 查看 HTTP 请求
{namespace="website"} |= "GET"
```

---

## 更新部署

### 方式 1: 重新构建镜像并部署

```bash
# 1. 进入项目目录
cd /Users/brunogao/work/codes/web/omniverse-website

# 2. 拉取最新代码
git pull

# 3. 重新构建镜像
docker build -t omniverse-website:latest -f Dockerfile .

# 4. 重启 Deployment (会使用新镜像)
kubectl rollout restart deployment/website -n website

# 5. 查看更新进度
kubectl rollout status deployment/website -n website
```

### 方式 2: 修改配置并更新

```bash
# 编辑部署配置
vim k8s/website-deployment.yaml

# 应用更新
kubectl apply -f k8s/website-deployment.yaml

# 查看更新进度
kubectl rollout status deployment/website -n website
```

### 回滚部署

```bash
# 查看历史版本
kubectl rollout history deployment/website -n website

# 回滚到上一版本
kubectl rollout undo deployment/website -n website

# 回滚到特定版本
kubectl rollout undo deployment/website -n website --to-revision=2
```

---

## 故障排查

### Pod 无法启动

```bash
# 查看 Pod 详情
kubectl describe pod -n website <pod-name>

# 查看事件
kubectl get events -n website --sort-by='.lastTimestamp'

# 常见问题:
# 1. 镜像拉取失败 -> 确认镜像存在: docker images | grep omniverse-website
# 2. 健康检查失败 -> 检查容器日志: kubectl logs -n website <pod-name>
# 3. 资源不足 -> 检查节点资源: kubectl top nodes
```

### 无法访问网站

```bash
# 1. 检查 Pod 是否运行
kubectl get pods -n website

# 2. 检查 Service
kubectl get svc -n website
kubectl describe svc website -n website

# 3. 检查 Ingress
kubectl get ingress -n website
kubectl describe ingress website -n website

# 4. 测试 Service 内部访问
kubectl run -it --rm debug --image=curlimages/curl --restart=Never -- \
  curl http://website.website.svc.cluster.local

# 5. 测试 Ingress
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080

# 6. 检查 ingress-nginx 日志
kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx
```

### 性能问题

```bash
# 查看资源使用
kubectl top pods -n website

# 如果 CPU/内存不足,调整资源限制
kubectl edit deployment website -n website

# 或者增加副本数
kubectl scale deployment website -n website --replicas=3
```

---

## 扩缩容

### 手动扩缩容

```bash
# 扩容到 3 个副本
kubectl scale deployment website -n website --replicas=3

# 缩容到 1 个副本
kubectl scale deployment website -n website --replicas=1
```

### 自动扩缩容 (HPA)

创建 HPA 配置:

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: website-hpa
  namespace: website
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: website
  minReplicas: 2
  maxReplicas: 10
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 70
  - type: Resource
    resource:
      name: memory
      target:
        type: Utilization
        averageUtilization: 80
```

应用 HPA:
```bash
kubectl apply -f website-hpa.yaml

# 查看 HPA 状态
kubectl get hpa -n website
```

---

## 安全建议

### 1. 使用专用 Service Account

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: website-sa
  namespace: website
---
# 在 Deployment 中引用
spec:
  template:
    spec:
      serviceAccountName: website-sa
```

### 2. 配置 Resource Quota

```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: website-quota
  namespace: website
spec:
  hard:
    requests.cpu: "2"
    requests.memory: 2Gi
    limits.cpu: "4"
    limits.memory: 4Gi
    pods: "10"
```

### 3. 配置 Network Policy

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: website-netpol
  namespace: website
spec:
  podSelector:
    matchLabels:
      app: website
  policyTypes:
  - Ingress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          name: infra  # 只允许来自 infra namespace 的流量
    ports:
    - protocol: TCP
      port: 3000
```

---

## 备份和恢复

### 备份部署配置

```bash
# 导出当前配置
kubectl get deployment website -n website -o yaml > website-deployment-backup.yaml
kubectl get service website -n website -o yaml > website-service-backup.yaml
kubectl get ingress website -n website -o yaml > website-ingress-backup.yaml
```

### 恢复部署

```bash
kubectl apply -f website-deployment-backup.yaml
kubectl apply -f website-service-backup.yaml
kubectl apply -f website-ingress-backup.yaml
```

---

## CI/CD 集成

### 使用 Gitea Actions (推荐)

创建 `.gitea/workflows/deploy.yml`:

```yaml
name: Deploy to K8s
on:
  push:
    branches:
      - main

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v3

      - name: Build Docker image
        run: |
          docker build -t omniverse-website:${{ github.sha }} .
          docker tag omniverse-website:${{ github.sha }} omniverse-website:latest

      - name: Deploy to K8s
        run: |
          kubectl rollout restart deployment/website -n website
          kubectl rollout status deployment/website -n website
```

---

## 性能优化建议

### 1. 启用 CDN 缓存

在 Cloudflare 设置页面规则:
- 缓存级别: Standard
- 浏览器缓存 TTL: 4 hours
- 边缘缓存 TTL: 1 day

### 2. 压缩静态资源

在 Ingress 中启用 gzip:
```yaml
annotations:
  nginx.ingress.kubernetes.io/enable-gzip: "true"
  nginx.ingress.kubernetes.io/gzip-types: "text/plain text/css application/json application/javascript text/xml application/xml text/javascript"
```

### 3. 配置缓存头

修改 Dockerfile,在 serve 命令中添加缓存配置:
```dockerfile
CMD ["serve", "-s", "dist", "-l", "3000", "--single", "--no-clipboard"]
```

---

## 快速命令参考

```bash
# 查看所有资源
kubectl get all -n website

# 查看 Pod 日志
kubectl logs -n website -l app=website --tail=100

# 进入 Pod 调试
kubectl exec -it -n website <pod-name> -- sh

# 重启部署
kubectl rollout restart deployment/website -n website

# 查看部署状态
kubectl get pods -n website -w

# 删除部署
kubectl delete -f k8s/website-deployment.yaml

# 端口转发(直接访问 Pod)
kubectl port-forward -n website svc/website 8080:80
# 访问: http://localhost:8080
```

---

## 总结

✅ **部署完成!** OmniVerse 网站已成功部署到 Kubernetes:

- **2个 Pod 副本** 运行正常
- **Ingress 配置** 正确,支持 www.omniverseai.net 和 omniverseai.net
- **健康检查** 通过
- **本地测试** 通过 (HTTP 200)
- **监控** 已集成 Grafana + Prometheus + Loki

### 下一步

1. ✅ 确认 Cloudflare DNS 指向正确
2. ✅ 在 Cloudflare 设置 SSL/TLS 为 "Full"
3. ✅ 访问 https://www.omniverseai.net 验证
4. 📊 在 Grafana 中配置网站监控 Dashboard
5. 🔔 配置告警规则(如 Pod 重启、高延迟等)

**现在你的网站已经在 K8s 上运行,并通过 Cloudflare CDN 加速,可以正式对外提供服务了! 🚀**
