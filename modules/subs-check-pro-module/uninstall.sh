#!/system/bin/sh

for dir in /data/local/subs-check-pro /data/adb/subs-check-pro; do
  if [ -f "${dir}/subs-check-pro.pid" ]; then
    PID=$(cat "${dir}/subs-check-pro.pid" 2>/dev/null)
    if [ -n "$PID" ] && [ -d "/proc/${PID}" ]; then
      kill -15 "$PID" 2>/dev/null
      sleep 1
      [ -d "/proc/${PID}" ] && kill -9 "$PID" 2>/dev/null
    fi
  fi
  rm -rf "${dir}"
done
