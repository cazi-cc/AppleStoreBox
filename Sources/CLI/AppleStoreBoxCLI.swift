import AppKit
import Foundation

private func printUsage() {
    print(L10n.t("""
    AppleStoreBox CLI v\(AppleStoreBoxIdentifiers.version) — macOS 多 Apple Store 账号免二次验证秒切工具

    用法:
      applestorebox init                               一次性初始化本机安全隔离环境（root 运行目录 + pf 5900 回环锁）
      applestorebox list                               列出所有已配置账号与回环端点
      applestorebox open <alias>                       打开指定账号的 App Store 首页
      applestorebox subs <alias>                       直达指定账号的 App Store 订阅管理页
      applestorebox stop <alias>                       立即注销释放指定副号的虚拟会话内存
      applestorebox sync                               将主账号键鼠/滚轮/改键/输入法/外观无感同步给所有副号
      applestorebox status                             查看安全隔离防线与各副号内存状态
      applestorebox mode <both|menuBarOnly|windowOnly> 切换 AppleStoreBox 图形端主力入口形态
      applestorebox ui                                 打开 AppleStoreBox 主窗口
      applestorebox settings                           打开 AppleStoreBox 偏好设置窗口
      applestorebox add <alias> <名称> [区码] [区名]     新增一个隐藏极简副号（需一次管理员授权）
      applestorebox remove <alias> [--keep-user]       移除指定副号（默认连同隐藏系统用户一并删除）
      applestorebox uninstall                          彻底卸载本机隔离防线与所有 applestorebox_* 隐藏副号
      applestorebox version                            输出版本号
    """, """
    AppleStoreBox CLI v\(AppleStoreBoxIdentifiers.version) — Zero-2FA Multi-Account Mac App Store Switcher

    Usage:
      applestorebox init                               One-time setup (root-owned runtime + loopback-only pf lock on 5900)
      applestorebox list                               List all configured accounts and loopback endpoints
      applestorebox open <alias>                       Open App Store Home for the given account
      applestorebox subs <alias>                       Jump straight to Subscriptions for the given account
      applestorebox stop <alias>                       Log out sandbox virtual session to reclaim RAM
      applestorebox sync                               Sync host mouse/scroll/keyboard/input/appearance to all sandboxes
      applestorebox status                             Show loopback firewall status and per-account process memory
      applestorebox mode <both|menuBarOnly|windowOnly> Switch AppleStoreBox GUI primary presentation mode
      applestorebox ui                                 Open AppleStoreBox main window
      applestorebox settings                           Open AppleStoreBox settings window
      applestorebox add <alias> <name> [code] [region] Create a hidden sandbox user (one admin prompt)
      applestorebox remove <alias> [--keep-user]       Remove a sandbox account (deletes local user unless --keep-user)
      applestorebox uninstall                          Completely remove pf rules, Screen Sharing config, and sandbox users
      applestorebox version                            Print version
    """))
}

private func isAppleStoreBoxAppRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: AppleStoreBoxIdentifiers.appBundleID).isEmpty
}

private func openViaRunningApp(_ urlString: String) -> Bool {
    guard isAppleStoreBoxAppRunning(), let url = URL(string: urlString) else { return false }
    return NSWorkspace.shared.open(url)
}

