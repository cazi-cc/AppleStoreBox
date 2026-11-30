<a id="zh-cn"></a>

# 更新日志

[简体中文](#zh-cn) | [English](#english)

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
- **全新 4 标签页原生 macOS 设置窗口**（`⌘,`）：分为「通用 / 同步与内存 / 命令行 / 安全」四页，内置一键安装/修复 CLI 软链与常用命令拷贝。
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
- **Native 4-Tab Settings Window** (`⌘,`): General, Sync & Memory, Command Line (with 1-click CLI symlink install/copy), and Security.
- **Region-Aware Add/Edit Account Sheets**: Pick from common App Store storefronts to auto-fill display name and CLI alias, with real-time validation and live card preview.
- **Modal Error Alerts Everywhere**: Errors surface as native alerts even when running in Menu Bar Only mode.

## v1.0.0 (2026-11-30)

- Initial open-source release: zero-2FA multi-account Mac App Store & subscription switching via hidden local macOS user isolation and loopback `Screen Sharing`.
- Automatic silent host HID & UI preference sync (pointer acceleration, scroll direction/speed, keyboard remaps, input sources, appearance, Dock).
- Hardened local loopback security (`pf` anchor blocking all non-`lo0` port 5900 traffic + boot LaunchDaemon + `root:wheel 0755` runtime isolation), auto-logout on close, three entry modes, and `applestorebox` CLI.
