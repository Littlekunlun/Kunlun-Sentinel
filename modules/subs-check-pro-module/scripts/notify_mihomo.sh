#!/system/bin/sh

# Subs-Check-Pro 检测完成回调脚本：
# 1) 节点信誉账本 + 小黑屋隔离 + Smart FLAKY 软降权引擎（纯 POSIX sh，零 /data/adb 依赖）
# 2) 1 秒内热刷新本机 Mihomo/BoxProxy 的「团子美区纯净」Provider
# 由 subs-check-pro (UID 3003 / GID 3003) 自动调用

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

# ==============================================================================
# 信誉账本与小黑屋引擎（与 PC 端完全对称）
# 24 轮滑窗 | 失败>=2 -> FLAKY (Smart x0.5) | 连败>=3 或 24轮>=6 -> BAN 6h
# 连续稳过 3 轮 -> 洗白 OK | 纯净节点 < 4 -> 安全熔断暂停小黑屋（绝不断网）
# ==============================================================================
WINDOW_SIZE=24
FLAKY_WINDOW_FAILS=2
BAN_CONSEC_FAILS=3
BAN_WINDOW_FAILS=6
BAN_SECONDS=21600
REHAB_CONSEC_PASSES=3
MIN_SAFE_NODES=4
PRUNE_ABSENT_SEC=604800

ALL_YAML="${REPUTATION_ALL_YAML:-/data/local/subs-check-pro/output/sub/all.yaml}"
LEDGER="${REPUTATION_LEDGER:-/data/local/subs-check-pro/output/stats/reputation.tsv}"
TMP_BASE="${REPUTATION_TMP_DIR:-/data/local/subs-check-pro/tmp}"
NOW_EPOCH="${REPUTATION_NOW_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
TAB=$(printf '\t')

trim_ws() {
  _v="$1"
  while [ "${_v# }" != "$_v" ]; do _v="${_v# }"; done
  while [ "${_v% }" != "$_v" ]; do _v="${_v% }"; done
  printf '%s' "$_v"
}

get_base_name() {
  _s="$1"
  case "$_s" in
    *"|US招牌") _s="${_s%|US招牌}" ;;
    *"|US普通") _s="${_s%|US普通}" ;;
  esac
  while :; do
    case "$_s" in
      *"|"*)
        _tail="${_s##*|}"
        case "$_tail" in
          GM*|YT*|FLAKY) _s="${_s%|*}" ;;
          *) break ;;
        esac
        ;;
      *) break ;;
    esac
  done
  trim_ws "$_s"
}

is_legacy_numbered() {
  _bn="$1"
  _bn="${_bn#🇺🇸}"
  case "$_bn" in
    US_[0-9]*)
      _num="${_bn#US_}"
      case "$_num" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
  esac
  return 1
}

is_clean_name() {
  _fn="$1"
  case "$_fn" in
    *"|YT-CN"*) return 1 ;;
  esac
  case "|${_fn}|" in
    *"|GM|"*) return 0 ;;
    *"|GM-US|"*) return 0 ;;
    *"|YT|"*) return 0 ;;
    *"|YTˣ|"*) return 0 ;;
    *"|YT-US|"*) return 0 ;;
    *"|YT-USˣ|"*) return 0 ;;
  esac
  return 1
}

add_flaky_tag() {
  _fn="$1"
  case "|${_fn}|" in
    *"|FLAKY|"*) printf '%s' "$_fn"; return ;;
  esac
  case "$_fn" in
    *"|US招牌") printf '%s|FLAKY|US招牌' "${_fn%|US招牌}" ;;
    *"|US普通") printf '%s|FLAKY|US普通' "${_fn%|US普通}" ;;
    *) printf '%s|FLAKY' "$_fn" ;;
  esac
}