private func openStandaloneProfile(_ profile: StoreProfile, target: LaunchTarget, settings: AppleStoreBoxSettings) {
    if !profile.isSandbox {
        if target == .subscriptions {
            for url in AppleStoreBoxSubscriptionsURL.orderedCandidates {
                if NSWorkspace.shared.open(url) {
                    print(L10n.t("已打开本机主力账号的订阅管理页。", "Opened host App Store Subscriptions page."))
                    return
                }
            }
            fputs(L10n.t("无法打开本机 App Store 订阅管理页。\n", "Could not open host App Store Subscriptions page.\n"), stderr)
            exit(1)
        } else {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: "/System/Applications/App Store.app"),
                configuration: NSWorkspace.OpenConfiguration()
            )
            print(L10n.t("已打开本机主力 App Store。", "Opened host App Store."))
            return
        }
    }

    if settings.autoSyncHostPreferences {
        if let summary = try? HostPreferenceSync.exportFromCurrentUser() {
            print("[AppleStoreBox] \(L10n.t("已同步主账号键鼠与外观", "Synced host preferences")) (\(summary.globalKeyCount) / \(summary.byHostKeyCount) / \(summary.domainCount))")
        }
    }

    let intentFile = AppleStoreBoxPaths.intentFile(for: profile.localUsername)
    let logoutFile = AppleStoreBoxPaths.logoutFile(for: profile.localUsername)
    try? FileManager.default.removeItem(at: logoutFile)
    let stamp = Int(Date().timeIntervalSince1970 * 1000)
    try? "\(target.rawValue) \(stamp)\n".write(to: intentFile, atomically: true, encoding: .utf8)

    let relay = ProfileLoopbackRelay(username: profile.localUsername, listenPort: profile.relayPort)
    relay.onReady = {
        let urlString = "vnc://\(profile.localUsername)@127.0.0.1:\(profile.relayPort)"
        print("[AppleStoreBox] Loopback relay ready: 127.0.0.1:\(profile.relayPort) -> 127.0.0.1:5900")
        DispatchQueue.main.async {
            guard let url = URL(string: urlString), NSWorkspace.shared.open(url) else {
                fputs("[AppleStoreBox] \(L10n.t("无法启动系统屏幕共享。", "Failed to launch macOS Screen Sharing."))\n", stderr)
                exit(1)
            }
            if settings.autoConfirmSelfLoginSheet {
                SelfLoginSheetConfirmer.confirmInBackground(for: profile.localUsername)
            }
        }
    }
    relay.onActive = {
        print("[AppleStoreBox] \(L10n.t("已连入「\(profile.displayName)」独立虚拟会话，关窗后自动释放。", "Connected to \"\(profile.displayName)\" virtual session. Will release on close."))")
    }
    relay.onAllClosed = {
        if settings.autoLogoutOnClose {
            print("[AppleStoreBox] \(L10n.t("检测到窗口关闭，正在注销释放内存…", "Window closed; logging out sandbox session to reclaim RAM…"))")
            try? "logout\n".write(to: logoutFile, atomically: true, encoding: .utf8)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                print("[AppleStoreBox] \(L10n.t("释放完成。", "Session released."))")
                exit(0)
            }
        } else {
            exit(0)
        }
    }
    relay.onFailed = { err in
        fputs("[AppleStoreBox] \(err.localizedDescription)\n", stderr)
        exit(1)
    }

    do {
        try relay.start()
    } catch {
        fputs("[AppleStoreBox] \(error.localizedDescription)\n", stderr)
        exit(1)
    }

    RunLoop.main.run()
}

private func runShell(_ path: String, _ args: [String]) -> (Int32, String) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: path)
    proc.arguments = args
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = pipe
    do {
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return (proc.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    } catch {
        return (1, error.localizedDescription)
    }
}

private func runAdmin(prompt: String, args: [String], preferBundled: Bool = false) -> (Int32, String) {
    guard let tools = AppleStoreBoxPaths.resolvedAdminScripts(preferBundled: preferBundled) else {
        return (1, L10n.t(
            "找不到内置管理脚本，请确认 AppleStoreBox.app 已正确安装，或先运行 `applestorebox init`。",
            "Admin scripts not found. Make sure AppleStoreBox.app is installed or run `applestorebox init` first."
        ))
    }
    return runShell("/usr/bin/osascript", [tools.appleScript.path, prompt, tools.adminScript.path] + args)
}

