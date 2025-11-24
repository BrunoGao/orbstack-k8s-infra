# 部署总结 - 2025-11-23

## ✅ 完成的任务

### 1. Grafana 端口暴露 ✅

**状态**: 运行中
**访问地址**: http://localhost:3000
**凭据**: admin / admin123

```bash
# Grafana 后台进程运行中,端口转发:
kubectl port-forward -n observability svc/monitoring-grafana 3000:80
```

**用途**:
- 查看集群监控指标
- 查看业务应用性能
- 查看日志 (Loki)
- 配置告警规则

**常用 Dashboard**:
- Kubernetes Cluster Overview (ID: 7249)
- Node Exporter (ID: 1860)
- Ingress Nginx (ID: 9614)

---

### 2. OmniVerse Website 部署 ✅

**状态**: 部署成功,2/2 Pod Running
**Namespace**: website
**域名**: https://www.omniverseai.net, https://omniverseai.net

#### 部署详情

| 项目 | 值 |
|------|-----|
| **镜像** | omniverse-website:latest |
| **副本数** | 2 |
| **容器端口** | 3000 |
| **Service** | website (ClusterIP, port 80) |
| **Ingress** | nginx, 192.168.194.201:30080 |
| **CPU 请求/限制** | 100m / 500m |
| **内存 请求/限制** | 128Mi / 512Mi |

#### 资源状态

```
NAME                           READY   STATUS    RESTARTS   AGE
pod/website-6f4449fc55-pfxrc   1/1     Running   0          5m
pod/website-6f4449fc55-w5s97   1/1     Running   0          5m

NAME              TYPE        CLUSTER-IP        EXTERNAL-IP   PORT(S)   AGE
service/website   ClusterIP   192.168.194.245   <none>        80/TCP    5m

NAME                      READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/website   2/2     2            2           5m
```

#### 本地测试

```bash
# 通过 Ingress 测试
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080
# 返回: HTTP 200, HTML 页面

# 查看日志
kubectl logs -n website -l app=website --tail=20
# 显示: GET / 请求正常处理
```

#### 访问流程

```
用户 (浏览器)
    ↓
https://www.omniverseai.net (Cloudflare CDN + SSL)
    ↓
Cloudflare Proxy (SSL 终止,转为 HTTP)
    ↓
你的服务器 IP
    ↓
K8s Ingress (127.0.0.1:30080)
    ↓
website Service (192.168.194.245:80)
    ↓
website Pods (2个副本,端口 3000)
```

---

## 📋 需要确认的配置

### Cloudflare 设置

请确认以下 Cloudflare 配置:

1. **DNS 记录**
   - 类型: A 或 CNAME
   - 名称: `@` 和 `www`
   - 内容: 你的服务器 IP 地址
   - Proxy: ✅ 开启 (橙色云朵)

2. **SSL/TLS 设置**
   - 加密模式: **Full** (推荐) 或 **Flexible**
   - 路径: SSL/TLS → Overview → Encryption mode

3. **Page Rules (可选)**
   - URL: `omniverseai.net/*`
   - 设置: Forwarding URL (301 永久重定向)
   - 目标: `https://www.omniverseai.net/$1`
   - 作用: 自动重定向到 www 版本

4. **缓存设置 (可选)**
   - Browser Cache TTL: 4 hours
   - Caching Level: Standard
   - Always Online: 开启

---

## 🎯 验证步骤

### 1. 本地验证 ✅

```bash
# 测试 Ingress
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080
# 预期: 返回 HTML 页面

# 检查 Pod 状态
kubectl get pods -n website
# 预期: 2/2 Running

# 查看日志
kubectl logs -n website -l app=website
# 预期: 显示 HTTP 请求日志
```

### 2. 公网验证 (需 Cloudflare 配置完成)

```bash
# 从外部访问
curl -I https://www.omniverseai.net
# 预期: HTTP/2 200

# 浏览器访问
# 打开: https://www.omniverseai.net
# 预期: 显示网站首页
```

### 3. 监控验证

```bash
# 访问 Grafana
open http://localhost:3000
# 登录: admin / admin123

# 在 Explore 中查询 website Pod 指标:
# Prometheus: container_memory_usage_bytes{namespace="website"}
# Loki: {namespace="website"}
```

---

## 📊 监控和运维

