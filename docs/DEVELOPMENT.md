# FlMeow 开发文档（v0.2 · 代码审查版）

> **FlMeow** = **FlClash 外壳与平台层**（UI、系统代理、虚拟网卡 / TUN、Helper 服务、多端打包）+ **meowx-core 内核**（mihomo 分支：Miu、AnyTLS+REALITY、Snell v6、喵窝组网）+ **妙妙屋X 主控直连 & 喵窝开关**。
>
> 本文基于 2026-11-26 拉取并审查的最新上游源码写成：
>
> | 仓库 | 本地目录 | 审查基线 |
> | --- | --- | --- |
> | `chen08209/FlClash` (`main`) | `FlClash/` | `afe71360`（pubspec `0.9.4+2026110401`） |
> | └ 子模块 `chen08209/Clash.Meta` (`FlClash`) | `FlClash/core/Clash.Meta` | `5b453f80` |
> | `mmwx-group/meowx-core` (`main`) | `Meowx-core/` | `7f1dd7b`（tag `v0.5.5`） |
> | `mmwx-group/meowC`（官方客户端，**仅作参考**） | `_refs/meowC/` | 浅克隆（50 commits） |
> | `mmwx-group/miaomiaowux-docs`（主控文档，**仅作参考**） | `_refs/miaomiaowux-docs/` | 浅克隆 |
>
> `FlMeow/` 子目录将在确认方案、正式开工时初始化（见 §2）。

---

## 0. 可行性评估结论：很高（8.5 / 10）

**可行度非常高，且工程风险可控。** 经过逐文件比对两套内核与客户端架构，核心结论如下：

1. **两个内核距离极近，移植面很小。**
   - FlClash 内核 = 上游 mihomo Alpha（截至 2026-11-11 `0455d0d2`）+ chen08209 的 **10 个补丁提交**（67 文件，+1777/−200，多数是独立新增的 `patch*.go`）。
   - meowx-core 已同步到上游 v1.19.33，两棵源码树不含测试仅差 **121 个文件（+1102/−1398）**，`go.mod` 仅 5 个依赖有小版本差。
   - **更关键的发现**：meowx-core 的基线来自 Bettbox（FlClash 分支），已经自带 11 个旧版 FlClash `patch*.go` 文件——逐一 `diff` 后发现其中 **7 个与新版 FlClash 100% 相同**、**2 个是纯新增**、**仅 2 个需要合并/替换**（`adapter/patch.go`、`component/updater/patch.go`）；`constant/features/` 与 `component/ca/ca-certificates.crt` 路径也**完全一致**。
2. **FlClash 外壳对内核的符号依赖完全闭合。**
   - FlClash 的 Go 桥接层（`FlClash/core/*.go`）共引用 mihomo 的 **217 个导出符号**。静态扫描显示 meowx-core 仅缺 **21 个符号，全部来自 chen08209 的 10 个补丁**，没有任何一个是上游新增而 meowx 缺失的 API。
   - 补丁 #10（`ResetNetwork()` 对 hysteria2 / tuic / wireguard 的网络切换重连）与 meowx-core **零冲突**，可直接打上。
3. **系统代理、TUN / 虚拟网卡与构建体系可 100% 保留。**
   - FlClash 的系统代理、窗口、托盘、开机自启、IPC 全部封装在本地 Rust 插件 `plugins/rust_api`；Android TUN 在 `android/service/VpnService.kt`；macOS TUN 走 setuid 内核 + `core/ownership_unix.go`；Windows TUN 走 `services/helper` Rust 服务。**这些平台层与 mihomo 具体分叉无关，完全可以原样保留。**
   - 两边使用相同的 Go build tag（`with_gvisor`），桌面端均为 `CGO_ENABLED=0` 纯 Go 二进制，Android 均为 gomobile AAR。
4. **妙妙屋X 主控直连与喵窝有官方规范 + 同协议参考实现。**
   - `miaomiaowux-docs/client-api.md` 完整公开了加密通道、登录、订阅与喵窝接口。
   - 官方 `meowC`（与 FlClash、meowx-core 同为 **GPL-3.0**）中，主控客户端和喵窝配置注入均高度模块化，可直接借鉴移植。
   - 喵窝在内核侧本质是一个 `type: tailscale` 出站 + meowx 独有的 `priority-rules`，挂载到 FlClash 现有的 `_makeRealProfileTask` 配置改写管线非常顺滑；内核侧桥接只需新增 1 个 RPC 方法（桌面与 Android 共用 `core/method.go`）。

**主要风险提示（详案见 §9）：**

| 风险 | 等级 | 简述 |
| --- | --- | --- |
| 订阅 UA 携带 `MeowX/` 标记 | 中（合规） | 官方文档提醒第三方不要冒用（避免拿到不支持的节点）。FlMeow 因使用 meowx-core 技术上可解析 Miu，但仍建议提供切换开关并在 README 写明（§5.2）。 |
| 补丁合并的隐性语义差异 | 中 | `adapter/provider/healthcheck.go`、`tunnel/statistic/*`、`component/updater/update_geo.go` 等处需仔细合并并靠 CI 的 `go vet` / `go test` 验证。 |
| 喵窝在 Windows / macOS 提权模式下的状态文件权限 | 中 | Windows TUN（SYSTEM）与系统代理（当前用户）虽然共用 `core.init` 传入的 `homeDir`，仍需实测 NTFS 权限；macOS 需验证 `ownership_unix.go` 对 `meowx-mesh` 目录的回收。 |
| FlClash 严苛的 CI 质量门 | 低 | 注释密度 ≤5%、单测覆盖率 ≥75%、超椭圆圆角 lint 等，新代码需遵守或在 FlMeow 中按需调整。 |

**工期预估**（单人熟悉 Flutter + Go）：内核替换 + 改名 + CI 出包约 **3–5 天**；UA + 主控登录约 **3–4 天**；喵窝约 **4–6 天**；README 与打磨 1–2 天。

---

## 1. 项目目标与范围

### 1.1 MVP 必做项

