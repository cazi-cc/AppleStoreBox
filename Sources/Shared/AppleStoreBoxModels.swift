import Foundation

enum AppleStoreBoxIdentifiers {
    static let version = "1.2.1"
    static let appBundleID = "dev.applestorebox.app"
    static let cliID = "dev.applestorebox.cli"
    static let pfAnchorName = "dev.applestorebox.loopback"
    static let pfAnchorPath = "/etc/pf.anchors/dev.applestorebox.loopback"
    static let pfDaemonPlistPath = "/Library/LaunchDaemons/dev.applestorebox.pf.plist"
    static let runtimeDirPath = "/Library/Application Support/AppleStoreBox"
}

enum StoreProfileKind: String, Codable, Equatable {
    case hostMain
    case sandboxUser
}

enum LaunchTarget: String, Codable, CaseIterable, Identifiable {
    case store
    case subscriptions

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .store: return L10n.t("App Store 首页", "App Store Home")
        case .subscriptions: return L10n.t("订阅管理页", "Subscriptions Page")
        }
    }
}

enum DisplayQuality: String, Codable, CaseIterable, Identifiable {
    case fullQuality
    case highPerformance
    case adaptive

    var id: String { rawValue }

    static var supportsHighPerformanceHost: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    var shortName: String {
        switch self {
        case .fullQuality: return L10n.t("最高画质", "Full Quality")
        case .highPerformance: return L10n.t("高性能 Retina", "High Performance")
        case .adaptive: return L10n.t("自适应", "Adaptive")
        }
    }

    var descriptionText: String {
        switch self {
        case .fullQuality:
            return L10n.t(
                "本机回环推荐：关闭自适应压缩，以无压缩全色彩打开虚拟窗口，清晰锐利且支持多副号同时开启。",
                "Recommended over loopback: disables adaptive compression for sharp, uncompressed full-color visuals and supports multiple concurrent windows."
            )
        case .highPerformance:
            return L10n.t(
                "尝试启用 Apple Silicon 高性能虚拟显示器（60fps、4:4:4 与动态 Retina 分辨率；若系统限制本机回环高性能流，可切回「最高画质」）。多窗口或 Intel 机型自动回退至最高画质。",
                "Requests Apple Silicon High Performance virtual display (60fps, 4:4:4, dynamic Retina; switch back to Full Quality if macOS restricts loopback High Performance). Falls back automatically on Intel Macs or a second window."
            )
        case .adaptive:
            return L10n.t(
                "由系统自动压缩画面以节省少量图形资源（画质较糊，仅建议低配机型使用）。",
                "Lets Screen Sharing dynamically compress frames to save GPU/CPU overhead (softer image)."
            )
        }
    }

    /// Synchronizes Apple's own `com.apple.ScreenSharing` quality default so standard mode
    /// uses uncompressed Full Quality (5) rather than blurry Adaptive compression (3).
    func applyScreenSharingClientPreference() {
        let defaults = UserDefaults(suiteName: "com.apple.ScreenSharing")
        switch self {
        case .fullQuality, .highPerformance:
            defaults?.set(5, forKey: "controlObserveQuality")
        case .adaptive:
            defaults?.set(3, forKey: "controlObserveQuality")
        }
    }

    /// Builds the loopback `vnc://` URL with Screen Sharing query options.
    /// When `otherActiveSandboxSessions` is true (macOS allows only one High Performance session at once)
    /// or on non-Apple Silicon hosts, `highPerformance` cleanly falls back to `fullQuality`.
    func vncURL(username: String, port: UInt16, otherActiveSandboxSessions: Bool = false) -> URL? {
        let effective: DisplayQuality
        if self == .highPerformance && (!Self.supportsHighPerformanceHost || otherActiveSandboxSessions) {
            effective = .fullQuality
        } else {
            effective = self
        }
        let query: String
        switch effective {
        case .highPerformance:
            query = "quality=high&numVirtualDisplays=1"
        case .fullQuality:
            query = "quality=full&numVirtualDisplays=0"
        case .adaptive:
            query = "quality=adaptive&numVirtualDisplays=0"
        }
        return URL(string: "vnc://\(username)@127.0.0.1:\(port)?\(query)")
    }
}

