# Subs-Check-Pro Module Changelog

## v1.0.9 (2026-12-20)
- **小黑屋升级为「v3 防误杀平衡版」（彻底根治手机休眠/弱网把全部好节点误关进牢的问题）**：
  - **区分明确送中与偶发超时**：普通超时入狱门槛放宽至 **连续 3 轮失败** 或 **24 轮累计 `>= 6` 次**（`FLAKY` 门槛 `>= 3` 次）；明确测出 `|YT-CN` 送中仍保持 **1 次即标 `|FLAKY`、连败 2 轮立刻严判入狱**；
  - **新增「在狱连稳 3 轮提前特赦」**：在狱期间若节点被机场修好并连续 3 轮测通纯净，立刻提前假释为 `|FLAKY`（再连稳 2 轮即彻底洗白回 `OK` 并清零累犯次数），彻底杜绝 90%+ 健康的黄金节点因旧账被关几十小时；真正长期送中的毒节点因测不通仍会被死锁至 72h~168h；
- **默认开启网络拥塞防护 `net-guard: true`**，并将手机端 `max-latency` 默认放宽回 `0`（覆盖升级自动迁移 `net-guard`、`max-latency: 2500 -> 0` 及补齐国内加密 DoH `nameserver`）。

## v1.0.8 (2026-12-17)
- **自动清洗旧版残留的带尾标幽灵账本键**：`notify_mihomo.sh` 读取 `reputation.tsv` 时自动过滤仍携带 `|US招牌` / `|US普通` / `|GM` / `|YT` / `|FLAKY` 尾标的旧版 `v1.0.5` 残留条目（`get_base(k) != k`），彻底根除 `reputation.log` 中 `jailed_all` 被旧幽灵键持续刷长的问题，下轮巡检自动还原清爽真实的关押名单。

## v1.0.7 (2026-12-16)
- **优化节点池质量（配合 Mihomo Smart 减少卡顿，零额外流量/零误杀）**：
  - 开启 **`drop-bad-cf-nodes: true`**：测活阶段直接剔除连不通 Cloudflare CDN（`cp.cloudflare.com/generate_204`）的残废节点；
  - 设置 **`max-latency: 2500`**（2500ms 测活冷握手硬延迟红线）：复用测活请求零额外开销，精准拦截 3 秒以上假活龟速节点，同时给 200ms 黄金线晚高峰冷握手留足余量，避免误杀；
  - **覆盖升级自动无损迁移**：刷入 `v1.0.7` 时，`customize.sh` 会自动把已有 `/data/local/subs-check-pro/config/config.yaml` 中的 `max-latency: 0` → `2500` 与 `drop-bad-cf-nodes: false` → `true`，无需手动改配置。

## v1.0.6 (2026-12-16)
- **Android 原生 `/system/bin/awk` 单次高速引擎（提速 300 倍）**：将 `notify_mihomo.sh` 由多次子进程 fork 的纯 `sh` 查表重写为严格 POSIX `awk` 单次扫描，回调耗时从锁屏 14~80 秒降至 **`< 0.1` 秒**，大幅省电；
- **升级为「严格阶梯加刑 + 在狱叠加 + 7 天封顶」小黑屋规则**（兼容平滑升级旧版 7 列 `reputation.tsv` 至 8 列）：
  - 明确送中（`|YT-CN`）**1 次**或 24 轮失败 `>= 2` 次立刻挂 `|FLAKY`（Smart 权重 `x0.5`）；
  - 入狱门槛收紧为 **连败 `>= 2` 轮** 或 **24 轮累计 `>= 4` 次**，累犯阶梯加刑：**第 1 次 6h → 第 2 次 24h → 第 3 次及以上 72h**；
  - **在狱复检继续叠加**：关押期间每多检测到 1 轮送中/失败，剩余刑期直接叠加 **`+6h`**（上限封顶 **7 天 / 168h**）；在狱恢复正常则不提前放行但停止加刑；
  - 刑满放行后进入 `|FLAKY` 考察期，需**连续稳过 5 轮**才彻底洗白并清零累犯次数；
  - 保持 **保底 4 节点安全熔断**；
- **新增独立战绩日志 `/data/local/subs-check-pro/logs/reputation.log`**（自动保留最近 200 行，每轮记录 `ok/flaky/banned` 及每个在狱节点的累犯档位与剩余小时数）。

## v1.0.5 (2026-12-16)
- **新增「24 轮节点信誉账本 + 6h 小黑屋隔离 + Smart 软降权」双层闭环**（纯 POSIX `sh` 实现，零额外进程与 `/data/adb` 依赖，账本保存于 `/data/local/subs-check-pro/output/stats/reputation.tsv`）：
  - **🟡 抖动降权**：24 轮内累计失败/送中 `>= 2` 次自动在 `|US招牌` 前追加 `|FLAKY`，配合 `Kunlun-Sentinel-Android.yaml` `v2.1.6` 原生 `policy-priority: 'FLAKY:0.5'` 权重减半，连续稳过 3 轮自动洗白恢复；
  - **🔴 6h 小黑屋**：连续失败/送中 `>= 3` 轮或 24 轮累计 `>= 6` 次自动从 `all.yaml` 原子剔除隔离 6 小时，到期自动进入考察期（`|FLAKY`）；
  - **🛡️ 保底 4 节点熔断**：若剔除小黑屋后可用纯净节点少于 **4 个**，自动暂停小黑屋剔除（降权保留兜底），绝不因机场大面积波动断网；
  - 7 天未出现的失效旧节点自动清理出账本；兼容旧版 `rename-node: true` 时自动安全跳过不误写。

