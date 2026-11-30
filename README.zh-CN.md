# AppleStoreBox

**免二次验证、不切主力桌面的 macOS 多区 Apple Store / 订阅管理秒切工具。**

[English](./README.md) | [简体中文](./README.zh-CN.md)

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-007AFF.svg)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-Native-F05138.svg)](https://swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

---

## 为什么做 AppleStoreBox？

如果你在 Mac 上同时管理多个地区（美区、日区、国区、土区等）的 App Store 订阅或外区应用，传统的开源切换工具都是靠 UI 自动化脚本反复「退出登录 → 填密重新登录」：
- 必须把 Apple ID 密码交给第三方工具保存；
- 每次切换都会频繁触发苹果**双重认证（2FA）**；
- macOS 一更新 App Store 界面，脚本就容易失效。

**AppleStoreBox 换了一条完全不同的苹果原生架构：**
- 每个副号运行在独立的**隐藏极简本地 macOS 标准用户**中（`IsHidden = 1`，开机和锁屏界面完全不可见，**不登 iCloud**，只登 App Store）。
- 每个本地用户拥有苹果原生独立的 `accountsd` 与钥匙串受信会话——**首次在窗口里登录一次 Apple ID 之后，以后永远 0 密码、0 二次验证！**
- **不离开你当前主力桌面**：AppleStoreBox 通过本机回环中继（`127.0.0.1:<端口> -> 127.0.0.1:5900`）拉起原生 Retina `屏幕共享` 独立虚拟窗口，直接落在当前桌面上，一键直达该账号的 **App Store** 或 **订阅管理页**（`macappstores://apps.apple.com/account/subscriptions`）。
- **AppleStoreBox 从不索取、也从不保存你的任何 Apple ID 密码。**

| 能力对比 | 传统 UI 自动填密切换器 | macOS 虚拟机 | **AppleStoreBox** |
| :--- | :---: | :---: | :---: |
| 无需保存 Apple ID 密码 | 否 | 是 | **是** |
| 首次登录后永久免二次验证 | 否 | 不适用 | **是** |
| 原生支持 Mac App Store | 易受 UI 改版影响 | 被 `Apple.Vz` 封禁 | **是（原生支持）** |
| 无需切换当前主力桌面 | 是 | 是 | **是（主桌面独立窗口）** |
| 闲置 0 图形内存占用 | 是 | 吃内存（4–8 GB） | **是（关窗自动注销释放）** |
| 自动同步主账号键鼠与外观手感 | 不适用 | 需手动配置 | **全自动无感同步** |

---

## 核心特性

- **三形态全支持，设置页实时切换**
  1. **顶部菜单栏常驻**（类 CC Switch 下拉面板，一键直达「商店 / 订阅 / 释放内存」）
  2. **独立桌面主窗口**（账号管理、实时进程/内存监控、向导式增删副号、安全边界自检）
  3. **配套命令行 CLI（`applestorebox`）**（适合终端、Raycast、Alfred 或全局快捷键触发）
- **主账号键鼠与外观偏好全自动无感同步**
  - 每次打开副号前自动把主账号的非敏感交互习惯同步给副号，并通过 `activateSettings -u` 即时生效：
    - **指针加速关闭**（`com.apple.mouse.linear`）、鼠标/触控板灵敏度、滚轮速度与非自然滚动方向（`com.apple.swipescrolldirection`）
    - 外接与内置键盘修饰键改键（`ByHost/.GlobalPreferences`）、按键重复速率、输入法列表（`HIToolbox`）、系统快捷键
    - 系统语言、地区、自动深浅色外观、光标大小与 Dock 习惯
- **16GB 内存友好设计**
  - 默认开启「关窗后自动注销副号会话」，先优雅退出 App Store 再清理图形桌面进程释放内存（注销本地会话**不会**登出 Apple ID！）。
- **严密本机安全边界**
  - 系统原生 `pf` 锚点规则（`dev.applestorebox.loopback`）阻断所有非 `lo0` 网卡的 `5900` 端口入站（同时覆盖 IPv4 与 IPv6），局域网与公网均无法连入。
  - 安装开机守护 `/Library/LaunchDaemons/dev.applestorebox.pf.plist`，重启 Mac 后依然持久锁定。
  - 屏幕共享访问白名单（`com.apple.access_screensharing`）仅放行专用 `applestorebox_*` 隐藏副号。
  - 所有特权执行脚本严格隔离在 `root:wheel 0755` 目录（`/Library/Application Support/AppleStoreBox`），与 `/Users/Shared/AppleStoreBox` 下的纯数据 IPC 彻底分离。
- **可选真·一键直入**
  - 可在偏好设置按需开启「自动点选“以本人身份登录”弹窗」（仅开启该选项时才需要辅助功能权限）。
- **一键彻底卸载**
  - 随时在设置窗口或终端运行 `applestorebox uninstall`，一键关闭屏幕共享、删除 `pf` 规则与开机守护、恢复原 ACL 并清理全部 `applestorebox_*` 隐藏副号。

---

## 环境要求

- macOS 15.0 及以上（已在 Apple Silicon macOS 27.2.1 完整实测）
- Xcode Command Line Tools（`xcode-select --install`），**无需安装完整 Xcode**

---

## 源码编译与安装

```bash
git clone https://github.com/cazi-cc/AppleStoreBox.git
cd AppleStoreBox

# 运行自动化测试（含语法校验、偏好白名单纵深防御测试与 Swift 单元测试）
./scripts/test.sh

# 无 Xcode 编译、签名并安装到 /Applications/AppleStoreBox.app 与 ~/.local/bin/applestorebox
./scripts/build.sh
```

> 请确保 `~/.local/bin` 已加入 `$PATH`，即可在终端直接运行 `applestorebox`。

---

## 快速上手

1. 打开 `/Applications/AppleStoreBox.app`（或运行 `applestorebox ui`）。
2. 点击顶部横幅的 **「一键初始化」**（或运行 `applestorebox init`）：一次性管理员授权部署 `root:wheel` 运行时、启用屏幕共享并将 5900 锁死为仅本机回环 `127.0.0.1`。
3. 点击右上角 **`+`**（或运行 `applestorebox add us 美区账号 US 美国`）创建一个隐藏副号并为其设置本机窗口密码。
4. 点击该账号的 **「打开 App Store」** 或 **「直达订阅管理」**：
   - 仅首次连接时，在屏幕共享框输入刚才设的本机窗口密码、勾选 **「在我的钥匙串中记住此密码」**，选择 **「以本人身份登录」**；
   - 在弹出的虚拟窗口 App Store 内登录你的副号 Apple ID（**无需登录系统 iCloud**）。
5. 用完直接关掉窗口即可。以后每次点「商店」或「订阅」，都是 **0 Apple ID 密码、0 二次验证**，且键鼠手感与主桌面完全一致。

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
applestorebox add <alias> <名称> [区码] [区名]     # 新增隐藏副号
applestorebox remove <alias> [--keep-user]       # 移除指定副号
applestorebox uninstall                          # 一键彻底卸载全部系统隔离配置
```

---

## 相关文档

- [系统架构与生命周期设计（`docs/ARCHITECTURE.md`）](./docs/ARCHITECTURE.md)
- [安全模型与权限边界（`SECURITY.md`）](./SECURITY.md)
- [参与贡献（`CONTRIBUTING.md`）](./CONTRIBUTING.md)

## 开源协议

[MIT](./LICENSE)
