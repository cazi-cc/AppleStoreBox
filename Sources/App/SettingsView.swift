import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: AppleStoreBoxController
    @State private var copiedCommand = false
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            presentationSection
            behaviorSection
            cliSection
            securitySection
        }
        .formStyle(.grouped)
        .alert(
            L10n.t("彻底卸载 AppleStoreBox 系统隔离环境？", "Uninstall AppleStoreBox System Infrastructure?"),
            isPresented: $confirmUninstall
        ) {
            Button(L10n.t("彻底卸载并恢复", "Uninstall Everything"), role: .destructive) {
                controller.uninstallAllInfra()
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.t(
                "这将关闭本机屏幕共享、移除 pf 防火墙规则与重启守护、删除全部 applestorebox_* 隐藏副号用户并恢复原始访问权限。此操作不可撤销。",
                "This disables Screen Sharing, removes the pf loopback rule & LaunchDaemon, deletes all applestorebox_* hidden sandbox users, and restores the prior ACL. This cannot be undone."
            ))
        }
        .onAppear {
            controller.refreshHealth()
        }
    }

    private var presentationSection: some View {
        Section {
            Picker(L10n.t("主力使用形态", "Primary Entry Mode"), selection: presentationModeBinding) {
                ForEach(PresentationMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)

            Text(controller.config.settings.presentationMode.descriptionText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker(L10n.t("点击账号行默认动作", "Default Row Click Action"), selection: defaultActionBinding) {
                ForEach(LaunchTarget.allCases) { target in
                    Text(target.displayName).tag(target)
                }
            }
        } header: {
            Text(L10n.t("入口形态与日常切换方式（即时生效）", "Entry Mode & Workflow (Instant)"))
        }
    }

    private var behaviorSection: some View {
        Section(L10n.t("自动化、键鼠同步与内存管理", "Automation, Host HID Sync & Memory")) {
            Toggle(
                L10n.t(
                    "每次打开副号前自动无感同步主账号键鼠/滚轮/改键/输入法与外观",
                    "Automatically sync host mouse, scroll, keyboard remaps, input sources & appearance"
                ),
                isOn: autoSyncBinding
            )

            HStack {
                Button(L10n.t("立即同步一次主账号偏好", "Sync Host Preferences Now")) {
                    controller.syncHostPreferences(silent: false)
                }
                if let summary = controller.lastSyncSummary {
                    Text(L10n.t(
                        "已同步：\(summary.globalKeyCount) 项全局 + \(summary.byHostKeyCount) 项外设 + \(summary.domainCount) 域",
                        "Synced: \(summary.globalKeyCount) global, \(summary.byHostKeyCount) HID, \(summary.domainCount) domains"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Toggle(
                L10n.t(
                    "关窗后自动注销副号会话释放内存（极致省内存）",
                    "Automatically log out sandbox session on window close (low RAM)"
                ),
                isOn: autoLogoutBinding
            )

            Toggle(
                L10n.t(
                    "自动点选「以本人身份登录」弹窗（真·一键直入）",
                    "Auto-confirm 'Log in as yourself' sheet (optional Accessibility)"
                ),
                isOn: autoConfirmBinding
            )

            HStack {
                Label(
                    controller.health.accessibilityGranted
                        ? L10n.t("辅助功能权限：已授权", "Accessibility: Granted")
                        : L10n.t("辅助功能权限：未授权（仅开启自动点选时需要）", "Accessibility: Not granted (only needed for auto-confirm)"),
                    systemImage: controller.health.accessibilityGranted ? "checkmark.circle.fill" : "hand.raised.fill"
                )
                .font(.caption)
                .foregroundStyle(controller.health.accessibilityGranted ? .green : .secondary)
                Spacer()
                if !controller.health.accessibilityGranted {
                    Button(L10n.t("前往授权", "Grant")) {
                        SelfLoginSheetConfirmer.requestAccessibilityPrompt()
                    }
                    .controlSize(.small)
                }
                Button(L10n.t("刷新", "Refresh")) {
                    controller.refreshHealth()
                }
                .controlSize(.small)
            }
        }
    }

    private var cliSection: some View {
        Section(L10n.t("命令行 CLI（可配合终端 / Raycast / 快捷键）", "CLI (Terminal / Raycast / Hotkeys)")) {
            LabeledContent(L10n.t("CLI 路径", "CLI Path"), value: AppleStoreBoxPaths.cliInstallPath.path)
            LabeledContent(
                L10n.t("安装状态", "Status"),
                value: controller.health.cliInstalled
                    ? L10n.t("已安装可执行", "Installed")
                    : L10n.t("未安装", "Not Installed")
            )
            HStack {
                Button(L10n.t("安装 / 修复 CLI 命令软链", "Install / Repair CLI Symlink")) {
                    controller.installCLISymlink(silent: false)
                }
                .controlSize(.small)
                Spacer()
            }
            HStack {
                Text("applestorebox list  |  applestorebox subs <alias>  |  applestorebox open <alias>  |  applestorebox sync")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                Button(copiedCommand ? L10n.t("已复制", "Copied") : L10n.t("复制", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("applestorebox list", forType: .string)
                    copiedCommand = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedCommand = false
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var securitySection: some View {
        Section(L10n.t("本机安全边界与系统维护", "Local Security Boundary & Maintenance")) {
            LabeledContent(
                L10n.t("特权运行时（root:wheel）", "Root-Owned Runtime"),
                value: controller.health.runtimeInstalled ? L10n.t("已部署", "Installed") : L10n.t("未部署", "Missing")
            )
            LabeledContent(
                L10n.t("屏幕共享监听（5900）", "Screen Sharing (5900)"),
                value: controller.health.screenSharingListening ? L10n.t("就绪（launchd 托管）", "Ready (launchd)") : L10n.t("未启动", "Disabled")
            )
            LabeledContent(
                L10n.t("pf 仅回环隔离规则", "pf Loopback-Only Lock"),
                value: controller.health.pfLoopbackLocked
                    ? L10n.t("已锁定仅 127.0.0.1（阻断外部/局域网入站）", "Locked to lo0 (blocks all external/LAN traffic)")
                    : L10n.t("未配置", "Not configured")
            )
            LabeledContent(
                L10n.t("重启自动持久保护", "Boot Persistence Daemon"),
                value: controller.health.pfLaunchDaemonInstalled ? L10n.t("已安装 LaunchDaemon", "Installed") : L10n.t("未安装", "Not installed")
            )

            HStack {
                Button(L10n.t("初始化 / 修复安全隔离环境", "Initialize / Repair Infrastructure")) {
                    controller.installOrRepairInfra()
                }
                .disabled(controller.isBusyAdminAction)

                Spacer()

                Button(L10n.t("彻底卸载系统隔离环境…", "Uninstall Infrastructure…"), role: .destructive) {
                    confirmUninstall = true
                }
                .disabled(controller.isBusyAdminAction)
            }
        }
    }

    private var presentationModeBinding: Binding<PresentationMode> {
        Binding(
            get: { controller.config.settings.presentationMode },
            set: { mode in
                controller.updateSettings { $0.presentationMode = mode }
            }
        )
    }

    private var defaultActionBinding: Binding<LaunchTarget> {
        Binding(
            get: { controller.config.settings.defaultAction },
            set: { target in
                controller.updateSettings { $0.defaultAction = target }
            }
        )
    }

    private var autoSyncBinding: Binding<Bool> {
        Binding(
            get: { controller.config.settings.autoSyncHostPreferences },
            set: { val in
                controller.updateSettings { $0.autoSyncHostPreferences = val }
            }
        )
    }

    private var autoLogoutBinding: Binding<Bool> {
        Binding(
            get: { controller.config.settings.autoLogoutOnClose },
            set: { val in
                controller.updateSettings { $0.autoLogoutOnClose = val }
            }
        )
    }

    private var autoConfirmBinding: Binding<Bool> {
        Binding(
            get: { controller.config.settings.autoConfirmSelfLoginSheet },
            set: { val in
                if val && !SelfLoginSheetConfirmer.hasAccessibilityPermission {
                    SelfLoginSheetConfirmer.requestAccessibilityPrompt()
                }
                controller.updateSettings { $0.autoConfirmSelfLoginSheet = val }
                controller.refreshHealth()
            }
        )
    }
}
