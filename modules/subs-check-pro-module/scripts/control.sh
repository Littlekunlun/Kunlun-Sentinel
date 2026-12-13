#!/system/bin/sh

DATA_DIR="/data/local/subs-check-pro"
BIN_PATH="${DATA_DIR}/bin/subs-check-pro"
CONFIG_PATH="${DATA_DIR}/config/config.yaml"
PID_FILE="${DATA_DIR}/subs-check-pro.pid"
LOG_FILE="${DATA_DIR}/logs/service.log"
TMP_DIR="${DATA_DIR}/tmp"
RUN_UID=3003
RUN_GID=3003

find_busybox() {
  for p in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /system/xbin/busybox /system/bin/busybox; do
    if [ -x "$p" ]; then
      echo "$p"
      return 0
    fi
  done
  command -v busybox 2>/dev/null
}

BUSYBOX=$(find_busybox)

log_msg() {
  mkdir -p "${DATA_DIR}/logs"
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "${LOG_FILE}"
}

is_running() {
  if [ -f "${PID_FILE}" ]; then
    local pid
    pid=$(cat "${PID_FILE}" 2>/dev/null)
    if [ -n "$pid" ] && [ -d "/proc/${pid}" ] && grep -q "subs-check-pro" "/proc/${pid}/cmdline" 2>/dev/null; then
      echo "$pid"
      return 0
    fi
  fi
  return 1
}

rotate_log() {
  if [ -f "${LOG_FILE}" ]; then
    local size
    size=$(wc -c < "${LOG_FILE}" 2>/dev/null || echo 0)
    if [ "${size:-0}" -gt 2097152 ]; then
      mv -f "${LOG_FILE}" "${LOG_FILE}.old"
    fi
  fi
}

start_service() {
  local pid
  if pid=$(is_running); then
    echo "subs-check-pro 已在运行 (PID: ${pid})"
    return 0
  fi

  if [ ! -x "${BIN_PATH}" ]; then
    echo "错误: 未找到可执行核心 ${BIN_PATH}"
    log_msg "ERROR: binary not found at ${BIN_PATH}"
    return 1
  fi

  if [ ! -f "${CONFIG_PATH}" ]; then
    echo "错误: 未找到配置文件 ${CONFIG_PATH}"
    log_msg "ERROR: config not found at ${CONFIG_PATH}"
    return 1
  fi

  mkdir -p "${DATA_DIR}/output" "${DATA_DIR}/logs" "${TMP_DIR}" "${DATA_DIR}/scripts"
  rotate_log
  chown -R "${RUN_UID}:${RUN_GID}" "${DATA_DIR}"
  chmod 0755 "${DATA_DIR}" "${DATA_DIR}/bin" "${DATA_DIR}/config" "${DATA_DIR}/output" "${DATA_DIR}/logs" "${TMP_DIR}" "${DATA_DIR}/scripts"
  chmod 0755 "${BIN_PATH}"
  [ -f "${DATA_DIR}/scripts/notify_mihomo.sh" ] && chmod 0755 "${DATA_DIR}/scripts/notify_mihomo.sh"
  chcon -R u:object_r:system_file:s0 "${DATA_DIR}/scripts" 2>/dev/null || true

  export SSL_CERT_DIR="/apex/com.android.conscrypt/cacerts:/system/etc/security/cacerts"
  export TZ="Asia/Shanghai"
  export HOME="${DATA_DIR}"
  export TMPDIR="${TMP_DIR}"

  cd "${DATA_DIR}" || return 1

  if [ -n "${BUSYBOX}" ] && "${BUSYBOX}" setuidgid "${RUN_UID}:${RUN_GID}" true 2>/dev/null; then
    if ! "${BUSYBOX}" setuidgid "${RUN_UID}:${RUN_GID}" test -x "${BIN_PATH}" 2>/dev/null; then
      log_msg "WARN: UID ${RUN_UID} cannot traverse to ${BIN_PATH}; diagnostics:"
      ls -ld /data /data/local "${DATA_DIR}" "${DATA_DIR}/bin" "${BIN_PATH}" >> "${LOG_FILE}" 2>&1
    fi
    log_msg "Starting subs-check-pro via busybox setuidgid ${RUN_UID}:${RUN_GID}"
    nohup "${BUSYBOX}" setuidgid "${RUN_UID}:${RUN_GID}" "${BIN_PATH}" -f "${CONFIG_PATH}" >> "${LOG_FILE}" 2>&1 &
  elif [ -n "${BUSYBOX}" ] && "${BUSYBOX}" chpst -u ":${RUN_UID}:${RUN_GID}" true 2>/dev/null; then
    log_msg "Starting subs-check-pro via busybox chpst :${RUN_UID}:${RUN_GID}"
    nohup "${BUSYBOX}" chpst -u ":${RUN_UID}:${RUN_GID}" "${BIN_PATH}" -f "${CONFIG_PATH}" >> "${LOG_FILE}" 2>&1 &
  else
    log_msg "WARN: setuidgid/chpst unavailable, falling back to su ${RUN_UID}"
    nohup su "${RUN_UID}" -c "cd '${DATA_DIR}' && SSL_CERT_DIR='${SSL_CERT_DIR}' TZ='${TZ}' HOME='${HOME}' TMPDIR='${TMPDIR}' '${BIN_PATH}' -f '${CONFIG_PATH}'" >> "${LOG_FILE}" 2>&1 &
  fi

  local new_pid=$!
  echo "${new_pid}" > "${PID_FILE}"
  sleep 2

  if pid=$(is_running); then
    echo "subs-check-pro 启动成功 (PID: ${pid}, UID: ${RUN_UID}, GID: ${RUN_GID})"
    echo "WebUI: http://127.0.0.1:8199/admin"
    log_msg "Started successfully (PID: ${pid})"
    return 0
  else
    echo "subs-check-pro 启动失败，请查看日志: ${LOG_FILE}"
    tail -n 15 "${LOG_FILE}" 2>/dev/null
    log_msg "ERROR: failed to stay alive after launch"
    return 1
  fi
}

stop_service() {
  local pid
  if pid=$(is_running); then
    kill -15 "${pid}" 2>/dev/null
    sleep 1
    [ -d "/proc/${pid}" ] && kill -9 "${pid}" 2>/dev/null
    rm -f "${PID_FILE}"
    log_msg "Stopped subs-check-pro (PID: ${pid})"
    echo "subs-check-pro 已停止 (原 PID: ${pid})"
  else
    rm -f "${PID_FILE}"
    echo "subs-check-pro 当前未运行"
  fi
}

status_service() {
  local pid
  if pid=$(is_running); then
    echo "状态: 运行中 (PID: ${pid}, UID: ${RUN_UID}, GID: ${RUN_GID})"
    echo "WebUI: http://127.0.0.1:8199/admin"
    echo "订阅 : http://127.0.0.1:8199/sub/KunlunAI/all.yaml"
    return 0
  else
    echo "状态: 未运行"
    return 1
  fi
}

case "$1" in
  start)
    start_service
    ;;
  stop)
    stop_service
    ;;
  restart)
    stop_service
    sleep 1
    start_service
    ;;
  status)
    status_service
    ;;
  *)
    echo "用法: $0 {start|stop|restart|status}"
    exit 1
    ;;
esac
