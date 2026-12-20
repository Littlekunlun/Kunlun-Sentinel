#!/system/bin/sh

# Subs-Check-Pro 检测完成回调脚本（Android 16 原生 /system/bin/awk 单次高速引擎，< 0.1s）
# 1) 24 轮防误杀平衡信誉账本（v3）：普通3连败/6累败入狱，明确YT-CN仍2连败严判；阶梯6h->24h->72h + 在狱续败+6h(封顶7天) + 在狱连稳3轮提前特赦为FLAKY + 连稳3轮洗白 + 4节点熔断
# 2) 记录独立战绩日志 /data/local/subs-check-pro/logs/reputation.log（保留最近 200 行）
# 3) 1 秒内热刷新本机 Mihomo/BoxProxy 的「团子美区纯净」Provider
# 由 subs-check-pro (UID 3003 / GID 3003) 自动调用，零 /data/adb 依赖

unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NO_PROXY no_proxy

COUNT="${SUCCESS_COUNT:-0}"
case "$COUNT" in
  ''|*[!0-9]*) COUNT=0 ;;
esac

if [ "$COUNT" -le 0 ]; then
  echo "[notify-mihomo] SUCCESS_COUNT=${COUNT}, skip refresh to preserve last good nodes"
  exit 0
fi

ALL_YAML="${REPUTATION_ALL_YAML:-/data/local/subs-check-pro/output/sub/all.yaml}"
LEDGER="${REPUTATION_LEDGER:-/data/local/subs-check-pro/output/stats/reputation.tsv}"
REP_LOG="${REPUTATION_LOG:-/data/local/subs-check-pro/logs/reputation.log}"
NOW_EPOCH="${REPUTATION_NOW_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
NOW_TS="${REPUTATION_NOW_TS:-$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "$NOW_EPOCH")}"

AWK_BIN=""
if [ -x /system/bin/awk ]; then
  AWK_BIN="/system/bin/awk"
elif command -v awk >/dev/null 2>&1; then
  AWK_BIN=$(command -v awk)
fi

