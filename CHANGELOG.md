<a id="zh-cn"></a>

# 更新日志

[简体中文](#zh-cn) | [English](#english)

## v1.0.0 (2026-11-30)

首个公开正式版本，面向 macOS 15+ 提供免密码、免二次验证、不切主力桌面的多区 Apple Store 与订阅管理体验：

### 核心能力
- **原生多用户隔离 + 免二次验证**：每个副号独立运行在隐藏本地标准 macOS 用户（`applestorebox_*`，`IsHidden = 1`，不登录 iCloud）中，首次在窗口登录一次 Apple ID 后永久免密免 2FA；AppleStoreBox 从不索取或保存任何 Apple ID 密码。
- **新建副号免设密、首次启动免输密**：创建副号时由当前用户会话通过 `SecRandomCopyBytes` 自动生成 28 位随机本地窗口密码，直接存入本机登录钥匙串并仅授权系统 `Screen Sharing.app` 读取，再经私有临时目录 `0600` 防软链一次性通道移交 `OpenDirectory` 并双端即刻覆零删除；删除副号与卸载时同步清理钥匙串。
- **真·点一下直达（50ms 纯原生 `AXUIElement`）**：授予一次辅助功能权限后，自动跳过系统「以本人身份登录 → 连接」确认窗口，无需「自动化 → System Events」权限，全语言通用。
- **本机回环超清画质**：设置窗「显示与同步」与 `applestorebox quality` 支持三档虚拟窗口画质，默认无压缩 **最高画质**（`?quality=full&numVirtualDisplays=0` + `controlObserveQuality = 5`），并提供 Apple Silicon **高性能 Retina**（`?quality=high&numVirtualDisplays=1`）按需切换。
- **主账号键鼠与外观全自动无感同步**：自动导出并实时激活严格白名单内的非敏感偏好（关闭指针加速、鼠标/触控板灵敏度、滚轮速度与非自然滚动、外接/内置键盘改键、输入法、语言、深浅色外观与 Dock 习惯）。
- **16GB 内存友好设计**：关窗后自动优雅退出副号 App Store 并注销虚拟图形会话（闲置 ~0 图形内存，不影响 Apple ID 登录状态）。

### 原生 macOS 界面、图标与 CLI
- **定制官方图标套件**：内置全新 `AppIcon.svg` 及 5 枚配套单色模板图标（菜单栏待机/活跃态、打开商店、订阅管理、添加副号），零外部依赖通过 macOS `WebKit` 构建。
- **三形态入口实时切换**：
  1. **原生 `NSMenu` 顶部菜单栏**：单击直达默认动作、按住 `⌥` 切换另一动作、数字键 `1`–`9` 快选、实时内存徽章与一键释放；
  2. **单列卡片主窗口**：国旗与稳定配色卡片、双击默认启动、醒目蓝色「添加副号」按钮（工具栏与列表下方）、地区预设表单、右上角 4 项隔离健康胶囊及运行脚本版本自动检测；
  3. **原生 4 标签页设置窗（`⌘,`）与 `applestorebox` CLI**：覆盖「通用 / 显示与同步 / 命令行 / 安全」，支持终端、Raycast、Alfred 与快捷指令。
- **全链路中英自适应**：内置标准 BCP-47 `en` / `zh-Hans` / `zh-Hant` `.lproj` 本地化包，GUI、CLI 与特权管理脚本全链路自动跟随系统及单应用语言设置。

### 严密本机安全防线与一键卸载
- 系统原生 `pf` 防火墙锚点（`dev.applestorebox.loopback`）阻断所有非 `lo0` 网卡对 `5900–5902` 端口的 IPv4/IPv6 入站，并由 `/Library/LaunchDaemons/dev.applestorebox.pf.plist` 开机持久生效。
- 全部特权脚本与签名助手严格隔离在 `root:wheel 0755` 目录（`/Library/Application Support/AppleStoreBox`），与 `/Users/Shared/AppleStoreBox`（`1775`）纯数据 IPC 彻底分离。
- 支持设置窗或 `applestorebox uninstall` 一键彻底还原全部系统改动并清理隐藏用户。

---

<a id="english"></a>

# Changelog

[简体中文](#zh-cn) | [English](#english)

## v1.0.0 (2026-11-30)

First public release of AppleStoreBox for macOS 15+: a native, zero-2FA multi-account Mac App Store & subscription switcher that keeps you on your primary desktop.

### Core Capabilities
- **Native Local User Isolation & Zero-2FA Switching**: Each secondary Apple ID lives inside its own hidden standard macOS user (`applestorebox_*`, `IsHidden = 1`, no iCloud). Sign in once for permanent zero-password, zero-2FA switching; AppleStoreBox never asks for or stores Apple ID passwords.
- **Zero-Password Account Creation & First Launch**: Automatically generates a 28-character CSPRNG local window password (`SecRandomCopyBytes`), stores it directly in your login Keychain pre-trusted for Apple's `Screen Sharing.app`, and transfers it to root `OpenDirectory` via an atomic `0600` non-symlink ephemeral file wiped and unlinked immediately by both sides. Keychain entries are cleaned up automatically on removal or uninstall.
- **Instant One-Click Launch (50ms Native `AXUIElement`)**: Automatically confirms macOS's `"Log in as yourself → Connect"` dialog across all macOS languages once Accessibility permission is granted — no System Events Automation prompt needed.
- **Crisp Loopback Display Quality**: 3-mode **Display Quality** selector in Settings (**Display & Sync**) and `applestorebox quality`, defaulting to uncompressed **Full Quality** (`?quality=full&numVirtualDisplays=0` + `controlObserveQuality = 5`) with optional Apple Silicon **High Performance** mode (`?quality=high&numVirtualDisplays=1`).
- **Automatic Silent Host HID & UI Sync**: Continuously mirrors strictly whitelisted non-secret UX preferences (pointer acceleration, scroll speed & direction, external/built-in keyboard modifier remaps, input sources, language, Light/Dark appearance, and Dock settings) live via `activateSettings -u`.
- **Lean Memory Lifecycle**: Automatically quits App Store and logs out each sandbox GUI session when its window closes (~0 idle GUI RAM while preserving Apple ID sign-in).

### Native macOS HIG Interface, Icons & CLI
- **Custom Official Icon Suite**: Ships with the redesigned `AppIcon.svg` and 5 monochrome template icons (Menu Bar idle/active, Store, Subscriptions, Add Account), rendered via built-in macOS `WebKit` with zero third-party build dependencies.
- **Three Live-Switchable Entry Modes**:
  1. **Native `NSMenu` Menu Bar Tray**: Click for default action, hold `⌥` for the alternate action, press `1`–`9` by keyboard, view live memory badges, and log out in one click.
  2. **Card-Based Main Window**: Flag- and color-coded account cards, double-click default launch, prominent blue **Add Account** buttons (toolbar and below the list), region-aware add/edit sheets, 4-check isolation health popover, and automatic runtime script update detection.
  3. **Native 4-Tab Settings Window (`⌘,`) & `applestorebox` CLI**: General, Display & Sync, Command Line, and Security panes plus full CLI support for Terminal, Raycast, Alfred, and Shortcuts.
- **End-to-End Localization**: Standard BCP-47 `en`, `zh-Hans`, and `zh-Hant` `.lproj` bundles with automatic system and per-app language adaptation across GUI, CLI, and admin helpers.

### Hardened Local Security & 1-Click Rollback
- Native `pf` firewall anchor (`dev.applestorebox.loopback`) drops all non-`lo0` inbound IPv4/IPv6 traffic on ports `5900–5902`, persisted across reboots by `/Library/LaunchDaemons/dev.applestorebox.pf.plist`.
- Root-owned runtime executables isolated under `root:wheel 0755` (`/Library/Application Support/AppleStoreBox`), separated from data-only IPC in `/Users/Shared/AppleStoreBox` (`1775`).
- Complete one-click system rollback in Settings or via `applestorebox uninstall`.
