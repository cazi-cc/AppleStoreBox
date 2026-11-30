import AppKit
import SwiftUI

/// Native toolbar-tab settings window (HIG: one pane per toolbar item, title follows the pane,
/// no minimize / zoom).
@MainActor
final class SettingsWindowController: NSWindowController {
    private let tabs = NSTabViewController()

    init(controller: AppleStoreBoxController) {
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = [.crossfade, .allowUserInteraction]
        tabs.canPropagateSelectedChildViewControllerTitle = true

        for pane in SettingsPane.allCases {
            let hosting = NSHostingController(rootView: SettingsPaneView(pane: pane, controller: controller))
            hosting.sizingOptions = [.preferredContentSize]
            hosting.title = pane.title
            let item = NSTabViewItem(viewController: hosting)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
            // Toolbar-style tabs reuse this as the NSToolbarItem identifier, so it must be a string.
            item.identifier = "settings.\(pane)"
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func select(_ pane: SettingsPane) {
        tabs.selectedTabViewItemIndex = pane.rawValue
    }
}

struct SettingsPaneView: View {
    let pane: SettingsPane
    @ObservedObject var controller: AppleStoreBoxController

    var body: some View {
        Group {
            switch pane {
            case .general: GeneralSettingsPane(controller: controller)
            case .sync: SyncSettingsPane(controller: controller)
            case .cli: CLISettingsPane(controller: controller)
            case .security: SecuritySettingsPane(controller: controller)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { controller.refreshHealth() }
    }
}

// MARK: - General

private struct GeneralSettingsPane: View {
    @ObservedObject var controller: AppleStoreBoxController

    private var mode: PresentationMode { controller.config.settings.presentationMode }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    ForEach(PresentationMode.allCases) { option in
                        ModeTile(mode: option, isSelected: option == mode) {
                            controller.updateSettings { $0.presentationMode = option }
                        }
                    }
                }
                .padding(.vertical, 4)
                FormCaption(mode.descriptionText)
            } header: {
                Text(L10n.t("入口形态", "Where AppleStoreBox Lives"))
            }

            Section {
                Picker(L10n.t("默认动作", "Default action"), selection: defaultActionBinding) {
                    ForEach(LaunchTarget.allCases) { target in
                        Text(target.shortName).tag(target)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L10n.t("一键直达", "One-Click Action"))
            } footer: {
                FormCaption(L10n.t(
                    "在菜单栏单击账号、在主窗口双击卡片时执行。在菜单栏按住 ⌥ 可改为另一项。",
                    "Runs when you click an account in the menu bar or double-click its card. Hold ⌥ in the menu bar for the other action."
                ))
            }

            Section(L10n.t("关于", "About")) {
                LabeledContent(L10n.t("版本", "Version"), value: AppleStoreBoxIdentifiers.version)
                LabeledContent(L10n.t("开源地址", "Source code")) {
                    Link("github.com/cazi-cc/AppleStoreBox", destination: URL(string: "https://github.com/cazi-cc/AppleStoreBox")!)
                }
            }
        }
    }

    private var defaultActionBinding: Binding<LaunchTarget> {
        Binding(
            get: { controller.config.settings.defaultAction },
            set: { target in controller.updateSettings { $0.defaultAction = target } }
        )
    }
}

private struct ModeTile: View {
    let mode: PresentationMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(height: 28)
                Text(mode.shortName)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(shape.fill(isSelected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03)))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isSelected ? 1.5 : 0.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Sync & Memory

private struct SyncSettingsPane: View {
    @ObservedObject var controller: AppleStoreBoxController