| 编号 | 模块 | 验收标准 |
| --- | --- | --- |
| **M1** | 内核替换为 meowx-core | Android / macOS / Windows 均能稳定连接 Miu、AnyTLS+REALITY、Snell v6 节点；FlClash 原有代理、规则、测速、DNS、Provider 等功能无退化 |
| **M2** | 保留 FlClash 系统代理与 TUN | Android VpnService、macOS setuid 内核 TUN、Windows Helper 服务 TUN、三端系统代理行为与 FlClash 上游一致 |
| **M3** | 默认订阅 UA 改为 MeowX 格式 | 默认使用 `mihomo/1.19.0 MeowX/<兼容版本> (<平台>)`，能从妙妙屋X 主控拿到 Miu 节点；保留 `clash.meta` 通用订阅回退逻辑及设置页切换开关 |
| **M4** | 全项目改名 FlMeow | 显示名、包名 / Bundle ID、二进制名、Helper 服务名、IPC 管道/Socket、安装包 GUID、更新检查仓库、图标、关于页全部更名；**可与原版 FlClash 同机共存** |
| **M5** | 妙妙屋X 主控直连 | UI 支持输入主控地址 + 账号 + 密码（含 2FA / 恢复码）登录 → 拉取「我的订阅」→ 一键导入/切换并同步流量信息 |
| **M6** | 喵窝开关 | 登录后可一键开关喵窝 → 自动向主控 enroll 入网 → 注入 tailscale 出站、`priority-rules`、MagicDNS 与 TUN 路由 → 查看本机 `100.x` IP 与连接状态 |
| **M7** | GitHub Actions 编译发布 + 缓存复用 | 严禁 Mac 本机编译；push `v*` tag 自动编译发布 Android / macOS（arm64+x64） / Windows（x64）至 GitHub Release，支持手动触发与缓存复用 |
| **M8** | 现代化 README | 中英双语、视觉美观、包含徽章、下载表、架构图、特性对比、常见问题与完整致谢（GPL-3.0） |

### 1.2 后续迭代（二期）

- 扫码登录与 `miaomiaowu://login?host=…&code=…` 深链（FlClash 已内置 `mobile_scanner`）。
- 加密实时推送 `/api/secure/ws`：`subscription_changed` 自动刷新订阅、`entry_failover` 转发链入口热切换（配合 meowx `component/entryoverride`）。
- 节点解锁标记、三网回程奖牌、po0 / IP 白名单自动上报、测速榜。
- 喵窝完整设备管理页（设备列表、改名、删除、共享设备展示、自定义设备名、站点网段冲突避让）。
- Windows arm64 / Linux 端构建。

### 1.3 明确边界

- **不做** meowC 的界面重构（液态玻璃 / 四 Tab），保持 FlClash 原生 UI 风格（`prism_ui`）仅新增功能入口。
- **不在** Mac 本地运行任何 Flutter / Gradle / Go / Cargo 编译命令；本机仅做静态代码检查、格式检查、符号扫描与 git 操作。
- **暂不做** Apple 公证 / Windows EV 代码签名（无证书，README 写明首次打开指引）。

---

## 2. 目录与仓库规划

### 2.1 本地工作区结构

```text
FlClash Revised/
├── FlClash/              # chen08209/FlClash 上游（只读，供对比与同步）
├── Meowx-core/           # mmwx-group/meowx-core 上游（只读，供对比与同步）
├── FlMeow/               # FlMeow 主开发仓库（开工时创建）
├── _refs/                # 第三方参考资料（不提交到仓库）
│   ├── meowC/
│   └── miaomiaowux-docs/
└── FlMeow-开发文档.md     # 本文档（开工后可同步至 FlMeow/docs/DEVELOPMENT.md）
```

### 2.2 GitHub 公开仓库（开工时用本机 `gh` 创建）

| 仓库 | 权限 | 用途 |
| --- | --- | --- |
| `Alumos/FlMeow` | `public` | 承载 FlClash `main` 完整历史作为起点（**独立建库而非 GitHub Fork**，避免受限于 fork 网络，Actions 缓存与 Release 独立）；本地添加 `upstream` remote 指向 `chen08209/FlClash` |
| `Alumos/meowx-core` | `public` | 承载 `mmwx-group/meowx-core` 完整历史，建立 **`flmeow`** 分支（= meowx 最新 tag + FlClash 10 个补丁）；作为 `FlMeow/core/Clash.Meta` 子模块（HTTPS 地址） |

> 注：FlClash 上游 `.gitmodules` 默认使用 `git@github.com:` SSH URL，在公开 Actions Runner 上易因缺少 SSH key 失败；FlMeow 统一改为 `https://github.com/...`（`core/Clash.Meta` 指向 `Alumos/meowx-core`，`plugins/prism_ui` 指向 `https://github.com/chen08209/prism_ui.git`）。

---

## 3. 上游深度审查结果

### 3.1 FlClash 架构与平台层机制

| 层级 | 技术栈与实现 | 关键文件 |
| --- | --- | --- |
| 前端 / 状态 | Flutter `3.50.0`（CI 锁定）、Riverpod 3、freezed、drift（SQLite）、自研组件库 `prism_ui`（子模块） | `lib/`、`pubspec.yaml`、`lib/database/` |
| Dart ↔ Go 通信 | **统一协议**：`area.verb` JSON-RPC（`core/protocol.go` + `core/method.go`）。桌面端内核为**独立进程** `FlClashCore`，经 Unix Socket / Windows 命名管道通信；Android 端为 gomobile AAR，通过 `core/mobile/mobile.go` 调用同一个 `core.InvokeMethod` | `lib/core/method.dart`、`lib/core/desktop/*`、`core/protocol.go`、`core/method.go`、`core/mobile/mobile.go` |
| Go 桥接层 | `module core`（`go 1.27.0`），通过 `replace github.com/metacubex/mihomo => ./Clash.Meta` 链接内核 | `core/*.go`（40+ 文件） |
| 桌面系统代理 & 平台能力 | 全部收敛在本地 Rust 插件 `plugins/rust_api`（含 `proxy`、`ipc`、`launch`、`window`、`tray`、`hotkey`、`network`、`wifi`、`editor` 等模块） | `plugins/rust_api/rust/src/` |
| Android TUN | Kotlin `VpnService` + `ProxyService`，通过 `TunHandler` 回调提供 `Protect(fd)`、`ResolveUid`、`ResolvePackage` | `android/service/src/main/java/com/follow/clash/service/VpnService.kt`、`android/core/build.gradle.kts` |
| macOS TUN | **setuid root 内核**：首次授权执行 `chown root:admin && chmod 4750`；内核运行期由 `core/ownership_unix.go` 定时将 `homeDir` 下新建文件归还 `realUid:realGid` | `core/ownership_unix.go`、`.agents/architecture.md` |
| Windows TUN | Rust **Helper 服务** `FlClashHelperService`（SYSTEM 权限），监听 `127.0.0.1` 随机端口（写入注册表 `Runtime\Port`），校验调用方进程 SID 与编译期写死的 `CORE_SHA256` 后启动内核 | `services/helper/build.rs`、`services/helper/src/service/{hub,windows,peer}.rs` |
| 本地构建钩子 | Dart native-assets 构建钩子 `plugins/setup`，基于 `build_config.yaml` 编译桌面 Go 内核与 Rust Helper，并按源码/环境指纹缓存到 `.dart_tool/hooks_runner` | `build_config.yaml`、`plugins/setup/setup_hooks/lib/src/{go_builder,build_cache,rust_builder}.dart` |
| 打包工具 | `dart tool/package.dart <platform>`：Android APK、macOS DMG（`appdmg`）、Windows Inno Setup 安装包（`.iss`）+ zip | `tool/package.dart`、`tool/src/package/*`、`windows/packaging/exe/inno_setup.iss` |
| 工程规范 | `AGENTS.md` + `.agents/*.md`（含 2251 行 `architecture.md`、`rules.md`、`commands.md`、`setting-changes.md`） | `FlClash/.agents/` |