run_reputation_awk() {
  [ -f "$ALL_YAML" ] || return 0
  if [ -z "$AWK_BIN" ]; then
    echo "[reputation] WARN: awk not found, skipping reputation pass"
    return 0
  fi

  mkdir -p "$(dirname "$LEDGER")" "$(dirname "$REP_LOG")" 2>/dev/null || return 0
  OUT_YAML="${ALL_YAML}.tmp.$$"
  OUT_TSV="${LEDGER}.tmp.$$"
  OUT_SUM="${ALL_YAML}.sum.$$"

  "$AWK_BIN" \
    -v now="$NOW_EPOCH" \
    -v ts="$NOW_TS" \
    -v out_yaml="$OUT_YAML" \
    -v out_tsv="$OUT_TSV" \
    -v out_sum="$OUT_SUM" \
    -v ledger_file="$LEDGER" \
    '
    function trim(s) {
      sub(/^[ \t\r\n]+/, "", s)
      sub(/[ \t\r\n]+$/, "", s)
      return s
    }
    function strike_dur(st) {
      if (st <= 1) return 21600
      if (st == 2) return 86400
      return 259200
    }
    function get_base(fn,    s, idx, p, tail) {
      s = trim(fn)
      sub(/\|(US招牌|US普通)$/, "", s)
      while (1) {
        idx = 0
        for (p = length(s); p >= 1; p--) {
          if (substr(s, p, 1) == "|") { idx = p; break }
        }
        if (idx == 0) break
        tail = substr(s, idx + 1)
        if (tail ~ /^(GM|YT|FLAKY)/) {
          s = substr(s, 1, idx - 1)
        } else {
          break
        }
      }
      return trim(s)
    }
    function is_legacy(bn,    s) {
      s = bn
      sub(/^🇺🇸/, "", s)
      return (s ~ /^US_[0-9]+$/)
    }
    function is_clean(fn,    w) {
      if (index(fn, "|YT-CN") > 0) return 0
      w = "|" fn "|"
      if (index(w, "|GM|") > 0 || index(w, "|GM-US|") > 0) return 1
      if (index(w, "|YT|") > 0 || index(w, "|YT-US|") > 0) return 1
      if (index(w, "|YTˣ|") > 0 || index(w, "|YT-USˣ|") > 0) return 1
      return 0
    }
    function add_flaky(fn,    w) {
      w = "|" fn "|"
      if (index(w, "|FLAKY|") > 0) return fn
      if (fn ~ /\|US招牌$/) {
        sub(/\|US招牌$/, "|FLAKY|US招牌", fn)
        return fn
      }
      if (fn ~ /\|US普通$/) {
        sub(/\|US普通$/, "|FLAKY|US普通", fn)
        return fn
      }
      return fn "|FLAKY"
    }
    function count_zeros(h,    i, c) {
      c = 0
      for (i = 1; i <= length(h); i++) {
        if (substr(h, i, 1) == "0") c++
      }
      return c
    }
    BEGIN {
      WINDOW = 24
      FLAKY_FAILS = 3
      BAN_CONSEC = 3
      BAN_YTCN_CONSEC = 2
      BAN_WINDOW = 6
      STACK_SEC = 21600
      MAX_BAN = 604800
      PAROLE_PASS = 3
      REHAB_PASS = 3
      MIN_SAFE = 4
      PRUNE_SEC = 604800

      hdr_n = 0
      blk_n = 0
      in_blk = 0
      legacy_cnt = 0

      # Load existing ledger if present (supports 7-col v1 and 8-col v2)
      old_n = 0
      while ((getline line < ledger_file) > 0) {
        sub(/\r$/, "", line)
        if (line == "" || substr(line, 1, 1) == "#" || index(line, "base_name\t") == 1) continue
        nc = split(line, cols, "\t")
        if (nc >= 7) {
          k = cols[1]
          # Auto-clean corrupted legacy ghost keys that still carry |GM/|YT/|FLAKY/|US招牌/|US普通 suffixes
          if (k == "" || get_base(k) != k) continue
          if (!(k in old_has)) {
            old_has[k] = 1
            old_order[++old_n] = k
          }
          old_hist[k] = cols[2]
          old_cf[k]   = cols[3] + 0
          old_cp[k]   = cols[4] + 0
          old_st[k]   = cols[5]
          old_qu[k]   = cols[6] + 0
          old_ls[k]   = cols[7] + 0
          if (nc >= 8 && cols[8] ~ /^[0-9]+$/) {
            old_sk[k] = cols[8] + 0
          } else {
            old_sk[k] = (cols[5] == "BAN") ? 1 : 0
          }
        }
      }
      close(ledger_file)
    }
    {
      sub(/\r$/, "", $0)
      if ($0 ~ /^- /) {
        blk_n++
        in_blk = 1
        blk_len[blk_n] = 1
        blk_lines[blk_n, 1] = $0
        blk_nidx[blk_n] = 0
        blk_fn[blk_n] = ""
        blk_bn[blk_n] = ""
        blk_q[blk_n] = ""
        blk_pre[blk_n] = ""
        blk_cl[blk_n] = 0
        blk_ytcn[blk_n] = 0
      } else if (!in_blk) {
        hdr[++hdr_n] = $0
        next
      } else {
        blk_len[blk_n]++
        blk_lines[blk_n, blk_len[blk_n]] = $0
      }

      if (blk_nidx[blk_n] == 0 && $0 ~ /^(-[ \t]+|[ \t]+)name:[ \t]*/) {
        pos = index($0, "name:")
        pre = substr($0, 1, pos + 4) " "
        raw = trim(substr($0, pos + 5))
        q = ""
        if (length(raw) >= 2 && substr(raw, 1, 1) == "\047" && substr(raw, length(raw), 1) == "\047") {
          q = "\047"
          raw = substr(raw, 2, length(raw) - 2)
        } else if (length(raw) >= 2 && substr(raw, 1, 1) == "\"" && substr(raw, length(raw), 1) == "\"") {
          q = "\""
          raw = substr(raw, 2, length(raw) - 2)
        }
        blk_nidx[blk_n] = blk_len[blk_n]
        blk_pre[blk_n] = pre
        blk_q[blk_n] = q
        blk_fn[blk_n] = raw
        bn = get_base(raw)
        blk_bn[blk_n] = bn
        if (is_legacy(bn)) legacy_cnt++
        ytcn = (index(raw, "|YT-CN") > 0) ? 1 : 0
        cl = is_clean(raw)
        blk_ytcn[blk_n] = ytcn
        blk_cl[blk_n] = cl
        if (bn != "") {
          if (!(bn in seen_has)) {
            seen_has[bn] = 1
            seen_order[++seen_n] = bn
            seen_clean[bn] = cl
          } else if (cl == 1) {
            seen_clean[bn] = 1
          }
          if (ytcn == 1) seen_ytcn[bn] = 1
        }
      }
    }
    END {
      if (blk_n <= 0) {
        print "SKIP_EMPTY" > out_sum
        close(out_sum)
        exit 0
      }
      if (legacy_cnt * 2 >= blk_n) {
        printf("SKIP_LEGACY %d %d\n", legacy_cnt, blk_n) > out_sum
        close(out_sum)
        exit 0
      }

      # Combined key order
      all_n = 0
      for (i = 1; i <= seen_n; i++) {
        k = seen_order[i]
        all_keys[++all_n] = k
        all_seen_set[k] = 1
      }
      for (i = 1; i <= old_n; i++) {
        k = old_order[i]
        if (!(k in all_seen_set)) {
          all_keys[++all_n] = k
        }
      }

      out_k_n = 0
      jail_str = ""
      jail_cnt = 0

      for (i = 1; i <= all_n; i++) {
        k = all_keys[i]
        present = (k in seen_has) ? 1 : 0
        passed  = present ? seen_clean[k] : 0
        ytcn    = (k in seen_ytcn) ? 1 : 0

        if (k in old_has) {
          hist = old_hist[k]
          cf   = old_cf[k]
          cp   = old_cp[k]
          st   = old_st[k]
          qu   = old_qu[k]
          ls   = old_ls[k]
          sk   = old_sk[k]
        } else {
          hist = ""
          cf = 0; cp = 0; st = "OK"; qu = 0; ls = now; sk = 0
        }

        if (present) {
          ls = now
        } else if ((now - ls) > PRUNE_SEC && now >= qu) {
          continue
        }

        hist = hist (passed ? "1" : "0")
        if (length(hist) > WINDOW) hist = substr(hist, length(hist) - WINDOW + 1)
        fails = count_zeros(hist)

        if (passed) {
          cf = 0
          cp++
        } else {
          cp = 0
          cf++
        }

        if (st == "BAN") {
          if (now < qu) {
            if (!passed) {
              stacked = qu + STACK_SEC
              cap = now + MAX_BAN
              if (stacked > cap) stacked = cap
              qu = stacked
              rem = qu - now
              if (rem >= 259200 && sk < 3) sk = 3
              else if (rem >= 86400 && sk < 2) sk = 2
            } else if (cp >= PAROLE_PASS) {
              # Early parole: 3 consecutive clean hours in jail -> release to FLAKY probation
              st = "FLAKY"
              qu = 0
              cp = 1
            }
          } else {
            if (passed) {
              st = "FLAKY"
              qu = 0
              cp = 1
            } else {
              sk++
              qu = now + strike_dur(sk)
            }
          }
        } else {
          if (cf >= BAN_CONSEC || (ytcn && cf >= BAN_YTCN_CONSEC) || (fails >= BAN_WINDOW && !passed)) {
            sk++
            st = "BAN"
            qu = now + strike_dur(sk)
          } else if (st == "FLAKY") {
            if (cp >= REHAB_PASS && fails < BAN_WINDOW) {
              st = "OK"
              sk = 0
            }
          } else {
            if (!passed && (ytcn || fails >= FLAKY_FAILS)) {
              st = "FLAKY"
            }
          }
        }

        new_st[k] = st
        out_k_order[++out_k_n] = k
        out_hist[k] = hist; out_cf[k] = cf; out_cp[k] = cp
        out_st[k] = st; out_qu[k] = qu; out_ls[k] = ls; out_sk[k] = sk

        if (st == "BAN") {
          jail_cnt++
          rem_h = (qu > now) ? (qu - now) / 3600.0 : 0.0
          item = sprintf("%s(s%d,%.1fh)", k, sk, rem_h)
          jail_str = (jail_str == "") ? item : (jail_str ", " item)
        }
      }

      # Safety circuit breaker (MIN_SAFE = 4)
      total_clean = 0
      kept_clean = 0
      for (b = 1; b <= blk_n; b++) {
        if (blk_cl[b]) {
          total_clean++
          bst = (blk_bn[b] != "" && (blk_bn[b] in new_st)) ? new_st[blk_bn[b]] : "OK"
          if (bst != "BAN") kept_clean++
        }
      }
      bypass = (kept_clean < MIN_SAFE) ? 1 : 0

      # Write out_yaml
      for (i = 1; i <= hdr_n; i++) print hdr[i] > out_yaml
      c_ok = 0; c_flaky = 0; c_ban = 0; written = 0
      for (b = 1; b <= blk_n; b++) {
        bst = (blk_bn[b] != "" && (blk_bn[b] in new_st)) ? new_st[blk_bn[b]] : "OK"
        if (bst == "BAN" && !bypass) {
          c_ban++
          continue
        }
        if (bst == "FLAKY" || (bst == "BAN" && bypass)) {
          c_flaky++
          tagged = add_flaky(blk_fn[b])
          for (j = 1; j <= blk_len[b]; j++) {
            if (j == blk_nidx[b] && blk_fn[b] != "") {
              printf("%s%s%s%s\n", blk_pre[b], blk_q[b], tagged, blk_q[b]) > out_yaml
            } else {
              print blk_lines[b, j] > out_yaml
            }
          }
        } else {
          c_ok++
          for (j = 1; j <= blk_len[b]; j++) print blk_lines[b, j] > out_yaml
        }
        written++
      }
      close(out_yaml)

      # Write out_tsv
      printf("base_name\thistory24\tconsec_fail\tconsec_pass\tstatus\tquarantine_until\tlast_seen\tstrikes\n") > out_tsv
      for (i = 1; i <= out_k_n; i++) {
        k = out_k_order[i]
        printf("%s\t%s\t%d\t%d\t%s\t%d\t%d\t%d\n", k, out_hist[k], out_cf[k], out_cp[k], out_st[k], out_qu[k], out_ls[k], out_sk[k]) > out_tsv
      }
      close(out_tsv)

      if (jail_str == "") jail_str = "none"
      bstr = bypass ? "true" : "false"
      printf("OK %d [%s] total=%d clean=%d ok=%d flaky=%d banned=%d jailed_all=%d bypass=%s | jail: %s\n",
             written, ts, blk_n, total_clean, c_ok, c_flaky, c_ban, jail_cnt, bstr, jail_str) > out_sum
      close(out_sum)
    }
    ' "$ALL_YAML" || {
      rm -f "$OUT_YAML" "$OUT_TSV" "$OUT_SUM"
      echo "[reputation] WARN: awk pass failed, kept original all.yaml"
      return 0
    }

  if [ ! -f "$OUT_SUM" ]; then
    rm -f "$OUT_YAML" "$OUT_TSV"
    return 0
  fi

  SUM_LINE=$(cat "$OUT_SUM")
  rm -f "$OUT_SUM"

  case "$SUM_LINE" in
    SKIP_LEGACY*)
      rm -f "$OUT_YAML" "$OUT_TSV"
      echo "[reputation] Detected legacy numbered nodes, skipping ledger until rename-node: false"
      return 0
      ;;
    SKIP_EMPTY*)
      rm -f "$OUT_YAML" "$OUT_TSV"
      return 0
      ;;
    OK\ *)
      WRITTEN_CNT=$(printf '%s' "$SUM_LINE" | "$AWK_BIN" '{print $2}')
      MSG_BODY="${SUM_LINE#OK ${WRITTEN_CNT} }"
      if [ "${WRITTEN_CNT:-0}" -gt 0 ] && [ -f "$OUT_YAML" ]; then
        mv -f "$OUT_YAML" "$ALL_YAML"
      else
        rm -f "$OUT_YAML"
      fi
      [ -f "$OUT_TSV" ] && mv -f "$OUT_TSV" "$LEDGER"

      echo "[reputation] ${MSG_BODY}"
      # Append capped reputation.log (max 200 lines)
      printf '%s\n' "$MSG_BODY" >> "$REP_LOG"
      if [ -f "$REP_LOG" ]; then
        tail -n 200 "$REP_LOG" > "${REP_LOG}.tmp.$$" 2>/dev/null && mv -f "${REP_LOG}.tmp.$$" "$REP_LOG"
      fi
      ;;
  esac
}

run_reputation_awk || echo "[reputation] WARN: reputation pass skipped, kept original all.yaml"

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