@main
struct AppleStoreBoxCLIMain {
    static func main() {
        let store = AppleStoreBoxConfigStore()
        var config = store.loadOrInitialize()
        let args = Array(CommandLine.arguments.dropFirst())

        guard let command = args.first else {
            printUsage()
            exit(0)
        }

        switch command {
        case "help", "-h", "--help":
            printUsage()

        case "version", "-v", "--version":
            print("AppleStoreBox \(AppleStoreBoxIdentifiers.version)")

        case "init":
            guard let infra = AppleStoreBoxPaths.bundledInfraDir() else {
                fputs(L10n.t("未找到 AppleStoreBox.app 内置基础设施脚本。\n", "Bundled Infra directory not found inside AppleStoreBox.app.\n"), stderr)
                exit(1)
            }
            let (code, out) = runAdmin(
                prompt: L10n.t(
                    "AppleStoreBox：安装系统隔离运行环境与 5900 仅本机回环 pf 防火墙规则",
                    "AppleStoreBox: Install root-owned runtime and loopback-only pf lock for port 5900"
                ),
                args: ["install-infra", infra.path],
                preferBundled: true
            )
            if code != 0 {
                fputs("\(out)\n", stderr)
                exit(1)
            }
            _ = try? HostPreferenceSync.exportFromCurrentUser()
            print(L10n.t("本机安全隔离环境初始化完成。", "Local isolation environment initialized cleanly."))

        case "list", "ls":
            print(L10n.t("别名\t名称\t\t\t地区\t本地用户\t\t端点", "ALIAS\tNAME\t\t\tREGION\tLOCAL USER\t\tENDPOINT"))
            print("---------------------------------------------------------------------")
            for p in config.profiles {
                let portText = p.isSandbox ? "127.0.0.1:\(p.relayPort)" : L10n.t("本机直开", "host")
                print("\(p.alias)\t\(p.displayName)\t\t\(p.badgeText)\t\(p.localUsername)\t\t\(portText)")
            }

        case "open", "subs", "subscriptions":
            guard args.count >= 2 else {
                fputs(L10n.t("缺少账号别名，例如：applestorebox \(command) us\n", "Missing alias, e.g.: applestorebox \(command) us\n"), stderr)
                exit(64)
            }
            let alias = AppleStoreBoxConfigStore.sanitizeAlias(args[1])
            let target: LaunchTarget = (command == "open") ? .store : .subscriptions
            guard let profile = config.profiles.first(where: { $0.alias == alias || $0.localUsername == alias }) else {
                fputs(L10n.t("未找到账号：\(alias)。请先运行 `applestorebox list` 查看。\n", "Unknown account: \(alias). Run `applestorebox list` first.\n"), stderr)
                exit(1)
            }
            if openViaRunningApp("applestorebox://open?alias=\(profile.alias)&target=\(target.rawValue)") {
                print(L10n.t("已交由 AppleStoreBox.app 唤起「\(profile.displayName)」（\(target.displayName)）。", "Dispatched to AppleStoreBox.app: \"\(profile.displayName)\" (\(target.displayName))."))
            } else {
                openStandaloneProfile(profile, target: target, settings: config.settings)
            }

        case "stop", "release":
            guard args.count >= 2 else {
                fputs(L10n.t("缺少账号别名，例如：applestorebox stop us\n", "Missing alias, e.g.: applestorebox stop us\n"), stderr)
                exit(64)
            }
            let alias = AppleStoreBoxConfigStore.sanitizeAlias(args[1])
            guard let profile = config.profiles.first(where: { $0.alias == alias || $0.localUsername == alias }),
                  profile.isSandbox
            else {
                fputs(L10n.t("未找到可释放的沙盒副号：\(alias)\n", "No sandbox account matched: \(alias)\n"), stderr)
                exit(1)
            }
            if openViaRunningApp("applestorebox://stop?alias=\(profile.alias)") {
                print(L10n.t("已通知 AppleStoreBox.app 注销释放「\(profile.displayName)」。", "Requested AppleStoreBox.app to release \"\(profile.displayName)\"."))
            } else {
                let logoutFile = AppleStoreBoxPaths.logoutFile(for: profile.localUsername)
                try? "logout\n".write(to: logoutFile, atomically: true, encoding: .utf8)
                print(L10n.t("已发送注销释放信号给 \(profile.localUsername)。", "Sent logout signal to \(profile.localUsername)."))
            }

        case "sync":
            do {
                let summary = try HostPreferenceSync.exportFromCurrentUser()
                print(L10n.t(
                    "已无感同步主账号键鼠/滚轮/键盘改键/输入法与外观：\(summary.globalKeyCount) 项全局 + \(summary.byHostKeyCount) 项外设 + \(summary.domainCount) 个偏好域。",
                    "Synced host input & UI preferences: \(summary.globalKeyCount) global, \(summary.byHostKeyCount) HID, \(summary.domainCount) domains."
                ))
            } catch {
                fputs("\(error.localizedDescription)\n", stderr)
                exit(1)
            }

        case "status":
            let fm = FileManager.default
            let runtimeOK = fm.isExecutableFile(atPath: AppleStoreBoxPaths.installedAdminScript.path)
            let (lCode, lOut) = runShell("/bin/launchctl", ["print", "system/com.apple.screensharing"])
            let (_, netstatOut) = runShell("/usr/sbin/netstat", ["-an", "-p", "tcp"])
            let listening = (lCode == 0 && lOut.contains("vnc-server"))
                || netstatOut.split(separator: "\n").contains { $0.contains(".5900 ") && $0.contains("LISTEN") }
            let pfLocked = fm.fileExists(atPath: AppleStoreBoxIdentifiers.pfAnchorPath)
            let pfDaemon = fm.fileExists(atPath: AppleStoreBoxIdentifiers.pfDaemonPlistPath)
            print("\(L10n.t("AppleStoreBox.app 运行中", "AppleStoreBox.app running")): \(isAppleStoreBoxAppRunning() ? L10n.t("是", "yes") : L10n.t("否", "no"))")
            print("\(L10n.t("主力入口形态", "Presentation mode")):    \(config.settings.presentationMode.displayName)")
            print("\(L10n.t("root 特权运行时", "Root runtime")):         \(runtimeOK ? L10n.t("已部署", "installed") : L10n.t("未部署", "missing"))")
            print("\(L10n.t("屏幕共享 5900 监听", "Screen Sharing 5900")):  \(listening ? L10n.t("就绪（launchd 托管）", "ready (launchd)") : L10n.t("未启动", "disabled"))")
            print("\(L10n.t("pf 仅回环隔离规则", "pf loopback anchor")):   \(pfLocked ? L10n.t("已配置", "configured") : L10n.t("未配置", "missing"))")
            print("\(L10n.t("开机持久 pf 守护", "Boot pf daemon")):       \(pfDaemon ? L10n.t("已安装", "installed") : L10n.t("未安装", "missing"))")
            print("")
            for p in config.profiles where p.isSandbox {
                let (code, psOut) = runShell("/bin/ps", ["-u", p.localUsername, "-o", "rss="])
                var count = 0
                var kb = 0.0
                if code == 0 {
                    for line in psOut.split(separator: "\n") {
                        if let v = Double(line.trimmingCharacters(in: .whitespaces)) {
                            count += 1
                            kb += v
                        }
                    }
                }
                print("\(p.alias) (\(p.localUsername)): \(count) procs, ~\(String(format: "%.1f", kb / 1024.0)) MB")
            }

        case "mode":
            guard args.count >= 2, let mode = PresentationMode(rawValue: args[1]) else {
                fputs("Usage: applestorebox mode <both|menuBarOnly|windowOnly>\n", stderr)
                exit(64)
            }
            config.settings.presentationMode = mode
            try? store.save(config)
            print("\(L10n.t("已将主力入口形态切换为：", "Presentation mode updated to: "))\(mode.displayName)")
            if isAppleStoreBoxAppRunning() {
                _ = openViaRunningApp("applestorebox://settings")
            }

        case "ui":
            if !openViaRunningApp("applestorebox://window") {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/Applications/AppleStoreBox.app"),
                    configuration: NSWorkspace.OpenConfiguration()
                )
            }

        case "settings":
            if !openViaRunningApp("applestorebox://settings") {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/Applications/AppleStoreBox.app"),
                    configuration: NSWorkspace.OpenConfiguration()
                )
            }