`FlClash/build_config.yaml`（构建总配置）：
```yaml
tags: with_gvisor
go_ldflags: "-w -s"
core_version: v1.19.34
core_dir: core
core_name: FlClashCore
output_dir: libclash
helper_dir: services/helper
helper_name: FlClashHelperService
```

### 3.2 FlClash 内核 10 个补丁与 meowx-core 冲突实测

`chen08209/Clash.Meta@FlClash` 在上游 mihomo `0455d0d2` 之上有 **10 个提交**：

| # | 提交 | 功能概要 | 与 meowx-core 的实测冲突情况 | 移植难度 |
| --- | --- | --- | --- | --- |
| 1 | `8dcfec76` | FlClash 基础支持（DNS 查询通知、Geo 更新钩子、外部 TLS 钩子、代理拨号环路通知、`AllProxies` / `ProvidersSnapshot`、`IsDirect`、`GetProxyNameList` 等） | 11 个已有 `patch*.go` 中 **7 个完全一致**、`tunnel/statistic/patch.go` 纯新增、`constant/features/` 完全一致；仅 **`adapter/patch.go`**（`UrlTestHook` 增加 `timedOut bool` 第 4 参数，同步改 `adapter/adapter.go:189`）和 **`component/updater/patch.go`**（替换旧 Bettbox `UpdateMMDBWithPath`）及 `listener/sing_tun/server_android.go`（10 行 stub，同时保留 meowx 在 `server.go` 中的 `shouldLogTun` 限流）需手工合并 | 中 |
| 2 | `6b706dc1` | 代理组按 `use` 位置混排 Provider | `adapter/outboundgroup/*`（纯新增 `patch.go` + 少量接入行） | 易 |
| 3 | `9939e722` | 一键清空 DNS 缓存和客户端状态（`dns.ClearAll`） | 纯新增 `dns/patch_clear.go` | 易 |
| 4 | `2205e13a` | 反查 Provider 生成节点所用的原始映射（`provider.ProxyMapping`） | 纯新增 `adapter/provider/patch_mapping.go` | 易 |
| 5 | `88ea8a07` | 不实际拨号地解析路由（`tunnel.ResolveRoute`） | 纯新增到 `tunnel/patch.go` | 易 |
| 6 | `d0565d68` | 健康检查未配超时则继承宿主测速超时（`SetDefaultTestTimeout`） | `adapter/provider/patch.go` 纯新增 + `healthcheck.go` 小改 | 易–中 |
| 7 | `3fd3c2ea` | 健康检查期间 Provider 热更新的新节点也参与测速 | `adapter/provider/healthcheck.go` + 纯新增 `common/singledo/patch.go` | 中 |
| 8 | `f1370331` | url-test 有成员测出结果后立即离开未测量选择 | `adapter/outboundgroup/urltest.go` 7 行 | 易 |
| 9 | `ae535706` | url-test 不可用选择短时保持 1 秒 | `adapter/outboundgroup/urltest.go` + `common/singledo/patch.go` | 易 |
| 10 | `5b453f80` | 网络切换时重开 hysteria2 / tuic / wireguard 共享连接（`ResetNetwork`） | **逐文件 diff 确认零冲突** | 易 |

### 3.3 meowx-core 专有能力与依赖差异

| 位置 | 功能 | FlMeow 需求 |
| --- | --- | --- |
| `adapter/outbound/miu.go`、`transport/miu/` | **Miu 私有协议** | ✅ 核心目标 |
| `adapter/outbound/anytls.go`、`transport/snell/v6_*` | AnyTLS+REALITY、Snell v6 | ✅ 核心目标 |
| `tunnel/priority_rules.go`、`hub/executor/` | **`priority-rules`**（先于 Rule/Global/Direct 模式匹配的最高优先级规则） | ✅ 喵窝必需 |
| `adapter/outbound/tailscale_status*.go` | 按出站名查询并唤醒 Tailscale（喵窝）状态 | ✅ 喵窝必需 |
| `third_party/sing-tun` + `go.mod` replace | 修复 TCP accept 暂时性错误导致 TUN 永久退出的补丁版 `sing-tun` | ✅ **必须**同步在 `FlMeow/core/go.mod` 加 replace |
| `component/ca/ca-certificates.crt` | 内嵌 CA 证书占位文件 | ✅ 与 FlClash 路径完全一致，CI 填充脚本无需改动 |
| `component/entryoverride/`、`component/dialer/entry.go` | 转发链入口 IP 覆盖 | 二期（实时推送） |
| `component/panelsecure/`、`component/panelrt/`、`component/speedtest/` | Go 版主控通道 / 测速 | 可选 |
| 根目录 `meowx_*.go` | `package main` 的 OpenWrt CLI 子命令 | ❌ 库模式不引用，无影响 |

**静态符号兼容性实测结果**（扫描 `FlClash/core` 引用的 217 个 `mihomo` 包级导出符号）：
```text
symbols referenced: 217
缺失 21 个（100% 源自 FlClash 10 个补丁）：
- adapter/provider:      ProxyMapping, SetDefaultTestTimeout
- component/http:        TLSConfigHook
- component/proxydialer: DefaultLoopNotify
- component/resolver:    InitiatorApp, InitiatorDirect
- component/updater:     GeoUpdateHook, RegisterGeoUpdaterWithCancel, StopGeoUpdater
- config:                GetProxyNameList
- dns:                   ClearAll, DefaultQueryNotify, QueryRecord
- tunnel:                AllProxies, InvalidateAllProxies, ProvidersSnapshot,
                         ResolveRoute, RuleProvidersSnapshot
```
> 另有方法签名差异 1 处：`adapter.UrlTestHook`（3 参 → 4 参 `timedOut bool`）。完整类型检查由 CI 的 `go vet`（桌面 + `GOOS=android`）兜底。

### 3.4 参考客户端 meowC 的 Go 扩展排查

| meowC 文件 | 行数 | 用途 | FlMeow 是否需要 |
| --- | --- | --- | --- |
| `core/meow_tailscale.go` | 49 | 按出站名唤醒并读取 tailscale 状态 | ✅ **MVP 必需**（改造成 FlClash `area.verb` RPC） |
| `core/meow_realtime.go` | 348 | 实时推送 WS 客户端与入口覆盖下发 | ⏳ 二期 |
| `core/meow_rules.go` | 125 | 容错过滤悬空代理组/rule-set 引用的规则 | 可选 |
| `core/meow_speedtest.go` | 41 | 测速 / 测速榜 | ⏳ 二期 |
| `core/meow_po0.go` / `meow_ggy.go` / `meow_akile.go` | 881 | 机场 IP 白名单 / 面板上报 | ⏳ 二期 |
| `core/meow_direct_fetch.go` | 122 | 直连拉取 | 不需要（Dart 侧已直连） |
| `core/meow_netreset_android.go` | 36 | Android 切网重置 | 不需要（FlClash 已有补丁 #10 `ResetNetwork`） |

