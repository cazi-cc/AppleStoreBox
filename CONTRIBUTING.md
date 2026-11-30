<a id="zh-cn"></a>

# 参与贡献指南

[简体中文](#zh-cn) | [English](#english)

欢迎提交 Issue、Pull Request 或不同 macOS 版本的兼容性反馈！

## 本地开发环境（无需完整 Xcode）

AppleStoreBox 仅依赖 **Xcode Command Line Tools** 即可完成全部编译、签名与测试：

```bash
xcode-select --install   # 如尚未安装

# 运行全部语法、安全白名单与 Swift 单元测试
./scripts/test.sh

# 仅编译不覆盖 /Applications（适合快速迭代开发）
./scripts/build.sh --no-install

# 编译、签名并安装到 /Applications/AppleStoreBox.app 与 ~/.local/bin/applestorebox
./scripts/build.sh
```

## 目录结构

```text
Sources/
  Shared/   数据模型、配置存储、主账号键鼠偏好导出、回环 TCP 中继、双语 L10n
  App/      AppKit/SwiftUI 应用入口、控制器、菜单栏菜单、主窗口卡片、分页设置窗口
  CLI/      独立 / IPC 双模式命令行工具 `applestorebox`
  Helper/   OpenDirectory 标准输入设密助手（零参数与磁盘泄露）
scripts/
  build.sh                无 Xcode 本地构建、图标生成、签名与打包脚本
  test.sh                 语法校验、偏好白名单纵深防御测试与 Swift 单元测试
  applestorebox-admin.sh  root 权限基础设施与隐藏副号管理脚本
  session-agent.sh        副号 Aqua 会话意图调度与关窗注销监听代理
  apply-host-prefs.py     副号端纵深防御白名单偏好即时生效器
  admin-run.applescript   自包含 macOS 原生管理员授权桥接脚本
docs/
  ARCHITECTURE.md         系统架构图与虚拟会话生命周期时序图
```

## 提交 PR 检查项

- 确保 `./scripts/test.sh` 与 `./scripts/build.sh --no-install` 零警告通过。
- 严禁硬编码个人用户名、UID、绝对个人路径或任何明文凭据。
- 所有特权执行脚本必须严格放在 `root:wheel 0755` 目录，偏好同步严格保持非敏感白名单。
- 新增用户可见文案请使用 `L10n.t(zh, en)` 同步提供中英文。

---

<a id="english"></a>

# Contributing to AppleStoreBox

[简体中文](#zh-cn) | [English](#english)

Contributions, bug reports, and macOS version compatibility feedback are very welcome!

## Local Development Setup

AppleStoreBox builds cleanly using **Xcode Command Line Tools only** — full Xcode is not required.

```bash
xcode-select --install   # if not already installed

# Run all syntax, security whitelist, and Swift unit tests
./scripts/test.sh

# Build without modifying /Applications (great for quick iteration)
./scripts/build.sh --no-install

# Build & install locally to /Applications/AppleStoreBox.app + ~/.local/bin/applestorebox
./scripts/build.sh
```

## Project Layout

```text
Sources/
  Shared/   Models, config store, host HID preference exporter, loopback TCP relay, L10n
  App/      AppKit/SwiftUI app entry, controller, menu bar menu, main window cards, tabbed settings
  CLI/      Standalone/IPC `applestorebox` command-line tool
  Helper/   OpenDirectory stdin password setter (zero argv/disk exposure)
scripts/
  build.sh                Reproducible CLT build, icon generation, signing & packaging
  test.sh                 Automated syntax, security whitelist, and Swift unit tests
  applestorebox-admin.sh  Root-owned infrastructure & hidden sandbox user management
  session-agent.sh        Sandbox Aqua session intent & clean logout watcher
  apply-host-prefs.py     Defense-in-depth guest preference applier
  admin-run.applescript   Self-contained macOS Authorization Services bridge
docs/
  ARCHITECTURE.md         System architecture & session lifecycle diagrams
```

## Pull Request Checklist

- Keep `./scripts/test.sh` and `./scripts/build.sh --no-install` passing cleanly with zero compiler warnings.
- Never hardcode personal usernames, UIDs, or machine-specific paths.
- Keep all privileged scripts inside `root:wheel 0755` paths and keep preference syncing strictly whitelisted to non-secret UX/HID keys.
- Provide bilingual strings via `L10n.t(zh, en)` for any new user-facing copy.
