import AppKit
import Combine

/// Menu bar extra built on a native NSMenu (CC Switch-style tray): one click on an account
/// runs the default action, ⌥ swaps to the other action, and 1–9 pick accounts by keyboard.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    var onOpenMainWindow: () -> Void = {}
    var onOpenSettings: (SettingsPane) -> Void = { _ in }
    var onAddAccount: () -> Void = {}

    private final class AccountPayload {
        let id: UUID
        let target: LaunchTarget

        init(id: UUID, target: LaunchTarget) {
            self.id = id
            self.target = target
        }
    }

    private let controller: AppleStoreBoxController
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var isMenuOpen = false
    private var iconShowsLive: Bool?
    private var cancellables = Set<AnyCancellable>()

    init(controller: AppleStoreBoxController) {
        self.controller = controller
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.button?.toolTip = "AppleStoreBox"
        updateIcon()
        setVisible(controller.config.settings.presentationMode.showsMenuBar)

        // Main queue (not RunLoop.main) so updates also land while the menu is tracking.
        controller.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.controllerDidChange() }
            .store(in: &cancellables)
    }

    func setVisible(_ visible: Bool) {
        statusItem.isVisible = visible
        if !visible {
            menu.cancelTracking()
        }
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        controller.reloadFromDisk()
        controller.refreshHealth()
        rebuild()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
    }

    // MARK: Building

    private func controllerDidChange() {
        updateIcon()
        if isMenuOpen {
            rebuild()
        }
    }

    private func updateIcon() {
        let anyLive = controller.config.profiles.contains { $0.isSandbox && controller.state(for: $0).isLive }
        guard anyLive != iconShowsLive else { return }
        iconShowsLive = anyLive
        statusItem.button?.image = MenuImages.templateAsset(
            anyLive ? "MenuBarActiveTemplate" : "MenuBarIdleTemplate",
            fallbackSymbol: anyLive ? "bag.fill" : "bag",
            size: 18,
            description: "AppleStoreBox"
        )
    }

    private func rebuild() {
        menu.removeAllItems()

        let settings = controller.config.settings
        let health = controller.health
        let busy = controller.isBusyAdminAction

        if busy {
            let item = NSMenuItem(title: controller.statusBanner ?? L10n.t("正在处理…", "Working…"), action: nil, keyEquivalent: "")
            item.image = MenuImages.symbol("hourglass")
            item.isEnabled = false
            menu.addItem(item)
            menu.addItem(.separator())
        } else if !health.isInfraReady {
            let item = actionItem(
                L10n.t("完成一次性初始化…", "Finish One-Time Setup…"),
                symbol: "exclamationmark.shield",
                action: #selector(setUpInfra)
            )
            item.subtitle = L10n.t("副号需要先初始化本机隔离环境", "Required before using secondary accounts")
            menu.addItem(item)
            menu.addItem(.separator())
        } else if health.needsRuntimeUpdate {
            let item = actionItem(
                L10n.t("更新受保护的运行脚本…", "Update Protected Runtime…"),
                symbol: "arrow.triangle.2.circlepath",
                action: #selector(setUpInfra)
            )
            item.subtitle = L10n.t("应用最新零密码钥匙串与语言修复", "Apply latest Keychain & localization updates")
            menu.addItem(item)
            menu.addItem(.separator())
        }

        menu.addItem(.sectionHeader(title: L10n.t("App Store 账号", "App Store Accounts")))

        let profiles = controller.config.profiles
        for (index, profile) in profiles.enumerated() {
            let state = controller.state(for: profile)
            menu.addItem(accountItem(profile, state: state, target: settings.defaultAction, index: index, isAlternate: false, busy: busy))
            menu.addItem(accountItem(profile, state: state, target: settings.defaultAction.other, index: index, isAlternate: true, busy: busy))
        }

        let hint = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        hint.attributedTitle = NSAttributedString(
            string: L10n.t(
                "单击：\(settings.defaultAction.shortName)　按住 ⌥：\(settings.defaultAction.other.shortName)",
                "Click: \(settings.defaultAction.shortName)   ⌥-click: \(settings.defaultAction.other.shortName)"
            ),
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        )
        hint.isEnabled = false
        menu.addItem(hint)

        let live = profiles.filter { $0.isSandbox && controller.state(for: $0).isLive }
        if !live.isEmpty {
            menu.addItem(.separator())
            for profile in live {
                let item = actionItem(
                    L10n.t("注销「\(profile.localizedDisplayName)」释放内存", "Log Out \"\(profile.localizedDisplayName)\""),
                    symbol: "eject",
                    action: #selector(releaseAccount(_:))
                )
                item.representedObject = AccountPayload(id: profile.id, target: settings.defaultAction)
                if let mb = controller.health.activeSandboxProcesses[profile.localUsername]?.rssMB, mb > 0 {
                    item.subtitle = L10n.t("当前占用约 \(Int(mb.rounded())) MB", "Using about \(Int(mb.rounded())) MB")
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let add = actionItem(L10n.t("添加副号…", "Add Account…"), symbol: "person.crop.circle.badge.plus", action: #selector(addAccount))
        add.image = MenuImages.templateAsset("AddAccountTemplate", fallbackSymbol: "person.crop.circle.badge.plus", size: 16)
        add.isEnabled = !busy
        menu.addItem(add)
        let sync = actionItem(L10n.t("同步键鼠与外观", "Sync Input & Appearance"), symbol: "arrow.triangle.2.circlepath", action: #selector(syncPreferences))
        sync.isEnabled = profiles.contains(where: \.isSandbox)
        menu.addItem(sync)

        menu.addItem(.separator())
        menu.addItem(actionItem(L10n.t("打开主窗口", "Open Main Window"), symbol: "macwindow", action: #selector(openMainWindow), key: "0"))
        menu.addItem(actionItem(L10n.t("设置…", "Settings…"), symbol: "gearshape", action: #selector(openSettings), key: ","))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L10n.t("退出 AppleStoreBox", "Quit AppleStoreBox"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
    }

    private func accountItem(
        _ profile: StoreProfile,
        state: SessionRuntimeState,
        target: LaunchTarget,
        index: Int,
        isAlternate: Bool,
        busy: Bool
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: profile.localizedDisplayName,
            action: #selector(openAccount(_:)),
            keyEquivalent: index < 9 ? "\(index + 1)" : ""
        )
        item.keyEquivalentModifierMask = isAlternate ? [.option] : []
        item.isAlternate = isAlternate
        item.target = self
        item.representedObject = AccountPayload(id: profile.id, target: target)
        item.image = MenuImages.image(for: profile)
        item.isEnabled = !busy && (!profile.isSandbox || controller.health.runtimeInstalled)

        if isAlternate {
            item.subtitle = target.actionTitle
        } else {
            item.subtitle = subtitle(for: profile, state: state)
            if profile.isSandbox, state == .active,
               let mb = controller.health.activeSandboxProcesses[profile.localUsername]?.rssMB, mb > 0 {
                item.badge = NSMenuItemBadge(string: "\(Int(mb.rounded())) MB")
            }
        }
        item.toolTip = profile.localizedNote.isEmpty ? nil : profile.localizedNote
        return item
    }

    private func subtitle(for profile: StoreProfile, state: SessionRuntimeState) -> String {
        guard profile.isSandbox else {
            return L10n.t("本机 App Store", "This Mac's App Store")
        }
        let region = profile.regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let status: String
        switch state {
        case .idle: status = L10n.t("未启动", "Idle")
        case .launching: status = L10n.t("正在启动…", "Starting…")
        case .active: status = L10n.t("运行中", "Running")
        case .releasing: status = L10n.t("正在释放…", "Releasing…")
        }
        return region.isEmpty ? status : "\(region) · \(status)"
    }

    private func actionItem(_ title: String, symbol: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.image = MenuImages.symbol(symbol)
        return item
    }

    // MARK: Actions

    private func profile(from sender: NSMenuItem) -> (StoreProfile, LaunchTarget)? {
        guard let payload = sender.representedObject as? AccountPayload,
              let profile = controller.config.profiles.first(where: { $0.id == payload.id })
        else { return nil }
        return (profile, payload.target)
    }

    @objc private func openAccount(_ sender: NSMenuItem) {
        guard let (profile, target) = profile(from: sender) else { return }
        controller.openProfile(profile, target: target)
    }

    @objc private func releaseAccount(_ sender: NSMenuItem) {
        guard let (profile, _) = profile(from: sender) else { return }
        controller.releaseProfile(profile)
    }

    @objc private func setUpInfra() {
        controller.installOrRepairInfra()
    }

    @objc private func addAccount() {
        onAddAccount()
    }

    @objc private func syncPreferences() {
        controller.syncHostPreferences(silent: false)
    }

    @objc private func openMainWindow() {
        onOpenMainWindow()
    }

    @objc private func openSettings() {
        onOpenSettings(.general)
    }
}