count_zeros() {
  _h="$1"
  _c=0
  while [ -n "$_h" ]; do
    _ch="${_h%"${_h#?}"}"
    [ "$_ch" = "0" ] && _c=$((_c + 1))
    _h="${_h#?}"
  done
  printf '%s' "$_c"
}

trim_window() {
  _h="$1"
  while [ "${#_h}" -gt "$WINDOW_SIZE" ]; do
    _h="${_h#?}"
  done
  printf '%s' "$_h"
}

lookup_tab_val() {
  # $1=file $2=key -> echoes remaining fields after first TAB
  _f="$1"
  _k="$2"
  [ -f "$_f" ] || return 1
  while IFS="$TAB" read -r _lk _rest; do
    if [ "$_lk" = "$_k" ]; then
      printf '%s' "$_rest"
      return 0
    fi
  done < "$_f"
  return 1
}

run_reputation_pass() {
  [ -f "$ALL_YAML" ] || return 0
  mkdir -p "$TMP_BASE" "$(dirname "$LEDGER")" 2>/dev/null || return 0

  WORK="${TMP_BASE}/rep_$$"
  rm -rf "$WORK" 2>/dev/null
  mkdir -p "$WORK" || return 0

  HEADER_FILE="${WORK}/header.yaml"
  META_FILE="${WORK}/blocks.tsv"
  SEEN_FILE="${WORK}/seen.tsv"
  NEXT_LEDGER="${WORK}/next_ledger.tsv"
  STATUS_FILE="${WORK}/status.tsv"
  OUT_YAML="${WORK}/all.yaml.tmp"

  : > "$HEADER_FILE"
  : > "$META_FILE"
  : > "$SEEN_FILE"

  # Pass 1: Split all.yaml into header + numbered block files & extract block names
  BLK_IDX=0
  IN_BLK=0
  CUR_BLK=""
  LEGACY_CNT=0
  LINE_NO=0

  flush_block_meta() {
    [ "$IN_BLK" -eq 1 ] || return 0
    _fn=""
    _bn=""
    _clean=0
    if [ -n "$CUR_FULLNAME" ]; then
      _fn="$CUR_FULLNAME"
      _bn=$(get_base_name "$_fn")
      if is_legacy_numbered "$_bn"; then
        LEGACY_CNT=$((LEGACY_CNT + 1))
      fi
      if is_clean_name "$_fn"; then
        _clean=1
      fi
    fi
    _out_bn="$_bn"; [ -n "$_out_bn" ] || _out_bn="-"
    _out_fn="$_fn"; [ -n "$_out_fn" ] || _out_fn="-"
    _out_q="$CUR_QUOTE"; [ -n "$_out_q" ] || _out_q="N"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$BLK_IDX" "$_out_bn" "$_clean" "$CUR_NAME_LINE" "$_out_q" "$_out_fn" >> "$META_FILE"
    if [ -n "$_bn" ]; then
      printf '%s\t%s\n' "$_bn" "$_clean" >> "$SEEN_FILE"
    fi
  }

  while IFS= read -r line || [ -n "$line" ]; do
    # Strip trailing CR if any
    line="${line%$(printf '\r')}"
    case "$line" in
      "- "*)
        flush_block_meta
        BLK_IDX=$((BLK_IDX + 1))
        IN_BLK=1
        LINE_NO=1
        CUR_BLK="${WORK}/blk_${BLK_IDX}.yaml"
        CUR_FULLNAME=""
        CUR_NAME_LINE=0
        CUR_QUOTE=""
        printf '%s\n' "$line" > "$CUR_BLK"
        ;;
      *)
        if [ "$IN_BLK" -eq 0 ]; then
          printf '%s\n' "$line" >> "$HEADER_FILE"
          continue
        fi
        LINE_NO=$((LINE_NO + 1))
        printf '%s\n' "$line" >> "$CUR_BLK"
        ;;
    esac

    # Detect name: line inside current block
    if [ "$CUR_NAME_LINE" -eq 0 ]; then
      case "$line" in
        "- name:"*|"  name:"*|"    name:"*)
          _raw="${line#*name:}"
          _raw=$(trim_ws "$_raw")
          _q="N"
          case "$_raw" in
            "'"*"'") _q="S"; _raw="${_raw#\'}"; _raw="${_raw%\'}" ;;
            '"'*'"') _q="D"; _raw="${_raw#\"}"; _raw="${_raw%\"}" ;;
          esac
          CUR_FULLNAME="$_raw"
          CUR_NAME_LINE="$LINE_NO"
          CUR_QUOTE="$_q"
          ;;
      esac
    fi
  done < "$ALL_YAML"
  flush_block_meta

  if [ "$BLK_IDX" -le 0 ]; then
    rm -rf "$WORK"
    return 0
  fi

  if [ $((LEGACY_CNT * 2)) -ge "$BLK_IDX" ]; then
    echo "[reputation] Detected legacy numbered nodes (${LEGACY_CNT}/${BLK_IDX}), skipping ledger until rename-node: false"
    rm -rf "$WORK"
    return 0
  fi

  # Deduplicate SEEN_FILE (if same base_name appears twice, clean=1 wins)
  SEEN_UNIQ="${WORK}/seen_uniq.tsv"
  : > "$SEEN_UNIQ"
  while IFS="$TAB" read -r _sb _sc; do
    [ -n "$_sb" ] || continue
    if _prev=$(lookup_tab_val "$SEEN_UNIQ" "$_sb"); then
      if [ "$_sc" = "1" ] && [ "$_prev" != "1" ]; then
        : > "${WORK}/su.tmp"
        while IFS="$TAB" read -r _k _v; do
          if [ "$_k" = "$_sb" ]; then printf '%s\t1\n' "$_k" >> "${WORK}/su.tmp"; else printf '%s\t%s\n' "$_k" "$_v" >> "${WORK}/su.tmp"; fi
        done < "$SEEN_UNIQ"
        mv -f "${WORK}/su.tmp" "$SEEN_UNIQ"
      fi
    else
      printf '%s\t%s\n' "$_sb" "$_sc" >> "$SEEN_UNIQ"
    fi
  done < "$SEEN_FILE"

  # Build combined key list (current + previously tracked)
  KEYS_FILE="${WORK}/keys.txt"
  : > "$KEYS_FILE"
  while IFS="$TAB" read -r _sb _sc; do
    printf '%s\n' "$_sb" >> "$KEYS_FILE"
  done < "$SEEN_UNIQ"
  if [ -f "$LEDGER" ]; then
    while IFS="$TAB" read -r _lb _lrest; do
      [ -n "$_lb" ] || continue
      case "$_lb" in \#*|base_name) continue ;; esac
      if ! lookup_tab_val "$SEEN_UNIQ" "$_lb" >/dev/null; then
        printf '%s\n' "$_lb" >> "$KEYS_FILE"
      fi
    done < "$LEDGER"
  fi

  # Pass 2: Compute state transitions
  printf 'base_name\thistory24\tconsec_fail\tconsec_pass\tstatus\tquarantine_until\tlast_seen\n' > "$NEXT_LEDGER"
  : > "$STATUS_FILE"

  while IFS= read -r _k; do
    [ -n "$_k" ] || continue
    if _sc=$(lookup_tab_val "$SEEN_UNIQ" "$_k"); then
      _present=1
      _passed="$_sc"
    else
      _present=0
      _passed=0
    fi

    _hist=""
    _cf=0
    _cp=0
    _st="OK"
    _qu=0
    _ls="$NOW_EPOCH"

    if [ -f "$LEDGER" ] && _lrow=$(lookup_tab_val "$LEDGER" "$_k"); then
      IFS="$TAB" read -r _hist _cf _cp _st _qu _ls <<EOF
