#!/system/bin/sh

# Subs-Check-Pro 检测完成回调脚本：1 秒内热刷新本机 Mihomo/BoxProxy 的「团子美区纯净」Provider
# 由 subs-check-pro (UID 3003 / GID 3003) 自动调用，严禁依赖 /data/adb (0700) 路径

# 清除 subs-check-pro 进程继承的代理环境变量，防止回环请求 127.0.0.1:9090 绕道 :7890
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NO_PROXY no_proxy

COUNT="${SUCCESS_COUNT:-0}"
case "$COUNT" in
  ''|*[!0-9]*) COUNT=0 ;;
esac

if [ "$COUNT" -le 0 ]; then
  echo "[notify-mihomo] SUCCESS_COUNT=${COUNT}, skip refresh to preserve last good nodes"
  exit 0
fi

HOST="127.0.0.1"
PORT="9090"
SECRET="MyLibProxy888"
PROV_PATH="/providers/proxies/%E5%9B%A2%E5%AD%90%E7%BE%8E%E5%8C%BA%E7%BA%AF%E5%87%80"

if command -v curl >/dev/null 2>&1; then
  if curl -fsS --noproxy '*' --connect-timeout 3 --max-time 8 -X PUT \
    -H "Authorization: Bearer ${SECRET}" \
    "http://${HOST}:${PORT}${PROV_PATH}" >/dev/null 2>&1; then
    echo "[notify-mihomo] Refreshed Mihomo provider [团子美区纯净] via curl (SUCCESS_COUNT=${COUNT})"
    exit 0
  fi
fi

if [ -x /system/bin/toybox ]; then
  RESP=$(printf 'PUT %s HTTP/1.1\r\nHost: %s:%s\r\nAuthorization: Bearer %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' \
    "${PROV_PATH}" "${HOST}" "${PORT}" "${SECRET}" | /system/bin/toybox nc -w 8 "${HOST}" "${PORT}" 2>&1 | head -n 1)
  case "$RESP" in
    *" 200 "*|*" 204 "*)
      echo "[notify-mihomo] Refreshed Mihomo provider [团子美区纯净] via toybox nc (SUCCESS_COUNT=${COUNT})"
      exit 0
      ;;
    *)
      echo "[notify-mihomo] WARN: Mihomo API returned: ${RESP}"
      exit 0
      ;;
  esac
elif command -v nc >/dev/null 2>&1; then
  RESP=$(printf 'PUT %s HTTP/1.1\r\nHost: %s:%s\r\nAuthorization: Bearer %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' \
    "${PROV_PATH}" "${HOST}" "${PORT}" "${SECRET}" | nc -w 8 "${HOST}" "${PORT}" 2>&1 | head -n 1)
  echo "[notify-mihomo] Mihomo API response via nc: ${RESP} (SUCCESS_COUNT=${COUNT})"
  exit 0
fi

echo "[notify-mihomo] WARN: neither curl nor toybox nc available"
exit 0