---

## 4. 总体架构设计

```mermaid
flowchart LR
  subgraph UI["Flutter 外壳（FlClash prism_ui + 新增独立页面）"]
    A["订阅 / 节点 / 连接 / 设置（FlClash）"]
    P["妙妙屋X 主控账号页（新增）"]
    M["喵窝开关与状态卡片（新增）"]
  end
  subgraph Dart["Dart 业务层"]
    PC["PanelClient（直连 + Ed25519 验签 + X25519/ChaCha20 RPC）"]
    RP["_makeRealProfileTask（FlClash 配置改写 isolate）"]
    MI["MeshInjection（注入 tailscale 节点 / priority-rules / DNS / TUN 路由）"]
    UA["默认订阅 UA：mihomo/1.19.0 MeowX/x (平台) + clash.meta 回退"]
  end
  subgraph Core["FlMeowCore（Go）"]
    BR["core/*.go 统一 RPC 桥接层（+ meow.tailscaleStatus）"]
    MX["Alumos/meowx-core@flmeow（meowx-core + FlClash 10 补丁）"]
  end
  subgraph Platform["平台层（100% 保留 FlClash）"]
    SP["桌面系统代理 / 托盘 / IPC（plugins/rust_api）"]
    TA["Android VpnService（Kotlin + gomobile AAR）"]
    TM["macOS TUN（setuid 内核 + ownership_unix.go）"]
    TW["Windows TUN（FlMeowHelperService Rust 服务）"]
  end
  Panel[("妙妙屋X 主控")]
  P --> PC --> Panel
  M --> PC
  A --> RP
  M --> MI --> RP
  UA --> A
  RP --> BR --> MX
  Platform --- Core
```

**核心解耦原则**：所有新增的妙妙屋X / 喵窝代码集中在新建目录 `lib/features/meowx/`，对 FlClash 原有代码仅保留极少量的「挂载点」（UA、配置改写、导航入口、RPC 注册），确保后续合并 FlClash 上游时冲突最小。

---

## 5. 详细实施方案

### 5.1 内核替换与桥接扩展（M1）

1. **构建 `Alumos/meowx-core` 的 `flmeow` 分支**：
   - 从 `v0.5.5` 切出 `flmeow` 分支。
   - 从 `FlClash/core/Clash.Meta` 导出 `0455d0d2..5b453f80` 的 10 个 patch 文件。
   - 逐个应用并手工处理仅有的冲突文件（`adapter/patch.go`、`adapter/adapter.go`、`component/updater/patch.go`、`component/updater/update_geo.go`、`adapter/provider/healthcheck.go`、`listener/sing_tun/server_android.go`、`tunnel/statistic/*`），同步迁入补丁附带的 `*_test.go`。
   - 打 tag `v0.5.5-flmeow.1`。
2. **接入 `FlMeow/core/`**：
   - `.gitmodules` 指向 `https://github.com/Alumos/meowx-core.git`（branch `flmeow`）。
   - `core/go.mod` 添加主模块 replace（Go 仅识别主模块的 replace）：
     ```go
     replace github.com/metacubex/sing-tun => ./Clash.Meta/third_party/sing-tun
     ```
   - 在 CI 中跑 `go mod tidy` 更新 `core/go.mod` / `core/go.sum`（或经你确认后本机仅执行 `go mod tidy`，不产生编译产物）。
   - `build_config.yaml` 更新 `core_version: meowx-v0.5.5`、`core_name: FlMeowCore`、`helper_name: FlMeowHelperService`。
3. **新增统一桥接 RPC 方法（`meow.tailscaleStatus`）**：
   - 在 `core/protocol.go` 注册 `meowTailscaleStatusMethod CoreMethod = "meow.tailscaleStatus"`。
   - 新增 `core/meow_tailscale.go`，调用 `outbound.TailscaleStatusByName`（或 meowx-core `adapter/outbound/tailscale_status.go` 导出函数），在 `core/method.go` 的 `methodHandlers` 注册。
   - 在 `lib/core/method.dart` 新增 `meowTailscaleStatus('meow.tailscaleStatus')`，`lib/core/controller.dart` 封装调用。
   - **优势**：因为 Android `core/mobile/mobile.go` 和桌面 `cmd/core` 共用 `core.InvokeMethod`，**写一次即自动支持三端**。

### 5.2 默认订阅 User-Agent 与回退策略（M3）

**涉及位置：**
- `lib/common/package.dart:8`：将默认 `ua` 改为与 meowC 一致的格式：
  ```dart
  // 常量与 meowC 兼容版本对齐，不绑定 FlMeow 自身版本，避免被主控误判为过旧客户端
  const meowxCompatVersion = '0.5.5';
  String get ua => 'mihomo/1.19.0 MeowX/$meowxCompatVersion ($_uaPlatform)';
  // _uaPlatform: Android / Windows / macOS
  ```
- `lib/models/config.dart:51`：`defaultUserAgents` 预设中加入 MeowX 兼容 UA、`clash.meta` 与原版选项，允许用户在「通用设置 → User-Agent」随时切换。
- `lib/common/task.dart:336`：`rawConfig['global-ua'] = realPatchConfig.globalUa ?? defaultUA`，内核自身更新 proxy-providers / rule-providers 自动继承同一 UA。
- `lib/models/profile.dart:185`（`Profile.update`）：
  1. 移植 meowC `lib/meowx/config/subscription_headers.dart` 的 `fetchClashSubscription`：先用当前默认 UA 请求；若检测到返回体是明文/base64 分享链接（非 Clash YAML），自动改用 `clash.meta` 重试一次（兼容只认 `clash` 关键字的第三方机场）。
  2. 补充解析妙妙屋X 订阅响应头 `profile-title`（支持 `base64:` 前缀）与 `profile-update-interval`。

> ⚠️ **合规与安全说明**：`miaomiaowux-docs/client-api.md` 注明主控识别 `MeowX/` 才下发 Miu / AnyTLS+REALITY / Snell v6 节点，并提醒第三方不要冒用以免无法解析。FlMeow 底层即 meowx-core，能原生解析上述协议；但仍建议：① 默认开启但在设置页提供一键切回标准 `mihomo/` UA 的开关；② README 如实说明此机制，建议用于个人自建主控或获得管理员授权的主控。

### 5.3 妙妙屋X 主控直连（M5）

在 `lib/features/meowx/` 下独立构建：

