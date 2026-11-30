import AppKit
import SwiftUI

@MainActor
final class AppleStoreBoxAppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppleStoreBoxController()

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindowController: NSWindowController?
    private var settingsWindowController: NSWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        controller.onPresentationModeChanged = { [weak self] mode in
            self?.syncStatusItem(for: mode)
        }

        setupStatusItem()
        controller.applyActivationPolicy()

        if controller.config.settings.presentationMode != .menuBarOnly {
            showMainWindow()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.t("偏好设置…", "Settings…"), action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("退出 AppleStoreBox", "Quit AppleStoreBox"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
        editMenu.addItem(withTitle: L10n.t("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.t("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.t("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: L10n.t("窗口", "Window"))
        windowMenu.addItem(withTitle: L10n.t("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettingsFromMenu() {
        showSettingsWindow()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            controller.handleIncomingURL(url) { [weak self] windowID in
                if windowID == "settings" {
                    self?.showSettingsWindow()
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

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "bag.fill", accessibilityDescription: "AppleStoreBox")
            button.image?.isTemplate = true
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 356, height: 330)
        pop.contentViewController = NSHostingController(
            rootView: MenuBarContentView(
                controller: controller,
                onOpenMainWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.showMainWindow()
                },
                onOpenSettings: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.showSettingsWindow()
                }
            )
        )
        popover = pop
        syncStatusItem(for: controller.config.settings.presentationMode)
    }

    private func syncStatusItem(for mode: PresentationMode) {
        statusItem?.isVisible = mode.showsMenuBar
        if !mode.showsMenuBar {
            popover?.performClose(nil)
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            controller.reloadFromDisk()
            controller.refreshHealth()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func showMainWindow() {
        if mainWindowController == nil {
            let root = MainWindowView(
                controller: controller,
                onOpenSettings: { [weak self] in self?.showSettingsWindow() }
            )
            let hosting = NSHostingController(rootView: root)
            let window = NSWindow(contentViewController: hosting)
            window.title = "AppleStoreBox"
            window.setContentSize(NSSize(width: 880, height: 580))
            window.minSize = NSSize(width: 780, height: 500)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.center()
            window.isReleasedWhenClosed = false
            mainWindowController = NSWindowController(window: window)
        }
        mainWindowController?.showWindow(nil)
        mainWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showSettingsWindow() {
        if settingsWindowController == nil {
            let root = SettingsView(controller: controller)
            let hosting = NSHostingController(rootView: root)
            let window = NSWindow(contentViewController: hosting)
            window.title = L10n.t("AppleStoreBox 偏好设置", "AppleStoreBox Settings")
            window.setContentSize(NSSize(width: 620, height: 590))
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindowController = NSWindowController(window: window)
        }
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
