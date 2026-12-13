# Subs-Check-Pro (Kunlun-Sentinel) Android Root 模块

专为 **Android 16 + Root（Magisk / KernelSU / APatch）** 打造的系统级 `subs-check-pro` 守护模块，与 `lanyi233/Sub-Store-Module` 和 `Kunlun-Sentinel-Android.yaml`（`liuran001/mihomo` eBPF 核心）无缝协作，彻底解决普通 App 在澎湃 OS 等系统上被杀后台的问题。

## 核心特性

- **系统级守护进程**：开机自启（等待 Sub-Store `127.0.0.1:3001` 就绪后拉起），不占桌面图标，比带 WebView 的 GUI App 更省内存。
- **低权限隔离 + eBPF 精准防回环**：以专属 **`UID 3003 / GID 3003 (AID_INET)`** 运行（严格 `< AID_APP_START(10000)`，豁免 Android 16 / 澎湃 OS `netd` eBPF 防火墙拦截），配合 `Kunlun-Sentinel-Android.yaml` 内 `ebpf-in.local.exclude-uid: [3003]` 在内核层零回环直连探测，绝不误放行其他 Root 进程。
- **仅监听本机回环**：默认绑定 `127.0.0.1:8199`，不向局域网暴露端口。
- **测完 1 秒实时热更新 Mihomo / BoxProxy（`v1.0.3+`）**：内置 `notify_mihomo.sh`（自动挂载 `callback-script`），每次整点或手动测速落盘后 1 秒内调用本机 REST API 热重载 `团子美区纯净` 节点池（不重启核心、不断流，0 节点时自动跳过保底）。
- **跨升级保留配置**：重刷或在线更新模块时，绝不覆盖您的 `/data/local/subs-check-pro/config/config.yaml`（`v1.0.3+` 仅在缺失 `callback-script` 时安全追加一行）。

## 安装与使用

1. 从本仓库 **Releases** 下载最新版 `Kunlun-SubsCheckPro-Module-vX.Y.Z.zip`；
2. 在 Magisk / KernelSU / APatch 管理器中刷入模块并重启手机（之后可卸载原有的 `subs-free` App）；
3. 浏览器打开管理面板：`http://127.0.0.1:8199/admin`（默认密码 `KunlunCheck888`）；
4. 纯净订阅地址（已接入 `Kunlun-Sentinel-Android.yaml` `v2.1.0+`）：`http://127.0.0.1:8199/sub/KunlunAI/all.yaml`。

## 未来如何更新？

1. **核心自动更新（零操作）**：配置已默认开启 `update: true` + 每周一 05:00 通过 `https://gh-proxy.org/` 自动升级官方 `sinspired/subs-check-pro` 最新版；
2. **核心随时一键手动更新**：在手机终端执行：
   ```sh
   su -c sh /data/adb/modules/subs_check_pro/scripts/update_core.sh
   ```
3. **模块本身在线更新**：已配置 `updateJson` 指向本仓库，后续模块脚本有更新时，Magisk / KernelSU / APatch 管理器会直接提示一键更新（不会覆盖你的 `config.yaml`）。

## 常用控制命令

```sh
su -c sh /data/adb/modules/subs_check_pro/scripts/control.sh status
su -c sh /data/adb/modules/subs_check_pro/scripts/control.sh restart
su -c sh /data/adb/modules/subs_check_pro/scripts/control.sh stop
```