## v1.0.4 (2026-12-16)
- **保留机场原始节点名（`rename-node: false`），保 Mihomo Smart 打分永久不串台**：
  - 经上游源码 `check.go:290` / `rename.go:56-61` 核验，开启 `rename-node: true` 后每小时乱序并发测速会清零计数器并重新分配 `US_1/US_2...`，导致同一名字跨小时对应不同物理服务器、污染 Smart `cache.db` 历史画像并使手动锁定暗中换机；
  - 默认配置切换为 `rename-node: false`（覆盖升级时自动将已有配置里的 `rename-node: true` 无损迁移为 `false`），永久保留机场原名并输出 `|GM-US|YT-US|US招牌` 格式（配套 `Kunlun-Sentinel-Android.yaml` `v2.1.5`）；
- **内置核心升级至官方 `sinspired/subs-check-pro v3.6.4`**（`Linux_aarch64` 静态二进制，SHA256 校验通过）。

## v1.0.3 (2026-12-13)
- **新增「测完 1 秒自动热刷新 BoxProxy / Mihomo」回调机制**：内置 `/data/local/subs-check-pro/scripts/notify_mihomo.sh` 并接入 `subs-check-pro` 原生 `callback-script`；每次检测完成落盘 `all.yaml` 且 `SUCCESS_COUNT > 0` 时，自动清除继承的代理环境变量并通过本机 Mihomo REST API（`PUT 127.0.0.1:9090/providers/proxies/团子美区纯净`）秒级热重载，不重启核心、不断连接；若某次异常测出 `0` 节点则自动跳过不误刷
- 覆盖升级时保留用户现有 `config.yaml`，并在未设置 `callback-script` 时自动追加，无需手动改配置
- 回调脚本部署于 `/data/local/subs-check-pro/scripts/`（属主 `3003:3003`），支持 `curl` 与 Android 内置 `/system/bin/toybox nc` 双引擎，零 `/data/adb` 权限依赖

## v1.0.2 (2026-12-13)
- **修复 Android 16 / 澎湃 OS 检测全部 0 节点（0 B 流量 / 全部超时）**：原 `UID 29999` 落在 `>= AID_APP_START (10000)` 区间且非 `PackageManager` 注册 App，会被 Android `netd` / `TrafficController` eBPF 出站防火墙（`uid_owner_map` / `uid_permission_map`）静默丢弃所有外网非回环数据包；现切换为系统级 **`UID 3003 / GID 3003 (AID_INET)`**（满足 `is_system_uid(3003) == true` 且无任何其他进程占用该 UID），配合 `Kunlun-Sentinel-Android.yaml` `v2.1.2` 的 `exclude-uid: [3003]` 彻底恢复直连探测
- `action.sh` 新增 `UID 3003` 外网直连连通性快速自检，点击管理器 Action 即可实时确认外网畅通
- 默认配置模板补充 `nameserver` 国内加密 DoH 与 `cron-expression: '0 * * * *'`、`timeout: 8000`、`update-on-startup: false`

## v1.0.1 (2026-12-12)
- 修复 `setuidgid 29999:3003` 执行 `Permission denied`：Android `/data/adb` 父目录默认权限为 `0700 (root:root)`，导致非 root UID 无法穿越该目录；现将运行与数据目录迁移至标准可穿越路径 `/data/local/subs-check-pro`（不触碰 `/data/adb` 权限，安全无风险）
- 覆盖安装自动迁移并清理 v1.0.0 遗留的 `/data/adb/subs-check-pro` 目录并保留配置

## v1.0.0 (2026-12-12)
- 首个正式版本，内置官方 `sinspired/subs-check-pro` `v3.6.3` (`Linux_aarch64` 纯静态二进制，SHA256 校验通过)
- 适配 Magisk / KernelSU / APatch 开机自启系统级守护进程，彻底摆脱小米澎湃 OS 杀后台问题
- 以低权限专属 `UID 29999 / GID 3003 (AID_INET)` 运行，配合 Mihomo `ebpf-in.local.exclude-uid: [29999]` 内核层精准防回环
- 自动配置 Android 16 Conscrypt CA 证书路径（`SSL_CERT_DIR`）与可写 `TMPDIR`
- 支持双重未来更新：内核每周自动热更新（及 `scripts/update_core.sh` 一键手动更新）+ 模块 `updateJson` 在线升级（保留现有 `config.yaml` 不覆盖）
