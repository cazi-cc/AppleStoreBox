import AppKit
import Foundation

struct InfraHealthStatus: Equatable {
    var runtimeInstalled: Bool = false
    var runtimeScriptsUpToDate: Bool = true
    var screenSharingListening: Bool = false
    var pfLoopbackLocked: Bool = false
    var pfLaunchDaemonInstalled: Bool = false
    var cliInstalled: Bool = false
    var accessibilityGranted: Bool = false
    var activeSandboxProcesses: [String: (count: Int, rssMB: Double)] = [:]

    var isInfraReady: Bool {
        runtimeInstalled && screenSharingListening && pfLoopbackLocked && pfLaunchDaemonInstalled
    }

    var needsRuntimeUpdate: Bool {
        isInfraReady && !runtimeScriptsUpToDate
    }

    static func == (lhs: InfraHealthStatus, rhs: InfraHealthStatus) -> Bool {
        guard lhs.runtimeInstalled == rhs.runtimeInstalled,
              lhs.runtimeScriptsUpToDate == rhs.runtimeScriptsUpToDate,
              lhs.screenSharingListening == rhs.screenSharingListening,
              lhs.pfLoopbackLocked == rhs.pfLoopbackLocked,
              lhs.pfLaunchDaemonInstalled == rhs.pfLaunchDaemonInstalled,
              lhs.cliInstalled == rhs.cliInstalled,
              lhs.accessibilityGranted == rhs.accessibilityGranted,
              lhs.activeSandboxProcesses.count == rhs.activeSandboxProcesses.count
        else { return false }
        for (k, lv) in lhs.activeSandboxProcesses {
            guard let rv = rhs.activeSandboxProcesses[k],
                  lv.count == rv.count,
                  Int(lv.rssMB.rounded()) == Int(rv.rssMB.rounded())
            else { return false }
        }
        return true
    }
}

private enum AdminHelperError: LocalizedError {
    case cancelled
    case missingScripts
    case failed(Int, String)

    var isCancelled: Bool {
        if case .cancelled = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return L10n.t("已取消操作。", "Action cancelled.")
        case .missingScripts:
            return L10n.t(
                "找不到系统管理脚本，请先运行初始化或重新下载安装 AppleStoreBox.app。",
                "Admin helper script not found. Please initialize or reinstall AppleStoreBox.app."
            )
        case .failed(_, let detail):
            return detail.isEmpty
                ? L10n.t("操作未完成或执行失败", "Action did not complete")
                : detail
        }
    }
}

@MainActor
final class AppleStoreBoxController: ObservableObject {
    @Published var config: AppleStoreBoxConfig
    @Published var sessionStates: [UUID: SessionRuntimeState] = [:]
    @Published var health = InfraHealthStatus()
    @Published var lastSyncSummary: HostPreferenceSyncSummary?
    @Published var statusBanner: String?
    @Published var alertError: String?
    @Published var isBusyAdminAction = false

    private let store: AppleStoreBoxConfigStore
    private var relays: [UUID: ProfileLoopbackRelay] = [:]

    var onPresentationModeChanged: ((PresentationMode) -> Void)?

    var showsMenuBar: Bool {
        config.settings.presentationMode.showsMenuBar
    }

    init(store: AppleStoreBoxConfigStore = AppleStoreBoxConfigStore()) {
        self.store = store
        self.config = store.loadOrInitialize()
        refreshHealth()
        if config.settings.autoSyncHostPreferences && FileManager.default.fileExists(atPath: AppleStoreBoxPaths.sharedDir.path) {
            syncHostPreferences(silent: true)
        }
    }

    func reloadFromDisk() {
        config = store.loadOrInitialize()
        applyActivationPolicy()
    }

    func applyActivationPolicy() {
        guard NSApp != nil else { return }
        let mode = config.settings.presentationMode
        let target: NSApplication.ActivationPolicy = mode.showsDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != target {
            NSApp.setActivationPolicy(target)
        }
        onPresentationModeChanged?(mode)
    }

    func updateSettings(_ mutate: (inout AppleStoreBoxSettings) -> Void) {
        mutate(&config.settings)
        persistConfig()
        applyActivationPolicy()
    }

    func persistConfig() {
        do {
            try store.save(config)
        } catch {
            alertError = L10n.t("保存配置失败：\(error.localizedDescription)", "Failed to save config: \(error.localizedDescription)")
        }
    }