        case "add":
            guard args.count >= 3 else {
                fputs("Usage: applestorebox add <alias> <displayName> [regionCode] [regionName]\n", stderr)
                exit(64)
            }
            let alias = AppleStoreBoxConfigStore.sanitizeAlias(args[1])
            let displayName = args[2]
            let regionCode = (args.count >= 4 ? args[3] : alias).uppercased()
            let regionName = args.count >= 5 ? args[4] : displayName

            guard AppleStoreBoxConfigStore.isValidAlias(alias) else {
                fputs("\(ConfigStorageError.invalidAlias.localizedDescription)\n", stderr)
                exit(64)
            }
            guard !config.profiles.contains(where: { $0.alias == alias }) else {
                fputs("\(ConfigStorageError.duplicateAlias(alias).localizedDescription)\n", stderr)
                exit(1)
            }
            let username = AppleStoreBoxConfigStore.suggestedSandboxUsername(for: alias)
            let port = AppleStoreBoxConfigStore.nextAvailablePort(in: config.profiles)

            let (code, output) = runAdmin(
                prompt: L10n.t(
                    "AppleStoreBox：创建隐藏极简副号 \(username)（\(displayName)）",
                    "AppleStoreBox: Create hidden sandbox user \(username) (\(displayName))"
                ),
                args: ["add-user", username, displayName]
            )
            if code != 0 {
                fputs("\(output)\n", stderr)
                exit(1)
            }
            config.profiles.append(
                StoreProfile(
                    alias: alias,
                    displayName: displayName,
                    regionCode: regionCode,
                    regionName: regionName,
                    kind: .sandboxUser,
                    localUsername: username,
                    relayPort: port
                )
            )
            try? store.save(config)
            _ = try? HostPreferenceSync.exportFromCurrentUser()
            print(L10n.t(
                "已成功新增副号「\(displayName)」（alias=\(alias), user=\(username), port=127.0.0.1:\(port)）。",
                "Added sandbox account \"\(displayName)\" (alias=\(alias), user=\(username), endpoint=127.0.0.1:\(port))."
            ))

