<a id="zh-cn"></a>

# 安全模型与安全策略

[简体中文](#zh-cn) | [English](#english)

AppleStoreBox 遵循**最小权限原则**、**零 Apple ID 凭据接触**与**严格本机回环隔离**三项核心安全设计。

## 1. 零 Apple ID 密码接触

- AppleStoreBox **从不索取、读取、缓存或保存**你的 Apple ID 账号或密码。
- 每个地区的 Apple ID 均在独立的标准 macOS 本地用户（`applestorebox_*`）内的官方 `App Store.app` 中原生登录，完全由苹果系统自身的钥匙串与 `amsaccountsd` / `accountsd` 托管。
- 创建隐藏副号时，由当前登录用户的 `AppleStoreBox` 进程在内存中通过 `SecRandomCopyBytes` 自动生成 28 位高强度随机本机窗口密码，原生存入当前用户登录钥匙串并仅授权系统 `/System/Applications/Utilities/Screen Sharing.app` 读取，随后通过用户私有 `0700` 临时目录内的一次性 `0600` 防软链文件（`O_CREAT|O_EXCL|O_NOFOLLOW`）移交 root `set-user-password`（Apple `OpenDirectory` `ODRecord.changePassword`）并由双端立即覆零删除；密码**绝不出现在命令行参数（`argv`）、环境变量、日志或持久文件中**。

## 2. 网络隔离（5900–5902 端口仅限本机回环）

启用 macOS 屏幕共享后会由 `launchd` 在 `5900` 端口托管 `vnc-server` 监听（Apple Silicon 高性能模式同时使用本机 UDP `5901–5902` 媒体流）。为彻底杜绝局域网或公网入站风险，AppleStoreBox 叠加了四层防线：

1. **系统原生 `pf` 防火墙锚点**：`/etc/pf.anchors/dev.applestorebox.loopback` 写入：
   ```pf
   block drop in quick on ! lo0 proto { tcp udp } to any port 5900:5902
   ```
   阻断除本机回环 `lo0` 以外**所有网卡**（以太网、Wi-Fi、VPN）对 `5900–5902` 端口的 IPv4 与 IPv6 入站访问。
2. **开机持久守护**：`/Library/LaunchDaemons/dev.applestorebox.pf.plist` 在每次启动 Mac 时执行 `/sbin/pfctl -E -f /etc/pf.conf`，确保重启后回环封锁依然持续有效。
3. **屏幕共享白名单（`com.apple.access_screensharing`）**：严格限定只允许专用 `applestorebox_*` 标准用户通过屏幕共享登录（默认移出当前主力管理员账号，并保存原始成员列表供卸载还原）。
4. **回环中继绑定**：`ProfileLoopbackRelay` 严格绑定至 `127.0.0.1:<port>`，仅转发至 `127.0.0.1:5900`。

## 3. 权限边界与防本地提权

- **特权执行目录隔离（`/Library/Application Support/AppleStoreBox`，`root:wheel 0755`）**：
  所有以 root 或子账号登录态执行的脚本和辅助程序（`applestorebox-admin.sh`、`session-agent.sh`、`apply-host-prefs.py`、`set-user-password`、`store-vnc-keychain`）全部存放在 `root:wheel 0755` 目录，普通本地用户无法篡改或替换。
- **纯数据共享目录（`/Users/Shared/AppleStoreBox`，`root:staff 1775` sticky bit）**：
  仅存放非可执行纯数据文件（`intent_*`、`logout_*`、`host-prefs/snapshot.plist`、`host-prefs/stamp`）。
- **纵深防御偏好白名单**：
  主账号导出端（`HostPreferenceSync.swift`）与副号导入端（`apply-host-prefs.py`）各自独立执行严格的非敏感键白名单（仅限鼠标指针加速、滚动方向、键盘改键、触控板、输入法、外观与 Dock），永不读取或写入凭据、钥匙串或 iCloud 域。
- **用户名正则防误删校验**：
  `applestorebox-admin.sh` 严格校验目标用户名必须匹配 `^applestorebox_[a-z0-9_]{1,20}$`，防止误操作任何非 AppleStoreBox 系统账号。

## 4. 一键彻底还原

在设置窗口点击“**彻底卸载系统隔离环境**”或运行 `applestorebox uninstall`，即可关闭屏幕共享、删除 `dev.applestorebox.pf` 守护与 `pf` 锚点、从 `/etc/pf.conf.applestorebox.bak` 还原 `/etc/pf.conf`、恢复原始 `com.apple.access_screensharing` 成员、删除全部 `applestorebox_*` 隐藏用户并清空运行目录。

## 漏洞反馈

如发现任何安全隐患，请通过 GitHub Security Advisories 私密提交，避免直接发布公开 Issue。

---

<a id="english"></a>

# Security Model & Policy

[简体中文](#zh-cn) | [English](#english)

AppleStoreBox is designed around **minimal privilege**, **zero Apple ID credential handling**, and **strict local loopback isolation**.

## 1. Zero Apple ID Credential Exposure

- AppleStoreBox **never** asks for, reads, caches, or stores your Apple ID email or password.
- Each regional Apple ID is signed in natively inside Apple's own `App Store.app` running under an isolated standard macOS user account (`applestorebox_*`), using Apple's native Keychain and `amsaccountsd`/`accountsd` session storage.
- Local sandbox window passwords are auto-generated in memory (`SecRandomCopyBytes`, 28 random characters) inside the logged-in user's native Aqua session, stored directly in the user's login Keychain with ACL trusting only Apple's `/System/Applications/Utilities/Screen Sharing.app`, and transferred to root `set-user-password` (`OpenDirectory` `ODRecord.changePassword`) via an atomic `0600` non-symlink ephemeral file (`O_CREAT|O_EXCL|O_NOFOLLOW`) in the user's private `0700` temp directory that is immediately zero-wiped and unlinked by both sides. Secrets never touch command-line arguments (`argv`), environment variables, logs, or persistent files.

## 2. Network Isolation (Ports 5900–5902 Loopback Lock)

Enabling macOS Screen Sharing starts `launchd`'s `vnc-server` listener on port `5900` (and Apple Silicon High Performance mode uses local UDP ports `5901–5902`). To guarantee zero exposure to LAN or Internet peers:

1. **Packet Filter (`pf`) Anchor**: `/etc/pf.anchors/dev.applestorebox.loopback` enforces:
   ```pf
   block drop in quick on ! lo0 proto { tcp udp } to any port 5900:5902
   ```
   This drops all non-loopback inbound IPv4 and IPv6 traffic destined for ports `5900–5902` across every external interface (Ethernet, Wi-Fi, VPN).
2. **Reboot Persistence**: `/Library/LaunchDaemons/dev.applestorebox.pf.plist` executes `/sbin/pfctl -E -f /etc/pf.conf` on every boot so the loopback lock remains active across restarts.
3. **Service ACL (`com.apple.access_screensharing`)**: Restricted strictly to dedicated `applestorebox_*` standard users (the primary admin user is excluded from Screen Sharing login and saved for exact restoration on uninstall).
4. **Loopback Relay Binding**: `ProfileLoopbackRelay` binds strictly to `127.0.0.1:<port>` (`NWEndpoint.Host.ipv4(.loopback)`) and forwards solely to `127.0.0.1:5900`.

## 3. Privilege Boundary & Local Privilege Escalation Prevention

- **Root-Owned Executables (`/Library/Application Support/AppleStoreBox`, `root:wheel 0755`)**:
  All elevated scripts (`applestorebox-admin.sh`, `session-agent.sh`, `apply-host-prefs.py`, `set-user-password`, `store-vnc-keychain`) live exclusively in a root-owned, non-group-writable directory so unprivileged local users cannot tamper with or swap scripts executed as root or inside sandbox logins.
- **Data-Only Shared IPC (`/Users/Shared/AppleStoreBox`, `root:staff 1775` sticky bit)**:
  Contains only non-executable plain data files (`intent_<user>`, `logout_<user>`, `host-prefs/snapshot.plist`, `host-prefs/stamp`).
- **Defense-in-Depth Preference Filtering**:
  Both the host exporter (`HostPreferenceSync.swift`) and guest applier (`apply-host-prefs.py`) independently enforce a strict whitelist of non-secret HID/UI keys (mouse acceleration, scroll direction, keyboard modifier remaps, input sources, appearance, Dock). Credential, Keychain, and iCloud domains are never read or applied.
- **Username Validation**:
  `applestorebox-admin.sh` rejects any target username that does not strictly match `^applestorebox_[a-z0-9_]{1,20}$`, preventing accidental modification or deletion of non-AppleStoreBox macOS users.

## 4. Clean Rollback

Running `applestorebox uninstall` (or clicking **Uninstall Infrastructure** in Settings) disables Screen Sharing, removes `dev.applestorebox.pf` and the `pf` anchor, restores `/etc/pf.conf` from `/etc/pf.conf.applestorebox.bak`, restores the original `com.apple.access_screensharing` membership, deletes all `applestorebox_*` users, and removes `/Library/Application Support/AppleStoreBox` and `/Users/Shared/AppleStoreBox`.

## Reporting a Vulnerability

If you discover a security issue, please report it privately via GitHub Security Advisories rather than opening a public issue.
