# Kubernetes 集群自动化运维指南

## 📋 概述

本指南介绍如何设置和使用 Kubernetes 集群的自动化功能，包括：

- 🚀 OrbStack 开机自动启动
- 🏥 定时健康检查和自动修复
- 💾 定时数据备份
- 📊 监控和告警

## 🚀 快速开始

### 一键配置所有自动化功能

```bash
cd /Users/brunogao/work/k8s/orbstack-k8s-infra
./scripts/setup-automation.sh
```

这将自动配置：
- ✅ OrbStack 登录时自动启动
- ✅ 每 15 分钟健康检查
- ✅ 每天凌晨 2:00 自动备份

## 🔧 功能详解

### 1. OrbStack 自动启动

**功能：** 在 macOS 登录时自动启动 OrbStack 和 Kubernetes 集群

**配置文件：**
- `scripts/auto-start-orbstack.sh` - 启动脚本
- `scripts/com.orbstack.auto-start.plist` - LaunchAgent 配置

**工作流程：**
1. macOS 登录时触发 LaunchAgent
2. 检查 OrbStack 是否运行，未运行则启动
3. 等待 Kubernetes 集群就绪（最多 5 分钟）
4. 检查关键命名空间的 Pod 状态
5. 将日志写入 `~/.orbstack-auto-start.log`

**手动控制：**
```bash
# 加载 LaunchAgent
launchctl load ~/Library/LaunchAgents/com.orbstack.auto-start.plist

# 卸载 LaunchAgent
launchctl unload ~/Library/LaunchAgents/com.orbstack.auto-start.plist

# 查看状态
launchctl list | grep orbstack

# 查看日志
tail -f ~/.orbstack-auto-start.log
```

**禁用自动启动：**
```bash
launchctl unload ~/Library/LaunchAgents/com.orbstack.auto-start.plist
rm ~/Library/LaunchAgents/com.orbstack.auto-start.plist
```

---

### 2. 定时健康检查

**功能：** 定期检查所有关键服务状态，发现问题自动修复

**配置文件：**
- `scripts/health-check.sh` - 健康检查脚本

**检查项目：**
- ✅ Kubernetes 集群连接
- ✅ 所有命名空间的 Pod 状态
- ✅ Service 可用性
- ✅ Ingress 配置和 IP 分配
- ✅ 容器就绪状态

**自动修复：**
- 重启 CrashLooping 的 Pod
- 重启 Not Ready 的 Deployment/StatefulSet
- 记录所有操作到日志

**运行频率：** 每 15 分钟（可自定义）

**手动运行：**
```bash
# 立即执行健康检查
./scripts/health-check.sh

# 查看日志
tail -f ~/.k8s-health-check.log

# 查看最近的检查结果
tail -100 ~/.k8s-health-check.log | grep "=========="
```

**修改检查频率：**
```bash
# 编辑 crontab
crontab -e

# 修改为每 30 分钟：
*/30 * * * * /Users/brunogao/work/k8s/orbstack-k8s-infra/scripts/health-check.sh >> ~/.k8s-health-check.log 2>&1

# 修改为每小时：
0 * * * * /Users/brunogao/work/k8s/orbstack-k8s-infra/scripts/health-check.sh >> ~/.k8s-health-check.log 2>&1
```

**禁用健康检查：**
```bash
crontab -l | grep -v health-check.sh | crontab -
```

---

### 3. 定时数据备份

**功能：** 自动备份所有重要数据和配置

**配置文件：**
- `scripts/auto-backup.sh` - 备份脚本

**备份内容：**

1. **PostgreSQL 数据库**
   - 所有业务数据库（health_db, stock_db, learn_db, ai_db）
   - 系统数据库（pg_dumpall）

2. **Redis 数据**
   - RDB 快照文件

3. **Kubernetes 配置**
   - 所有 Ingress 配置
   - 所有 ConfigMap
   - 所有 Secret（包含敏感信息）
   - 所有 PVC

4. **Helm Values**
   - 所有 values 文件
   - Ingress YAML 文件

**备份位置：** `~/k8s-backups/`

**备份保留：** 最近 7 天

**运行频率：** 每天凌晨 2:00

**手动运行：**
```bash
# 立即执行备份
./scripts/auto-backup.sh

# 查看备份文件
ls -lh ~/k8s-backups/

# 查看备份日志
tail -f ~/k8s-backups/backup.log

# 查看最新备份
ls -lt ~/k8s-backups/backup_*.tar.gz | head -1
```

**恢复备份：**
```bash
# 1. 解压备份文件
cd ~/k8s-backups
tar -xzf backup_20250125_020000.tar.gz

# 2. 恢复 PostgreSQL
kubectl exec -n data postgres-postgresql-0 -it -- psql -U postgres

# 在 psql 中执行：
\i /path/to/backup/postgres/20250125_020000/health_db.sql

# 或直接从本地恢复：
kubectl exec -n data postgres-postgresql-0 -i -- \
  psql -U appuser health_db < postgres/20250125_020000/health_db.sql

# 3. 恢复 Redis
kubectl cp redis/20250125_020000/dump.rdb data/redis-master-0:/data/dump.rdb
kubectl rollout restart statefulset redis-master -n data

# 4. 恢复 Kubernetes 配置
kubectl apply -f k8s/20250125_020000/ingress-all.yaml
```

**修改备份时间：**
```bash
# 编辑 crontab
crontab -e

# 修改为每天凌晨 3:00：
0 3 * * * /Users/brunogao/work/k8s/orbstack-k8s-infra/scripts/auto-backup.sh >> ~/k8s-backups/backup.log 2>&1

# 修改为每 12 小时：
0 */12 * * * /Users/brunogao/work/k8s/orbstack-k8s-infra/scripts/auto-backup.sh >> ~/k8s-backups/backup.log 2>&1
```