        case "remove", "rm":
            guard args.count >= 2 else {
                fputs("Usage: applestorebox remove <alias> [--keep-user]\n", stderr)
                exit(64)
            }
            let alias = AppleStoreBoxConfigStore.sanitizeAlias(args[1])
            let keepUser = args.contains("--keep-user")
            guard let profile = config.profiles.first(where: { $0.alias == alias || $0.localUsername == alias }),
                  profile.isSandbox
            else {
                fputs(L10n.t("未找到可删除的副号：\(alias)\n", "No removable sandbox account matched: \(alias)\n"), stderr)
                exit(1)
            }
            if !keepUser {
                let (code, output) = runAdmin(
                    prompt: L10n.t(
                        "AppleStoreBox：删除本机隐藏沙盒副号 \(profile.localUsername)",
                        "AppleStoreBox: Delete hidden sandbox user \(profile.localUsername)"
                    ),
                    args: ["remove-user", profile.localUsername]
                )
                if code != 0 {
                    fputs("\(output)\n", stderr)
                    exit(1)
                }
            }
            config.profiles.removeAll { $0.id == profile.id }
            try? store.save(config)
            print(L10n.t("已移除副号「\(profile.displayName)」。", "Removed \"\(profile.displayName)\"."))

        case "uninstall":
            let (code, output) = runAdmin(
                prompt: L10n.t(
                    "AppleStoreBox：彻底卸载系统隔离环境与所有 applestorebox_* 隐藏副号",
                    "AppleStoreBox: Completely uninstall isolation infrastructure and all applestorebox_* sandbox users"
                ),
                args: ["uninstall-all"]
            )
            if code != 0 {
                fputs("\(output)\n", stderr)
                exit(1)
            }
            config.profiles.removeAll { $0.isSandbox }
            try? store.save(config)
            print(L10n.t("已彻底卸载 AppleStoreBox 系统隔离环境。", "AppleStoreBox system infrastructure completely uninstalled."))

        default:
            fputs(L10n.t("未知命令：\(command)\n", "Unknown command: \(command)\n"), stderr)
            printUsage()
            exit(64)
        }
    }
}
