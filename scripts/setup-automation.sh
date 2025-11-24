#!/bin/bash
# 一键配置 Kubernetes 集群自动化功能
# 包括：OrbStack 自动启动、健康检查、自动备份

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_separator() {
    echo -e "${BLUE}==========================================${NC}"
}

print_separator
echo -e "${BLUE}Kubernetes 集群自动化配置${NC}"
print_separator

# 1. 配置 OrbStack 开机自动启动
log_info "1. 配置 OrbStack 开机自动启动..."

PLIST_FILE="$SCRIPT_DIR/com.orbstack.auto-start.plist"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"

mkdir -p "$LAUNCH_AGENTS_DIR"

# 复制 plist 文件
cp "$PLIST_FILE" "$LAUNCH_AGENTS_DIR/"
log_success "  已复制 LaunchAgent 配置"

# 加载 LaunchAgent
launchctl unload "$LAUNCH_AGENTS_DIR/com.orbstack.auto-start.plist" 2>/dev/null || true
launchctl load "$LAUNCH_AGENTS_DIR/com.orbstack.auto-start.plist"
log_success "  已加载 LaunchAgent"

log_success "✓ OrbStack 将在下次登录时自动启动"

# 2. 配置定时健康检查（使用 crontab）
log_info "2. 配置定时健康检查..."

# 创建临时 crontab 文件
TEMP_CRON=$(mktemp)

# 获取当前 crontab（如果存在）
crontab -l > "$TEMP_CRON" 2>/dev/null || true

# 删除旧的健康检查任务
sed -i '' '/health-check.sh/d' "$TEMP_CRON" 2>/dev/null || true

# 添加新的健康检查任务（每 15 分钟执行一次）
echo "*/15 * * * * $SCRIPT_DIR/health-check.sh >> $HOME/.k8s-health-check.log 2>&1" >> "$TEMP_CRON"

# 安装新的 crontab
crontab "$TEMP_CRON"
rm "$TEMP_CRON"

log_success "✓ 已配置定时健康检查（每 15 分钟）"

# 3. 配置定时备份（使用 crontab）
log_info "3. 配置定时备份..."

# 创建临时 crontab 文件
TEMP_CRON=$(mktemp)

# 获取当前 crontab
crontab -l > "$TEMP_CRON" 2>/dev/null || true

# 删除旧的备份任务
sed -i '' '/auto-backup.sh/d' "$TEMP_CRON" 2>/dev/null || true

# 添加新的备份任务（每天凌晨 2 点执行）
echo "0 2 * * * $SCRIPT_DIR/auto-backup.sh >> $HOME/k8s-backups/backup.log 2>&1" >> "$TEMP_CRON"

# 安装新的 crontab
crontab "$TEMP_CRON"
rm "$TEMP_CRON"

log_success "✓ 已配置定时备份（每天凌晨 2:00）"

# 4. 测试运行所有脚本
log_info "4. 测试运行所有脚本..."

log_info "  → 测试健康检查脚本..."
if "$SCRIPT_DIR/health-check.sh" > /dev/null 2>&1; then
    log_success "    健康检查脚本运行正常"
else
    log_warn "    健康检查脚本运行失败，请检查日志"
fi

log_info "  → 测试备份脚本（可能需要几分钟）..."
if "$SCRIPT_DIR/auto-backup.sh" > /dev/null 2>&1; then
    log_success "    备份脚本运行正常"
else
    log_warn "    备份脚本运行失败，请检查日志"
fi

# 5. 显示配置摘要
print_separator
log_success "自动化配置完成！"
print_separator

echo ""
echo "已配置的自动化功能："
echo ""
echo "1️⃣  ${GREEN}OrbStack 自动启动${NC}"
echo "   - 登录时自动启动 OrbStack"
echo "   - 等待 Kubernetes 集群就绪"
echo "   - 检查关键服务状态"
echo "   - 日志: $HOME/.orbstack-auto-start.log"
echo ""

echo "2️⃣  ${GREEN}定时健康检查${NC}"
echo "   - 频率: 每 15 分钟"
echo "   - 检查所有命名空间的 Pod 状态"
echo "   - 自动重启有问题的服务"
echo "   - 日志: $HOME/.k8s-health-check.log"
echo ""

echo "3️⃣  ${GREEN}定时数据备份${NC}"
echo "   - 频率: 每天凌晨 2:00"
echo "   - 备份 PostgreSQL、Redis 数据"
echo "   - 备份 Kubernetes 配置"
echo "   - 备份位置: $HOME/k8s-backups/"
echo "   - 保留: 最近 7 天"
echo ""

echo "手动运行命令："
echo "  - 健康检查: $SCRIPT_DIR/health-check.sh"
echo "  - 立即备份: $SCRIPT_DIR/auto-backup.sh"
echo ""

echo "查看计划任务："
echo "  - crontab -l"
echo ""

echo "查看 LaunchAgent 状态："
echo "  - launchctl list | grep orbstack"
echo ""

print_separator
log_info "提示：下次重启或注销后，所有自动化功能将生效"
print_separator
