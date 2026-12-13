#!/system/bin/sh

# 一键在线更新官方 sinspired/subs-check-pro (Linux_aarch64 静态核心)
# 用法: su -c sh /data/adb/modules/subs_check_pro/scripts/update_core.sh

SCRIPT_DIR="${0%/*}"
CONTROL="${SCRIPT_DIR}/control.sh"
DATA_DIR="/data/local/subs-check-pro"
BIN_PATH="${DATA_DIR}/bin/subs-check-pro"
TMP_DIR="${DATA_DIR}/tmp/core_update"
GH_PROXY="https://gh-proxy.org/"
RUN_UID=29999
RUN_GID=3003

export SSL_CERT_DIR="/apex/com.android.conscrypt/cacerts:/system/etc/security/cacerts"

find_busybox() {
  for p in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /system/xbin/busybox /system/bin/busybox; do
    [ -x "$p" ] && echo "$p" && return 0
  done
  command -v busybox 2>/dev/null
}

BUSYBOX=$(find_busybox)

fetch_url() {
  local url="$1"
  local out="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --connect-timeout 10 --max-time 120 -o "$out" "$url"
  elif [ -n "${BUSYBOX}" ]; then
    "${BUSYBOX}" wget -T 30 -O "$out" "$url"
  else
    echo "错误: 未找到 curl 或 busybox wget"
    return 1
  fi
}

echo "- 正在查询 sinspired/subs-check-pro 最新版本..."
rm -rf "${TMP_DIR}"
mkdir -p "${TMP_DIR}"

API_JSON="${TMP_DIR}/latest.json"
if ! fetch_url "https://api.github.com/repos/sinspired/subs-check-pro/releases/latest" "${API_JSON}" 2>/dev/null; then
  fetch_url "${GH_PROXY}https://api.github.com/repos/sinspired/subs-check-pro/releases/latest" "${API_JSON}" || {
    echo "错误: 查询最新版本失败，请检查网络"
    rm -rf "${TMP_DIR}"
    exit 1
  }
fi

TAG=$(grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' "${API_JSON}" | head -n 1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')
if [ -z "${TAG}" ]; then
  echo "错误: 无法解析最新版本号"
  rm -rf "${TMP_DIR}"
  exit 1
fi

echo "- 最新官方版本: ${TAG}"
DL_URL="${GH_PROXY}https://github.com/sinspired/subs-check-pro/releases/download/${TAG}/subs-check-pro_Linux_aarch64.tar.gz"
TAR_FILE="${TMP_DIR}/core.tar.gz"

echo "- 正在下载: ${DL_URL}"
if ! fetch_url "${DL_URL}" "${TAR_FILE}"; then
  echo "错误: 下载核心包失败"
  rm -rf "${TMP_DIR}"
  exit 1
fi

echo "- 正在解压并校验..."
mkdir -p "${TMP_DIR}/extract"
if [ -n "${BUSYBOX}" ]; then
  "${BUSYBOX}" tar -xzf "${TAR_FILE}" -C "${TMP_DIR}/extract"
else
  tar -xzf "${TAR_FILE}" -C "${TMP_DIR}/extract"
fi

NEW_BIN="${TMP_DIR}/extract/subs-check-pro"
if [ ! -s "${NEW_BIN}" ]; then
  echo "错误: 解压后未找到有效 subs-check-pro 二进制"
  rm -rf "${TMP_DIR}"
  exit 1
fi

echo "- 停止当前服务并替换核心（保留您的 config.yaml 与输出数据）..."
sh "${CONTROL}" stop
cp -f "${NEW_BIN}" "${BIN_PATH}"
chown "${RUN_UID}:${RUN_GID}" "${BIN_PATH}"
chmod 0755 "${BIN_PATH}"
chcon u:object_r:system_file:s0 "${BIN_PATH}" 2>/dev/null || true
rm -rf "${TMP_DIR}"

echo "- 重启服务..."
sh "${CONTROL}" start
echo "✓ 核心已升级至 ${TAG}！"
