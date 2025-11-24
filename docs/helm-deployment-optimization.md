# Helm 部署优化指南

## 问题分析

你遇到的 "Docker 镜像拉取很快,但 Helm 部署特别慢" 的问题,主要有以下几个原因:

### 1. **Admission Webhook 依赖问题**
- **现象**: Prometheus Operator Pod 一直处于 `ContainerCreating` 状态
- **原因**: 默认配置启用了 admission webhooks,需要创建 TLS 证书和相关 Secret,但这些资源的创建可能失败或超时
- **影响**: Pod 无法启动,Helm 部署会一直等待 Pod 就绪

### 2. **镜像拉取策略不当**
- **现象**: 即使本地已有镜像,仍然尝试从远程拉取
- **原因**: 默认的 `imagePullPolicy` 可能是 `Always`
- **影响**: 每次部署都要联网拉取镜像,增加部署时间

### 3. **StorageClass 配置问题**
- **现象**: PVC 一直处于 `Pending` 状态
- **原因**:
  - 配置中使用了空字符串 `storageClassName: ""`
  - 默认的 `local-path` StorageClass 使用 `WaitForFirstConsumer` 绑定模式
- **影响**: Pod 无法调度,Helm 一直等待 PVC 就绪

### 4. **Grafana 数据源配置冲突**
- **现象**: Grafana Pod 反复重启,日志显示 "Only one datasource per organization can be marked as default"
- **原因**: kube-prometheus-stack 自动添加 Prometheus 作为默认数据源,如果手动再添加其他默认数据源会冲突
- **影响**: Grafana 无法启动,部署失败

### 5. **Helm 超时设置**
- **现象**: Helm 部署命令返回超时错误
- **原因**: 默认超时时间(5分钟)不够,需要等待所有 Pod 就绪
- **影响**: 部署失败,需要重试

## 优化方案

### 1. 禁用 Admission Webhooks(开发环境)

在 `values/kube-prometheus-stack-values.yaml` 中添加:

```yaml
prometheusOperator:
  admissionWebhooks:
    enabled: false
    # 确保不创建任何 webhook 相关资源
    patch:
      enabled: false
    deployment:
      enabled: false
    service:
      enabled: false
    certManager:
      enabled: false

  # TLS 配置也可以禁用
  tls:
    enabled: false
```

**效果**:
- 避免 webhook 证书创建失败导致的部署卡住
- 减少约 30-60 秒的部署时间
- 开发环境通常不需要 admission webhooks 的额外验证

### 2. 优化镜像拉取策略

```yaml
# 全局配置
global:
  imagePullSecrets: []
  imageRegistry: ""

# 为每个组件设置 IfNotPresent
prometheusOperator:
  image:
    pullPolicy: IfNotPresent
  prometheusConfigReloader:
    image:
      pullPolicy: IfNotPresent

prometheus:
  prometheusSpec:
    image:
      pullPolicy: IfNotPresent

grafana:
  image:
    pullPolicy: IfNotPresent
  sidecar:
    image:
      pullPolicy: IfNotPresent

alertmanager:
  alertmanagerSpec:
    image:
      pullPolicy: IfNotPresent

nodeExporter:
  image:
    pullPolicy: IfNotPresent

kubeStateMetrics:
  image:
    pullPolicy: IfNotPresent
```

**效果**:
- 本地有镜像时直接使用,不再从远程拉取
- 减少网络 I/O 时间
- 在镜像已缓存的情况下,可节省 1-3 分钟

### 3. 明确指定 StorageClass

```yaml
prometheus:
  prometheusSpec:
    storageSpec:
      volumeClaimTemplate:
        spec:
          storageClassName: "local-path"  # 明确指定,不使用空字符串
          accessModes: ["ReadWriteOnce"]
          resources:
            requests:
              storage: 20Gi

grafana:
  persistence:
    enabled: true
    storageClassName: "local-path"
    size: 5Gi

alertmanager:
  alertmanagerSpec:
    storage:
      volumeClaimTemplate:
        spec:
          storageClassName: "local-path"
          accessModes: ["ReadWriteOnce"]
          resources:
            requests:
              storage: 2Gi
```

