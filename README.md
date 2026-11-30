# AppleStoreBox

**Zero-2FA, Multi-Account Mac App Store & Subscription Switcher — without leaving your main desktop.**

[English](./README.md) | [简体中文](./README.zh-CN.md)

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-007AFF.svg)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-Native-F05138.svg)](https://swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

---

## Why AppleStoreBox?

If you manage subscriptions or download apps across multiple regional Apple IDs (US, JP, CN, TR, etc.) on macOS, traditional tools rely on UI-automation scripts that sign out and sign back into the Mac App Store every single time. That means:
- You have to hand your Apple ID passwords to a third-party app/script;
- Signing out & in triggers frequent **Apple Two-Factor Authentication (2FA)** prompts;
- UI automation breaks whenever Apple changes App Store menus or dialogs.

**AppleStoreBox takes a fundamentally different, Apple-native approach:**
- Every secondary Apple ID lives in its own **hidden, ultra-minimal local macOS standard user** (`IsHidden = 1`, invisible on Boot/Lock Screen, **no iCloud**, App Store only).
- Because each macOS user owns an isolated `accountsd` + Keychain trusted session, once you sign in to an Apple ID inside its window **one time**, you get **permanent zero-password, zero-2FA switching** forever.
- **No desktop switching**: AppleStoreBox launches a lightweight local loopback TCP relay (`127.0.0.1:<port> -> 127.0.0.1:5900`) and opens the sandbox user's independent virtual desktop inside a native Retina `Screen Sharing.app` window right on your main desktop — jumping straight to **App Store** or **Subscriptions** (`macappstores://apps.apple.com/account/subscriptions`).
- **AppleStoreBox NEVER asks for or stores your Apple ID passwords.**

| Capability | UI-Automation Switchers | macOS Virtual Machines | **AppleStoreBox** |
| :--- | :---: | :---: | :---: |
| No Apple ID passwords stored | No | Yes | **Yes** |
| Zero 2FA after initial login | No | N/A | **Yes** |
| Works with Mac App Store | Fragile | Blocked by `Apple.Vz` | **Yes (Native)** |
| Stays on your main desktop | Yes | Yes | **Yes (Virtual Window)** |
| 0 GUI RAM when idle | Yes | Heavy (4–8 GB) | **Yes (Auto-Logout on Close)** |
| Syncs host mouse/keyboard feel | N/A | Manual | **Automatic & Silent** |

---

## Key Features

- **Three Entry Modes (Switch Live in Settings)**
  1. **Menu Bar Popover** — instant one-click switching (Store / Subscriptions / Release RAM)
  2. **Standalone Main Window** — account cards, live per-account RAM monitor, add/remove wizard, security health
  3. **Companion CLI (`applestorebox`)** — ideal for Terminal, Raycast, Alfred, or global hotkeys
- **Automatic Silent Host HID & UI Preference Sync**
  - Automatically syncs non-secret comfort preferences from your main macOS user to every sandbox user before launch (and live via `activateSettings -u`):
    - Pointer acceleration OFF (`com.apple.mouse.linear`), mouse/trackpad scaling, scroll speed & natural/traditional scroll direction (`com.apple.swipescrolldirection`)
    - External & built-in keyboard modifier remappings (`ByHost/.GlobalPreferences`), key repeat rate, input sources (`HIToolbox`), symbolic hotkeys
    - System language, locale, dark/light appearance, cursor size, and Dock behavior
- **Ultra-Lean Memory Lifecycle (16 GB Friendly)**
  - Closing a sandbox window gracefully quits App Store and logs out that sandbox user's GUI session automatically (logging out a local macOS session **never** signs out its Apple ID!).
- **Hardened Local Security Boundary**
  - macOS native `pf` firewall anchor (`dev.applestorebox.loopback`) blocks **all non-loopback inbound TCP/UDP port 5900 traffic** (both IPv4 & IPv6) — unreachable from LAN and Internet alike.
  - Persistent boot `LaunchDaemon` (`/Library/LaunchDaemons/dev.applestorebox.pf.plist`) keeps the loopback lock enforced after reboots.
  - Screen Sharing SACL (`com.apple.access_screensharing`) restricts access strictly to `applestorebox_*` sandbox users.
  - Privileged executables live exclusively in `root:wheel 0755` (`/Library/Application Support/AppleStoreBox`), completely separated from data-only IPC under `/Users/Shared/AppleStoreBox`.
- **Optional Zero-Click Entry**
  - Opt-in toggle in Settings to auto-confirm the Screen Sharing `"Log in as yourself"` sheet (requires Accessibility permission only if you enable this toggle).
- **1-Click Full Uninstall**
  - Cleanly disables Screen Sharing, removes `pf` rules & LaunchDaemon, restores prior ACL, and deletes all `applestorebox_*` hidden users from Settings or `applestorebox uninstall`.

---

## Requirements

- macOS 15.0 or later (tested up to macOS 27.2.1 on Apple Silicon)
- Xcode Command Line Tools (`xcode-select --install`) — **full Xcode is NOT required**

---

## Build & Install from Source

```bash
git clone https://github.com/cazi-cc/AppleStoreBox.git
cd AppleStoreBox

# Run automated tests
./scripts/test.sh

# Compile, sign, and install to /Applications/AppleStoreBox.app + ~/.local/bin/applestorebox
./scripts/build.sh
```

> Make sure `~/.local/bin` is in your `$PATH` to invoke `applestorebox` directly from Terminal.

---

## Quick Start

1. Open **AppleStoreBox** from `/Applications/AppleStoreBox.app` (or run `applestorebox ui`).
2. Click **Initialize** in the top banner (or run `applestorebox init`) — one administrator prompt sets up `/Library/Application Support/AppleStoreBox`, enables local Screen Sharing, and locks TCP/UDP 5900 strictly to `127.0.0.1` via `pf`.
3. Click **`+`** (or run `applestorebox add us "US Account" US "United States"`) to create a hidden local sandbox user and give it a local window password.
4. Click **Open App Store** or **Open Subscriptions** on the new account:
   - On the very first connection, enter that sandbox user's local window password in Screen Sharing, tick **Remember this password in my keychain**, and pick **Log in as yourself**.
   - Sign in to your regional Apple ID inside the window's **App Store** (do **not** sign in to system iCloud).
5. Close the window when finished. From now on, clicking **Store** or **Subs** opens that Apple ID with **zero Apple ID password and zero 2FA**.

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
applestorebox add <alias> <name> [code] [region] # Create a new hidden sandbox account
applestorebox remove <alias> [--keep-user]       # Remove a sandbox account
applestorebox uninstall                          # Complete system rollback
```

---

## Documentation

- [Architecture & Lifecycle (`docs/ARCHITECTURE.md`)](./docs/ARCHITECTURE.md)
- [Security Model (`SECURITY.md`)](./SECURITY.md)
- [Contributing (`CONTRIBUTING.md`)](./CONTRIBUTING.md)

## License

[MIT](./LICENSE)