```text
lib/features/meowx/
├── panel/
│   ├── crypto.dart          # Ed25519 验签（内置官方信任根公钥）+ X25519 + HKDF-SHA256 + ChaCha20-Poly1305
│   ├── client.dart          # /api/secure/cert 缓存与验签 + DoH 兜底 + /api/secure/rpc + 业务接口
│   └── models.dart          # LoginResult / RemoteSubscription / MeshPanelStatus / MeshEnrollment / MeshDeviceList
├── account/
│   ├── account_state.dart   # Riverpod 状态与持久化（host/token/nickname/avatar）
│   └── account_actions.dart # 登录、2FA/恢复码、登出、拉取订阅、导入并切换
├── mesh/
│   ├── mesh_config.dart     # 纯函数：配置注入、priority-rules、DNS、TUN 路由裁剪（移植自 meowC）
│   └── mesh_controller.dart # 状态机：检查可用性 → enroll → 触发重载 → 唤醒出站 → 轮询状态
└── views/
    ├── panel_login_page.dart   # 主控地址 + 账号 + 密码 + 2FA 输入页
    └── panel_account_page.dart # 账号信息 + 我的订阅列表 + 喵窝开关与状态卡片
```

**关键实现细节：**
1. **新增依赖**：`pubspec.yaml` 增加 `cryptography: ^2.7.0`（纯 Dart，零原生编译成本，与 meowC 完全一致）。
2. **强制直连 + 严格校验证书**：FlClash 在 `lib/main.dart:40` 注册了全局 `FlClashHttpOverrides`（会把所有请求导向本地代理端口，且受 `checkCertificate` 开关影响）。`PanelClient` 创建专属 `Dio` 时，通过 `IOHttpClientAdapter.createHttpClient` 显式覆写：
   - `client.findProxy = (_) => 'DIRECT'`（避免系统代理模式下请求主控成环）；
   - `client.badCertificateCallback = null`（强制系统证书校验，不随全局忽略证书开关放宽），叠加 DoH（`1.1.1.1` / `223.5.5.5`）连接失败兜底与 Ed25519 证书域名严格绑定校验。
3. **凭据隔离**：检查 `lib/providers/actions/backup.dart` 的备份归档逻辑，确保主控会话 `token` **不写入**本地/WebDAV 备份包，避免备份文件泄露账号权限。
4. **订阅导入复用 FlClash 原生管线**：按 `client-api.md` 规则（`/x/` 短链直用，其余路径调 **`GET /user/token`** 拼 `?token=`；**严禁调用 `POST /user/token`**，否则会重置全部节点凭据），拿到 URL 后直接调用 FlClash 现有 Profile 添加/更新逻辑，自动复用 FlClash 的数据库、UA、定时更新与流量进度条。
5. **登出与过期处理**：
   - 主动登出：删除 `url.host == account.host` 的订阅档、清空 token/昵称、关闭喵窝。
   - 会话过期（加密 RPC 返回 `401 unauthorized`）：仅清 token 并标记「登录已过期」，**保留已导入的订阅**不影响断网。
6. **UI 入口**：在 `lib/views/profiles/profiles.dart` 顶部或 `lib/views/tools.dart` 增加「妙妙屋X 主控 & 喵窝」卡片入口，使用 `prism_ui` 组件与 superellipse 圆角（通过 `test/lint/superellipse_corners_test.dart`）。

### 5.4 喵窝内置组网与开关（M6）

**工作原理**：妙妙屋X 主控内置 Headscale（Tailscale 协议）。打开喵窝开关后，客户端通过加密 RPC 申请一次性入网凭据，并把一个 `type: tailscale` 出站和 `priority-rules` 注入到运行配置中。

```mermaid
sequenceDiagram
  participant U as 用户
  participant D as FlMeow (Dart)
  participant P as 妙妙屋X 主控
  participant C as FlMeowCore (Go)
  U->>D: 打开「喵窝」开关
  D->>P: GET /user/mesh/status
  P-->>D: available / control_url / magic_dns / device_cidr
  alt 本地 meowx-mesh/tailscaled.state 无设备记录
    D->>P: POST /user/mesh/enroll (hostname, os, client=meowx, version)
    P-->>D: auth_key (10分钟一次性) + sites
  end
  D->>D: 组装 MakeRealProfileState 注入配置
  D->>C: config.setup 重载配置
  D->>C: meow.tailscaleStatus("喵窝") 唤醒懒启动出站
  C-->>D: 本机 100.x IP + 对端直连/中继状态
  D-->>U: 状态卡片显示已上线
```

**注入配置块**（移植 meowC `mesh_config.dart` 的 `applyMeowNetworking` 纯函数）：
```yaml
proxies:
  - name: 喵窝
    type: tailscale
    control-url: <control_url>
    state-dir: meowx-mesh
    hostname: <规范化设备名>
    accept-routes: true
    udp: true
    auth-key: <仅首次入网或被主控删除后携带，成功后立刻丢弃>
priority-rules:                                # meowx-core 专有，规则/全局/直连模式全生效
  - IP-CIDR,100.64.0.0/10,喵窝,no-resolve
  - DOMAIN-SUFFIX,<magic_dns>,喵窝
  - IP-CIDR,<未与本机重叠的站点网段>,喵窝,no-resolve
dns:
  nameserver-policy:
    "+.<magic_dns>": "ts://喵窝"
  fake-ip-filter: ["+.<magic_dns>"]            # 仅 fake-ip 模式追加
tun:
  route-address / route-exclude-address        # 自动从排除网段中抠出 100.64.0.0/10 及站点网段
```
- **防路由冲突**：若订阅本身带有 `type: tailscale` 节点，开启喵窝时自动剥离它们，并将指向它们的规则改写为 `DIRECT`（同 meowC 二选一机制）。
- **挂载点**：`lib/common/task.dart:161`（`_makeRealProfileTask` 运行在独立 `compute` isolate，无法直接读 Riverpod）接收 `MakeRealProfileState`；参照 `mitm` 字段的做法，在 `lib/providers/actions/setup.dart:567` 将 `MeshInjection?` 传入即可，对上游侵入仅数行。
- **跨平台注意事项**：
  - **Android**：VpnService 快速启动 / 磁贴冷启动时内存里无 `auth_key`，已入网设备直接靠 `meowx-mesh/tailscaled.state` 密钥上线。
  - **macOS**：TUN 模式内核以 setuid root 运行，`core/ownership_unix.go` 会定时递归把 `homeDir` 下新建文件归还当前用户，上线后需实测确认 `meowx-mesh/` 权限正确。
  - **Windows**：`core.init` 会把当前用户的 `homeDir` 传给内核（即使内核由 SYSTEM 权限的 Helper 启动），因此相对路径 `meowx-mesh` 指向同一目录；但需实测 SYSTEM 写入后切回普通用户模式（系统代理）读写 `tailscaled.state` 的 NTFS 权限是否畅通。
  - **系统代理模式提示**：非 TUN 模式下仅走 HTTP/SOCKS 代理的应用可访问喵窝，ICMP ping / 原生 SSH 等需开启 TUN，界面应明确提示。