$_lrow
EOF
    fi

    if [ "$_present" -eq 1 ]; then
      _ls="$NOW_EPOCH"
    else
      if [ $((NOW_EPOCH - _ls)) -gt "$PRUNE_ABSENT_SEC" ]; then
        continue
      fi
    fi

    _hist=$(trim_window "${_hist}${_passed}")
    _fails=$(count_zeros "$_hist")

    if [ "$_passed" -eq 1 ]; then
      _cf=0
      _cp=$((_cp + 1))
    else
      _cp=0
      _cf=$((_cf + 1))
    fi

    if [ "$_st" = "BAN" ]; then
      if [ "$NOW_EPOCH" -lt "$_qu" ]; then
        if [ "$_passed" -eq 0 ]; then
          _qu=$((NOW_EPOCH + BAN_SECONDS))
        fi
      else
        if [ "$_passed" -eq 1 ]; then
          _st="FLAKY"
          _qu=0
          _cp=1
        else
          _qu=$((NOW_EPOCH + BAN_SECONDS))
        fi
      fi
    else
      if [ "$_cf" -ge "$BAN_CONSEC_FAILS" ] || { [ "$_fails" -ge "$BAN_WINDOW_FAILS" ] && [ "$_passed" -eq 0 ]; }; then
        _st="BAN"
        _qu=$((NOW_EPOCH + BAN_SECONDS))
      elif [ "$_st" = "FLAKY" ]; then
        if [ "$_cp" -ge "$REHAB_CONSEC_PASSES" ] && [ "$_fails" -lt "$BAN_WINDOW_FAILS" ]; then
          _st="OK"
        fi
      else
        if [ "$_fails" -ge "$FLAKY_WINDOW_FAILS" ] && [ "$_passed" -eq 0 ]; then
          _st="FLAKY"
        fi
      fi
    fi

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_k" "$_hist" "$_cf" "$_cp" "$_st" "$_qu" "$_ls" >> "$NEXT_LEDGER"
    printf '%s\t%s\n' "$_k" "$_st" >> "$STATUS_FILE"
  done < "$KEYS_FILE"

  # Pass 3: Safety circuit breaker check (MIN_SAFE_NODES = 4)
  TOTAL_CLEAN=0
  KEPT_CLEAN=0
  while IFS="$TAB" read -r _idx _bn _cl _nl _q _fn; do
    [ "$_cl" = "1" ] || continue
    TOTAL_CLEAN=$((TOTAL_CLEAN + 1))
    _bst="OK"
    if [ -n "$_bn" ] && _sv=$(lookup_tab_val "$STATUS_FILE" "$_bn"); then
      _bst="$_sv"
    fi
    [ "$_bst" != "BAN" ] && KEPT_CLEAN=$((KEPT_CLEAN + 1))
  done < "$META_FILE"

  BYPASS_BAN=0
  if [ "$KEPT_CLEAN" -lt "$MIN_SAFE_NODES" ]; then
    BYPASS_BAN=1
    echo "[reputation] WARN: clean nodes after quarantine (${KEPT_CLEAN}) < ${MIN_SAFE_NODES}, bypassing quarantine to keep network alive"
  fi

  # Pass 4: Rewrite all.yaml atomically
  cat "$HEADER_FILE" > "$OUT_YAML"
  C_OK=0
  C_FLAKY=0
  C_BANNED=0
  WRITTEN=0

  while IFS="$TAB" read -r _idx _bn _cl _nl _q _fn; do
    _bst="OK"
    if [ -n "$_bn" ] && _sv=$(lookup_tab_val "$STATUS_FILE" "$_bn"); then
      _bst="$_sv"
    fi

    if [ "$_bst" = "BAN" ] && [ "$BYPASS_BAN" -eq 0 ]; then
      C_BANNED=$((C_BANNED + 1))
      continue
    fi

    _bfile="${WORK}/blk_${_idx}.yaml"
    if [ "$_bst" = "FLAKY" ] || { [ "$_bst" = "BAN" ] && [ "$BYPASS_BAN" -eq 1 ]; }; then
      C_FLAKY=$((C_FLAKY + 1))
      _tagged=$(add_flaky_tag "$_fn")
      _qch=""
      [ "$_q" = "S" ] && _qch="'"
      [ "$_q" = "D" ] && _qch='"'
      _ln=0
      while IFS= read -r _bl || [ -n "$_bl" ]; do
        _ln=$((_ln + 1))
        if [ "$_ln" -eq "$_nl" ] && [ "$_fn" != "-" ] && [ -n "$_fn" ]; then
          _pre="${_bl%%name:*}name: "
          printf '%s%s%s%s\n' "$_pre" "$_qch" "$_tagged" "$_qch" >> "$OUT_YAML"
        else
          printf '%s\n' "$_bl" >> "$OUT_YAML"
        fi
      done < "$_bfile"
    else
      C_OK=$((C_OK + 1))
      cat "$_bfile" >> "$OUT_YAML"
    fi
    WRITTEN=$((WRITTEN + 1))
  done < "$META_FILE"

  if [ "$WRITTEN" -gt 0 ]; then
    mv -f "$OUT_YAML" "$ALL_YAML"
  fi
  mv -f "$NEXT_LEDGER" "$LEDGER"

  _bstr="false"
  [ "$BYPASS_BAN" -eq 1 ] && _bstr="true"
  echo "[reputation] total=${BLK_IDX} clean=${TOTAL_CLEAN} ok=${C_OK} flaky=${C_FLAKY} banned=${C_BANNED} bypass=${_bstr}"
  rm -rf "$WORK"
}

run_reputation_pass || echo "[reputation] WARN: reputation pass skipped, kept original all.yaml"

if [ "${REPUTATION_DRY_RUN:-0}" = "1" ]; then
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
