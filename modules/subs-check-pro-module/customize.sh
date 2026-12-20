#!/system/bin/sh

SKIPUNZIP=1
DATA_DIR="/data/local/subs-check-pro"
LEGACY_DIR="/data/adb/subs-check-pro"
RUN_UID=3003
RUN_GID=3003

if [ "$BOOTMODE" != true ]; then
  abort "! 请在 Magisk / KernelSU / APatch 管理器中安装，不支持 Recovery 刷入"
fi

if [ "$ARCH" != "arm64" ]; then
  abort "! 本模块仅支持 arm64-v8a 设备（当前架构: ${ARCH}）"
fi

ui_print "=============================================="
ui_print "  Subs-Check-Pro (Kunlun-Sentinel) 模块安装"
ui_print "=============================================="

# 停止可能运行中的旧实例（兼容 v1.0.0 旧路径与当前路径）
for pfile in "${DATA_DIR}/subs-check-pro.pid" "${LEGACY_DIR}/subs-check-pro.pid"; do
  if [ -f "${pfile}" ]; then
    OLD_PID=$(cat "${pfile}" 2>/dev/null)
    if [ -n "$OLD_PID" ] && [ -d "/proc/${OLD_PID}" ]; then
      ui_print "- 停止旧版 subs-check-pro (PID: ${OLD_PID})"
      kill -15 "$OLD_PID" 2>/dev/null
      sleep 1
      [ -d "/proc/${OLD_PID}" ] && kill -9 "$OLD_PID" 2>/dev/null
    fi
  fi
done

ui_print "- 解压模块文件..."
unzip -o "$ZIPFILE" -x 'META-INF/*' -d "$MODPATH" >&2

mkdir -p "${DATA_DIR}/bin" "${DATA_DIR}/config" "${DATA_DIR}/output" "${DATA_DIR}/logs" "${DATA_DIR}/tmp" "${DATA_DIR}/scripts"

# 自动迁移 v1.0.0 遗留数据目录 (/data/adb -> /data/local，绕开 /data/adb 0700 限制)
if [ -d "${LEGACY_DIR}" ]; then
  ui_print "- 检测到 v1.0.0 旧目录，正在迁移至 ${DATA_DIR}..."
  if [ -f "${LEGACY_DIR}/config/config.yaml" ] && [ ! -f "${DATA_DIR}/config/config.yaml" ]; then
    cp -f "${LEGACY_DIR}/config/config.yaml" "${DATA_DIR}/config/config.yaml"
    sed -i 's|/data/adb/subs-check-pro|/data/local/subs-check-pro|g' "${DATA_DIR}/config/config.yaml" 2>/dev/null || true
  fi
  rm -rf "${LEGACY_DIR}"
fi

# 部署核心二进制（若 zip 内置则安装/升级）
if [ -f "${MODPATH}/bin/subs-check-pro" ]; then
  ui_print "- 安装 subs-check-pro (ARM64 静态核心)..."
  cp -f "${MODPATH}/bin/subs-check-pro" "${DATA_DIR}/bin/subs-check-pro"
  rm -rf "${MODPATH}/bin"
else
  ui_print "! 模块包未内置核心，重启后请执行 scripts/update_core.sh 在线拉取"
fi

# 部署测完自动热刷新 Mihomo 回调脚本至可穿越目录（UID 3003 可直接执行）
if [ -f "${MODPATH}/scripts/notify_mihomo.sh" ]; then
  ui_print "- 部署 Mihomo 测完自动热刷新回调脚本..."
  cp -f "${MODPATH}/scripts/notify_mihomo.sh" "${DATA_DIR}/scripts/notify_mihomo.sh"
fi