enum PresentationMode: String, Codable, CaseIterable, Identifiable {
    case both
    case menuBarOnly
    case windowOnly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .both:
            return L10n.t("菜单栏 + 独立窗口双开", "Menu Bar + Main Window")
        case .menuBarOnly:
            return L10n.t("仅顶部菜单栏常驻", "Menu Bar Only")
        case .windowOnly:
            return L10n.t("仅独立桌面窗口", "Main Window Only")
        }
    }

    var descriptionText: String {
        switch self {
        case .both:
            return L10n.t(
                "同时在顶部菜单栏和程序坞显示，点菜单栏秒切，也可打开完整管理窗口。",
                "Show both the menu bar menu for instant switching and the Dock icon for full management."
            )
        case .menuBarOnly:
            return L10n.t(
                "隐藏程序坞 Dock 图标，平时只驻留顶部菜单栏，点一下即选账号切换。",
                "Hide the Dock icon and live cleanly in the macOS menu bar for one-click switching."
            )
        case .windowOnly:
            return L10n.t(
                "不占用顶部菜单栏空间，需要时通过 Spotlight 或程序坞打开主窗口操作。",
                "Keep the menu bar clean and open AppleStoreBox as a regular desktop window when needed."
            )
        }
    }

    var showsMenuBar: Bool {
        self == .both || self == .menuBarOnly
    }

    var showsDockIcon: Bool {
        self == .both || self == .windowOnly
    }
}

struct StoreProfile: Codable, Equatable, Hashable, Identifiable {
    let id: UUID
    var alias: String
    var displayName: String
    var regionCode: String
    var regionName: String
    var kind: StoreProfileKind
    var localUsername: String
    var relayPort: UInt16
    var note: String

    init(
        id: UUID = UUID(),
        alias: String,
        displayName: String,
        regionCode: String,
        regionName: String,
        kind: StoreProfileKind,
        localUsername: String,
        relayPort: UInt16 = 0,
        note: String = ""
    ) {
        self.id = id
        self.alias = alias
        self.displayName = displayName
        self.regionCode = regionCode
        self.regionName = regionName
        self.kind = kind
        self.localUsername = localUsername
        self.relayPort = relayPort
        self.note = note
    }

    var badgeText: String {
        let trimmed = regionCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !trimmed.isEmpty { return trimmed }
        return kind == .hostMain ? "MAIN" : "APP"
    }

    var isSandbox: Bool {
        kind == .sandboxUser
    }

    /// Dynamically adapts unmodified built-in hostMain default names when the user switches language,
    /// while preserving any custom user-edited display name verbatim.
    var localizedDisplayName: String {
        if kind == .hostMain && (displayName == "主力账号（本机）" || displayName == "Main Account (Host)") {
            return L10n.t("主力账号（本机）", "Main Account (Host)")
        }
        return displayName
    }

    /// Dynamically adapts unmodified built-in hostMain default notes when the user switches language.
    var localizedNote: String {
        if kind == .hostMain
            && (note == "直接打开本机当前桌面 App Store，零切换开销。"
                || note == "Opens the native App Store directly on your primary macOS desktop.") {
            return L10n.t(
                "直接打开本机当前桌面 App Store，零切换开销。",
                "Opens the native App Store directly on your primary macOS desktop."
            )
        }
        return note
    }
}

struct AppleStoreBoxSettings: Codable, Equatable {
    var presentationMode: PresentationMode = .both
    var defaultAction: LaunchTarget = .subscriptions
    var displayQuality: DisplayQuality = .fullQuality
    var autoSyncHostPreferences: Bool = true
    var autoLogoutOnClose: Bool = true
    var autoConfirmSelfLoginSheet: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        presentationMode = try c.decodeIfPresent(PresentationMode.self, forKey: .presentationMode) ?? .both
        defaultAction = try c.decodeIfPresent(LaunchTarget.self, forKey: .defaultAction) ?? .subscriptions
        displayQuality = try c.decodeIfPresent(DisplayQuality.self, forKey: .displayQuality) ?? .fullQuality
        autoSyncHostPreferences = try c.decodeIfPresent(Bool.self, forKey: .autoSyncHostPreferences) ?? true
        autoLogoutOnClose = try c.decodeIfPresent(Bool.self, forKey: .autoLogoutOnClose) ?? true
        autoConfirmSelfLoginSheet = try c.decodeIfPresent(Bool.self, forKey: .autoConfirmSelfLoginSheet) ?? true
    }
}

struct AppleStoreBoxConfig: Codable, Equatable {
    var version: Int = 1
    var profiles: [StoreProfile]
    var settings: AppleStoreBoxSettings
}

enum SessionRuntimeState: Equatable {
    case idle
    case launching
    case active
    case releasing

    var label: String {
        switch self {
        case .idle: return L10n.t("未启动（0 图形内存）", "Idle (0 GUI RAM)")
        case .launching: return L10n.t("正在唤起虚拟会话…", "Starting virtual session…")
        case .active: return L10n.t("独立窗口运行中", "Virtual window active")
        case .releasing: return L10n.t("正在注销释放内存…", "Logging out to reclaim RAM…")
        }
    }
}

