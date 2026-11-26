<div align="center">

<img src="docs/logo.png" alt="FlMeow Logo" width="128" />

# FlMeow

**FlClash 跨平台外壳 × meowx-core 内核 × 妙妙屋X 主控直连 & 喵窝组网**

保留 FlClash 原生界面、系统代理与虚拟网卡（TUN），原生支持 Miu / AnyTLS + REALITY / Snell v6 协议与喵窝 Mesh 组网，开源无广告。

**简体中文** · [English](README_EN.md)

[![Release](https://img.shields.io/github/v/release/Alumos/FlMeow?include_prereleases&style=flat-square&logo=github&label=Release&color=6366F1)](https://github.com/Alumos/FlMeow/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Alumos/FlMeow/total?style=flat-square&logo=github&label=Downloads&color=8B5CF6)](https://github.com/Alumos/FlMeow/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Alumos/FlMeow/build.yaml?style=flat-square&logo=githubactions&logoColor=white&label=CI%20Build)](https://github.com/Alumos/FlMeow/actions/workflows/build.yaml)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20macOS%20%7C%20Windows-0EA5E9?style=flat-square)](https://github.com/Alumos/FlMeow/releases/latest)
[![License](https://img.shields.io/github/license/Alumos/FlMeow?style=flat-square&label=License&color=10B981)](LICENSE)

[核心特性](#核心特性) · [版本对比](#版本对比) · [下载安装](#下载安装) · [快速上手](#快速上手) · [系统架构](#系统架构) · [常见问题](#常见问题) · [开发文档](docs/DEVELOPMENT.md)

</div>

---

## FlMeow 是什么

**FlMeow** 基于 [FlClash](https://github.com/chen08209/FlClash) 构建，完整保留其精致的跨平台界面（`prism_ui`）、系统代理与虚拟网卡（TUN）实现，并将底层内核替换为 [meowx-core](https://github.com/mmwx-group/meowx-core)（同步移植全部 FlClash 内核补丁），同时内建 **妙妙屋X（MiaomiaowuX）主控直连** 与 **喵窝（MeowNest）组网开关**。

> [!NOTE]
> FlMeow 使用独立的包名、内核二进制、Helper 服务名、IPC 管道 / Socket 与数据目录，**可与原版 FlClash 同机安装与运行，互不冲突**。

## 核心特性

- **完整保留 FlClash 体验与平台层**：沿用 `prism_ui` 跨平台界面（Material You 动态取色、浅色/深色主题、连续超椭圆圆角、自适应布局、配置编辑器、覆写脚本、WebDAV 备份、连接/DNS/日志实时视图），100% 保留三端 **系统代理** 与 **虚拟网卡（TUN）**：
  - **Android**：原生 Kotlin `VpnService` + 分应用代理 + 快捷设置磁贴
  - **macOS**：setuid Core 虚拟网卡 + 自动权限回收（`ownership_unix.go`）
  - **Windows**：独立 Rust 提权服务 `FlMeowHelperService`（校验调用方进程 SID 与编译期 `CORE_SHA256`）
- **meowx-core 内核加持**：基于 [`Alumos/meowx-core`](https://github.com/Alumos/meowx-core)（`flmeow` 分支，同步 [mmwx-group/meowx-core](https://github.com/mmwx-group/meowx-core) 并集成全部 FlClash 补丁），原生支持 **Miu**、**AnyTLS + REALITY**、**Snell v6** 及 **`priority-rules`**，同时完整兼容标准 mihomo 协议与配置体系。
- **开箱即用的 MeowX 兼容订阅 UA**：默认订阅与内核 `global-ua` 使用 `mihomo/1.19.0 MeowX/0.5.5 (<平台>)`，无需额外配置即可从妙妙屋X 主控拉取 Miu 等私有协议节点；遇到仅识别通用 UA 的机场返回分享链接时自动回退至 `clash.meta` 重试，且可在设置页随时切回标准 UA。
- **内置妙妙屋X（MiaomiaowuX）主控直连**：支持直接输入主控地址、账号、密码与 **2FA / 恢复码** 登录；通信采用 **Ed25519 证书验签 + X25519 / HKDF-SHA256 / ChaCha20-Poly1305 端到端加密 RPC**（强制直连、严格校验 TLS 证书并支持 DoH 兜底，会话凭据与备份归档严格隔离），支持一键拉取并导入「我的订阅」。
- **内置喵窝（MeowNest）Mesh 组网开关**：一键向主控入网并自动注入 `type: tailscale` 出站、MagicDNS、TUN 路由裁剪与 **`priority-rules`**；在 **规则 / 全局 / 直连** 三种代理模式下均可稳定互访 `100.64.0.0/10` 组网设备，并实时展示本机 `100.x` IP 与连接状态。

## 版本对比

| 特性维度 | FlClash（原版） | MeowX 官方（meowC） | **FlMeow** |
| --- | :---: | :---: | :---: |
| 底层内核 | Clash.Meta（mihomo） | `meowx-core` | **`meowx-core` + FlClash 补丁** |
| Miu / AnyTLS + REALITY / Snell v6 | — | ✅ | **✅** |
| `priority-rules` 高优规则 | — | ✅ | **✅** |
| 界面外壳 | FlClash `prism_ui` | MeowX 定制 UI | **FlClash `prism_ui`** |
| 三端系统代理 & TUN（VpnService / setuid / Helper） | ✅ | ✅ | **✅（100% 沿用 FlClash）** |
| 覆写脚本 / 内置编辑器 / WebDAV 备份 | ✅ | 部分 | **✅** |
| 默认 MeowX 兼容订阅 UA（含 `clash.meta` 回退） | — | ✅ | **✅（设置可切换）** |
| 妙妙屋X 主控加密直连登录 & 一键导订阅 | — | ✅ | **✅** |
| 喵窝（MeowNest）内置组网开关 | — | ✅ | **✅** |
| 与原版 FlClash 同机共存 | — | ✅ | **✅（独立包名与服务）** |

## 下载安装

前往 [GitHub Releases](https://github.com/Alumos/FlMeow/releases/latest) 获取最新版本的安装包与校验信息：

| 平台 | 系统要求 | 架构与安装包格式 | 选型建议 | 获取方式 |
| --- | --- | --- | --- | --- |
| **Android** | Android 7.0+ | `arm64-v8a` APK<br>`armeabi-v7a` APK<br>`x86_64` APK<br>`universal` APK | 绝大多数现代手机选择 `arm64-v8a`；不确定设备架构可选 `universal` | [Releases 下载](https://github.com/Alumos/FlMeow/releases/latest) |
| **macOS** | macOS 12+ | Apple Silicon（`arm64`）`.dmg`<br>Intel（`x64`）`.dmg` | M1 / M2 / M3 / M4 芯片选 `arm64`，Intel Mac 选 `x64` | [Releases 下载](https://github.com/Alumos/FlMeow/releases/latest) |
| **Windows** | Windows 10 / 11 | `x64` 安装版（`.exe`）<br>`x64` 便携版（`.zip`） | 日常使用推荐 `.exe` 安装版；免安装或 U 盘携带选 `.zip` | [Releases 下载](https://github.com/Alumos/FlMeow/releases/latest) |

> [!TIP]
> 支持通过 `flmeow://install-config?url=<URL编码订阅链接>` 一键导入订阅，同时兼容 `clash://` 与 `clashmeta://` 深链协议。

## 快速上手

1. **连接主控或导入订阅**
   打开应用内的 **妙妙屋X 主控** 入口，输入主控地址、账号与密码（支持 2FA / 恢复码）登录后，一键导入「我的订阅」；也可以直接粘贴任意订阅链接，FlMeow 默认以 MeowX 兼容 UA 拉取配置，并对通用机场自动回退至 `clash.meta`。
2. **开启系统代理或虚拟网卡（TUN）**
   在仪表盘启动核心后，日常浏览可开启 **系统代理**；如需接管终端、游戏、原生 SSH 或全局应用流量，推荐开启 **虚拟网卡（TUN）** 模式。
3. **一键开启喵窝（MeowNest）**
   登录妙妙屋X 主控后，直接打开 **喵窝** 开关即可自动完成设备入网、Tailscale 出站与 `priority-rules` 注入，在规则 / 全局 / 直连模式下均可无缝访问 `100.x` 设备与 MagicDNS 域名。

## 系统架构

```mermaid
flowchart LR
  subgraph UI["UI 外壳层（FlClash prism_ui）"]
    U1["订阅 / 代理 / 连接 / 设置"]
    U2["妙妙屋X 主控账号 & 我的订阅"]
    U3["喵窝（MeowNest）开关与状态"]
  end

  subgraph Dart["Dart 业务层"]
    D1["PanelClient（Ed25519 + X25519/ChaCha20-Poly1305 直连 RPC）"]
    D2["订阅拉取（MeowX UA + clash.meta 自动回退）"]
    D3["配置改写管线 & MeshInjection（Tailscale + priority-rules + DNS/TUN）"]
  end

  subgraph Core["FlMeowCore（Go）"]
    C1["core/*.go 统一 JSON-RPC 桥接（含 meow.tailscaleStatus）"]
    C2["Alumos/meowx-core@flmeow（Miu / AnyTLS+REALITY / Snell v6 / priority-rules）"]
  end

  subgraph Platform["平台层（100% 沿用 FlClash）"]
    P1["桌面系统代理 / 托盘 / IPC（plugins/rust_api）"]
    P2["Android TUN（Kotlin VpnService + gomobile AAR）"]
    P3["macOS TUN（setuid Core + ownership_unix.go）"]
    P4["Windows TUN（FlMeowHelperService Rust 服务）"]
  end

  Panel[("妙妙屋X 主控")]

  U2 --> D1 --> Panel
  U3 --> D1
  U1 --> D2 --> D3
  U3 --> D3
  D3 --> C1 --> C2
  Platform --- Core
```

## 常见问题

<details>
<summary><strong>macOS 提示“已损坏，无法打开”或“无法验证开发者”怎么办？</strong></summary>

由于目前未购买 Apple Developer 证书，macOS 发布包未经过 Apple 公证（Notarization），首次打开会被 Gatekeeper 拦截。

将 `FlMeow.app` 拖入 `/Applications`（应用程序）目录后，在终端执行以下命令清除隔离属性即可正常运行：

```bash
xattr -dr com.apple.quarantine /Applications/FlMeow.app
```

</details>

<details>
<summary><strong>Windows SmartScreen 拦截提示与 TUN Helper 服务说明</strong></summary>

- **SmartScreen 放行**：由于安装包未购买 EV 代码签名证书，首次运行 `.exe` 时可能出现 Windows Defender SmartScreen 提示，点击 **更多信息 → 仍要运行** 即可。
- **TUN Helper 服务**：Windows 虚拟网卡（TUN）模式由独立的 Rust 系统服务 `FlMeowHelperService`（SYSTEM 权限）驱动。服务在启动 `FlMeowCore` 前会严格校验调用方进程 SID 与编译期嵌入的 `CORE_SHA256` 哈希；首次启用 TUN 模式时按系统 UAC 提示授权安装/启动服务即可。

</details>

<details>
<summary><strong>FlMeow 能否与原版 FlClash 同时安装和运行？</strong></summary>

**可以，完全独立共存。** FlMeow 已对所有运行时可能冲突的标识完成隔离更名：

- 应用名与包标识：`FlMeow` / `com.alumos.flmeow`（Android & macOS）
- Windows 安装包：独立的 Inno Setup `AppId` GUID，安装或卸载不会覆盖原版 FlClash
- 内核与提权服务：`FlMeowCore`、`FlMeowHelperService`
- 进程间通信与数据目录：独立命名管道 `\\.\pipe\FlMeowCore_`、Unix Socket `/tmp/FlMeowSocket_` 及应用配置目录

> 注：FlMeow 保留了 `clash://` 与 `clashmeta://` 协议关联以兼容主流机场一键导入，若同机安装了 FlClash，系统可能弹窗询问打开方式；使用 `flmeow://` 则始终直接唤起 FlMeow。

</details>

<details>
<summary><strong>使用喵窝（MeowNest）时，应该选系统代理还是 TUN 模式？</strong></summary>

**强烈推荐开启 TUN（虚拟网卡）模式。**

- **系统代理模式**：仅遵循系统 HTTP/SOCKS 代理配置的应用（如浏览器、已配置代理的客户端）能够通过代理端口访问喵窝 `100.x` 地址与 MagicDNS 域名；不支持 ICMP `ping`、默认不走代理的原生 SSH / RDP / SMB 等流量。
- **TUN 模式**：所有进出虚拟网卡的 TCP / UDP / ICMP 流量都会交由 `meowx-core` 处理，搭配 `priority-rules` 与自动 TUN 路由裁剪，无论处于规则、全局还是直连模式，均可获得接近局域网的完整喵窝互访体验。

</details>

<details>
<summary><strong>默认订阅 User-Agent 机制说明，以及如何在设置中切回标准 UA？</strong></summary>

妙妙屋X 主控仅在识别到客户端 UA 含有 `MeowX/` 标记时才会下发 Miu、AnyTLS + REALITY、Snell v6 等私有协议节点。由于 FlMeow 底层即运行 `meowx-core`，可原生完整解析上述协议，因此默认订阅 UA 与 `global-ua` 设为 `mihomo/1.19.0 MeowX/0.5.5 (<平台>)`；当请求普通第三方机场返回明文/Base64 节点列表时，会自动使用 `clash.meta` 重试一次。

- 如需使用标准 UA，可随时在应用内前往 **设置 → 通用 → User-Agent** 切换为标准 `mihomo` / `clash.meta` 或自定义 UA。
- 请将 MeowX UA 用于个人自建主控或经管理员授权的妙妙屋X 主控。

</details>

## CI/CD 与构建理念

FlMeow 坚持 **100% 透明的 GitHub Actions 云端构建与发布**，所有 Release 产物均由公开工作流 [`.github/workflows/build.yaml`](.github/workflows/build.yaml) 自动编译、嵌入经 SHA-256 校验的 curl 官方 CA 根证书包并直接发布，不上传任何本地私下打包的二进制文件。

为兼顾构建速度与仓库 10 GB 缓存配额，CI 采用 **双层缓存复用策略**：

- **`main` 分支预热（读 + 写）**：自动维护 Go 模块与编译缓存、桌面 Go 内核指纹产物（`.dart_tool/hooks_runner`）、Android gomobile AAR、Rust（`Swatinem/rust-cache`）、Gradle 与 Flutter/pub 缓存。
- **`v*` Tag 发布（只读恢复）**：发布构建直接复用 `main` 预热的全部缓存层而不写入新条目，显著缩短三端出包耗时且不触发缓存淘汰。

如需自行从源码构建（需 Flutter 3.50、Go 1.27 与 Rust）：

```bash
git clone --recursive https://github.com/Alumos/FlMeow.git
cd FlMeow
flutter pub get
dart run tool/package.dart android   # 或 macos、windows
```

更多内核补丁细节、主控协议、喵窝配置注入与双上游同步流程，请参阅完整 [开发文档（docs/DEVELOPMENT.md）](docs/DEVELOPMENT.md)。

## 致谢与开源协议

FlMeow 站在众多优秀开源项目的肩膀上，谨向以下上游项目与开发者致以诚挚感谢：

- **[chen08209/FlClash](https://github.com/chen08209/FlClash)** — 优雅的跨平台 Flutter 外壳（`prism_ui`）、桌面系统代理 / TUN / Helper 服务及多端打包工具链
- **[mmwx-group/meowx-core](https://github.com/mmwx-group/meowx-core)** — 为 mihomo 带来 Miu、AnyTLS + REALITY、Snell v6、`priority-rules` 与 Tailscale 状态扩展的增强内核
- **[mmwx-group/meowC](https://github.com/mmwx-group/meowC)** — 妙妙屋X 加密主控协议、喵窝组网配置注入与订阅 UA 回退机制参考实现（GPL-3.0）
- **[MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo)** — 强大的上游代理内核基石

### 许可证

本项目严格遵循 **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)** 协议开源，完整保留上游版权声明与许可证文本，客户端主仓库（[`Alumos/FlMeow`](https://github.com/Alumos/FlMeow)）与内核分支仓库（[`Alumos/meowx-core`](https://github.com/Alumos/meowx-core)）均公开全部源代码。