### 5.5 品牌更名清单（M4）

**原则：「对外可见与运行时冲突项全部更名，内部代码命名空间尽量不动」**——既保证与 FlClash 同机安装运行零冲突，又避免上千处 Dart/Kotlin `import` 改动导致未来无法合并上游。

| 类别 | 精确位置 | 改为 |
| --- | --- | --- |
| 应用名 & 更新仓库 | `lib/common/constant.dart:12` (`appName`), `:137` (`repository`) | `'FlMeow'`、`'Alumos/FlMeow'` |
| Android 包名 | `android/app/build.gradle.kts:36` (`applicationId`) | `"com.alumos.flmeow"`（待 Q3 确认） |
| Android 名称 & 图标 | `android/app/src/main/AndroidManifest.xml`、`res/mipmap-*` | `FlMeow` + 新图标 |
| macOS 配置 | `macos/Runner/Configs/AppInfo.xcconfig` (`PRODUCT_NAME`, `PRODUCT_BUNDLE_IDENTIFIER`) | `FlMeow`、`com.alumos.flmeow` |
| Windows 配置 | `windows/CMakeLists.txt` (`project`, `BINARY_NAME`)、`windows/runner/main.cpp:73`、`Runner.rc` | `FlMeow` / `FlMeow.exe` |
| Windows 安装包 | `windows/packaging/exe/inno_setup.iss`、`tool/src/package/windows.dart` | **必须生成新 `AppId` GUID**，防止覆盖卸载原版 FlClash；进程检测列表同步改为 `FlMeow,FlMeowCore,FlMeowHelperService` |
| 内核 & Helper 二进制 | `build_config.yaml` (`core_name`, `helper_name`) | `FlMeowCore`、`FlMeowHelperService` |
| Helper 服务硬编码 | `services/helper/build.rs`、`services/helper/src/service/{hub,windows,peer,linux}.rs`、`lib/core/desktop/helper_client.dart` | 管道 `\\.\pipe\FlMeowCore_`、Socket `/tmp/FlMeowSocket_`、服务名 `FlMeowHelperService`、注册表 `Services\FlMeowHelperService\Runtime`、响应头 `x-flmeow-helper-protocol` |
| 深链 Scheme | `macos/Runner/Info.plist`、`android/.../AndroidManifest.xml`、`windows/packaging/exe/inno_setup.iss` | 新增 `flmeow://`；`clash://` / `clashmeta://` 按 Q5 决定是否保留 |
| 多语言文案 | `arb/*.arb`（含 `desc` 中的 ClashMeta 描述与所有 `FlClash` 字样） | `FlMeow` / `meowx-core` |
| 打包产物名 & 关于页 | `tool/src/package/*`、`.github/release_template.md`、`lib/views/about.dart` | `FlMeow-<ver>-<os>-<arch>.<ext>`；关于页致谢 FlClash / meowx-core / MeowX |
| **保留不改** | `pubspec.yaml` 的 Dart package `name: fl_clash`、Android 各模块 Gradle `namespace` 与 Kotlin 包目录 `com.follow.clash.*`、gomobile `-javapkg` | 保持不变，省去千行级无意义冲突 |

> 清理项：直接移除 FlClash 官网 `site/`、`release_telegram.py`、`.github/workflows/pages.yaml`、`.github/workflows/issue-gate.yaml`。

### 5.6 GitHub Actions 编译、发布与缓存优化（M7）

#### 工作流裁剪（基于 `FlClash/.github/workflows/build.yaml`）

| Job | 平台 / 动作 | 调整 |
| --- | --- | --- |
| `go` | `ubuntu-latest`：gofmt + `go test` + `go vet`（含 `GOOS=android GOARCH=arm64`） | **保留为核心守门员** |
| `dart` / `plugins` / `rust` / `windows-helper-test` / `android` | 代码质量与单测 | 保留（如新代码初期覆盖率未到 75%，可暂调整阈值） |
| `desktop` | debug 构建验证（非 tag 推送） | 仅留 `windows-2022` + `macos-latest`，移除 `linux` |
| `version` | 从 tag `vX.Y.Z[-pre.N]` 解析版本并生成递增 build number | 判断条件改为 `github.repository == 'Alumos/FlMeow' \|\| github.event_name == 'workflow_dispatch'` |
| `build` | 发布编译矩阵（tag 推送或手动触发） | 4 路矩阵：`android` (`ubuntu-latest`)、`windows-x64` (`windows-2022`)、`macos-arm64` (`macos-latest`)、`macos-x64` (`macos-15-intel`)；移除 Linux & Windows arm64 |
| `upload` | 合并 `manifest.json` + 发布 GitHub Release | 仅保留 `softprops/action-gh-release@v2`（预发布 tag 自动勾选 `prerelease: true`）；删除 Telegram、Homebrew tap、F-Droid 推送 |

#### 必踩坑修复

1. **Android 签名必设固定 Keystore**：
   - FlClash 原 `build.yaml` 即使没配 secrets 也会创建空 `keystore.jks` 和空 `local.properties` 导致构建失败；需加 `if: ${{ secrets.KEYSTORE != '' }}` 判断。
   - **强烈建议配一个 FlMeow 专属 Keystore**：不配则会回落到 CI 每次随机生成的 debug keystore（并带 `.dev` 后缀），导致**每次发新版本安卓都无法覆盖安装**。开工时可用本机 `keytool` 生成一次，经 `gh secret set` 写入 `KEYSTORE / KEY_ALIAS / STORE_PASSWORD / KEY_PASSWORD`，备份文件交给你离线保存。
2. **CA 证书包自动嵌入**：`build.yaml` 的 `Fetch CA certificates` 步骤往 `core/Clash.Meta/component/ca/ca-certificates.crt` 写入 curl 官方 CA 根证书并做 SHA256 校验，已确认 `Meowx-core` 存在相同路径，直接复用。
3. **免费额度**：公开仓库的 GitHub Actions 分钟数（含 `macos-latest` 与 `macos-15-intel`）**完全免费**。

#### 深度缓存复用策略（解决上游 tag 构建「每次冷启动」问题）

审查 `FlClash/.agents/commands.md:478-489` 发现一个重要细节：GitHub Actions 单仓库缓存上限为 **10 GB**，tag 构建能读 `main` 的缓存，但不能被后续 tag 读取。上游 FlClash 为了不撑爆 10 GB，把 `setup-go` 和 `flutter-action` 的 `cache` 设为 `${{ env.BRANCH_CACHE }}`——结果是 **tag 发布构建连读都不读，每次都从零编译**！

FlMeow 改为**「`main` 负责读写预热，tag 发布只读不写」**的双层缓存架构：