**修改保留天数：**

编辑 `scripts/auto-backup.sh`，找到这一行：
```bash
find "$BACKUP_DIR" -name "backup_*.tar.gz" -mtime +7 -delete
```

修改 `+7` 为你想要的天数，例如保留 30 天：
```bash
find "$BACKUP_DIR" -name "backup_*.tar.gz" -mtime +30 -delete
```

**禁用自动备份：**
```bash
crontab -l | grep -v auto-backup.sh | crontab -
```

---

## 📊 监控和日志

### 查看所有自动化任务

```bash
# 查看 crontab 任务
crontab -l

# 查看 LaunchAgent 状态
launchctl list | grep orbstack
```

### 日志文件位置

| 功能 | 日志文件 |
|------|---------|
| OrbStack 自动启动 | `~/.orbstack-auto-start.log` |
| OrbStack 自动启动错误 | `~/.orbstack-auto-start-error.log` |
| 健康检查 | `~/.k8s-health-check.log` |
| 数据备份 | `~/k8s-backups/backup.log` |

### 实时监控日志

```bash
# 监控自动启动日志
tail -f ~/.orbstack-auto-start.log

# 监控健康检查日志
tail -f ~/.k8s-health-check.log

# 监控备份日志
tail -f ~/k8s-backups/backup.log

# 同时监控所有日志
tail -f ~/.orbstack-auto-start.log ~/.k8s-health-check.log ~/k8s-backups/backup.log
```

### 清理日志

```bash
# 清空日志文件（保留文件）
> ~/.orbstack-auto-start.log
> ~/.k8s-health-check.log
> ~/k8s-backups/backup.log

# 或删除日志文件
rm ~/.orbstack-auto-start.log ~/.k8s-health-check.log
rm ~/k8s-backups/backup.log
```

---

## 🔍 故障排查

### OrbStack 未自动启动

**检查步骤：**
```bash
# 1. 检查 LaunchAgent 是否加载
launchctl list | grep orbstack

# 2. 查看错误日志
cat ~/.orbstack-auto-start-error.log

# 3. 手动测试脚本
./scripts/auto-start-orbstack.sh

# 4. 检查脚本权限
ls -l scripts/auto-start-orbstack.sh

# 5. 重新加载 LaunchAgent
launchctl unload ~/Library/LaunchAgents/com.orbstack.auto-start.plist
launchctl load ~/Library/LaunchAgents/com.orbstack.auto-start.plist
```

### 健康检查未执行

**检查步骤：**
```bash
# 1. 检查 crontab 配置
crontab -l | grep health-check

# 2. 手动运行脚本测试
./scripts/health-check.sh

# 3. 检查脚本权限
ls -l scripts/health-check.sh

# 4. 查看系统日志
log show --predicate 'process == "cron"' --last 1h
```

### 备份失败

**检查步骤：**
```bash
# 1. 检查备份目录权限
ls -ld ~/k8s-backups

# 2. 手动运行备份测试
./scripts/auto-backup.sh

# 3. 检查磁盘空间
df -h

# 4. 查看备份日志
cat ~/k8s-backups/backup.log

# 5. 检查 PostgreSQL 连接
kubectl exec -n data postgres-postgresql-0 -- psql -U postgres -c "SELECT version();"

# 6. 检查 Redis 连接
kubectl exec -n data redis-master-0 -- redis-cli -a redis123 ping
```

---

## ⚙️ 高级配置

### 自定义健康检查

编辑 `scripts/health-check.sh`，添加自定义检查：

```bash
# 添加自定义业务 namespace 检查
if check_namespace "myapp"; then
    check_pods "myapp" "app=myapp-api" 2 || restart_pod "myapp" "app=myapp-api"
    check_service "myapp" "myapp-service"
fi
```

### 备份到远程服务器

修改 `scripts/auto-backup.sh`，在压缩后添加：

```bash
# 上传到远程服务器
scp "backup_${DATE}.tar.gz" user@remote-server:/backup/k8s/

# 或使用 rsync
rsync -avz "backup_${DATE}.tar.gz" user@remote-server:/backup/k8s/
```

### 添加告警通知

在健康检查或备份脚本中添加通知：

```bash
# 使用企业微信 webhook
send_wechat_alert() {
    local message=$1
    curl -X POST "https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=YOUR_KEY" \
        -H "Content-Type: application/json" \
        -d "{\"msgtype\":\"text\",\"text\":{\"content\":\"$message\"}}"
}

# 在检测到问题时调用
if ! check_pods "data" "app.kubernetes.io/name=postgresql" 1; then
    send_wechat_alert "⚠️ PostgreSQL Pod 异常，正在尝试修复..."
fi
```

---

## 📚 最佳实践

1. **定期检查日志**
   - 每周查看一次自动化日志
   - 确认所有任务正常执行

2. **测试备份恢复**
   - 每月测试一次备份恢复流程
   - 确保备份文件可用

3. **监控磁盘空间**
   - 备份会占用磁盘空间
   - 定期清理旧备份

4. **更新自动化脚本**
   - 随着业务变化更新健康检查逻辑
   - 添加新的服务检查

5. **安全考虑**
   - 备份文件包含敏感信息
   - 确保备份目录权限安全
   - 考虑加密备份文件

---

## 🆘 获取帮助

如果遇到问题：

1. 查看本文档的故障排查部分
2. 检查日志文件
3. 运行脚本的 verbose 模式（添加 `-x`）
4. 提交 Issue 到项目仓库

---

**作者：** Bruno Gao
**更新时间：** 2025-01-25