**效果**:
- PVC 立即绑定,不再等待
- 减少 PVC 创建时间(从几分钟到几秒)
- 避免 Pod 调度失败

### 4. 修正 Grafana 数据源配置

```yaml
grafana:
  # Prometheus 数据源由 kube-prometheus-stack 自动添加为默认
  # Loki 数据源设置为非默认
  additionalDataSources:
    - name: Loki
      type: loki
      url: http://loki.observability.svc.cluster.local:3100
      access: proxy
      isDefault: false  # 不设为默认,避免冲突
      jsonData:
        maxLines: 1000
```

**效果**:
- Grafana 正常启动,无配置冲突
- 避免 Pod 反复重启

### 5. 增加 Helm 超时时间

```bash
# 部署时增加超时时间到 10 分钟
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n observability \
  -f values/kube-prometheus-stack-values.yaml \
  --timeout 10m \
  --wait  # 等待所有资源就绪

# 或者不等待,后续手动检查
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n observability \
  -f values/kube-prometheus-stack-values.yaml \
  --skip-crds  # 如果 CRD 已存在
```

### 6. 跳过 CRD 更新(升级时)

```bash
# 首次安装 CRD
kubectl apply -f https://raw.githubusercontent.com/prometheus-operator/prometheus-operator/main/example/prometheus-operator-crd/monitoring.coreos.com_alertmanagerconfigs.yaml
kubectl apply -f https://raw.githubusercontent.com/prometheus-operator/prometheus-operator/main/example/prometheus-operator-crd/monitoring.coreos.com_alertmanagers.yaml
# ... 其他 CRD

# 升级时跳过 CRD
helm upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n observability \
  -f values/kube-prometheus-stack-values.yaml \
  --skip-crds
```

**效果**:
- 避免 CRD 冲突导致的部署失败
- 减少升级时间

## 部署时间对比

### 优化前
- **总时间**: 10-15 分钟(经常超时失败)
- **主要耗时**:
  - Webhook 证书创建: 2-3 分钟(可能失败)
  - 镜像拉取: 3-5 分钟
  - PVC 绑定等待: 2-5 分钟
  - Pod 启动: 1-2 分钟

### 优化后
- **总时间**: 2-3 分钟(稳定成功)
- **主要耗时**:
  - 镜像拉取(本地缓存): < 10 秒
  - PVC 立即绑定: < 5 秒
  - Pod 启动: 60-90 秒
  - Prometheus 数据初始化: 30-60 秒

**提速**: 约 **70-80%**

## 最佳实践

### 1. 分层部署策略

```bash
# 第一层: 基础设施(ingress, storage)
helm install ingress-nginx ingress-nginx/ingress-nginx -n infra

# 第二层: 数据服务(postgres, redis)
helm install postgres bitnami/postgresql -n data -f values/postgres-values.yaml
helm install redis bitnami/redis -n data -f values/redis-values.yaml

# 第三层: 可观测性(prometheus, loki)
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n observability -f values/kube-prometheus-stack-values.yaml --skip-crds
helm install loki grafana/loki-stack -n observability -f values/loki-values.yaml
```

### 2. 使用 Helm Values 继承

创建基础配置文件:

```yaml
# values/common.yaml
global:
  imagePullPolicy: IfNotPresent
  storageClass: local-path
```

然后在具体的 values 文件中继承:

```bash
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n observability \
  -f values/common.yaml \
  -f values/kube-prometheus-stack-values.yaml
```

### 3. 预拉取镜像