    func state(for profile: StoreProfile) -> SessionRuntimeState {
        sessionStates[profile.id] ?? .idle
    }

    func refreshHealth() {
        let profiles = config.profiles
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            var next = InfraHealthStatus()
            next.runtimeInstalled = fm.isExecutableFile(atPath: AppleStoreBoxPaths.installedAdminScript.path)
            next.runtimeScriptsUpToDate = next.runtimeInstalled && AppleStoreBoxPaths.areInstalledRuntimeScriptsUpToDate()
            next.screenSharingListening = Self.checkPort5900Listening()
            next.pfLoopbackLocked = fm.fileExists(atPath: AppleStoreBoxIdentifiers.pfAnchorPath)
            next.pfLaunchDaemonInstalled = fm.fileExists(atPath: AppleStoreBoxIdentifiers.pfDaemonPlistPath)
            next.cliInstalled = fm.isExecutableFile(atPath: AppleStoreBoxPaths.cliInstallPath.path)
            next.accessibilityGranted = SelfLoginSheetConfirmer.hasAccessibilityPermission

            for profile in profiles where profile.isSandbox {
                next.activeSandboxProcesses[profile.localUsername] = Self.measureUserProcesses(profile.localUsername)
            }

            DispatchQueue.main.async {
                self.health = next
            }
        }
    }

    func syncHostPreferences(silent: Bool = false) {
        do {
            let summary = try HostPreferenceSync.exportFromCurrentUser()
            lastSyncSummary = summary
            if !silent {
                statusBanner = L10n.t(
                    "已无感同步主账号键鼠/滚轮/键盘改键/输入法与外观（\(summary.globalKeyCount) 项全局 + \(summary.byHostKeyCount) 项外设 + \(summary.domainCount) 个偏好域）",
                    "Synced host input, mouse, keyboard, and UI preferences (\(summary.globalKeyCount) global, \(summary.byHostKeyCount) HID, \(summary.domainCount) domains)"
                )
            }
        } catch {
            if !silent {
                alertError = L10n.t("同步主账号偏好失败：\(error.localizedDescription)", "Failed to sync host preferences: \(error.localizedDescription)")
            }
        }
    }

    func installCLISymlink(silent: Bool = false) {
        let execURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/applestorebox")
        guard FileManager.default.isExecutableFile(atPath: execURL.path) else {
            if !silent {
                alertError = L10n.t(
                    "未在应用包内找到内置 CLI 可执行文件。",
                    "Embedded CLI executable not found inside AppleStoreBox.app."
                )
            }
            return
        }
        let cliLink = AppleStoreBoxPaths.cliInstallPath
        let cliDir = cliLink.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: cliLink.path) || (try? FileManager.default.attributesOfItem(atPath: cliLink.path)) != nil {
                try? FileManager.default.removeItem(at: cliLink)
            }
            try FileManager.default.createSymbolicLink(at: cliLink, withDestinationURL: execURL)
            refreshHealth()
            if !silent {
                statusBanner = L10n.t(
                    "已安装命令行入口：\(cliLink.path)",
                    "Installed CLI symlink at \(cliLink.path)"
                )
            }
        } catch {
            if !silent {
                alertError = L10n.t(
                    "安装 CLI 软链失败：\(error.localizedDescription)",
                    "Failed to install CLI symlink: \(error.localizedDescription)"
                )
            }
        }
    }

    func installOrRepairInfra() {
        guard let infraDir = AppleStoreBoxPaths.bundledInfraDir() else {
            alertError = L10n.t(
                "未找到应用内置的基础设施脚本，请重新下载安装 AppleStoreBox.app。",
                "Bundled infrastructure scripts were not found inside AppleStoreBox.app. Please reinstall AppleStoreBox.app."
            )
            return
        }

        let isUpdate = health.isInfraReady
        let lang = L10n.languageCode
        isBusyAdminAction = true
        statusBanner = isUpdate
            ? L10n.t("正在更新受保护的运行脚本与仅回环防火墙规则…", "Updating protected runtime scripts and loopback firewall rules…")
            : L10n.t(
                "正在初始化本机安全隔离环境（root:wheel 运行目录 + 5900–5902 仅回环 pf 规则 + 屏幕共享）…",
                "Initializing local isolation infrastructure (root:wheel runtime, loopback-only pf lock, Screen Sharing)…"
            )

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.runAdminHelper(
                prompt: isUpdate
                    ? L10n.t(
                        "AppleStoreBox：更新受保护的运行脚本（含零密码钥匙串写入与 5900–5902 仅回环 pf 规则）",
                        "AppleStoreBox: Update protected runtime scripts (zero-password Keychain helper and loopback-only pf rules for ports 5900–5902)"
                    )
                    : L10n.t(
                        "AppleStoreBox：安装系统隔离运行环境、启用仅本机回环 5900–5902 的 pf 防火墙规则及重启守护",
                        "AppleStoreBox: Install isolated local runtime, loopback-only pf rule for ports 5900–5902, and reboot persistence daemon"
                    ),
                args: ["install-infra", infraDir.path, lang],
                preferBundled: true
            )
            DispatchQueue.main.async {
                self.isBusyAdminAction = false
                switch result {
                case .success:
                    self.installCLISymlink(silent: true)
                    if self.config.settings.autoSyncHostPreferences {
                        self.syncHostPreferences(silent: true)
                    }
                    self.refreshHealth()
                    self.statusBanner = isUpdate
                        ? L10n.t("受保护的运行脚本已更新至最新版本。", "Protected runtime scripts updated to the latest version.")
                        : L10n.t(
                            "本机安全隔离环境初始化完成，现在可以新增或一键打开副号了。",
                            "Local isolation infrastructure is ready. You can now add and launch sandbox accounts."
                        )
                case .failure(let error):
                    if error.isCancelled {
                        self.statusBanner = L10n.t("已取消操作", "Action cancelled")
                    } else {
                        self.alertError = L10n.t(
                            "初始化隔离环境失败：\(error.localizedDescription)",
                            "Failed to initialize isolation environment: \(error.localizedDescription)"
                        )
                    }
                }
            }
        }
    }

    func uninstallAllInfra() {
        for profile in config.profiles where profile.isSandbox {
            if let relay = relays.removeValue(forKey: profile.id) {
                relay.stop()
            }
            sessionStates[profile.id] = .idle
        }

        let lang = L10n.languageCode
        let sandboxProfilesToClean = config.profiles.filter(\.isSandbox)
        isBusyAdminAction = true
        statusBanner = L10n.t("正在卸载系统隔离环境与隐藏副号…", "Uninstalling local isolation environment and hidden sandbox users…")

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.runAdminHelper(
                prompt: L10n.t(
                    "AppleStoreBox：彻底卸载系统隔离环境（关闭屏幕共享、移除 pf 规则与重启守护、删除所有 applestorebox_* 隐藏副号）",
                    "AppleStoreBox: Uninstall isolation infrastructure (disable Screen Sharing, remove pf rule & daemon, delete all applestorebox_* sandbox users)"
                ),
                args: ["uninstall-all", lang],
                preferBundled: false
            )
            if case .success = result {
                for p in sandboxProfilesToClean {
                    SandboxCredentialHelper.deleteFromLoginKeychain(
                        server: "127.0.0.1:\(p.relayPort)",
                        username: p.localUsername
                    )
                }
            }
            DispatchQueue.main.async {
                self.isBusyAdminAction = false
                switch result {
                case .success:
                    self.config.profiles.removeAll { $0.isSandbox }
                    self.persistConfig()
                    self.refreshHealth()
                    self.statusBanner = L10n.t(
                        "系统隔离环境、pf 防火墙规则与全部隐藏副号均已彻底清理恢复。",
                        "Isolation infrastructure, pf rules, and all sandbox accounts have been cleanly removed."
                    )
                case .failure(let error):
                    if error.isCancelled {
                        self.statusBanner = L10n.t("已取消卸载", "Uninstall cancelled")
                    } else {
                        self.alertError = L10n.t(
                            "卸载系统隔离环境失败：\(error.localizedDescription)",
                            "Failed to uninstall isolation infrastructure: \(error.localizedDescription)"
                        )
                    }
                }
            }
        }
    }

    func openProfile(_ profile: StoreProfile, target: LaunchTarget) {
        if !profile.isSandbox {
            openHostMainAppStore(target: target)
            return
        }

        if !health.runtimeInstalled {
            alertError = L10n.t(
                "尚未初始化本机隔离环境，请先点击主窗口顶部的「一键初始化」。",
                "Local isolation infrastructure is not initialized yet. Click 'Set Up Now' at the top of the window first."
            )
            return
        }

        if config.settings.autoSyncHostPreferences {
            syncHostPreferences(silent: true)
        }

        do {
            try writeIntent(target, for: profile.localUsername)
            try? FileManager.default.removeItem(at: AppleStoreBoxPaths.logoutFile(for: profile.localUsername))
        } catch {
            alertError = L10n.t("写入会话意图失败：\(error.localizedDescription)", "Failed to write session intent: \(error.localizedDescription)")
            return
        }

        let displayName = profile.localizedDisplayName
        if relays[profile.id] != nil {
            activateScreenSharing()
            statusBanner = L10n.t(
                "已向「\(displayName)」发送跳转请求：\(target.displayName)",
                "Sent jump request to \"\(displayName)\": \(target.displayName)"
            )
            return
        }

        let hasOtherActiveSandbox = relays.keys.contains { $0 != profile.id }
        let quality = config.settings.displayQuality
        quality.applyScreenSharingClientPreference()

        sessionStates[profile.id] = .launching
        let relay = ProfileLoopbackRelay(username: profile.localUsername, listenPort: profile.relayPort)
        let profileID = profile.id
        let username = profile.localUsername
        let port = profile.relayPort

        relay.onReady = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let url = quality.vncURL(
                    username: username,
                    port: port,
                    otherActiveSandboxSessions: hasOtherActiveSandbox
                ), NSWorkspace.shared.open(url) else {
                    self.relays.removeValue(forKey: profileID)
                    relay.stop()
                    self.sessionStates[profileID] = .idle
                    self.alertError = L10n.t(
                        "无法拉起系统「屏幕共享」连接到 127.0.0.1:\(port)。",
                        "Could not open macOS Screen Sharing for 127.0.0.1:\(port)."
                    )
                    return
                }
                self.statusBanner = L10n.t(
                    "已拉起「\(displayName)」独立虚拟会话（\(target.displayName)）",
                    "Launched virtual session for \"\(displayName)\" (\(target.displayName))"
                )
                if self.config.settings.autoConfirmSelfLoginSheet {
                    SelfLoginSheetConfirmer.confirmInBackground(for: username)
                }
            }
        }

        relay.onActive = { [weak self] in
            DispatchQueue.main.async {
                self?.sessionStates[profileID] = .active
                self?.refreshHealth()
            }
        }

        relay.onAllClosed = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.relays.removeValue(forKey: profileID)
                if self.config.settings.autoLogoutOnClose {
                    self.triggerSessionLogout(profileID: profileID, username: username, displayName: displayName)
                } else {
                    self.sessionStates[profileID] = .idle
                    self.statusBanner = L10n.t(
                        "已关闭「\(displayName)」窗口（会话保留热缓存）",
                        "Closed \"\(displayName)\" window (session kept warm)"
                    )
                }
            }
        }

        relay.onFailed = { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.relays.removeValue(forKey: profileID)
                self.sessionStates[profileID] = .idle
                self.alertError = L10n.t(
                    "本机回环中继启动失败（127.0.0.1:\(port)）：\(error.localizedDescription)",
                    "Loopback relay failed on 127.0.0.1:\(port): \(error.localizedDescription)"
                )
            }
        }

        relays[profile.id] = relay
        do {
            try relay.start()
        } catch {
            relays.removeValue(forKey: profile.id)
            sessionStates[profile.id] = .idle
            alertError = L10n.t(
                "无法绑定本机回环端口 127.0.0.1:\(port)：\(error.localizedDescription)",
                "Failed to bind loopback port 127.0.0.1:\(port): \(error.localizedDescription)"
            )
        }
    }

    func releaseProfile(_ profile: StoreProfile) {
        guard profile.isSandbox else { return }
        if let relay = relays.removeValue(forKey: profile.id) {
            relay.stop()
        }
        triggerSessionLogout(
            profileID: profile.id,
            username: profile.localUsername,
            displayName: profile.localizedDisplayName
        )
    }

    func updateProfileMetadata(
        _ profile: StoreProfile,
        displayName: String,
        regionCode: String,
        regionName: String,
        note: String
    ) throws {
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw ConfigStorageError.emptyDisplayName }
        guard let idx = config.profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        config.profiles[idx].displayName = trimmedName
        config.profiles[idx].regionCode = regionCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        config.profiles[idx].regionName = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        config.profiles[idx].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        persistConfig()
    }

    func addSandboxProfile(
        alias rawAlias: String,
        displayName rawName: String,
        regionCode rawCode: String,
        regionName rawRegion: String,
        note rawNote: String
    ) {
        guard health.runtimeInstalled else {
            alertError = L10n.t(
                "请先点击「一键初始化」，完成后再添加隐藏副号。",
                "Please complete the one-time setup before adding a sandbox account."
            )
            return
        }
        guard health.runtimeScriptsUpToDate else {
            alertError = L10n.t(
                "检测到受保护的运行脚本有新版本，请先点击主窗口顶部的「一键更新」，完成后再添加副号。",
                "Protected runtime scripts need updating first. Click Update at the top of the main window before adding an account."
            )
            return
        }

        let alias = AppleStoreBoxConfigStore.sanitizeAlias(rawAlias)
        let displayName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let regionCode = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let regionName = rawRegion.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !displayName.isEmpty else {
            alertError = ConfigStorageError.emptyDisplayName.localizedDescription
            return
        }
        guard AppleStoreBoxConfigStore.isValidAlias(alias) else {
            alertError = ConfigStorageError.invalidAlias.localizedDescription
            return
        }
        if config.profiles.contains(where: { $0.alias == alias }) {
            alertError = ConfigStorageError.duplicateAlias(alias).localizedDescription
            return
        }

        let username = AppleStoreBoxConfigStore.suggestedSandboxUsername(for: alias)
        guard AppleStoreBoxConfigStore.isValidUsername(username) else {
            alertError = ConfigStorageError.invalidUsername.localizedDescription
            return
        }
        if config.profiles.contains(where: { $0.localUsername == username }) {
            alertError = ConfigStorageError.duplicateUsername(username).localizedDescription
            return
        }

        let port = AppleStoreBoxConfigStore.nextAvailablePort(in: config.profiles)
        let lang = L10n.languageCode
        let callerUser = NSUserName()
        let serverKey = "127.0.0.1:\(port)"
        let keychainLabel = "AppleStoreBox (\(displayName))"
        isBusyAdminAction = true
        statusBanner = L10n.t(
            "正在创建隐藏沙盒副号 \(username)（自动配置随机窗口密码与本机钥匙串）…",
            "Creating hidden sandbox user \(username) (auto-configuring local Keychain credential)…"
        )

        DispatchQueue.global(qos: .userInitiated).async {
            let generatedPassword = SandboxCredentialHelper.generateRandomPassword()
            let storedInKeychain = SandboxCredentialHelper.storeInLoginKeychain(
                server: serverKey,
                username: username,
                label: keychainLabel,
                password: generatedPassword
            )

            let prompt = L10n.t(
                "AppleStoreBox：创建隐藏极简副号 \(username)（\(displayName)）并自动配置本机屏幕共享钥匙串",
                "AppleStoreBox: Create hidden sandbox user \(username) (\(displayName)) and configure loopback Screen Sharing Keychain"
            )

            let result: Result<String, AdminHelperError>
            if storedInKeychain {
                do {
                    result = try SandboxCredentialHelper.withEphemeralPasswordFile(generatedPassword) { pwURL in
                        Self.runAdminHelper(
                            prompt: prompt,
                            args: ["add-user", username, displayName, "--caller-user", callerUser, "--password-file", pwURL.path, lang],
                            preferBundled: false
                        )
                    }
                } catch {
                    result = .failure(.failed(1, error.localizedDescription))
                }
                if case .failure = result {
                    SandboxCredentialHelper.deleteFromLoginKeychain(server: serverKey, username: username)
                }
            } else {
                result = Self.runAdminHelper(
                    prompt: prompt,
                    args: ["add-user", username, displayName, "--caller-user", callerUser, lang],
                    preferBundled: false
                )
            }
            DispatchQueue.main.async {
                self.isBusyAdminAction = false
                switch result {
                case .success(let output):
                    let profile = StoreProfile(
                        alias: alias,
                        displayName: displayName,
                        regionCode: regionCode.isEmpty ? alias.uppercased() : regionCode,
                        regionName: regionName.isEmpty ? displayName : regionName,
                        kind: .sandboxUser,
                        localUsername: username,
                        relayPort: port,
                        note: note
                    )
                    self.config.profiles.append(profile)
                    self.persistConfig()
                    if self.config.settings.autoSyncHostPreferences {
                        self.syncHostPreferences(silent: true)
                    }
                    self.refreshHealth()
                    if output.contains("CREATED_WITH_KEYCHAIN:") {
                        self.statusBanner = L10n.t(
                            "已新增副号「\(displayName)」，窗口密码已自动存入本机钥匙串，点一下即可启动。",
                            "Added \"\(displayName)\". Its local window credential was saved to Keychain — one click to launch."
                        )
                    } else {
                        self.statusBanner = L10n.t(
                            "已新增副号「\(displayName)」（\(username)），首次点开登录一次 Apple ID 即可永久免二次验证。",
                            "Added \"\(displayName)\" (\(username)). Sign in to Apple ID once in its window for permanent zero-2FA access."
                        )
                    }
                case .failure(let error):
                    if error.isCancelled {
                        self.statusBanner = L10n.t("已取消新增副号", "Add account cancelled")
                    } else {
                        self.alertError = L10n.t("新增副号失败：\(error.localizedDescription)", "Failed to add account: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    func removeSandboxProfile(_ profile: StoreProfile, deleteSystemUser: Bool) {
        guard profile.isSandbox else {
            alertError = ConfigStorageError.cannotDeleteHostMain.localizedDescription
            return
        }
        releaseProfile(profile)

        let displayName = profile.localizedDisplayName
        if !deleteSystemUser {
            config.profiles.removeAll { $0.id == profile.id }
            persistConfig()
            refreshHealth()
            statusBanner = L10n.t(
                "已从 AppleStoreBox 列表移除「\(displayName)」（本机系统用户保留）。",
                "Removed \"\(displayName)\" from AppleStoreBox (local macOS user kept)."
            )
            return
        }

        let lang = L10n.languageCode
        isBusyAdminAction = true
        statusBanner = L10n.t("正在移除系统隐藏副号 \(profile.localUsername)…", "Removing hidden system user \(profile.localUsername)…")
        let username = profile.localUsername
        let port = profile.relayPort
        let id = profile.id

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.runAdminHelper(
                prompt: L10n.t(
                    "AppleStoreBox：删除本机隐藏沙盒副号 \(username)（\(displayName)）",
                    "AppleStoreBox: Delete hidden local sandbox user \(username) (\(displayName))"
                ),
                args: ["remove-user", username, lang],
                preferBundled: false
            )
            if case .success = result {
                SandboxCredentialHelper.deleteFromLoginKeychain(server: "127.0.0.1:\(port)", username: username)
            }
            DispatchQueue.main.async {
                self.isBusyAdminAction = false
                switch result {
                case .success:
                    self.config.profiles.removeAll { $0.id == id }
                    self.persistConfig()
                    self.refreshHealth()
                    self.statusBanner = L10n.t(
                        "已彻底删除副号「\(displayName)」及系统用户 \(username)。",
                        "Deleted \"\(displayName)\" and local user \(username)."
                    )
                case .failure(let error):
                    if error.isCancelled {
                        self.statusBanner = L10n.t("已取消删除副号", "Delete cancelled")
                    } else {
                        self.alertError = L10n.t("删除副号失败：\(error.localizedDescription)", "Failed to delete account: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    func handleIncomingURL(_ url: URL, openWindow: (String) -> Void) {
        guard url.scheme == "applestorebox" else { return }
        reloadFromDisk()
        let host = url.host ?? ""
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func param(_ name: String) -> String? {
            queryItems.first(where: { $0.name == name })?.value
        }

        switch host {
        case "open":
            guard let alias = param("alias"),
                  let profile = config.profiles.first(where: { $0.alias == alias || $0.localUsername == alias })
            else {
                alertError = L10n.t("未找到简称对应的账号。", "No account matched that alias.")
                return
            }
            let target = LaunchTarget(rawValue: param("target") ?? "") ?? config.settings.defaultAction
            openProfile(profile, target: target)
        case "stop":
            guard let alias = param("alias"),
                  let profile = config.profiles.first(where: { $0.alias == alias || $0.localUsername == alias })
            else { return }
            releaseProfile(profile)
        case "sync":
            syncHostPreferences(silent: false)
        case "window":
            NSApp.activate(ignoringOtherApps: true)
            openWindow("main")
        case "settings":
            NSApp.activate(ignoringOtherApps: true)
            openWindow("settings")
        default:
            break
        }
    }

    private func openHostMainAppStore(target: LaunchTarget) {
        switch target {
        case .store:
            let appURL = URL(fileURLWithPath: "/System/Applications/App Store.app")
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            statusBanner = L10n.t("已打开本机主力 App Store", "Opened host App Store")
        case .subscriptions:
            for url in AppleStoreBoxSubscriptionsURL.orderedCandidates {
                if NSWorkspace.shared.open(url) {
                    statusBanner = L10n.t("已打开本机主力账号的订阅管理页", "Opened host Subscriptions page")
                    return
                }
            }
            alertError = L10n.t("无法拉起本机 App Store 订阅管理页。", "Could not open the App Store Subscriptions page.")
        }
    }

    private func activateScreenSharing() {
        let appURL = URL(fileURLWithPath: "/System/Applications/Utilities/Screen Sharing.app")
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    private func writeIntent(_ target: LaunchTarget, for username: String) throws {
        try FileManager.default.createDirectory(at: AppleStoreBoxPaths.sharedDir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let payload = "\(target.rawValue) \(stamp)\n"
        let file = AppleStoreBoxPaths.intentFile(for: username)
        try payload.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
    }

    private func triggerSessionLogout(profileID: UUID, username: String, displayName: String) {
        sessionStates[profileID] = .releasing
        let file = AppleStoreBoxPaths.logoutFile(for: username)
        try? "logout\n".write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        statusBanner = L10n.t(
            "已关闭「\(displayName)」窗口，正在注销释放副号内存…",
            "Closed \"\(displayName)\" window; logging out sandbox session to reclaim RAM…"
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self else { return }
            if self.relays[profileID] == nil {
                self.sessionStates[profileID] = .idle
            }
            self.refreshHealth()
            self.statusBanner = L10n.t("「\(displayName)」虚拟会话已注销释放", "\"\(displayName)\" virtual session released")
        }
    }

    nonisolated private static func runAdminHelper(
        prompt: String,
        args: [String],
        preferBundled: Bool
    ) -> Result<String, AdminHelperError> {
        guard let tools = AppleStoreBoxPaths.resolvedAdminScripts(preferBundled: preferBundled) else {
            return .failure(.missingScripts)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [tools.appleScript.path, prompt, tools.adminScript.path] + args
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let outText = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if proc.terminationStatus == 0 {
                return .success(outText)
            }
            var detail = errText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? outText.trimmingCharacters(in: .whitespacesAndNewlines)
                : errText.trimmingCharacters(in: .whitespacesAndNewlines)
            if proc.terminationStatus == 125
                || detail.contains("APPLESTOREBOX_CANCELLED")
                || detail.contains("(-128)")
                || detail.localizedCaseInsensitiveContains("user canceled")
                || detail.contains("用户已取消")
                || detail.contains("使用者已取消") {
                return .failure(.cancelled)
            }
            // Strip noisy AppleScript file-offset wrapper (`.../admin-run.applescript:917:999: execution error: ... (1)`)
            if let range = detail.range(of: "execution error: ") {
                detail = String(detail[range.upperBound...])
                    .replacingOccurrences(of: #"\s*\(\d+\)\s*$"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return .failure(.failed(Int(proc.terminationStatus), detail))
        } catch {
            return .failure(.failed(1, error.localizedDescription))
        }
    }

    nonisolated private static func checkPort5900Listening() -> Bool {
        let launchdProc = Process()
        launchdProc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        launchdProc.arguments = ["print", "system/com.apple.screensharing"]
        let lPipe = Pipe()
        launchdProc.standardOutput = lPipe
        launchdProc.standardError = Pipe()
        if (try? launchdProc.run()) != nil {
            let data = lPipe.fileHandleForReading.readDataToEndOfFile()
            launchdProc.waitUntilExit()
            if launchdProc.terminationStatus == 0,
               let text = String(data: data, encoding: .utf8),
               text.contains("vnc-server") {
                return true
            }
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        proc.arguments = ["-an", "-p", "tcp"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let text = String(data: data, encoding: .utf8) ?? ""
            return text.split(separator: "\n").contains { $0.contains(".5900 ") && $0.contains("LISTEN") }
        } catch {
            return false
        }
    }

    nonisolated private static func measureUserProcesses(_ username: String) -> (Int, Double) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-u", username, "-o", "rss="]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return (0, 0) }
            let text = String(data: data, encoding: .utf8) ?? ""
            var count = 0
            var totalKB = 0.0
            for line in text.split(separator: "\n") {
                if let kb = Double(line.trimmingCharacters(in: .whitespaces)) {
                    count += 1
                    totalKB += kb
                }
            }
            return (count, totalKB / 1024.0)
        } catch {
            return (0, 0)
        }
    }
}