| 缓存层 | 缓存路径 | Cache Key 设计 | `main` 分支 | `v*` Tag 发布 |
| --- | --- | --- | --- | --- |
| **Go 模块 & 编译缓存** | `~/go/pkg/mod` + `go env GOCACHE` | `go-${{ runner.os }}-${{ env.GO_VERSION }}-${{ hashFiles('core/go.sum', 'core/Clash.Meta/go.sum') }}` | 读 + 写 | **只读恢复**（`actions/cache/restore@v4`） |
| **桌面 Go 内核指纹产物** | `.dart_tool/hooks_runner`（`plugins/setup` 自带内容指纹缓存） | 随 Rust 缓存或独立 key `core-hook-${{ runner.os }}-${{ hashFiles('build_config.yaml', 'core/**/*.go', 'core/Clash.Meta/**/*.go') }}` | 读 + 写 | **只读恢复** |
| **Android gomobile AAR** | `android/core/build/outputs` + `android/core/build/intermediates` | `gomobile-${{ env.GO_VERSION }}-${{ env.NDK_VERSION }}-${{ hashFiles('build_config.yaml', 'core/**/*.go', 'core/go.sum', 'core/Clash.Meta/**/*.go') }}` | 读 + 写 | **只读恢复**（改 UI 不重编 3 个 ABI 的 Go 内核！） |
| **Rust（Helper + rust_api）** | `Swatinem/rust-cache@v2`（`services/helper`、`plugins/rust_api/rust`） | action 内置 key | `save-if: true` | `save-if: false`（仍自动读取 `main` 缓存） |
| **Gradle** | `gradle/actions/setup-gradle@v6` | action 内置 | `cache-read-only: false` | `cache-read-only: true` |
| **Flutter SDK + pub** | `subosito/flutter-action@v2` + `~/.pub-cache` | Flutter 版本 + `pubspec.lock` | 读 + 写 | **只读恢复** |

> **发版习惯**：合并改动推到 `main`（自动刷新全部缓存）→ 绿灯后再打 `v*` tag → 发布构建命中所有缓存，**纯 Dart 改动预计 8–15 分钟出齐三端 Release 包**（相比冷编译 30–45 分钟提速 2–3 倍），且永不污染 10 GB 缓存配额。

### 5.7 现代化 README 规划（M8）

- 中英双语（`README.md` 中文主站 + `README_EN.md`）。
- 顶部居中定制 Logo + 标语 + `shields.io` 动态徽章（Release 版本、总下载量、Actions 状态、支持平台、GPL-3.0）。
- **一键下载矩阵**：按 Android / macOS (Apple Silicon & Intel) / Windows 列出直达 `releases/latest/download/` 的下载表。
- **特性对比表**：清晰对比「原版 FlClash」「官方 MeowX (meowC)」「FlMeow」在内核协议（Miu / AnyTLS+REALITY / Snell v6）、外壳（系统代理 / TUN / UI）、主控直连、喵窝与平台覆盖上的差异。
- **三步快速上手**：① 登录妙妙屋X 主控或粘贴订阅链接 → ② 开启系统代理或 TUN → ③ 一键打开喵窝。
- **平台排障折叠区 (`<details>`)**：macOS `xattr -dr com.apple.quarantine` 命令、Windows SmartScreen 放行、TUN 权限说明、系统代理下喵窝限制、订阅 UA 合规说明。
- **Mermaid 架构图** + **开源许可与致谢**（FlClash、meowx-core、MeowX / meowC、mihomo，严格遵守 GPL-3.0）。

---

## 6. 里程碑与开发节奏

| 阶段 | 工作内容 | 交付与验收（CI 驱动，你亲自实测） |
| --- | --- | --- |
| **P0 基建准备**（0.5 天） | 创建 `Alumos/FlMeow` & `Alumos/meowx-core`；推送历史；`.gitmodules` 改 HTTPS；生成 Android Keystore 并存入 Secrets；搭建基础 CI 与缓存 | 空改动的 CI 校验全绿 |
| **P1 内核替换**（2–3 天） | `flmeow` 分支移植 FlClash 10 个补丁；接入子模块与 `sing-tun` replace；更新 `build_config.yaml` | CI `go` job（含 Android `go vet`）与桌面 debug 构建通过 |
| **P2 更名与首次出包**（1–2 天） | 完成 §5.5 全部更名、新图标、调整发布工作流与缓存策略 | 发布 **`v0.1.0-pre.1`** 三端安装包；与原版 FlClash 同机共存；**你实测系统代理、TUN 与 Miu 节点可用** |
| **P3 默认 UA 与主控直连**（3–4 天） | MeowX UA + `clash.meta` 回退；`lib/features/meowx/panel` 加密通道；登录页（含 2FA）+ 我的订阅列表与一键导入 | 发布 **`v0.1.0-pre.2`**；你实测主控直连登录并拉出 Miu 节点 |
| **P4 喵窝内置组网**（4–6 天） | Go 侧 `meow.tailscaleStatus` RPC；`mesh_config.dart` 配置注入；`mesh_controller.dart` 状态机；喵窝开关与状态 UI | 发布 **`v0.1.0-pre.3`**；三端实测开启喵窝互访 `100.x` 与 MagicDNS |
| **P5 README 与正式版**（1–2 天） | 撰写现代化中英 README、补充截图、完善关于页致谢与排障文档 | 发布 **`v0.1.0`** 正式版 |

---

## 7. 双上游持续同步机制

### 7.1 同步 FlClash 上游
```bash
cd FlMeow
git fetch upstream
git merge upstream/main          # 公开仓库使用 merge，不改写历史
```
- 冲突仅会落在：改名配置、`.github/workflows/build.yaml`、UA 与 `_makeRealProfileTask` 挂载点。
- 若上游推进了 `core/Clash.Meta` 子模块指针：保留 FlMeow 的子模块指针，对 FlClash 子模块增量导出 `git format-patch <旧>..<新>` 并合入 `Alumos/meowx-core@flmeow`。

### 7.2 同步 meowx-core 上游
```bash
cd meowx-core-fork
git fetch upstream-meowx --tags
git checkout -b flmeow-v0.5.6 v0.5.6
git cherry-pick <flmeow 上的 10 个 FlClash 补丁提交>   # 保持补丁按主题拆分，便于变基/拣选
# 静态检查通过 → 推送 → 更新 FlMeow 子模块指针 → CI 验证
```

---

## 8. 本机静态验证规范（零本地编译）

经检查，本机已安装 `go 1.27.4`、`gofmt`、`python3`、`node`、`gh`、`keytool`（未装 Flutter/Dart）。严格遵守「不在 Mac 本机编译」约束：

| 本机允许的基础验证 | 具体方式 |
| --- | --- |
| Go 代码格式 | `gofmt -l core/` |
| 内核导出符号静态核对 | `python3 symcheck.py FlMeow/core FlMeow/core/Clash.Meta` |
| Workflow / YAML 语法校验 | `python3 -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" .github/workflows/build.yaml` |
| 更名遗漏排查 | `grep -rIn "FlClash\|follow\.clash\|FlClashCore\|FlClashHelperService"` |
| 补丁干跑测试 | `git apply --check` / `git am` |
| **全部交给 GitHub Actions** | `go vet`、`go test`、`flutter analyze`、`flutter test`、`dart format`、`cargo test`、三端 Release 构建 |