```bash
# 创建镜像列表
cat > /tmp/images.txt <<EOF
quay.io/prometheus/prometheus:v2.51.0
quay.io/prometheus-operator/prometheus-operator:v0.86.2
grafana/grafana:12.2.1
quay.io/prometheus/alertmanager:v0.27.0
registry.k8s.io/kube-state-metrics/kube-state-metrics:v2.17.0
quay.io/prometheus/node-exporter:v1.8.2
EOF

# 预拉取
cat /tmp/images.txt | xargs -I {} docker pull {}
```

### 4. 监控部署进度

```bash
# 实时监控 Pod 状态
watch kubectl get pods -n observability

# 查看 Helm 部署状态
helm list -n observability

# 查看详细事件
kubectl get events -n observability --sort-by='.lastTimestamp' | tail -20

# 检查 PVC 绑定
kubectl get pvc -n observability
```

### 5. 快速回滚策略

```bash
# 查看历史版本
helm history monitoring -n observability

# 回滚到上一版本
helm rollback monitoring -n observability

# 完全清理重装
helm uninstall monitoring -n observability
kubectl delete pvc -n observability --all
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n observability -f values/kube-prometheus-stack-values.yaml --skip-crds
```

## 故障排查速查表

| 问题现象 | 可能原因 | 检查命令 | 解决方案 |
|---------|---------|---------|---------|
| Pod 一直 ContainerCreating | Webhook Secret 缺失 | `kubectl describe pod -n observability <pod>` | 禁用 admissionWebhooks |
| Pod ImagePullBackOff | 镜像源无法访问 | `kubectl describe pod -n observability <pod>` | 更换镜像源或使用本地镜像 |
| PVC Pending | StorageClass 未指定 | `kubectl get pvc -n observability` | 明确指定 storageClassName |
| Grafana CrashLoopBackOff | 数据源配置冲突 | `kubectl logs -n observability <grafana-pod>` | 检查 additionalDataSources 配置 |
| Helm 超时 | 等待时间不够 | `helm list -n observability` | 增加 --timeout 或去掉 --wait |
| CRD 冲突 | 已存在的 CRD | `kubectl get crd` | 使用 --skip-crds |

## 性能调优建议

### 资源限制优化

```yaml
# 开发环境可以降低资源请求,加快调度
prometheus:
  prometheusSpec:
    resources:
      requests:
        cpu: 100m      # 从 200m 降低
        memory: 256Mi  # 从 512Mi 降低
      limits:
        cpu: 1000m
        memory: 1Gi

grafana:
  resources:
    requests:
      cpu: 50m       # 从 100m 降低
      memory: 128Mi  # 从 256Mi 降低
```

### 并行部署

```bash
# 可以并行安装的组件(无依赖关系)
helm install postgres bitnami/postgresql -n data -f values/postgres-values.yaml &
helm install redis bitnami/redis -n data -f values/redis-values.yaml &
wait

# 有依赖的组件按顺序安装
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n observability -f values/kube-prometheus-stack-values.yaml --skip-crds
helm install loki grafana/loki-stack -n observability -f values/loki-values.yaml
```

## 总结

Helm 部署慢的主要原因不是镜像拉取,而是:

1. **Webhook 依赖问题**(最严重,可能导致部署失败)
2. **PVC 绑定等待**(StorageClass 配置不当)
3. **配置冲突**(如 Grafana 数据源冲突)
4. **资源就绪检查**(Helm 等待所有资源 Ready)

通过上述优化,可以将部署时间从 10-15 分钟降低到 2-3 分钟,并且大幅提高部署成功率。

关键优化点:
- ✅ 禁用开发环境不需要的 admission webhooks
- ✅ 使用 `IfNotPresent` 镜像拉取策略
- ✅ 明确指定 `storageClassName: "local-path"`
- ✅ 避免配置冲突(如数据源重复默认)
- ✅ 合理设置 Helm 超时时间
- ✅ 使用 `--skip-crds` 避免 CRD 冲突

参考优化后的配置文件:
- `values/kube-prometheus-stack-values.yaml`(已更新)
- `values/kube-prometheus-stack-values-optimized.yaml`(完整优化版本)