# 保护用户已有配置：覆盖安装绝不覆盖现有 config.yaml，仅在未设置 callback-script 时自动追加
if [ -f "${MODPATH}/config/config.yaml" ]; then
  cp -f "${MODPATH}/config/config.yaml" "${DATA_DIR}/config/config.yaml.default"
  if [ ! -f "${DATA_DIR}/config/config.yaml" ]; then
    ui_print "- 首次安装：写入默认省电配置 ${DATA_DIR}/config/config.yaml"
    cp -f "${MODPATH}/config/config.yaml" "${DATA_DIR}/config/config.yaml"
  else
    ui_print "- 检测到已有配置，保留您的 ${DATA_DIR}/config/config.yaml 不覆盖"
    if ! grep -Eq '^[[:space:]]*callback-script:[[:space:]]*[^[:space:]#]+' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      printf "\n# 每次检测完成并落盘 all.yaml 后，1 秒内热刷新本机 Mihomo/BoxProxy 的 团子美区纯净 Provider\ncallback-script: '/data/local/subs-check-pro/scripts/notify_mihomo.sh'\n" >> "${DATA_DIR}/config/config.yaml"
      ui_print "  [OK] 已自动为现有配置追加 callback-script（测完 1 秒热刷新 BoxProxy）"
    fi
    if grep -Eq '^[[:space:]]*rename-node:[[:space:]]*true([[:space:]]|#|$)' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      sed -i -E 's|^([[:space:]]*rename-node:[[:space:]]*)true|\1false|' "${DATA_DIR}/config/config.yaml" 2>/dev/null || true
      ui_print "  [OK] 已将 rename-node 切换为 false（保留机场原名，保 Smart 历史打分不串台）"
    fi
    if grep -Eq '^[[:space:]]*max-latency:[[:space:]]*2500([[:space:]]|#|$)' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      sed -i -E 's|^([[:space:]]*max-latency:[[:space:]]*)2500([[:space:]]*#?.*)|\10\2|' "${DATA_DIR}/config/config.yaml" 2>/dev/null || true
      ui_print "  [OK] 已将手机端 max-latency 放宽为 0（避免移动网/休眠冷握手抖动误杀好节点）"
    fi
    if grep -Eq '^[[:space:]]*drop-bad-cf-nodes:[[:space:]]*false([[:space:]]|#|$)' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      sed -i -E 's|^([[:space:]]*drop-bad-cf-nodes:[[:space:]]*)false|\1true|' "${DATA_DIR}/config/config.yaml" 2>/dev/null || true
      ui_print "  [OK] 已开启 drop-bad-cf-nodes: true（自动剔除连不通 Cloudflare CDN 的残废节点）"
    fi
    if grep -Eq '^[[:space:]]*net-guard:[[:space:]]*false([[:space:]]|#|$)' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      sed -i -E 's|^([[:space:]]*net-guard:[[:space:]]*)false|\1true|' "${DATA_DIR}/config/config.yaml" 2>/dev/null || true
      ui_print "  [OK] 已开启 net-guard: true（网络拥塞自适应降并发与恢复补测）"
    elif ! grep -Eq '^[[:space:]]*net-guard:' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      printf "\n# 网络拥塞防护（检测到本机网络拥塞时自动降并发并恢复补测，正常时零开销）\nnet-guard: true\n" >> "${DATA_DIR}/config/config.yaml"
      ui_print "  [OK] 已追加开启 net-guard: true（网络拥塞防护）"
    fi
    if grep -Eq '^[[:space:]]*nameserver:[[:space:]]*\[\]([[:space:]]|#|$)' "${DATA_DIR}/config/config.yaml" 2>/dev/null; then
      sed -i -E 's|^[[:space:]]*nameserver:[[:space:]]*\[\].*|nameserver:\n  - https://223.5.5.5/dns-query\n  - https://1.12.12.12/dns-query|' "${DATA_DIR}/config/config.yaml" 2>/dev/null || true
      ui_print "  [OK] 已为 nameserver 补回国内加密 DoH（绕过 Android 53 端口劫持）"
    fi
    ui_print "  （新版默认模板已另存为 config.yaml.default 供参考）"
  fi
  rm -rf "${MODPATH}/config"
fi

ui_print "- 设置目录与低权限运行归属 (UID=${RUN_UID}, GID=${RUN_GID})..."
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "${MODPATH}/service.sh" 0 0 0755
set_perm "${MODPATH}/action.sh" 0 0 0755
set_perm "${MODPATH}/uninstall.sh" 0 0 0755
set_perm_recursive "${MODPATH}/scripts" 0 0 0755 0755

chown -R "${RUN_UID}:${RUN_GID}" "${DATA_DIR}"
chmod 0755 "${DATA_DIR}" "${DATA_DIR}/bin" "${DATA_DIR}/config" "${DATA_DIR}/output" "${DATA_DIR}/logs" "${DATA_DIR}/tmp" "${DATA_DIR}/scripts"
[ -f "${DATA_DIR}/bin/subs-check-pro" ] && chmod 0755 "${DATA_DIR}/bin/subs-check-pro"
[ -f "${DATA_DIR}/scripts/notify_mihomo.sh" ] && chmod 0755 "${DATA_DIR}/scripts/notify_mihomo.sh"
[ -f "${DATA_DIR}/config/config.yaml" ] && chmod 0644 "${DATA_DIR}/config/config.yaml"
chcon -R u:object_r:system_file:s0 "${DATA_DIR}/bin" 2>/dev/null || true
chcon -R u:object_r:system_file:s0 "${DATA_DIR}/scripts" 2>/dev/null || true

ui_print "----------------------------------------------"
ui_print "安装完成！请重启手机使系统守护进程生效。"
ui_print "  WebUI : http://127.0.0.1:8199/admin"
ui_print "  订阅  : http://127.0.0.1:8199/sub/KunlunAI/all.yaml"
ui_print "  配置  : ${DATA_DIR}/config/config.yaml"
ui_print "  提醒  : 请确保 Mihomo eBPF 已配置 exclude-uid: [3003]"
ui_print "=============================================="