---

## 9. 风险清单与应对

| 编号 | 风险 | 应对措施 |
| --- | --- | --- |
| R1 | 移植补丁 1、6、7 时与 meowx 改动产生行为偏差 | 同步移植 FlClash 原有的 `dns/patch_test.go`、`adapter/provider/patch_test.go`、`adapter/outboundgroup/patch_test.go` 等单测，交由 CI 验证 |
| R2 | 方法签名或结构体字段隐性不兼容 | P1 阶段由 CI 的 `go` job（桌面 + `GOOS=android GOARCH=arm64 go vet`）第一时间拦截 |
| R3 | `MeowX/` UA 的合规性及后续主控变更 | 默认启用但提供设置开关、UA 版本号独立常量化，README 如实标注 |
| R4 | Windows SYSTEM Helper 与普通用户模式切换导致 `meowx-mesh` 目录权限冲突 | 依赖 `core.init` 统一 `homeDir`，P4 阶段重点双模式切换实测 |
| R5 | macOS setuid 内核创建 `meowx-mesh` 文件归属 root | 依托 `core/ownership_unix.go` 递归回收机制并在 P4 实测验证 |
| R6 | FlClash CI 严格门禁（5% 注释密度、75% 覆盖率、超椭圆圆角 lint） | 新写 Dart 代码遵守 `prism_ui` 与 `lint_options.yaml` 规范；必要时在 FlMeow 工作流合理放宽覆盖率阈值 |
| R7 | Android 缺少固定签名导致无法覆盖升级 | P0 阶段生成独立 release keystore 写入 GitHub Secrets，本地加密备份交由你保管 |
| R8 | 未签名包被 macOS Gatekeeper / Windows SmartScreen 拦截 | README 与 Release Notes 顶部提供明确放行指引 |
| R9 | GPL-3.0 开源合规义务 | 仓库公开、完整保留上游 LICENSE 与版权声明、复用 meowC 代码的文件头注明来源、关于页显式致谢 |

---

## 10. 开工前需你拍板的 9 个决策

| 编号 | 问题 | 推荐方案 |
| --- | --- | --- |
| **Q1** | GitHub 仓库命名 | `Alumos/FlMeow`（主仓库）+ `Alumos/meowx-core`（内核分支仓库），均为 `public` |
| **Q2** | 内核维护方式 | 推荐独立的 `Alumos/meowx-core` (`flmeow` 分支) 作为子模块（比补丁队列更方便在本地解冲突） |
| **Q3** | Android `applicationId` & macOS `Bundle ID` | `com.alumos.flmeow` |
| **Q4** | 订阅 UA 默认值 | 默认 `mihomo/1.19.0 MeowX/0.5.5 (<平台>)`（可拉 Miu），同时在设置页保留切回标准 UA 的开关 |
| **Q5** | 深链 `clash://` / `clashmeta://` | 保留以支持主流机场「一键导入」，并新增 `flmeow://`（若同机装 FlClash，系统会弹窗或按默认选择打开） |
| **Q6** | Release 产物平台 | Android（arm64 / armv7 / x64 / universal APK）、macOS（arm64 + x64 DMG）、Windows（x64 安装包 + zip）；暂不做 Linux 与 Windows arm64 |
| **Q7** | 应用图标与 Logo | 开工时可用 AI 图像生成出几版「猫猫 + 闪电/代理」风格图标给你挑选，或你提供原图 |
| **Q8** | 版本号体系 | 从 `v0.1.0` 起步（与 FlClash 解耦），关于页同时展示 FlClash 上游基线版本与 meowx-core 版本 |
| **Q9** | 扫码登录与实时推送（`/api/secure/ws`） | 放二期（MVP 先聚焦主控账号密码登录 + 我的订阅 + 喵窝开关，尽快产出可测版本） |

---

## 附录 A：核心代码位置索引

| 用途 | 路径 |
| --- | --- |
| 构建总配置（tags / 内核名 / Helper 名） | `FlClash/build_config.yaml` |
| 桌面 Go 内核构建与指纹缓存 | `FlClash/plugins/setup/setup_hooks/lib/src/{go_builder,build_cache}.dart` |
| Android gomobile 构建任务 | `FlClash/android/core/build.gradle.kts` (`GomobileBind`) |
| Android 签名与打包配置 | `FlClash/android/app/build.gradle.kts:16-75` |
| 桌面系统代理 / IPC / 窗口 Rust 插件 | `FlClash/plugins/rust_api/rust/src/` |
| Windows Helper 服务（SHA256 / 命名管道 / 注册表） | `FlClash/services/helper/{build.rs,src/service/}` |
| macOS setuid 权限回收 | `FlClash/core/ownership_unix.go` |
| 统一内核 RPC 协议与派发 | `FlClash/core/{protocol,method}.go`、`core/mobile/mobile.go`、`lib/core/method.dart` |
| 全局 HTTP 代理覆写与 CA 信任 | `FlClash/lib/common/http.dart` |
| 默认 UA 与订阅下载更新 | `FlClash/lib/common/package.dart:8`、`lib/models/config.dart:51`、`lib/models/profile.dart:185` |
| 运行配置改写管线（喵窝挂载点） | `FlClash/lib/common/task.dart:161`、`lib/providers/actions/setup.dart:567` |
| 应用名 & 更新检查仓库 | `FlClash/lib/common/constant.dart:12,137` |
| CI 工作流与缓存说明 | `FlClash/.github/workflows/build.yaml`、`FlClash/.agents/commands.md:478` |
| 打包脚本与 Windows 安装脚本 | `FlClash/tool/package.dart`、`tool/src/package/*`、`windows/packaging/exe/inno_setup.iss` |
| meowC 主控加密与登录参考 | `_refs/meowC/lib/meowx/panel/{crypto,client,account,models,mesh}.dart` |
| meowC 喵窝注入与状态机参考 | `_refs/meowC/lib/meowx/config/mesh_config.dart`、`lib/meowx/state/mesh.dart` |
| meowC UA 与订阅回退参考 | `_refs/meowC/lib/common/package.dart:6-9`、`lib/meowx/config/subscription_headers.dart` |
| meowC Tailscale 状态查询参考 | `_refs/meowC/core/meow_tailscale.go`、`core/go.mod` |
| 妙妙屋X 官方第三方接入文档 | `_refs/miaomiaowux-docs/src/content/docs/{client-api,meownest}.md` |
| meowx-core 专有实现 | `Meowx-core/adapter/outbound/{miu,tailscale_status}.go`、`tunnel/priority_rules.go` |