enum AppleStoreBoxPaths {
    static let runtimeDir = URL(fileURLWithPath: AppleStoreBoxIdentifiers.runtimeDirPath, isDirectory: true)
    static let sharedDir = URL(fileURLWithPath: "/Users/Shared/AppleStoreBox", isDirectory: true)
    static let hostPrefsDir = sharedDir.appendingPathComponent("host-prefs", isDirectory: true)
    static let hostPrefsSnapshot = hostPrefsDir.appendingPathComponent("snapshot.plist")
    static let hostPrefsStamp = hostPrefsDir.appendingPathComponent("stamp")
    static let configDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/applestorebox", isDirectory: true)
    static let configFile = configDir.appendingPathComponent("config.json")
    static let installedAdminScript = runtimeDir.appendingPathComponent("applestorebox-admin.sh")
    static let installedAdminAppleScript = runtimeDir.appendingPathComponent("admin-run.applescript")
    static let cliInstallPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/bin/applestorebox")

    static let runtimeArtifactNames: [String] = [
        "applestorebox-admin.sh",
        "session-agent.sh",
        "apply-host-prefs.py",
        "admin-run.applescript",
        "set-user-password",
        "store-vnc-keychain",
    ]

    static func intentFile(for username: String) -> URL {
        sharedDir.appendingPathComponent("intent_\(username)")
    }

    static func logoutFile(for username: String) -> URL {
        sharedDir.appendingPathComponent("logout_\(username)")
    }

    /// Resolves `AppleStoreBox.app/Contents/Resources/Infra` from either the GUI app
    /// or the symlinked `applestorebox` CLI inside `Contents/Helpers/applestorebox`.
    static func bundledInfraDir() -> URL? {
        let fm = FileManager.default
        if let bundleRes = Bundle.main.resourceURL {
            let candidate = bundleRes.appendingPathComponent("Infra", isDirectory: true)
            if fm.fileExists(atPath: candidate.appendingPathComponent("applestorebox-admin.sh").path) {
                return candidate
            }
        }

        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let contentsDir = execURL.deletingLastPathComponent().deletingLastPathComponent()
        let helperRelative = contentsDir.appendingPathComponent("Resources/Infra", isDirectory: true)
        if fm.fileExists(atPath: helperRelative.appendingPathComponent("applestorebox-admin.sh").path) {
            return helperRelative
        }

        let installedAppInfra = URL(fileURLWithPath: "/Applications/AppleStoreBox.app/Contents/Resources/Infra", isDirectory: true)
        if fm.fileExists(atPath: installedAppInfra.appendingPathComponent("applestorebox-admin.sh").path) {
            return installedAppInfra
        }

        return nil
    }

    /// Checks whether every bundled runtime script/helper matches the installed copy
    /// in `/Library/Application Support/AppleStoreBox` byte-for-byte.
    static func areInstalledRuntimeScriptsUpToDate() -> Bool {
        let fm = FileManager.default
        guard let bundled = bundledInfraDir() else {
            return fm.isExecutableFile(atPath: installedAdminScript.path)
        }
        for name in runtimeArtifactNames {
            let src = bundled.appendingPathComponent(name)
            let dst = runtimeDir.appendingPathComponent(name)
            guard fm.fileExists(atPath: src.path), fm.fileExists(atPath: dst.path) else {
                return false
            }
            if !fm.contentsEqual(atPath: src.path, andPath: dst.path) {
                return false
            }
        }
        return true
    }

    /// Returns the preferred (adminAppleScript, adminShellScript) pair.
    /// Once initialized, always prefers the `root:wheel 0755` installed copy under `/Library/Application Support/AppleStoreBox`.
    static func resolvedAdminScripts(preferBundled: Bool = false) -> (appleScript: URL, adminScript: URL)? {
        let fm = FileManager.default
        if !preferBundled,
           fm.fileExists(atPath: installedAdminAppleScript.path),
           fm.isExecutableFile(atPath: installedAdminScript.path) {
            return (installedAdminAppleScript, installedAdminScript)
        }
        if let infra = bundledInfraDir() {
            let appleScript = infra.appendingPathComponent("admin-run.applescript")
            let adminScript = infra.appendingPathComponent("applestorebox-admin.sh")
            if fm.fileExists(atPath: appleScript.path), fm.isExecutableFile(atPath: adminScript.path) {
                return (appleScript, adminScript)
            }
        }
        return nil
    }
}

enum AppleStoreBoxSubscriptionsURL {
    static let primary = URL(string: "macappstores://apps.apple.com/account/subscriptions")!
    static let fallback = URL(string: "itms-apps://apps.apple.com/account/subscriptions")!
    static let orderedCandidates: [URL] = [primary, fallback]
}
