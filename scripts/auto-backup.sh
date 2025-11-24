#!/bin/bash
# Kubernetes 数据自动备份脚本
# 备份 PostgreSQL、Redis 数据和关键配置

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="${BACKUP_DIR:-$HOME/k8s-backups}"
DATE=$(date +%Y%m%d_%H%M%S)
LOG_FILE="$BACKUP_DIR/backup.log"

# 创建备份目录
mkdir -p "$BACKUP_DIR"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

log "=========================================="
log "开始数据备份: $DATE"
log "=========================================="

# 1. 备份 PostgreSQL 数据库
log "→ 备份 PostgreSQL 数据库..."

POSTGRES_BACKUP_DIR="$BACKUP_DIR/postgres/$DATE"
mkdir -p "$POSTGRES_BACKUP_DIR"

# 获取所有数据库列表
DATABASES=("health_db" "stock_db" "learn_db" "ai_db")

for db in "${DATABASES[@]}"; do
    log "  - 备份数据库: $db"
    kubectl exec -n data postgres-postgresql-0 -- \
        pg_dump -U appuser "$db" > "$POSTGRES_BACKUP_DIR/${db}.sql" 2>/dev/null || \
        log "    警告: 数据库 $db 可能不存在或备份失败"
done

# 备份所有数据库（包括系统表）
log "  - 备份所有数据库（pg_dumpall）"
kubectl exec -n data postgres-postgresql-0 -- \
    pg_dumpall -U postgres > "$POSTGRES_BACKUP_DIR/all_databases.sql" 2>/dev/null || \
    log "    警告: pg_dumpall 失败"

log "  ✓ PostgreSQL 备份完成: $POSTGRES_BACKUP_DIR"

# 2. 备份 Redis 数据
log "→ 备份 Redis 数据..."

REDIS_BACKUP_DIR="$BACKUP_DIR/redis/$DATE"
mkdir -p "$REDIS_BACKUP_DIR"

# 触发 Redis BGSAVE
kubectl exec -n data redis-master-0 -- redis-cli -a redis123 BGSAVE 2>/dev/null || true

# 等待备份完成
sleep 5

# 复制 RDB 文件
kubectl cp data/redis-master-0:/data/dump.rdb "$REDIS_BACKUP_DIR/dump.rdb" 2>/dev/null || \
    log "  警告: Redis 备份文件复制失败"

log "  ✓ Redis 备份完成: $REDIS_BACKUP_DIR"

# 3. 备份 Kubernetes 配置
log "→ 备份 Kubernetes 配置..."

K8S_BACKUP_DIR="$BACKUP_DIR/k8s/$DATE"
mkdir -p "$K8S_BACKUP_DIR"

# 备份所有 Ingress
kubectl get ingress -A -o yaml > "$K8S_BACKUP_DIR/ingress-all.yaml"

# 备份所有 ConfigMap（排除系统 ConfigMap）
kubectl get configmap -A -o yaml > "$K8S_BACKUP_DIR/configmap-all.yaml"

# 备份所有 Secret（警告：包含敏感信息）
kubectl get secret -A -o yaml > "$K8S_BACKUP_DIR/secret-all.yaml"

# 备份 PVC
kubectl get pvc -A -o yaml > "$K8S_BACKUP_DIR/pvc-all.yaml"

log "  ✓ Kubernetes 配置备份完成: $K8S_BACKUP_DIR"

# 4. 备份 Helm Values
log "→ 备份 Helm Values 配置..."

VALUES_BACKUP_DIR="$BACKUP_DIR/values/$DATE"
mkdir -p "$VALUES_BACKUP_DIR"

cp -r "$PROJECT_DIR/values" "$VALUES_BACKUP_DIR/"
cp -r "$PROJECT_DIR"/*.yaml "$VALUES_BACKUP_DIR/" 2>/dev/null || true

log "  ✓ Helm Values 备份完成: $VALUES_BACKUP_DIR"

# 5. 压缩备份
log "→ 压缩备份文件..."

cd "$BACKUP_DIR"
tar -czf "backup_${DATE}.tar.gz" \
    "postgres/$DATE" \
    "redis/$DATE" \
    "k8s/$DATE" \
    "values/$DATE" 2>/dev/null

BACKUP_SIZE=$(du -h "backup_${DATE}.tar.gz" | cut -f1)
log "  ✓ 备份压缩完成: backup_${DATE}.tar.gz (大小: $BACKUP_SIZE)"

# 6. 清理旧备份（保留最近 7 天）
log "→ 清理旧备份文件..."

find "$BACKUP_DIR" -name "backup_*.tar.gz" -mtime +7 -delete 2>/dev/null || true
find "$BACKUP_DIR/postgres" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} \; 2>/dev/null || true
find "$BACKUP_DIR/redis" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} \; 2>/dev/null || true
find "$BACKUP_DIR/k8s" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} \; 2>/dev/null || true
find "$BACKUP_DIR/values" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} \; 2>/dev/null || true

REMAINING=$(find "$BACKUP_DIR" -name "backup_*.tar.gz" | wc -l)
log "  ✓ 清理完成，当前保留 $REMAINING 个备份文件"

log "=========================================="
log "备份完成: $DATE"
log "备份位置: $BACKUP_DIR/backup_${DATE}.tar.gz"
log "=========================================="
