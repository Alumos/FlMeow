<div align="center">

<img src="assets/images/icon.png" alt="FlMeow Logo" width="112" />

# FlMeow Pre (Concord Rust Core)

**FlClash Pre Shell × Concord Rust Core × Miu v2 / Snell v6 / AnyTLS+REALITY × MiaomiaowuX Panel & MeowNest**

A high-performance, open-source, ad-free multi-platform proxy client powered by the Rust Concord core with native MeowX protocol support, HTTPS MITM modules, system proxy, and TUN.

[简体中文](README.md) · **English**

[![Pre-release](https://img.shields.io/github/v/release/Alumos/FlMeow?include_prereleases&style=flat-square&logo=github&label=Pre-release&color=6366F1)](https://github.com/Alumos/FlMeow/releases)
[![Downloads](https://img.shields.io/github/downloads/Alumos/FlMeow/total?style=flat-square&logo=github&label=Downloads&color=8B5CF6)](https://github.com/Alumos/FlMeow/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/Alumos/FlMeow/build.yaml?branch=pre&style=flat-square&logo=githubactions&logoColor=white&label=CI%20pre)](https://github.com/Alumos/FlMeow/actions/workflows/build.yaml)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20macOS%20%7C%20Windows-0EA5E9?style=flat-square)](https://github.com/Alumos/FlMeow/releases)
[![License](https://img.shields.io/github/license/Alumos/FlMeow?style=flat-square&label=License&color=10B981)](LICENSE)

</div>

---

## Overview

**FlMeow Pre** (`pre` branch of `Alumos/FlMeow`) pairs the [FlClash (`pre`)](https://github.com/chen08209/FlClash) cross-platform Flutter shell with the Rust [Concord](https://github.com/concord-net/concord) core via [`Alumos/concord`](https://github.com/Alumos/concord) (`flmeow` branch), porting the MeowX protocol stack into Safe Rust.

> [!NOTE]
> FlMeow Pre uses an isolated package ID (`com.alumos.flmeow.pre`), binaries (`FlMeowPre` / `FlMeowPreCore`), Windows Helper (`FlMeowPreHelperService`), installer GUID, and data directory — it runs side by side with both upstream FlClash and the Go-based FlMeow (`main` branch).

## Highlights

- **Concord Rust Core (`Alumos/concord@flmeow`)**:
  - **Miu v2 in Safe Rust (`concord-miu` + `concord-proxy`)**: outer TLS 1.3 (TLS / uTLS / REALITY / ECH), 9 wire frames, HKDF-SHA256 derived traffic shaping (per-lane nonce + small-record shaping), pooled TLS lanes (warm pool, `min-idle-session` burst pre-warming, 64 KiB dead-lane replay), UoT v2 UDP, and `raw=1` inner-TLS zero-copy bypass.
  - **Snell v6 & AnyTLS + REALITY**: Snell v6 cross-checked against `sing-snell` golden vectors; AnyTLS with full `reality-opts` support.
  - **Native Concord Capabilities**: userspace TCP/IP TUN stack (CUBIC / Reno / BBR), HTTPS MITM modules (Surge / Loon / Quantumult X / Stash), and native Tailscale Mesh.
- **MiaomiaowuX Panel & MeowNest**:
  - End-to-end encrypted RPC (`Ed25519` + `X25519` / `HKDF-SHA256` / `ChaCha20-Poly1305`) with direct transport and DoH fallback;
  - Password, 2FA / recovery code, QR code & `miaomiaowu://login` deep-link sign-in;
  - Encrypted `/api/secure/ws` live push for automatic subscription refresh on `subscription_changed`;
  - One-tap MeowNest enrollment bridged directly into Concord's native `mesh.tailscale` with `accept-inbound` support.

## Downloads

Download the latest **`v*-rs.*`** Pre-release assets (`FlMeow-Pre-*`) from [GitHub Releases](https://github.com/Alumos/FlMeow/releases):

- **Android**: `arm64`, `armv7`, `amd64` APKs
- **macOS**: Apple Silicon (`arm64`) and Intel (`amd64`) DMGs (for unsigned builds, run `xattr -dr com.apple.quarantine /Applications/FlMeowPre.app`)
- **Windows**: `amd64` setup `.exe` and portable `.zip`

## License & Credits

Licensed under **GPL-3.0-or-later**. Built on the shoulders of:

- [FlClash](https://github.com/chen08209/FlClash) & [prism_ui](https://github.com/chen08209/prism_ui)
- [Concord](https://github.com/concord-net/concord)
- [meowx-core](https://github.com/mmwx-group/meowx-core) & [meowC](https://github.com/mmwx-group/meowC)
- [sing-snell](https://github.com/sagernet/sing-snell)
