#!/system/bin/sh

MODDIR="${0%/*}"
CONTROL="${MODDIR}/scripts/control.sh"

# 等待系统开机完成
until [ "$(getprop sys.boot_completed)" = "1" ]; do
  sleep 2
done
sleep 5

# 等待 Sub-Store (127.0.0.1:3001) 就绪（最多等待 30 秒，避免开机首次抢跑）
WAIT=0
while [ "$WAIT" -lt 30 ]; do
  if (command -v curl >/dev/null 2>&1 && curl -sf --max-time 1 http://127.0.0.1:3001/ >/dev/null 2>&1) || \
     (grep -q ":0BB9 " /proc/net/tcp 2>/dev/null || grep -q ":0BB9 " /proc/net/tcp6 2>/dev/null); then
    break
  fi
  sleep 2
  WAIT=$((WAIT + 2))
done

sh "${CONTROL}" start
