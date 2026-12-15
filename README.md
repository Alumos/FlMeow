<div align="center">

<img src="assets/images/icon.png" alt="FlMeow Logo" width="112" />

# FlMeow Pre（Concord Rust 内核）

**FlClash Pre 跨平台外壳 × Concord Rust 高性能内核 × Miu v2 / Snell v6 / AnyTLS+REALITY × 妙妙屋X 主控直连 & 喵窝组网**

原生 Rust 异步内核带来更低内存占用与零 GC 抖动，同时完整支持妙妙屋X 协议生态、HTTPS MITM 模块、系统代理与虚拟网卡（TUN），开源无广告。

**简体中文** · [English](README_EN.md)

[![Pre-release](https://img.shields.io/github/v/release/Alumos/FlMeow?include_prereleases&style=flat-square&logo=github&label=Pre-release&color=6366F1)](https://github.com/Alumos/FlMeow/releases)
[![Downloads](https://img.shields.io/github/downloads/Alumos/FlMeow/total?style=flat-square&logo=github&label=Downloads&color=8B5CF6)](https://github.com/Alumos/FlMeow/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/Alumos/FlMeow/build.yaml?branch=pre&style=flat-square&logo=githubactions&logoColor=white&label=CI%20pre)](https://github.com/Alumos/FlMeow/actions/workflows/build.yaml)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20macOS%20%7C%20Windows-0EA5E9?style=flat-square)](https://github.com/Alumos/FlMeow/releases)
[![License](https://img.shields.io/github/license/Alumos/FlMeow?style=flat-square&label=License&color=10B981)](LICENSE)

[核心特性](#核心特性) · [路线对比](#路线对比) · [下载安装](#下载安装) · [快速上手](#快速上手) · [常见问题](#常见问题) · [开源致谢](#开源致谢)

</div>

---

## FlMeow Pre 是什么

**FlMeow Pre** 是 `Alumos/FlMeow` 的 `pre` 分支预发布线，基于 [FlClash (`pre`)](https://github.com/chen08209/FlClash) 与开源 Rust 内核 [Concord](https://github.com/concord-net/concord) 构建，通过独立内核分支 [`Alumos/concord`](https://github.com/Alumos/concord)（`flmeow` 分支）将妙妙屋X 生态的核心传输协议原生移植为 **Safe Rust** 实现。

> [!NOTE]
> FlMeow Pre 使用完全独立的包名（`com.alumos.flmeow.pre`）、二进制名（`FlMeowPre` / `FlMeowPreCore`）、Windows Helper 服务（`FlMeowPreHelperService`）、安装包 GUID 与数据目录，**可与原版 FlClash 及 Go 内核版 FlMeow（`main` 分支）同机共存、互不覆盖**。

## 核心特性

- **纯 Rust 高性能 Concord 内核（[`Alumos/concord@flmeow`](https://github.com/Alumos/concord)）**
  - **Miu v2 原生 Rust 实现（`concord-miu` + `concord-proxy`）**：完整支持外层 TLS 1.3（TLS / uTLS / REALITY / ECH）、9 种帧协议、HKDF-SHA256 派生去特征（含每通道随机 nonce 与小包整形表）、通道池（热池、服务端空闲协商、`min-idle-session` 突发预热、坏通道 64KB 透明重放）、UoT v2 UDP 以及 `raw=1` 内层 TLS 裸段透传。
  - **Snell v6 & AnyTLS + REALITY**：Snell v6 通过 `sing-snell` 黄金向量交叉验证；AnyTLS 放开 `reality-opts` 解析与安全模式互斥校验。
  - **Concord 原生增强能力**：原生用户态 TUN 协议栈（CUBIC / Reno / BBR）、HTTPS MITM 模块（兼容 Surge / Loon / Quantumult X / Stash 模块与 QuickJS 脚本）、Native Tailscale Mesh。
- **妙妙屋X（MiaomiaowuX）主控直连**
  - 支持账号密码、2FA / 恢复码登录，以及 **扫码 / `miaomiaowu://login` 深链登录**；
  - 采用 **Ed25519 证书验签 + X25519 / HKDF-SHA256 / ChaCha20-Poly1305** 端到端加密通道（强制直连与 DoH 兜底）；
  - 支持加密实时推送 `/api/secure/ws`，收到 `subscription_changed` 自动刷新订阅；
  - 默认使用 MeowX 兼容订阅 UA，遇到返回分享链接的普通机场自动回退 `clash.meta`（设置页可随时切换）。
- **喵窝（MeowNest）一键接入**
  - 登录主控后一键 enroll 拿到 Headscale 控制地址与一次性密钥，自动接管到 Concord 原生 `mesh.tailscale`（天然先于代理模式与规则接管 tailnet 地址与 MagicDNS），并支持 `accept-inbound` 反向入站转接。

## 路线对比

| 特性维度 | FlClash Pre（原版） | FlMeow `main`（Go） | **FlMeow Pre（Rust）** |
| --- | :---: | :---: | :---: |
| 底层内核 | Concord（Rust） | `meowx-core`（Go） | **`Alumos/concord`（Rust）** |
| Miu v2（去特征 + 通道池 + 裸段） | — | ✅ | **✅（Safe Rust）** |
| Snell v6 / AnyTLS + REALITY | 部分（AnyTLS 无 REALITY） | ✅ | **✅** |
| 原生 HTTPS MITM 模块 | ✅ | — | **✅** |
| 妙妙屋X 主控加密直连 / 扫码 / WS 实时刷新 | — | 主控登录 | **✅** |
| 喵窝（Headscale）Mesh 组网 | 手动配置 | 独立配置注入 | **✅（一键接入原生 Mesh）** |
| 三端同机共存 | — | 与 FlClash 共存 | **✅（与 FlClash & FlMeow main 均共存）** |

## 下载安装

前往 [GitHub Releases](https://github.com/Alumos/FlMeow/releases) 查找最新的 **`v*-rs.*`** Pre-release，下载对应平台的 `FlMeow-Pre-*` 安装包：

| 平台 | 系统要求 | 安装包 | 说明 |
| --- | --- | --- | --- |
| **Android** | Android 7.0+ | `FlMeow-Pre-*-android-arm64.apk`<br>`FlMeow-Pre-*-android-armv7.apk`<br>`FlMeow-Pre-*-android-amd64.apk` | 现代手机选 `arm64` |
| **macOS** | macOS 12+ | `FlMeow-Pre-*-macos-arm64.dmg`<br>`FlMeow-Pre-*-macos-amd64.dmg` | Apple Silicon 选 `arm64`，Intel 选 `amd64` |
| **Windows** | Windows 10 / 11 | `FlMeow-Pre-*-windows-amd64-setup.exe`<br>`FlMeow-Pre-*-windows-amd64-portable.zip` | 推荐安装版 `.exe`，免安装选 `.zip` |

> [!TIP]
> 支持 `flmeowpre://install-config?url=<URL>`、`clash://`、`clashmeta://` 订阅导入深链，以及 `miaomiaowu://login?host=...&code=...` 主控快捷登录深链。

## 快速上手

1. **登录主控或导入订阅**：在「工具 → 妙妙屋X」登录主控（支持账密 / 2FA / 扫码深链）一键导入订阅，或直接粘贴订阅链接。
2. **开启代理 / TUN**：在仪表盘启动核心，按需开启系统代理或虚拟网卡（TUN）。
3. **开启喵窝**：在妙妙屋X 账号页一键打开「喵窝」，随后可在系统自带的 Tailscale 页面查看本机 `100.x` 地址与设备路径。

## 常见问题

<details>
<summary>macOS 提示“已损坏”或无法打开未公证应用？</summary>

由于暂无 Apple Developer 公证证书，拖入 `/Applications` 后在终端执行一次放行命令即可：

```zsh
xattr -dr com.apple.quarantine /Applications/FlMeowPre.app
```

</details>

<details>
<summary>Windows SmartScreen 拦截或提示风险？</summary>

开源构建暂未购买 EV 代码签名证书。弹窗时点击 **更多信息 → 仍要运行**；如开启了 Windows 智能应用控制拦截未签名的 `FlMeowPreCore.exe`，可参考应用内提示调整策略。

</details>

<details>
<summary>关于默认订阅 User-Agent 的合规说明</summary>

FlMeow Pre 底层已原生实现 Miu v2、Snell v6 与 AnyTLS+REALITY，默认携带 `MeowX/` 兼容 UA 以便向你自建或已获授权的妙妙屋X 主控请求对应协议节点；可在设置页随时切回标准 UA，遇到仅认 `clash` 关键字的普通机场会自动回退 `clash.meta` 重试。

</details>

## 开源致谢

本项目基于 **GPL-3.0-or-later** 开源发布，谨向以下上游项目致谢：

- [FlClash](https://github.com/chen08209/FlClash) & [prism_ui](https://github.com/chen08209/prism_ui)
- [Concord](https://github.com/concord-net/concord)
- [meowx-core](https://github.com/mmwx-group/meowx-core) & [meowC](https://github.com/mmwx-group/meowC)
- [sing-snell](https://github.com/sagernet/sing-snell)
