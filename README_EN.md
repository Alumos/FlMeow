<div align="center">

<img src="docs/logo.png" alt="FlMeow Logo" width="128" />

# FlMeow

**FlClash Cross-Platform Shell × meowx-core × MiaomiaowuX Panel & MeowNest Mesh**

Retains FlClash's polished UI, System Proxy, and Virtual Network Card (TUN), powered by `meowx-core` with native Miu, AnyTLS + REALITY, Snell v6, MiaomiaowuX direct login, and MeowNest Mesh — open source and ad-free.

[简体中文](README.md) · **English**

[![Release](https://img.shields.io/github/v/release/Alumos/FlMeow?include_prereleases&style=flat-square&logo=github&label=Release&color=6366F1)](https://github.com/Alumos/FlMeow/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Alumos/FlMeow/total?style=flat-square&logo=github&label=Downloads&color=8B5CF6)](https://github.com/Alumos/FlMeow/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Alumos/FlMeow/build.yaml?style=flat-square&logo=githubactions&logoColor=white&label=CI%20Build)](https://github.com/Alumos/FlMeow/actions/workflows/build.yaml)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20macOS%20%7C%20Windows-0EA5E9?style=flat-square)](https://github.com/Alumos/FlMeow/releases/latest)
[![License](https://img.shields.io/github/license/Alumos/FlMeow?style=flat-square&label=License&color=10B981)](LICENSE)

[Features](#features) · [Comparison](#comparison) · [Download](#download) · [Quick Start](#quick-start) · [Architecture](#architecture) · [FAQ](#faq) · [Development Docs](docs/DEVELOPMENT.md)

</div>

---

## What Is FlMeow

**FlMeow** is built on [FlClash](https://github.com/chen08209/FlClash), keeping its refined cross-platform interface (`prism_ui`), **System Proxy**, and **Virtual Network Card (TUN)** layers intact while replacing the underlying proxy kernel with [meowx-core](https://github.com/mmwx-group/meowx-core) (with all FlClash kernel patches ported cleanly). On top of that, FlMeow ships with built-in **MiaomiaowuX (妙妙屋X) Panel Direct Login** and a one-click **MeowNest (喵窝) Mesh** toggle.

> [!NOTE]
> FlMeow uses an independent application name, package / bundle ID, core binary, Windows Helper service, IPC pipe / socket, and data directory — **it installs and runs side-by-side with upstream FlClash without conflicts**.

## Features

- **Polished FlClash UI & Platform Layer (`prism_ui`)**: Preserves FlClash's Material You + Apple-inspired interface (dynamic color, light/dark themes, continuous superellipse corners, adaptive desktop/mobile layouts, built-in config editor, override scripts, WebDAV/local backup, live connections/DNS/log views) along with 100% of FlClash's **System Proxy** and **TUN (Virtual Network Card)** implementations:
  - **Android**: Native Kotlin `VpnService`, per-app proxy, and Quick Settings tile
  - **macOS**: setuid Core TUN with automatic file ownership recovery (`ownership_unix.go`)
  - **Windows**: Dedicated Rust Helper service (`FlMeowHelperService`) verifying caller SID and compile-time `CORE_SHA256`
- **Powered by `meowx-core`**: Uses [`Alumos/meowx-core`](https://github.com/Alumos/meowx-core) (`flmeow` branch, tracking [mmwx-group/meowx-core](https://github.com/mmwx-group/meowx-core) plus all FlClash patches) to unlock native **Miu**, **AnyTLS + REALITY**, **Snell v6**, and **`priority-rules`** alongside full mihomo compatibility.
- **MeowX-Compatible Default Subscription User-Agent**: Uses `mihomo/1.19.0 MeowX/0.5.5 (<Platform>)` for subscription fetches and `global-ua` out of the box so MiaomiaowuX panels deliver private Miu nodes automatically. If a generic provider responds with plain/Base64 share links instead of Clash YAML, FlMeow automatically retries with `clash.meta` — and you can switch back to a standard UA anytime in Settings.
- **Built-in MiaomiaowuX (妙妙屋X) Panel Direct Login**: Sign in directly with panel host, username, password, and **2FA / recovery code** over an end-to-end encrypted RPC channel (**Ed25519 certificate verification + X25519 / HKDF-SHA256 / ChaCha20-Poly1305**, forced `DIRECT` with strict TLS verification and DoH fallback; session tokens are excluded from backups). Browse your subscriptions and import or switch with one click.
- **Built-in MeowNest (喵窝) Mesh Toggle**: One toggle enrolls your device with the panel and injects the `type: tailscale` outbound, MagicDNS, automatic TUN route adjustments, and **`priority-rules`**. Reach `100.64.0.0/10` mesh peers reliably across **Rule**, **Global**, and **Direct** proxy modes, with live local `100.x` IP and connection status.

## Comparison

| Capability | FlClash (Upstream) | MeowX Official (`meowC`) | **FlMeow** |
| --- | :---: | :---: | :---: |
| Underlying Kernel | Clash.Meta (`mihomo`) | `meowx-core` | **`meowx-core` + FlClash patches** |
| Miu / AnyTLS + REALITY / Snell v6 | — | ✅ | **✅** |
| `priority-rules` | — | ✅ | **✅** |
| UI Shell | FlClash `prism_ui` | MeowX Custom UI | **FlClash `prism_ui`** |
| System Proxy & TUN (Android / macOS / Windows) | ✅ | ✅ | **✅ (100% FlClash platform layer)** |
| Override Scripts / Built-in Editor / WebDAV Backup | ✅ | Partial | **✅** |
| Default MeowX Subscription UA (`clash.meta` fallback) | — | ✅ | **✅ (switchable in Settings)** |
| MiaomiaowuX Direct Encrypted Login & One-Click Import | — | ✅ | **✅** |
| MeowNest (喵窝) Mesh Toggle | — | ✅ | **✅** |
| Coexists Side-by-Side with FlClash | — | ✅ | **✅ (isolated ID, service & IPC)** |

## Download

Download the latest release packages and manifest directly from [GitHub Releases](https://github.com/Alumos/FlMeow/releases/latest):

| Platform | OS Requirement | Architecture / Format | Recommendation | Download |
| --- | --- | --- | --- | --- |
| **Android** | Android 7.0+ | `arm64-v8a` APK<br>`armeabi-v7a` APK<br>`x86_64` APK<br>`universal` APK | Pick `arm64-v8a` for most modern phones, or `universal` if unsure | [Latest Release](https://github.com/Alumos/FlMeow/releases/latest) |
| **macOS** | macOS 12+ | Apple Silicon (`arm64`) `.dmg`<br>Intel (`x64`) `.dmg` | Pick `arm64` for M1 / M2 / M3 / M4 Macs, `x64` for Intel Macs | [Latest Release](https://github.com/Alumos/FlMeow/releases/latest) |
| **Windows** | Windows 10 / 11 | `x64` Installer (`.exe`)<br>`x64` Portable (`.zip`) | Pick `.exe` for standard installation, or `.zip` for portable use | [Latest Release](https://github.com/Alumos/FlMeow/releases/latest) |

> [!TIP]
> FlMeow supports one-click subscription import via `flmeow://install-config?url=<URL-encoded subscription link>`, as well as `clash://` and `clashmeta://` deep links.

## Quick Start

1. **Connect Your Panel or Import a Subscription**
   Open the **MiaomiaowuX Panel** section in FlMeow, sign in with your panel host, username, password (and 2FA / recovery code if enabled), and import your subscription in one click. Alternatively, paste any subscription URL directly — FlMeow sends the MeowX-compatible UA by default and automatically falls back to `clash.meta` for generic providers.
2. **Enable System Proxy or TUN**
   Start the core on the dashboard and enable **System Proxy** for everyday browser and app traffic, or turn on **TUN (Virtual Network Card)** for full system-wide routing (terminals, SSH, games, and non-proxy-aware apps).
3. **Flip On MeowNest (喵窝)**
   Once signed in to your MiaomiaowuX panel, toggle **MeowNest** on. FlMeow automatically enrolls the device, injects the Tailscale outbound and `priority-rules`, and shows your `100.x` mesh IP — working seamlessly in Rule, Global, and Direct modes.

## Architecture

```mermaid
flowchart LR
  subgraph UI["UI Shell (FlClash prism_ui)"]
    U1["Profiles / Proxies / Connections / Settings"]
    U2["MiaomiaowuX Panel Account & Subscriptions"]
    U3["MeowNest Mesh Toggle & Status"]
  end

  subgraph Dart["Dart Application Layer"]
    D1["PanelClient (Ed25519 + X25519/ChaCha20-Poly1305 Direct RPC)"]
    D2["Subscription Fetcher (MeowX UA + clash.meta Fallback)"]
    D3["Profile Pipeline & MeshInjection (Tailscale + priority-rules + DNS/TUN)"]
  end

  subgraph Core["FlMeowCore (Go)"]
    C1["core/*.go Unified JSON-RPC Bridge (+ meow.tailscaleStatus)"]
    C2["Alumos/meowx-core@flmeow (Miu / AnyTLS+REALITY / Snell v6 / priority-rules)"]
  end

  subgraph Platform["Platform Layer (100% FlClash)"]
    P1["Desktop System Proxy / Tray / IPC (plugins/rust_api)"]
    P2["Android TUN (Kotlin VpnService + gomobile AAR)"]
    P3["macOS TUN (setuid Core + ownership_unix.go)"]
    P4["Windows TUN (FlMeowHelperService Rust Service)"]
  end

  Panel[("MiaomiaowuX Panel")]

  U2 --> D1 --> Panel
  U3 --> D1
  U1 --> D2 --> D3
  U3 --> D3
  D3 --> C1 --> C2
  Platform --- Core
```

## FAQ

<details>
<summary><strong>macOS says "FlMeow is damaged and can't be opened" or "cannot be verified"</strong></summary>

Release builds are currently unsigned and not notarized with an Apple Developer certificate, so macOS Gatekeeper quarantines downloaded `.dmg` builds on first launch.

Drag `FlMeow.app` into `/Applications`, then remove the quarantine attribute in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/FlMeow.app
```

</details>

<details>
<summary><strong>Windows SmartScreen warning & TUN Helper Service</strong></summary>

- **SmartScreen**: Because Windows builds are not signed with an EV code-signing certificate, Windows Defender SmartScreen may show a warning on first run. Click **More info → Run anyway** to proceed.
- **TUN Helper Service**: Windows TUN mode is managed by the dedicated Rust service `FlMeowHelperService` (running as SYSTEM). Before starting `FlMeowCore`, it validates both the caller process SID and the compile-time `CORE_SHA256` digest. Approve the UAC prompt when enabling TUN for the first time.

</details>

<details>
<summary><strong>Can FlMeow coexist with upstream FlClash on the same device?</strong></summary>

**Yes — completely side-by-side.** Every runtime identifier that could conflict has been isolated:

- App name & identifier: `FlMeow` / `com.alumos.flmeow` (Android & macOS)
- Windows Installer: Independent Inno Setup `AppId` GUID (installing or uninstalling will not overwrite FlClash)
- Core & Helper binaries: `FlMeowCore` and `FlMeowHelperService`
- IPC & data directories: Dedicated named pipe (`\\.\pipe\FlMeowCore_`), Unix socket (`/tmp/FlMeowSocket_`), and isolated app data folder

> Note: FlMeow keeps `clash://` and `clashmeta://` deep-link compatibility for mainstream providers (your OS may ask which app to open if FlClash is also installed), while `flmeow://` always targets FlMeow exclusively.

</details>

<details>
<summary><strong>Should I use System Proxy or TUN when MeowNest (喵窝) is enabled?</strong></summary>

**TUN mode is strongly recommended.**

- **System Proxy**: Only applications that respect system HTTP/SOCKS proxy settings can reach MeowNest `100.x` addresses and MagicDNS hostnames. ICMP `ping`, raw UDP/TCP, and native SSH / RDP / SMB tools typically bypass System Proxy.
- **TUN Mode**: Captures system-wide TCP, UDP, and ICMP traffic through the virtual network interface. Combined with `priority-rules` and automatic TUN route adjustment, MeowNest behaves like a native local network regardless of whether you are in Rule, Global, or Direct mode.

</details>

<details>
<summary><strong>How does the default subscription User-Agent work, and how do I switch it back?</strong></summary>

MiaomiaowuX panels only emit private protocol nodes (Miu, AnyTLS + REALITY, Snell v6) when the client User-Agent includes `MeowX/`. Because FlMeow runs `meowx-core` natively and parses all of these protocols, its default subscription UA and `global-ua` are set to `mihomo/1.19.0 MeowX/0.5.5 (<Platform>)`. When a generic provider returns plain/Base64 links instead of Clash YAML, FlMeow automatically retries once with `clash.meta`.

- To switch back to a standard `mihomo` / `clash.meta` UA (or set a custom one) at any time, go to **Settings → General → User-Agent**.
- Please use the MeowX User-Agent with your own self-hosted panel or panels where you have administrator permission.

</details>

## CI/CD & Build Philosophy

FlMeow is built **100% transparently on GitHub Actions** — every official artifact is compiled and published directly by [`.github/workflows/build.yaml`](.github/workflows/build.yaml) (including SHA-256-verified curl CA root certificates), with zero locally built binaries uploaded to Releases.

To keep multi-platform releases fast while staying safely under GitHub's 10 GB repository cache limit, CI uses a **dual-layer cache reuse strategy**:

- **`main` branch (read + write warmup)**: Maintains Go module/build caches, desktop core fingerprint artifacts (`.dart_tool/hooks_runner`), Android gomobile AAR outputs, Rust (`Swatinem/rust-cache`), Gradle, and Flutter/pub caches.
- **`v*` tag releases (read-only restore)**: Release workflows restore all caches warmed on `main` without writing redundant tag-scoped entries, cutting build time dramatically while preventing cache eviction.

To build from source yourself (requires Flutter 3.50, Go 1.27, and Rust):

```bash
git clone --recursive https://github.com/Alumos/FlMeow.git
cd FlMeow
flutter pub get
dart run tool/package.dart android   # or macos, windows
```

For full architecture notes, kernel patch details, panel RPC specs, MeowNest config injection, and dual-upstream sync workflows, see the [Development Documentation (docs/DEVELOPMENT.md)](docs/DEVELOPMENT.md) *(in Chinese)*.

## Credits & License

FlMeow builds upon the outstanding work of the open-source community:

- **[chen08209/FlClash](https://github.com/chen08209/FlClash)** — Cross-platform Flutter UI (`prism_ui`), desktop System Proxy / TUN / Helper service, and packaging pipeline
- **[mmwx-group/meowx-core](https://github.com/mmwx-group/meowx-core)** — Enhanced mihomo fork adding Miu, AnyTLS + REALITY, Snell v6, `priority-rules`, and Tailscale status support
- **[mmwx-group/meowC](https://github.com/mmwx-group/meowC)** — Reference implementation for MiaomiaowuX encrypted panel RPC, MeowNest mesh injection, and subscription UA fallback (GPL-3.0)
- **[MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo)** — Upstream proxy core foundation

### License

FlMeow is released under the **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)**. All upstream copyright notices and license terms are preserved in full, and complete source code is publicly available across both [`Alumos/FlMeow`](https://github.com/Alumos/FlMeow) and [`Alumos/meowx-core`](https://github.com/Alumos/meowx-core).
