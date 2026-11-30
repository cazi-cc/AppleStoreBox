<a id="zh-cn"></a>

<p align="center">
  <img src="./Resources/Icons/AppIcon.svg" width="96" height="96" alt="AppleStoreBox Icon" />
</p>

# AppleStoreBox

**免二次验证、不切主力桌面的 macOS 多区 Apple Store / 订阅管理秒切工具。**

[简体中文](#zh-cn) | [English](#english)

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-007AFF.svg)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-Native-F05138.svg)](https://swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

---

## 为什么做 AppleStoreBox？

如果你在 Mac 上同时管理多个地区（美区、日区、国区、土区等）的 App Store 订阅或外区应用，传统的切换工具通常依赖 UI 自动化脚本反复「退出登录 → 自动填密重新登录」：
- 需要把你的 Apple ID 密码交给第三方工具保存；
- 每次切换容易反复触发苹果**双重认证（2FA）**；
- macOS 一更新 App Store 界面，模拟点击脚本就容易失效。

**AppleStoreBox 采用苹果系统原生多用户隔离思路：**
- 每个副号运行在独立的**隐藏极简本地 macOS 标准用户**中（`IsHidden = 1`，开机和锁屏界面完全不可见，**不登录 iCloud**，只登录 App Store）。
- 每个本地用户拥有系统原生独立的 `accountsd` 与钥匙串受信会话——**首次在窗口里正常完成一次登录与验证后，后续永久 0 密码、0 二次验证！**
- **不离开你当前主力桌面**：AppleStoreBox 通过本机回环中继（`127.0.0.1:<端口> → 127.0.0.1:5900`）拉起原生 Retina `屏幕共享` 独立虚拟窗口，直接落在当前桌面上，一键直达该账号的 **App Store** 或 **订阅管理页**（`macappstores://apps.apple.com/account/subscriptions`）。
- **AppleStoreBox 从不索取、也从不保存你的任何 Apple ID 密码。**

| 能力对比 | 传统 UI 自动填密工具 | macOS 虚拟机 | **AppleStoreBox** |
| :--- | :---: | :---: | :---: |
| 无需保存 Apple ID 密码 | 否 | 是 | **是** |
| 首次登录后永久免二次验证 | 否 | 不适用 | **是** |
| 原生支持 Mac App Store | 易受 UI 改版影响 | 被 `Apple.Vz` 封禁 | **是（原生支持）** |
| 无需切换当前主力桌面 | 是 | 是 | **是（主桌面独立窗口）** |
| 闲置 0 图形内存占用 | 是 | 吃内存（4–8 GB） | **是（关窗自动注销释放）** |
| 自动同步主账号键鼠与外观手感 | 不适用 | 需手动配置 | **全自动无感同步** |

---

## 核心特性

- **三形态全支持，在设置窗口实时切换**
  1. **顶部菜单栏常驻**（类 CC Switch 原生下拉菜单：单击账号直达默认动作，按住 ⌥ 切换「商店 / 订阅」，数字键 1–9 快选，运行中副号一键释放内存）
  2. **独立桌面主窗口**（国旗/配色区分的账号卡片、实时内存状态、选地区自动填写的添加向导、隔离环境自检）
  3. **配套命令行 CLI（`applestorebox`）**（适合终端、Raycast、Alfred 或全局快捷键触发）
- **主账号键鼠与外观偏好全自动无感同步**
  - 每次打开副号前自动把主账号的非敏感交互偏好同步给副号，并通过 `activateSettings -u` 即时生效：
    - **指针加速关闭**（`com.apple.mouse.linear`）、鼠标/触控板灵敏度、滚轮速度与非自然滚动方向（`com.apple.swipescrolldirection`）
    - 外接与内置键盘修饰键改键（`ByHost/.GlobalPreferences`）、按键重复速率、输入法列表（`HIToolbox`）、系统快捷键
    - 系统语言、地区、自动深浅色外观、光标大小与 Dock 习惯
- **16GB 内存友好设计**
  - 默认开启「关窗后自动注销副号会话」，先优雅退出 App Store 再释放图形桌面进程（注销本地会话**不会**登出 Apple ID）。
- **严密本机安全边界**
  - 系统原生 `pf` 锚点规则（`dev.applestorebox.loopback`）阻断所有非 `lo0` 网卡的 `5900–5902` 端口入站（覆盖 IPv4 与 IPv6），局域网与公网均无法连入。
  - 安装开机守护 `/Library/LaunchDaemons/dev.applestorebox.pf.plist`，重启 Mac 后依然持久锁定。
  - 屏幕共享访问白名单（`com.apple.access_screensharing`）仅放行专用 `applestorebox_*` 隐藏副号。
  - 所有特权执行脚本与助手严格隔离在 `root:wheel 0755` 目录（`/Library/Application Support/AppleStoreBox`），与 `/Users/Shared/AppleStoreBox` 下的纯数据 IPC 彻底分离。
- **超清回环画质 + 零密码新建 + 点一下直达**
  - 默认启用无压缩**最高画质**屏幕共享（`?quality=full&numVirtualDisplays=0` 并同步写入 `controlObserveQuality = 5`），告别默认自适应模糊压缩且支持多副号并发窗口；同时可在设置中按需切换 Apple Silicon **高性能 Retina** 模式。
  - 新建副号时自动生成 28 位随机窗口密码并直接写入本机登录钥匙串授权给「屏幕共享」，新建与首次连接均**免设密、免输密**。
  - 内置 50ms 原生 `AXUIElement` 监听（无需 System Events 自动化权限），授予一次辅助功能权限即可自动跳过「以本人身份登录 → 连接」确认窗，真正点一下直达。
- **一键彻底卸载**
  - 随时在偏好设置或终端运行 `applestorebox uninstall`，一键关闭屏幕共享、移除 `pf` 规则与开机守护、恢复原始 ACL 并清理全部 `applestorebox_*` 隐藏副号与钥匙串项。

---

## 直接下载使用（推荐）

1. 前往 [Releases 页面](https://github.com/cazi-cc/AppleStoreBox/releases) 下载最新 `AppleStoreBox-v1.2.2-macos-arm64.zip`（支持 Apple Silicon，macOS 15.0 及以上）。
2. 解压后将 `AppleStoreBox.app` 拖入 `/Applications/`。
3. **首次打开提示**：由于开源版本暂未使用付费 Apple Developer 证书公证，从浏览器下载后 macOS Gatekeeper 可能会拦截提示“已损坏”或“无法验证开发者”。在终端运行下面一行命令解除下载隔离属性后即可正常双击打开：
   ```bash
   xattr -cr /Applications/AppleStoreBox.app
   ```
4. 打开 **AppleStoreBox**，点击初始化引导卡片中的 **「一键初始化」**（一次管理员授权完成本机安全隔离部署，并自动安装 `applestorebox` 命令行入口）。
5. 点击右上角 **`+`**（或菜单栏「添加副号…」），选择地区即可自动填充名称与简称（如 🇺🇸 `美区账号` / `us`）。通过一次管理员授权后，AppleStoreBox 会自动生成随机窗口密码并存入本机钥匙串，全程无需手动设密。
6. （可选推荐）按主窗口顶部引导授予一次 **辅助功能** 权限，之后点击账号卡片或菜单栏项时将自动跳过「以本人身份登录 → 连接」弹窗，真正点一下直达。
7. 首次打开副号窗口后，在独立窗口的 **App Store** 中正常登录你的副号 Apple ID（**无需登录系统 iCloud**）。用完直接关掉窗口即可，之后每次点「商店」或「订阅」均 **0 密码、0 二次验证、超清 Retina 画质**，且键鼠手感与主桌面完全一致。

---

## 从源码编译（无需安装完整 Xcode）

只需安装 Xcode Command Line Tools（`xcode-select --install`）：

```bash
git clone https://github.com/cazi-cc/AppleStoreBox.git
cd AppleStoreBox

# 运行自动化测试（语法校验、偏好白名单纵深防御测试与 Swift 单元测试）
./scripts/test.sh

# 编译、签名并安装到 /Applications/AppleStoreBox.app 与 ~/.local/bin/applestorebox
./scripts/build.sh
```

---

## CLI 常用命令

```bash
applestorebox init                               # 一次性初始化本机安全隔离环境
applestorebox list                               # 列出所有已配置账号与回环端点
applestorebox subs <alias>                       # 一键直达该账号订阅管理页
applestorebox open <alias>                       # 一键打开该账号 App Store 首页
applestorebox stop <alias>                       # 立即注销释放副号会话内存
applestorebox sync                               # 立即同步主账号键鼠/键盘/外观偏好
applestorebox status                             # 查看安全防线与各副号内存占用
applestorebox mode <both|menuBarOnly|windowOnly> # 切换图形端主力入口形态
applestorebox quality <highPerformance|fullQuality|adaptive> # 切换副号虚拟窗口画质
applestorebox add <alias> <名称> [区码] [区名]     # 新增隐藏副号（自动写入钥匙串）
applestorebox remove <alias> [--keep-user]       # 移除指定副号
applestorebox uninstall                          # 一键彻底卸载全部系统隔离配置
```

---

## 免责声明与法律提示

1. **非官方与商标声明**：本项目为独立第三方开源工具，**与 Apple Inc. 没有任何关联、赞助、授权或官方背书**。`Apple`、`App Store`、`macOS`、`Apple ID`、`iCloud` 等名称与服务均为 Apple Inc. 的注册商标，所有权利归其各自所有者所有。
2. **合法合规使用**：本工具仅调用 macOS 原生多用户、屏幕共享与 `pf` 防火墙能力，**不破解、不逆向、不绕过** Apple 的身份认证、双重验证（2FA）、DRM 或计费系统。请仅用于管理你自己合法拥有的 Apple 账号，并自行确保你的使用方式符合所在地法律法规及 Apple 媒体服务条款。
3. **系统修改与风险自担**：初始化过程需要你本人通过 macOS 原生管理员授权创建隐藏标准用户、启用本地屏幕共享并写入仅回环 `pf` 锚点规则；软件按 MIT 协议以“**现状（AS-IS）**”提供，不作任何明示或默示担保。作者及贡献者不对因使用或误用本软件导致的任何数据丢失、系统配置异常、网络策略冲突或账号限制承担责任。你可随时通过设置窗口或 `applestorebox uninstall` 一键还原系统改动。

---

## 相关文档

- [更新日志（`CHANGELOG.md`）](./CHANGELOG.md)
- [系统架构与生命周期设计（`docs/ARCHITECTURE.md`）](./docs/ARCHITECTURE.md)
- [安全模型与权限边界（`SECURITY.md`）](./SECURITY.md)
- [参与贡献（`CONTRIBUTING.md`）](./CONTRIBUTING.md)
- [开源协议（`LICENSE` — MIT）](./LICENSE)

---

<a id="english"></a>

# AppleStoreBox (English)

**Zero-2FA, Multi-Account Mac App Store & Subscription Switcher — without leaving your main desktop.**

[简体中文](#zh-cn) | [English](#english)

---

## Why AppleStoreBox?

Traditional macOS App Store account switchers automate signing out and signing back in inside your main user session:
- You must entrust your Apple ID passwords to a third-party app or script;
- Repeated sign-ins frequently trigger **Apple Two-Factor Authentication (2FA)**;
- UI-automation scripts break whenever Apple updates App Store menus or sheets.

**AppleStoreBox uses native macOS local user isolation instead:**
- Each secondary Apple ID runs inside its own **hidden, minimal standard macOS user** (`IsHidden = 1`, invisible on Boot/Lock Screen, **no iCloud**, App Store only).
- Because each local user keeps its own native `accountsd` and Keychain trusted session, signing in once gives you **permanent zero-password, zero-2FA switching** afterward.
- **Stay on your main desktop**: AppleStoreBox opens a loopback-only TCP relay (`127.0.0.1:<port> → 127.0.0.1:5900`) and presents that sandbox account's independent virtual desktop in a native Retina `Screen Sharing.app` window right on your main screen — jumping straight to **App Store** or **Subscriptions** (`macappstores://apps.apple.com/account/subscriptions`).
- **AppleStoreBox NEVER asks for or stores any Apple ID password.**

| Capability | UI-Automation Switchers | macOS Virtual Machines | **AppleStoreBox** |
| :--- | :---: | :---: | :---: |
| Zero Apple ID passwords stored | No | Yes | **Yes** |
| Zero 2FA after initial sign-in | No | N/A | **Yes** |
| Native Mac App Store support | Fragile | Blocked by `Apple.Vz` | **Yes (Native)** |
| Stay on your main desktop | Yes | Yes | **Yes (Virtual Window)** |
| 0 GUI RAM when idle | Yes | Heavy (4–8 GB) | **Yes (Auto-Logout on Close)** |
| Syncs host mouse/keyboard feel | N/A | Manual | **Automatic & Silent** |

---

## Key Features

- **Three Entry Modes (Switch Live in Settings)**:
  1. **Menu Bar Menu** — CC Switch-style native menu: click an account for the default action, hold ⌥ for the other, press 1–9 to pick, release running sessions in one click
  2. **Standalone Main Window** — flag- and color-coded account cards, live RAM stats, region-aware add wizard, isolation health check
  3. **Companion CLI (`applestorebox`)** — ideal for Terminal, Raycast, Alfred, or global hotkeys
- **Automatic Silent Host HID & UI Sync**:
  - Automatically syncs strictly whitelisted non-secret UX preferences (pointer acceleration `com.apple.mouse.linear`, scroll direction `com.apple.swipescrolldirection`, scroll speed, external keyboard modifier remaps, input sources, symbolic hotkeys, language, appearance, cursor size, and Dock behavior) and activates them live via `activateSettings -u`.
- **Ultra-Lean Memory Lifecycle**:
  - Closing a sandbox window gracefully quits App Store and logs out that sandbox GUI session automatically (logging out a local macOS user session **never** signs out its Apple ID).
- **Hardened Local Security Boundary**:
  - Native `pf` anchor (`dev.applestorebox.loopback`) drops all non-loopback IPv4 & IPv6 inbound port `5900–5902` traffic, persisted across reboots via `/Library/LaunchDaemons/dev.applestorebox.pf.plist`.
  - Screen Sharing ACL (`com.apple.access_screensharing`) is restricted strictly to `applestorebox_*` hidden users.
  - Privileged executables live strictly in `root:wheel 0755` (`/Library/Application Support/AppleStoreBox`), separated from data-only IPC under `/Users/Shared/AppleStoreBox`.
- **Crisp Loopback Quality, Zero-Password Setup & True One-Click Launch**:
  - Defaults to uncompressed **Full Quality** (`?quality=full&numVirtualDisplays=0` + `controlObserveQuality = 5`) for crisp text across all Macs and concurrent windows, with optional **High Performance** mode available in Settings on Apple Silicon.
  - Creating an account auto-generates a 28-character random window password and saves it straight to your macOS Keychain pre-trusted for `Screen Sharing.app` — zero password typing during creation or first connect.
  - Built-in 50ms native `AXUIElement` confirmer (no System Events Automation prompt needed) skips the `"Log in as yourself → Connect"` dialog once Accessibility is granted, plus 1-click full uninstall (`applestorebox uninstall`).

---

## Download & Run (Recommended)

1. Download the latest `AppleStoreBox-v1.2.2-macos-arm64.zip` from [Releases](https://github.com/cazi-cc/AppleStoreBox/releases) (Apple Silicon, macOS 15.0+).
2. Unzip and drag `AppleStoreBox.app` into `/Applications/`.
3. **First launch note**: Because this open-source release is ad-hoc signed without a paid Apple Developer notarization certificate, clear the browser quarantine flag once before opening:
   ```bash
   xattr -cr /Applications/AppleStoreBox.app
   ```
4. Launch **AppleStoreBox** and click **Set Up Now** on the onboarding card (one admin prompt sets up the isolated runtime, loopback-only `pf` lock, and installs the `applestorebox` CLI symlink).
5. Click **`+`** (or **Add Account…** in the menu bar) and pick a region to auto-fill the name and alias. After one admin approval, AppleStoreBox automatically creates the hidden user and stores its random window credential in Keychain — no password prompt needed.
6. *(Recommended)* Click **Grant Access…** on the top one-click banner to enable Accessibility so macOS's `"Log in as yourself → Connect"` sheet is confirmed automatically.
7. Open the new account once and sign in to your Apple ID inside **App Store** (skip iCloud). Close the window when finished — future launches open straight in with **zero passwords, zero 2FA, and crisp Retina quality**.

---

## Build from Source (No Full Xcode Needed)

Requires Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/cazi-cc/AppleStoreBox.git
cd AppleStoreBox
./scripts/test.sh
./scripts/build.sh
```

---

## CLI Reference

```bash
applestorebox init                               # One-time security & isolation setup
applestorebox list                               # List accounts and loopback endpoints
applestorebox subs <alias>                       # Jump straight to Subscriptions
applestorebox open <alias>                       # Open App Store Home
applestorebox stop <alias>                       # Log out sandbox session immediately
applestorebox sync                               # Sync host mouse/keyboard/UI preferences
applestorebox status                             # Inspect pf lock, daemon, and RAM usage
applestorebox mode <both|menuBarOnly|windowOnly> # Switch GUI entry mode
applestorebox quality <highPerformance|fullQuality|adaptive> # Switch virtual window display quality
applestorebox add <alias> <name> [code] [region] # Create a new hidden sandbox account (auto Keychain)
applestorebox remove <alias> [--keep-user]       # Remove a sandbox account
applestorebox uninstall                          # Complete system rollback
```

---

## Disclaimer & Legal Notice

1. **Affiliation & Trademarks**: AppleStoreBox is an independent, unofficial open-source project and is **not affiliated with, endorsed by, sponsored by, or authorized by Apple Inc.** `Apple`, `App Store`, `macOS`, `Apple ID`, and `iCloud` are registered trademarks of Apple Inc.
2. **Lawful & Compliant Use**: This software relies solely on built-in macOS multi-user isolation, native Screen Sharing, and `pf` firewall facilities. It does **not** bypass, crack, or reverse-engineer Apple authentication, 2FA, DRM, or billing mechanisms. Use it exclusively with Apple accounts you lawfully own and in compliance with applicable laws and Apple Media Services Terms and Conditions.
3. **No Warranty**: Provided **"AS IS"** under the [MIT License](./LICENSE) without warranty of any kind. Because initial setup modifies local macOS users, Screen Sharing, and `pf` firewall rules under explicit administrator authorization, you assume all risk for system configuration, data integrity, and account compliance. A one-click full rollback (`applestorebox uninstall`) is provided.

---

## Documentation & License

- [Changelog (`CHANGELOG.md`)](./CHANGELOG.md)
- [Architecture & Lifecycle (`docs/ARCHITECTURE.md`)](./docs/ARCHITECTURE.md)
- [Security Model (`SECURITY.md`)](./SECURITY.md)
- [Contributing (`CONTRIBUTING.md`)](./CONTRIBUTING.md)
- [MIT License](./LICENSE)
