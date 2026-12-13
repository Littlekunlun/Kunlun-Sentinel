#!/system/bin/sh

MODDIR="${0%/*}"
CONTROL="${MODDIR}/scripts/control.sh"
LOG_FILE="/data/local/subs-check-pro/logs/service.log"

echo "=============================================="
echo "  Subs-Check-Pro (Kunlun-Sentinel) 状态管理"
echo "=============================================="

if sh "${CONTROL}" status; then
  echo ""
  echo "- 正在重启守护进程以刷新状态..."
  sh "${CONTROL}" restart
else
  echo ""
  echo "- 正在启动守护进程..."
  sh "${CONTROL}" start
fi

echo ""
echo "--- 最近日志 (最新 8 行) ---"
tail -n 8 "${LOG_FILE}" 2>/dev/null || echo "(暂无日志)"
echo "----------------------------------------------"
echo "手动升级核心命令:"
echo "  su -c sh ${MODDIR}/scripts/update_core.sh"
echo "=============================================="
