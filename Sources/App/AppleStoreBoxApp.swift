import AppKit
import Combine
import SwiftUI

@MainActor
final class AppleStoreBoxAppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppleStoreBoxController()
    let ui = AppUIState()

    private var statusMenu: StatusMenuController?
    private var mainWindowController: NSWindowController?
    private var settingsWindowController: SettingsWindowController?
    private var cancellables = Set<AnyCancellable>()
    private var pendingErrors: [String] = []
    private var isPresentingError = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        let menu = StatusMenuController(controller: controller)
        menu.onOpenMainWindow = { [weak self] in self?.showMainWindow() }
        menu.onOpenSettings = { [weak self] pane in self?.showSettingsWindow(pane: pane) }
        menu.onAddAccount = { [weak self] in self?.showAddAccount() }
        statusMenu = menu

        controller.onPresentationModeChanged = { [weak self] mode in
            self?.statusMenu?.setVisible(mode.showsMenuBar)
        }
        controller.applyActivationPolicy()

        // Errors surface as native alerts wherever the user is: on the key window, or
        // app-modal when AppleStoreBox only lives in the menu bar.
        controller.$alertError
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in self?.enqueueError(message) }
            .store(in: &cancellables)

        if controller.config.settings.presentationMode != .menuBarOnly {
            showMainWindow()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            controller.handleIncomingURL(url) { [weak self] windowID in
                if windowID == "settings" {
                    self?.showSettingsWindow(pane: .general)
                } else {
                    self?.showMainWindow()
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        controller.config.settings.presentationMode == .windowOnly
    }

    // MARK: Windows

    func showMainWindow() {
        if mainWindowController == nil {
            let root = MainWindowView(
                controller: controller,
                ui: ui,
                openSettings: { [weak self] pane in self?.showSettingsWindow(pane: pane) }
            )
            let hosting = NSHostingController(rootView: root)
            hosting.sizingOptions = [.minSize]
            hosting.sceneBridgingOptions = [.toolbars]

            let window = NSWindow(contentViewController: hosting)
            window.title = "AppleStoreBox"
            window.subtitle = L10n.t("多账号 App Store 一键直达", "Every App Store account, one click away")
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.tabbingMode = .disallowed
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 760, height: 620))
            window.center()
            window.setFrameAutosaveName("AppleStoreBox.MainWindow")
            mainWindowController = NSWindowController(window: window)
        }
        mainWindowController?.showWindow(nil)
        mainWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showSettingsWindow(pane: SettingsPane) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(controller: controller)
        }
        settingsWindowController?.select(pane)
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showAddAccount() {
        showMainWindow()
        DispatchQueue.main.async { [weak self] in
            self?.ui.showAddSheet = true
        }
    }

    // MARK: Errors

    private func enqueueError(_ message: String) {
        controller.alertError = nil
        pendingErrors.append(message)
        presentNextError()
    }

    private func presentNextError() {
        guard !isPresentingError, !pendingErrors.isEmpty else { return }
        isPresentingError = true
        let message = pendingErrors.removeFirst()

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.t("操作未完成", "Couldn't Complete the Action")
        alert.informativeText = message
        alert.addButton(withTitle: L10n.t("好", "OK"))

        let finish: () -> Void = { [weak self] in
            self?.isPresentingError = false
            self?.presentNextError()
        }

        let candidates = [settingsWindowController?.window, mainWindowController?.window].compactMap { $0 }
        let host = candidates.first(where: { $0.isKeyWindow })
            ?? candidates.first(where: { $0.isVisible && !$0.isMiniaturized })
        if let host, host.attachedSheet == nil {
            alert.beginSheetModal(for: host) { _ in finish() }
        } else {
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            finish()
        }
    }

    // MARK: Main menu

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.t("关于 AppleStoreBox", "About AppleStoreBox"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(item(L10n.t("设置…", "Settings…"), #selector(openSettingsFromMenu), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("隐藏 AppleStoreBox", "Hide AppleStoreBox"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: L10n.t("隐藏其他", "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: L10n.t("全部显示", "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("退出 AppleStoreBox", "Quit AppleStoreBox"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addSubmenu(appMenu, to: mainMenu)

        let fileMenu = NSMenu(title: L10n.t("文件", "File"))
        fileMenu.addItem(item(L10n.t("添加副号…", "Add Account…"), #selector(addAccountFromMenu), "n"))
        fileMenu.addItem(item(L10n.t("同步键鼠与外观", "Sync Input & Appearance"), #selector(syncFromMenu), ""))
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L10n.t("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        addSubmenu(fileMenu, to: mainMenu)

        let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
        editMenu.addItem(withTitle: L10n.t("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: L10n.t("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.t("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.t("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.t("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        addSubmenu(editMenu, to: mainMenu)

        let windowMenu = NSMenu(title: L10n.t("窗口", "Window"))
        windowMenu.addItem(withTitle: L10n.t("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L10n.t("缩放", "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(item(L10n.t("AppleStoreBox 主窗口", "AppleStoreBox Window"), #selector(openMainWindowFromMenu), "0"))
        addSubmenu(windowMenu, to: mainMenu)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func addSubmenu(_ submenu: NSMenu, to menu: NSMenu) {
        let holder = NSMenuItem()
        holder.submenu = submenu
        menu.addItem(holder)
    }

    @objc private func openSettingsFromMenu() {
        showSettingsWindow(pane: .general)
    }

    @objc private func addAccountFromMenu() {
        showAddAccount()
    }

    @objc private func syncFromMenu() {
        controller.syncHostPreferences(silent: false)
    }

    @objc private func openMainWindowFromMenu() {
        showMainWindow()
    }
}

@main
enum AppleStoreBoxMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppleStoreBoxAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