### 查看网站状态

```bash
# 所有资源
kubectl get all -n website

# 实时日志
kubectl logs -n website -l app=website -f

# Pod 资源使用
kubectl top pods -n website

# Ingress 状态
kubectl get ingress -n website
```

### Grafana 监控

访问: http://localhost:3000

**关键指标**:
- Pod CPU 使用率
- Pod 内存使用率
- HTTP 请求数
- HTTP 响应时间
- Pod 重启次数

**查询示例** (在 Explore → Prometheus):
```promql
# Pod CPU 使用率
rate(container_cpu_usage_seconds_total{namespace="website"}[5m])

# Pod 内存使用
container_memory_usage_bytes{namespace="website"}

# HTTP 请求率
rate(nginx_ingress_controller_requests{exported_namespace="website"}[5m])
```

**日志查询** (在 Explore → Loki):
```logql
# 所有日志
{namespace="website"}

# 错误日志
{namespace="website"} |= "error"

# HTTP 请求
{namespace="website"} |~ "GET|POST"
```

---

## 🔄 更新部署

### 代码更新流程

```bash
# 1. 进入项目目录
cd /Users/brunogao/work/codes/web/omniverse-website

# 2. 拉取最新代码
git pull

# 3. 重新构建镜像
docker build -t omniverse-website:latest -f Dockerfile .

# 4. 重启 Deployment
kubectl rollout restart deployment/website -n website

# 5. 查看更新进度
kubectl rollout status deployment/website -n website

# 6. 验证
kubectl get pods -n website
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080
```

### 回滚

```bash
# 回滚到上一版本
kubectl rollout undo deployment/website -n website

# 查看历史
kubectl rollout history deployment/website -n website
```

---

## 🛠️ 故障排查

### Pod 启动失败

```bash
# 查看 Pod 详情
kubectl describe pod -n website <pod-name>

# 查看日志
kubectl logs -n website <pod-name>

# 查看事件
kubectl get events -n website --sort-by='.lastTimestamp'
```

### 无法访问网站

```bash
# 1. 检查 Pod
kubectl get pods -n website

# 2. 检查 Service
kubectl get svc -n website

# 3. 检查 Ingress
kubectl get ingress -n website
kubectl describe ingress website -n website

# 4. 测试内部访问
kubectl run -it --rm test --image=curlimages/curl --restart=Never -- \
  curl http://website.website.svc.cluster.local

# 5. 测试 Ingress
curl -H "Host: www.omniverseai.net" http://127.0.0.1:30080

# 6. 检查 ingress-nginx 日志
kubectl logs -n infra -l app.kubernetes.io/name=ingress-nginx
```

### Cloudflare 问题

```bash
# 检查 DNS 解析
dig www.omniverseai.net
nslookup www.omniverseai.net

# 检查 SSL 配置
curl -I https://www.omniverseai.net

# 绕过 Cloudflare 测试
curl -H "Host: www.omniverseai.net" http://<你的服务器IP>:30080
```

---

## 📚 相关文档

- [网站部署详细指南](./website-deployment-guide.md)
- [集群就绪报告](./cluster-readiness-report.md)
- [Helm 优化指南](./helm-deployment-optimization.md)
- [快速部署参考](./quick-deploy-guide.md)

---

## 🎉 部署成功!

两个主要任务已完成:

1. ✅ **Grafana 监控** - http://localhost:3000 (admin/admin123)
2. ✅ **OmniVerse 网站** - https://www.omniverseai.net (待 Cloudflare 配置)

### 下一步

1. **确认 Cloudflare DNS 配置**
   - 设置 A 记录或 CNAME 指向你的服务器
   - 开启 Proxy (橙色云朵)
   - SSL/TLS 设置为 "Full"

2. **浏览器访问验证**
   - 访问 https://www.omniverseai.net
   - 检查页面是否正常加载
   - 检查 HTTPS 证书是否有效

3. **配置监控告警**
   - 在 Grafana 中创建 Dashboard
   - 配置告警规则(Pod 重启、高延迟等)
   - 设置通知渠道

**你的网站现在已经在 Kubernetes 上运行,准备对外提供服务! 🚀**

---

**部署时间**: 2025-11-23 08:33 CST
**部署者**: Claude Code
**状态**: ✅ 成功
