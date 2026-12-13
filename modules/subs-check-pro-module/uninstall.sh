#!/system/bin/sh

DATA_DIR="/data/adb/subs-check-pro"

if [ -f "${DATA_DIR}/subs-check-pro.pid" ]; then
  PID=$(cat "${DATA_DIR}/subs-check-pro.pid" 2>/dev/null)
  if [ -n "$PID" ] && [ -d "/proc/${PID}" ]; then
    kill -15 "$PID" 2>/dev/null
    sleep 1
    [ -d "/proc/${PID}" ] && kill -9 "$PID" 2>/dev/null
  fi
fi

rm -rf "${DATA_DIR}"
