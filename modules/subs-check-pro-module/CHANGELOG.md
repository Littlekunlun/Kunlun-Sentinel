# Subs-Check-Pro Module Changelog

## v1.0.0 (2026-12-12)
- 首个正式版本，内置官方 `sinspired/subs-check-pro` `v3.6.3` (`Linux_aarch64` 纯静态二进制，SHA256 校验通过)
- 适配 Magisk / KernelSU / APatch 开机自启系统级守护进程，彻底摆脱小米澎湃 OS 杀后台问题
- 以低权限专属 `UID 29999 / GID 3003 (AID_INET)` 运行，配合 Mihomo `ebpf-in.local.exclude-uid: [29999]` 内核层精准防回环
- 自动配置 Android 16 Conscrypt CA 证书路径（`SSL_CERT_DIR`）与可写 `TMPDIR`
- 支持双重未来更新：内核每周自动热更新（及 `scripts/update_core.sh` 一键手动更新）+ 模块 `updateJson` 在线升级（保留现有 `config.yaml` 不覆盖）
