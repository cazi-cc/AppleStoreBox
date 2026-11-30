# Security Model & Policy

AppleStoreBox is designed around minimal privilege, zero Apple ID credential handling, and strict local loopback isolation.

## 1. Zero Apple ID Credential Exposure

- AppleStoreBox **never** asks for, reads, caches, or stores your Apple ID email or password.
- Each regional Apple ID is signed in natively inside Apple's own `App Store.app` running under an isolated standard macOS user account (`applestorebox_*`), using Apple's native Keychain and `amsaccountsd`/`accountsd` session storage.
- Local sandbox window passwords are collected directly by macOS SecurityAgent / native hidden dialog and passed solely via stdin pipe in RAM to Apple's `OpenDirectory` API (`ODRecord.changePassword`). They never touch command-line arguments (`argv`), files, environment variables, or logs.

## 2. Network Isolation (Port 5900 Loopback Lock)

Enabling macOS Screen Sharing starts `launchd`'s `vnc-server` listener on port `5900`. To guarantee zero exposure to LAN or Internet peers:

1. **Packet Filter (`pf`) Anchor**: `/etc/pf.anchors/dev.applestorebox.loopback` enforces:
   ```pf
   block drop in quick on ! lo0 proto { tcp udp } to any port 5900
   ```
   This drops all non-loopback inbound IPv4 and IPv6 traffic destined for port `5900` across every external interface (Ethernet, Wi-Fi, VPN).
2. **Reboot Persistence**: `/Library/LaunchDaemons/dev.applestorebox.pf.plist` executes `/sbin/pfctl -E -f /etc/pf.conf` on every boot so the loopback lock remains active across restarts.
3. **Service ACL (`com.apple.access_screensharing`)**: Restricted strictly to dedicated `applestorebox_*` standard users (the primary admin user is excluded from Screen Sharing login and saved for exact restoration on uninstall).
4. **Loopback Relay Binding**: `ProfileLoopbackRelay` binds strictly to `127.0.0.1:<port>` (`NWEndpoint.Host.ipv4(.loopback)`) and forwards solely to `127.0.0.1:5900`.

## 3. Privilege Boundary & Local Privilege Escalation Prevention

- **Root-Owned Executables (`/Library/Application Support/AppleStoreBox`, `root:wheel 0755`)**:
  All elevated scripts (`applestorebox-admin.sh`, `session-agent.sh`, `apply-host-prefs.py`, `set-user-password`) live exclusively in a root-owned, non-group-writable directory so unprivileged local users cannot tamper with or swap scripts executed as root or inside sandbox logins.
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
