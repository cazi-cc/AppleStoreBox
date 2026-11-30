# Contributing to AppleStoreBox

Contributions, bug reports, and macOS version compatibility feedback are very welcome!

## Local Development Setup

AppleStoreBox builds cleanly using **Xcode Command Line Tools only** — full Xcode is not required.

```bash
xcode-select --install   # if not already installed

# Run all syntax, whitelist security, and Swift unit tests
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
  App/      AppKit/SwiftUI app entry, controller, menu bar popover, main window, settings
  CLI/      Standalone/IPC `applestorebox` command-line tool
  Helper/   OpenDirectory stdin password setter (zero argv/disk exposure)
scripts/
  build.sh              Reproducible CLT build, icon generation, signing & packaging
  test.sh               Automated syntax, security whitelist, and Swift unit tests
  applestorebox-admin.sh     Root-owned infrastructure & hidden sandbox user management
  session-agent.sh      Sandbox Aqua session intent & clean logout watcher
  apply-host-prefs.py   Defense-in-depth guest preference applier
  admin-run.applescript Self-contained macOS Authorization Services bridge
docs/
  ARCHITECTURE.md       System architecture & session lifecycle diagrams
```

## Pull Request Checklist

- Keep `./scripts/test.sh` and `./scripts/build.sh --no-install` passing cleanly with zero compiler warnings.
- Never hardcode personal usernames, UIDs, or machine-specific paths.
- Keep all privileged scripts inside `root:wheel 0755` paths and keep preference syncing strictly whitelisted to non-secret UX/HID keys.
- Provide bilingual strings via `L10n.t(zh, en)` for any new user-facing copy.
