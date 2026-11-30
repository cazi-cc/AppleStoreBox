<a id="zh-cn"></a>

# 更新日志

[简体中文](#zh-cn) | [English](#english)

## v1.2.3 (2026-11-30)

### 关键修复（解决多副号场景下 `/dev/console` 属主漂移问题）
- **修复已有副号运行过后再添加第 2 个副号时报错「一次性密码通道权限校验未通过」**：
  - 根因：当已存在的副号（如 `applestorebox_us`，UID `502`）拉起过虚拟桌面会话后，macOS `loginwindow` 会把 `/dev/console` 的属主改为该副号 UID，导致特权脚本误将副号当成主力用户；
  - 修复：由前端与 CLI 显式传入 `--caller-user`，并在 `applestorebox-admin.sh` 中用 `primary_host_user()` 严格排除所有 `applestorebox_*` 沙盒用户（回退至真实非沙盒 `Finder` 桌面属主与管理员用户），同时加固 `com.apple.access_screensharing` 保护规则，杜绝新增副号时误移出已有副号；
  - 精简错误弹窗文本，自动剥离冗余的 `admin-run.applescript:...: execution error:` 技术前缀。

## v1.2.2 (2026-11-30)

### 关键修复（新增副号 100% 稳定零密码写入钥匙串）
- **修复新增副号直接提示「已取消新增副号」且创建失败的问题**：
  - 根因：旧版 `applestorebox-admin.sh` 在 root 权限下嵌套 `launchctl asuser` + `sudo -H -u` 访问当前用户钥匙串与弹窗，导致 macOS Mach 会话上下文被重置并被误判为取消；
  - 新方案：彻底移除特权脚本内的 `sudo` 调用，改由 `AppleStoreBox.app` / CLI 在当前用户原生 Aqua 会话中直接通过 `SecRandomCopyBytes` 生成 28 位随机窗口密码并原生写入登录钥匙串（预授权 `Screen Sharing.app`），再经用户私有 `0700` 临时目录内 `0600` 防软链一次性文件传递给 root 设置 `OpenDirectory` 密码，两端即刻覆零删除；
  - 同步优化回退弹窗仅对真正的 `-128` 取消返回取消状态，其余错误如实提示，并新增运行脚本版本不一致时的前置更新提示。

## v1.2.1 (2026-11-30)

### 界面细节优化
- **突出主窗口「添加副号」入口**：右上角工具栏的「添加副号」按钮升级为带图标与文字的蓝色高亮实心主按钮，同时在主页账号列表下方对称放置同款蓝色「添加副号」按钮，添加新副号一目了然。

## v1.2.0 (2026-11-30)

### 全新官方图标套件、零密码新建、超清回环画质与全链路语言自适应
- **全新定制 macOS 图标套件**：
  - 全面启用定制 `AppIcon.svg` 应用图标及 5 枚配套单色模板图标（菜单栏待机/活跃态、打开商店、订阅管理、添加副号），自动适配 macOS 浅色/深色主题与原生强调色，编译阶段使用内置 `WebKit` 渲染零外部依赖。
- **新建副号免设密、首次启动免输密**：
  - 新增独立签名助手 `store-vnc-keychain`，创建隐藏副号时在内存中自动生成 28 位高强度随机本机窗口密码，写入 `OpenDirectory` 并直接以精确格式（`srvr="127.0.0.1:<端口>"`、`ptcl="vnc "`）存入本机登录钥匙串且预授权给系统「屏幕共享」；
  - 新建与首次连接均不再弹出本机窗口密码框，密码绝不进入命令行参数、文件或日志；删除副号与彻底卸载时同步清理对应钥匙串项。
- **本机回环超清画质升级（无压缩最高画质 / 高性能 Retina）**：
  - 设置窗「显示与同步」新增三档「虚拟窗口画质」切换（命令行支持 `applestorebox quality <fullQuality|highPerformance|adaptive>`）；
  - 默认启用无压缩 **最高画质**（`?quality=full&numVirtualDisplays=0` 并同步将系统屏幕共享偏好设为 `controlObserveQuality = 5`），告别默认自适应压缩导致的模糊，且稳定支持多副号并发窗口；同时提供 **高性能 Retina**（`?quality=high&numVirtualDisplays=1`，Apple Silicon 60fps 4:4:4 与动态分辨率）按需切换；
  - `pf` 仅回环隔离锚点同步扩展覆盖 `5900:5902`（TCP/UDP，IPv4/IPv6），兼顾高性能媒体流与严格本机隔离。
- **真·点一下直达（「以本人身份登录」原生秒过）**：
  - 将 `SelfLoginSheetConfirmer` 由缓慢的 `NSAppleScript + System Events` 重构为 **50ms 纯原生 Swift `AXUIElement`**，不再额外申请「自动化 → System Events」权限，且全语言通用精准匹配当前 `applestorebox_*` 副号单选框并自动点击默认「连接」按钮；
  - 默认开启自动确认，并在主窗口顶部提供可一键跳转系统辅助功能设置页的引导条，授权返回后自动消失。
- **全面语言自适应审计与修复**：
  - 修复 `applestorebox-admin.sh` 在 root 环境下读取语言错误导致回退密码弹窗始终显示英文的问题，改为由调用端显式透传语言并用 `sudo -H -u` 读取真实当前用户环境；
  - 规范 `Info.plist` 为标准 BCP-47 `CFBundleLocalizations`（`en` / `zh-Hans` / `zh-Hant`）并内置 `.lproj/InfoPlist.strings`，原生适配系统语言与 macOS 单应用语言设置；
  - 动态本地化内置默认主力账号文案，补齐 CLI 遗漏的英文输出，并优雅处理取消授权（不再弹出英文 `execution error (-128)` 报错窗）；
  - 新增「受保护运行脚本版本检测」，升级应用后主窗口与安全状态胶囊会自动提示一键同步最新版 root 运行脚本。

## v1.1.0 (2026-11-30)

### 界面全面重构（HIG 原生体验升级）
- **菜单栏改用原生 `NSMenu` 下拉菜单**（类 CC Switch 托盘体验）：
  - 单击账号直接执行默认动作（订阅管理或 App Store），按住 `⌥` 切换为另一项动作；
  - 菜单打开时按数字键 `1`–`9` 直接选中对应账号；
  - 实时显示运行中副号的内存占用徽章，并提供一键「注销释放内存」；
  - 有副号在运行时，菜单栏图标自动切换为实心状态。
- **主窗口改为单列账号卡片视图**：
  - 每张卡片通过国旗与稳定配色区分不同区账号，直观展示运行状态与实时内存占用；
  - 突出默认主操作按钮，支持双击卡片直达，更多操作收纳进 `⋯` 与右键菜单；
  - 常驻横幅升级为自动淡出的底部浮层提示（Toast）；
  - 隔离环境状态收进右上角状态胶囊，点开弹出 4 项健康检查详情；
  - 未初始化或尚未添加副号时提供清晰的步骤引导卡片。
- **全新 4 标签页原生 macOS 设置窗口**（`⌘,`）：分为「通用 / 显示与同步 / 命令行 / 安全」四页，内置一键安装/修复 CLI 软链与常用命令拷贝。
- **添加/编辑副号表单升级**：支持从常见 App Store 地区列表选择并自动填充显示名称与 CLI 简称，附带简称合法性与冲突实时校验及顶部卡片预览。
- **全场景错误提示**：即使在「仅菜单栏」模式下出错，也会弹出原生系统提示窗，不再静默失败。

## v1.0.0 (2026-11-30)

- 首个公开开源版本：基于隐藏本地标准用户隔离 + 本机回环 `Screen Sharing` 实现免密码、免二次验证多区 Apple Store 切换。
- 支持主账号键鼠（含关闭指针加速与非自然滚动）、键盘改键、输入法与外观全自动无感同步。
- 实现 `pf` 锚点仅本机回环锁定 5900（含重启持久化守护）、`root:wheel 0755` 特权运行时目录隔离、关窗自动注销释放内存、三形态入口与 `applestorebox` CLI。

---

<a id="english"></a>

# Changelog

[简体中文](#zh-cn) | [English](#english)

## v1.2.3 (2026-11-30)

### Critical Fix (`/dev/console` Ownership Drift After Virtual Sessions)
- **Fixed adding a second sandbox account failing with ephemeral password file ownership mismatch after an earlier sandbox session ran**:
  - Root cause: once an existing sandbox user (e.g. `applestorebox_us`, UID `502`) opens a virtual Screen Sharing session, macOS `loginwindow` reassigns `/dev/console` ownership to that sandbox UID, misleading `applestorebox-admin.sh` about the real primary desktop user.
  - Fix: pass `--caller-user` explicitly from the app and CLI, resolve `primary_host_user()` strictly excluding all `applestorebox_*` users (falling back to the non-sandbox `Finder` session owner / primary admin), and guard `com.apple.access_screensharing` so existing sandbox users are never removed when adding new ones.
  - Strip noisy AppleScript byte-offset prefixes from admin error alerts for cleaner user feedback.

## v1.2.2 (2026-11-30)

### Critical Fix (Reliable Zero-Password Keychain Account Creation)
- **Fixed adding a new sandbox account immediately reporting "Add account cancelled" without creating the user**:
  - Root cause: invoking `sudo -H -u` inside `launchctl asuser` from root reset macOS's Mach bootstrap session, causing Keychain storage and the fallback dialog to fail and be misclassified as user cancellation.
  - Fix: eliminated all `sudo` calls from `applestorebox-admin.sh`; `AppleStoreBox.app` and the CLI now generate the 28-char CSPRNG password (`SecRandomCopyBytes`) and store it directly into the logged-in user's Aqua login Keychain (pre-trusted for `Screen Sharing.app`), then transfer it to root via an atomic `O_CREAT|O_EXCL|O_NOFOLLOW` `0600` ephemeral file in the user's private `0700` temp dir that is zero-wiped and unlinked immediately by both sides.
  - Fallback dialogs now surface real errors cleanly instead of masking them as cancellation, and adding an account checks that installed root runtime scripts are up to date first.

## v1.2.1 (2026-11-30)

### UI Polish
- **Prominent Add Account Actions**: Upgraded the top-right toolbar **Add Account** control to a vibrant blue prominent button with both icon and label, and added a matching blue **Add Account** button directly below the account list on the main window.

## v1.2.0 (2026-11-30)

### New Official Icon Suite, Zero-Password Setup, Crisp Loopback Quality & Full Localization Audit
- **New Custom macOS Icon Suite**:
  - Replaced placeholder symbols with the redesigned `AppIcon.svg` and 5 matching monochrome template icons (Menu Bar idle/active, Store, Subscriptions, Add Account), automatically adapting to Light/Dark mode and system accent colors, rasterized cleanly via built-in macOS `WebKit` with zero third-party build dependencies.
- **Zero-Password Account Creation & First Launch**:
  - Added signed Keychain helper `store-vnc-keychain`: creating a hidden sandbox account now auto-generates a strong 28-character random local password in memory, sets it via `OpenDirectory`, and stores it directly in your macOS login Keychain pre-trusted for Apple's `Screen Sharing.app` (`srvr="127.0.0.1:<port>"`, `ptcl="vnc "`).
  - Eliminates both the password setup dialog and the first-connect password sheet while keeping secrets out of `argv`, files, and logs; removing accounts or uninstalling cleans up Keychain items automatically.
- **Crisp Loopback Quality (Full Quality Default + High Performance Option)**:
  - Added a 3-mode **Display Quality** selector in Settings (**Display & Sync**) and `applestorebox quality <fullQuality|highPerformance|adaptive>`.
  - Defaults to uncompressed **Full Quality** (`?quality=full&numVirtualDisplays=0` plus syncing `com.apple.ScreenSharing` `controlObserveQuality = 5`) for sharp, reliable rendering across all Macs and concurrent windows, with optional **High Performance** (`?quality=high&numVirtualDisplays=1`) available on Apple Silicon.
  - Expanded the `pf` loopback-only anchor to ports `5900:5902` (TCP/UDP, IPv4 & IPv6).
- **Instant One-Click Launch (Native Swift `AXUIElement`)**:
  - Rewrote `SelfLoginSheetConfirmer` from slow `NSAppleScript + System Events` polling to a pure native **50ms Swift `AXUIElement`** watcher — eliminating the extra System Events Automation permission prompt and working cleanly across all macOS languages.
  - Enabled by default with a dismissible one-click Accessibility guidance bar in the main window.
- **End-to-End Localization & Upgrade Polish**:
  - Fixed root `applestorebox-admin.sh` fallback dialogs showing English on Chinese macOS by passing explicit language codes and resolving real console user prefs with `sudo -H -u`.
  - Updated `CFBundleLocalizations` to standard BCP-47 (`en`, `zh-Hans`, `zh-Hant`) with real `.lproj/InfoPlist.strings` bundles so both macOS system language and per-app language overrides work seamlessly.
  - Dynamically localized unmodified default host profile strings, fixed remaining unlocalized CLI output, handled user-cancelled admin prompts gracefully (no scary `(-128)` alerts), and added automatic detection when root runtime scripts need a one-click update after upgrading the app.

## v1.1.0 (2026-11-30)

### Full Frontend Overhaul (Native macOS HIG)
- **Native `NSMenu` Menu Bar Tray** (CC Switch style):
  - Single-click an account to run the default action (Subscriptions or App Store); hold `⌥` to swap to the alternate action.
  - Press `1`–`9` while the menu is open to launch accounts directly by keyboard.
  - Displays live memory badges on running sandbox accounts with one-click logout & RAM release.
  - Menu bar icon fills automatically while any sandbox session is active.
- **Single-Column Account Card Main Window**:
  - Flag- and color-coded account cards with live status chips, memory figures, prominent default action button, double-click launch, and `⋯` / context menus.
  - Replaced the static status banner with an auto-dismissing bottom activity toast.
  - Compact top-right isolation health pill with a 4-check popover and step-by-step onboarding cards.
- **Native 4-Tab Settings Window** (`⌘,`): General, Display & Sync, Command Line (with 1-click CLI symlink install/copy), and Security.
- **Region-Aware Add/Edit Account Sheets**: Pick from common App Store storefronts to auto-fill display name and CLI alias, with real-time validation and live card preview.
- **Modal Error Alerts Everywhere**: Errors surface as native alerts even when running in Menu Bar Only mode.

## v1.0.0 (2026-11-30)

- Initial open-source release: zero-2FA multi-account Mac App Store & subscription switching via hidden local macOS user isolation and loopback `Screen Sharing`.
- Automatic silent host HID & UI preference sync (pointer acceleration, scroll direction/speed, keyboard remaps, input sources, appearance, Dock).
- Hardened local loopback security (`pf` anchor blocking all non-`lo0` port 5900 traffic + boot LaunchDaemon + `root:wheel 0755` runtime isolation), auto-logout on close, three entry modes, and `applestorebox` CLI.