    private var settings: AppleStoreBoxSettings { controller.config.settings }
    private var hasSandbox: Bool { controller.config.profiles.contains(where: \.isSandbox) }

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("虚拟窗口画质", "Window quality"), selection: displayQualityBinding) {
                    ForEach(DisplayQuality.allCases) { quality in
                        Text(quality.shortName).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
                FormCaption(settings.displayQuality.descriptionText)
            } header: {
                Text(L10n.t("窗口显示", "Display"))
            }

            Section {
                Toggle(isOn: binding(\.autoSyncHostPreferences)) {
                    Text(L10n.t("打开副号前自动同步", "Sync before opening an account"))
                    FormCaption(L10n.t(
                        "指针加速、滚轮方向与速度、键盘改键、输入法、语言与深浅色外观。不含任何账号或密码信息。",
                        "Pointer acceleration, scrolling, keyboard remaps, input sources, language and appearance. Never accounts or passwords."
                    ))
                }
                LabeledContent {
                    Button(L10n.t("立即同步", "Sync Now")) {
                        controller.syncHostPreferences(silent: false)
                    }
                    .disabled(!hasSandbox)
                } label: {
                    Text(L10n.t("手动同步", "Manual sync"))
                    FormCaption(lastSyncText)
                }
            } header: {
                Text(L10n.t("键鼠与外观", "Input & Appearance"))
            }

            Section {
                Toggle(isOn: binding(\.autoLogoutOnClose)) {
                    Text(L10n.t("关闭窗口后注销副号会话", "Log out when its window closes"))
                    FormCaption(L10n.t(
                        "最省内存。关闭此项会保留会话，下次打开更快，但会持续占用内存。",
                        "Uses the least memory. Turn off to keep sessions warm — faster to reopen, but they keep using memory."
                    ))
                }
            } header: {
                Text(L10n.t("内存", "Memory"))
            }

            Section {
                Toggle(isOn: autoConfirmBinding) {
                    Text(L10n.t("自动确认「以本人身份登录」", "Auto-confirm \"Log in as yourself\""))
                    FormCaption(L10n.t(
                        "使用原生辅助功能 API 极速自动点选确认，跳过「以本人身份登录 → 连接」弹窗，真正点一下直达。",
                        "Uses native Accessibility API to instantly confirm \"Log in as yourself → Connect\" for true one-click launch."
                    ))
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        if !controller.health.accessibilityGranted {
                            Button(L10n.t("前往授权…", "Grant Access…")) {
                                SelfLoginSheetConfirmer.openAccessibilitySettings()
                            }
                        }
                        Button(L10n.t("重新检测", "Check Again")) {
                            controller.refreshHealth()
                        }
                    }
                } label: {
                    Label {
                        Text(controller.health.accessibilityGranted
                             ? L10n.t("辅助功能：已授权", "Accessibility: allowed")
                             : L10n.t("辅助功能：未授权", "Accessibility: not allowed"))
                    } icon: {
                        Image(systemName: controller.health.accessibilityGranted ? "checkmark.circle.fill" : "hand.raised.circle")
                            .foregroundStyle(controller.health.accessibilityGranted ? Color.green : Color.secondary)
                    }
                }
            } header: {
                Text(L10n.t("一键直入", "One-Click Launch"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshHealth()
        }
    }

    private var displayQualityBinding: Binding<DisplayQuality> {
        Binding(
            get: { controller.config.settings.displayQuality },
            set: { value in controller.updateSettings { $0.displayQuality = value } }
        )
    }

    private var lastSyncText: String {
        guard let summary = controller.lastSyncSummary else {
            return L10n.t("本次启动尚未同步", "Not synced since launch")
        }
        let time = summary.exportedAt.formatted(date: .omitted, time: .shortened)
        return L10n.t(
            "上次 \(time) · \(summary.globalKeyCount) 项全局、\(summary.byHostKeyCount) 项外设、\(summary.domainCount) 个偏好域",
            "Last at \(time) · \(summary.globalKeyCount) global, \(summary.byHostKeyCount) device, \(summary.domainCount) domains"
        )
    }

    private func binding(_ keyPath: WritableKeyPath<AppleStoreBoxSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { controller.config.settings[keyPath: keyPath] },
            set: { value in controller.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }

    private var autoConfirmBinding: Binding<Bool> {
        Binding(
            get: { controller.config.settings.autoConfirmSelfLoginSheet },
            set: { value in
                if value && !SelfLoginSheetConfirmer.hasAccessibilityPermission {
                    SelfLoginSheetConfirmer.openAccessibilitySettings()
                }
                controller.updateSettings { $0.autoConfirmSelfLoginSheet = value }
                controller.refreshHealth()
            }
        )
    }
}

// MARK: - CLI

private struct CLISettingsPane: View {
    @ObservedObject var controller: AppleStoreBoxController
    @State private var copied: String?

    private var sampleAlias: String {
        controller.config.profiles.first(where: \.isSandbox)?.alias ?? "us"
    }

    private struct CommandHint: Identifiable {
        let command: String
        let summary: String
        var id: String { command }
    }

    private var commands: [CommandHint] {
        [
            CommandHint(command: "applestorebox list", summary: L10n.t("列出全部账号", "List all accounts")),
            CommandHint(command: "applestorebox subs \(sampleAlias)", summary: L10n.t("直达该账号的订阅管理", "Open that account's Subscriptions")),
            CommandHint(command: "applestorebox open \(sampleAlias)", summary: L10n.t("打开该账号的 App Store", "Open that account's App Store")),
            CommandHint(command: "applestorebox stop \(sampleAlias)", summary: L10n.t("注销会话、释放内存", "Log out and free memory")),
            CommandHint(command: "applestorebox sync", summary: L10n.t("同步键鼠与外观", "Sync input & appearance")),
            CommandHint(command: "applestorebox status", summary: L10n.t("查看环境与内存状态", "Show setup and memory status")),
        ]
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button(controller.health.cliInstalled ? L10n.t("重新安装", "Reinstall") : L10n.t("安装", "Install")) {
                        controller.installCLISymlink(silent: false)
                    }
                } label: {
                    Label {
                        Text(controller.health.cliInstalled
                             ? L10n.t("已安装", "Installed")
                             : L10n.t("未安装", "Not installed"))
                        Text(AppleStoreBoxPaths.cliInstallPath.path)
                            .font(.caption)
                            .monospaced()
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } icon: {
                        Image(systemName: controller.health.cliInstalled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(controller.health.cliInstalled ? Color.green : Color.orange)
                    }
                }
            } header: {
                Text(L10n.t("applestorebox 命令", "The applestorebox Command"))
            } footer: {
                FormCaption(L10n.t(
                    "确保 ~/.local/bin 在 PATH 中。可配合终端、Raycast、Alfred 或快捷指令使用。",
                    "Make sure ~/.local/bin is on your PATH. Works with Terminal, Raycast, Alfred or Shortcuts."
                ))
            }

            Section(L10n.t("常用命令", "Common Commands")) {
                ForEach(commands) { item in
                    LabeledContent {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item.command, forType: .string)
                            copied = item.command
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.5))
                                if copied == item.command { copied = nil }
                            }
                        } label: {
                            Image(systemName: copied == item.command ? "checkmark" : "doc.on.doc")
                                .frame(width: 16)
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.t("拷贝", "Copy"))
                    } label: {
                        Text(item.command)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                        Text(item.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Security

private struct SecuritySettingsPane: View {
    @ObservedObject var controller: AppleStoreBoxController
    @State private var confirmUninstall = false

    var body: some View {
        let health = controller.health
        Form {
            Section {
                ForEach(health.checks) { check in
                    HealthCheckRow(check: check)
                }
            } header: {
                Text(L10n.t("本机隔离环境", "Local Isolation"))
            } footer: {
                FormCaption(L10n.t(
                    "5900–5902 端口只接受来自本机 127.0.0.1 的连接；AppleStoreBox 不保存任何 Apple ID 密码。",
                    "Ports 5900–5902 only accept connections from 127.0.0.1 on this Mac. AppleStoreBox never stores Apple ID passwords."
                ))
            }

            Section {
                LabeledContent {
                    Button(
                        health.needsRuntimeUpdate
                            ? L10n.t("更新运行脚本", "Update Runtime")
                            : (health.isInfraReady ? L10n.t("重新部署", "Repair") : L10n.t("一键初始化", "Set Up"))
                    ) {
                        controller.installOrRepairInfra()
                    }
                    .disabled(controller.isBusyAdminAction)
                } label: {
                    Text(
                        health.needsRuntimeUpdate
                            ? L10n.t("同步新版运行脚本", "Sync latest runtime")
                            : (health.isInfraReady ? L10n.t("检查并修复", "Check & repair") : L10n.t("初始化", "Set up"))
                    )
                    FormCaption(L10n.t("需要一次管理员授权。", "Needs one administrator approval."))
                }

                LabeledContent {
                    Button(L10n.t("卸载…", "Uninstall…"), role: .destructive) {
                        confirmUninstall = true
                    }
                    .disabled(controller.isBusyAdminAction)
                } label: {
                    Text(L10n.t("完整卸载", "Remove everything"))
                    FormCaption(L10n.t(
                        "关闭屏幕共享、移除 pf 规则与开机守护，并删除全部 applestorebox_* 隐藏用户。",
                        "Turns off Screen Sharing, removes the pf rule and startup daemon, and deletes every applestorebox_* hidden user."
                    ))
                }
            } header: {
                Text(L10n.t("维护", "Maintenance"))
            }
        }
        .alert(L10n.t("完整卸载隔离环境？", "Remove the isolation setup?"), isPresented: $confirmUninstall) {
            Button(L10n.t("卸载", "Uninstall"), role: .destructive) {
                controller.uninstallAllInfra()
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.t(
                "将关闭本机屏幕共享、移除 pf 防火墙规则与开机守护，并删除全部 applestorebox_* 隐藏副号用户（含其中的 Apple ID 登录状态）。此操作无法撤销。",
                "This turns off Screen Sharing, removes the pf rule and startup daemon, and deletes every applestorebox_* hidden user along with its Apple ID sign-in. This can't be undone."
            ))
        }
    }
}
