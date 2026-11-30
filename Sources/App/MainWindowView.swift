import AppKit
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var controller: AppleStoreBoxController
    @ObservedObject var ui: AppUIState
    let openSettings: (SettingsPane) -> Void

    @State private var editingProfile: StoreProfile?
    @State private var pendingDelete: StoreProfile?
    @State private var showHealth = false
    @State private var dismissedAccessibilityTip = false

    private var profiles: [StoreProfile] { controller.config.profiles }
    private var hasSandbox: Bool { profiles.contains(where: \.isSandbox) }
    private var defaultAction: LaunchTarget { controller.config.settings.defaultAction }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !controller.health.isInfraReady {
                    SetupCard(isBusy: controller.isBusyAdminAction) {
                        controller.installOrRepairInfra()
                    }
                } else if controller.health.needsRuntimeUpdate {
                    RuntimeUpdateCard(isBusy: controller.isBusyAdminAction) {
                        controller.installOrRepairInfra()
                    }
                }

                if hasSandbox
                    && controller.health.isInfraReady
                    && (!controller.config.settings.autoConfirmSelfLoginSheet || !controller.health.accessibilityGranted)
                    && !dismissedAccessibilityTip {
                    AccessibilityTipCard(
                        needsPermission: !controller.health.accessibilityGranted,
                        onGrant: {
                            controller.updateSettings { $0.autoConfirmSelfLoginSheet = true }
                            if !SelfLoginSheetConfirmer.hasAccessibilityPermission {
                                SelfLoginSheetConfirmer.openAccessibilitySettings()
                            }
                            controller.refreshHealth()
                        },
                        onRefresh: { controller.refreshHealth() },
                        onDismiss: { dismissedAccessibilityTip = true }
                    )
                }

                header

                VStack(spacing: 10) {
                    ForEach(profiles) { profile in
                        AccountCard(
                            profile: profile,
                            state: controller.state(for: profile),
                            rssMB: controller.health.activeSandboxProcesses[profile.localUsername]?.rssMB,
                            defaultAction: defaultAction,
                            isBusy: controller.isBusyAdminAction,
                            onOpen: { target in controller.openProfile(profile, target: target) },
                            onRelease: { controller.releaseProfile(profile) },
                            onEdit: { editingProfile = profile },
                            onDelete: { pendingDelete = profile }
                        )
                    }
                }

                if hasSandbox {
                    HStack {
                        Spacer()
                        Button {
                            ui.showAddSheet = true
                        } label: {
                            HStack(spacing: 7) {
                                TemplateIcon(name: "AddAccountTemplate", fallbackSymbol: "plus", size: 15)
                                Text(L10n.t("添加副号", "Add Account"))
                                    .fontWeight(.medium)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .controlSize(.large)
                        .disabled(!controller.health.runtimeInstalled || controller.isBusyAdminAction)
                        .help(L10n.t("添加一个新的 App Store 副号", "Add another App Store account"))
                        Spacer()
                    }
                    .padding(.top, 6)
                } else {
                    AddFirstAccountCard(
                        isReady: controller.health.runtimeInstalled,
                        isBusy: controller.isBusyAdminAction
                    ) {
                        ui.showAddSheet = true
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 80)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 620, minHeight: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar { toolbarContent }
        .activityToast(controller: controller)
        .sheet(isPresented: $ui.showAddSheet) {
            AddAccountSheet(controller: controller)
        }
        .sheet(item: $editingProfile) { profile in
            EditAccountSheet(profile: profile, controller: controller)
        }
        .confirmationDialog(
            L10n.t("移除这个副号？", "Remove this account?"),
            isPresented: deleteDialogBinding,
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { profile in
            Button(L10n.t("移除并删除隐藏用户", "Remove and Delete Hidden User"), role: .destructive) {
                controller.removeSandboxProfile(profile, deleteSystemUser: true)
                pendingDelete = nil
            }
            Button(L10n.t("仅从列表移除", "Remove from List Only")) {
                controller.removeSandboxProfile(profile, deleteSystemUser: false)
                pendingDelete = nil
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {
                pendingDelete = nil
            }
        } message: { profile in
            Text(L10n.t(
                "「\(profile.localizedDisplayName)」对应本机隐藏用户 \(profile.localUsername)。删除隐藏用户会清除其中的 Apple ID 登录状态，需要一次管理员授权；仅从列表移除则保留该用户，之后可重新添加。",
                "\"\(profile.localizedDisplayName)\" uses the hidden local user \(profile.localUsername). Deleting the user also removes its Apple ID sign-in and needs administrator approval; removing from the list keeps the user so you can add it back later."
            ))
        }
        .task(id: profiles.contains { controller.state(for: $0).isLive }) {
            // Keep the memory figure on running sessions fresh while the window is open.
            guard profiles.contains(where: { controller.state(for: $0).isLive }) else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                if Task.isCancelled { break }
                controller.refreshHealth()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshHealth()
        }
        .onAppear {
            controller.reloadFromDisk()
            controller.refreshHealth()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("App Store 账号", "App Store Accounts"))
                    .font(.title2.weight(.semibold))
                Text(L10n.t(
                    "\(profiles.count) 个账号 · 双击卡片直达\(defaultAction.shortName)",
                    "\(profiles.count) account\(profiles.count == 1 ? "" : "s") · Double-click a card for \(defaultAction.shortName)"
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
            HealthPill(health: controller.health) {
                controller.refreshHealth()
                showHealth.toggle()
            }
            .popover(isPresented: $showHealth, arrowEdge: .bottom) {
                HealthPopover(
                    controller: controller,
                    onOpenSecurity: {
                        showHealth = false
                        openSettings(.security)
                    }
                )
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                controller.syncHostPreferences(silent: false)
            } label: {
                Label(L10n.t("同步键鼠与外观", "Sync Input & Appearance"), systemImage: "arrow.triangle.2.circlepath")
            }
            .help(L10n.t(
                "把本机的指针、滚轮、键盘改键、输入法与外观设置同步给所有副号",
                "Copy this Mac's pointer, scrolling, keyboard remaps, input sources and appearance to every account"
            ))
            .disabled(!hasSandbox)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                ui.showAddSheet = true
            } label: {
                HStack(spacing: 5) {
                    TemplateIcon(name: "AddAccountTemplate", fallbackSymbol: "plus", size: 14)
                    Text(L10n.t("添加副号", "Add Account"))
                        .fontWeight(.medium)
                }
                .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .help(L10n.t("添加一个新的 App Store 副号", "Add another App Store account"))
            .disabled(controller.isBusyAdminAction)
        }
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }
}

// MARK: - Header pieces

private struct HealthPill: View {
    let health: InfraHealthStatus
    let action: () -> Void

    var body: some View {
        let ready = health.isInfraReady && health.runtimeScriptsUpToDate
        let needsUpdate = health.needsRuntimeUpdate
        let color: Color = ready ? .green : .orange
        let title: String = ready
            ? L10n.t("隔离环境正常", "Isolation Ready")
            : (needsUpdate ? L10n.t("可更新脚本", "Update Available") : L10n.t("需要初始化", "Setup Needed"))
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: ready ? "lock.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundStyle(color)
                Text(title)
                    .font(.callout.weight(.medium))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L10n.t("查看本机隔离环境状态", "Show local isolation status"))
    }
}

private struct HealthPopover: View {
    @ObservedObject var controller: AppleStoreBoxController
    let onOpenSecurity: () -> Void

    var body: some View {
        let health = controller.health
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("本机隔离环境", "Local Isolation"))
                    .font(.headline)
                Text(L10n.t(
                    "副号窗口通过仅限本机访问的屏幕共享打开，局域网与互联网均无法连接。",
                    "Account windows open over Screen Sharing that only this Mac can reach — never your network or the internet."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(health.checks) { check in
                    HealthCheckRow(check: check)
                }
            }

            Divider()

            HStack {
                Button(L10n.t("安全设置…", "Security Settings…"), action: onOpenSecurity)
                Spacer()
                Button(
                    health.needsRuntimeUpdate
                        ? L10n.t("更新运行脚本", "Update Runtime")
                        : (health.isInfraReady ? L10n.t("重新部署", "Repair") : L10n.t("一键初始化", "Set Up"))
                ) {
                    controller.installOrRepairInfra()
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.isBusyAdminAction)
            }
        }
        .padding(16)
        .frame(width: 360)
    }
}

// MARK: - Onboarding cards

private struct RuntimeUpdateCard: View {
    let isBusy: Bool
    let onUpdate: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(.orange)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("受保护的运行脚本有新版本", "Protected runtime update available"))
                    .font(.headline)
                Text(L10n.t(
                    "更新后将启用零密码自动钥匙串写入、全语言弹窗适配与 5900–5902 仅回环锁，已有副号与登录状态完全保留。",
                    "Applies zero-password Keychain setup, full language adaptation, and 5900–5902 loopback locking. Existing accounts stay intact."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(action: onUpdate) {
                Text(isBusy ? L10n.t("正在更新…", "Updating…") : L10n.t("一键更新", "Update"))
            }
            .buttonStyle(.borderedProminent)
            .disabled(isBusy)
        }
        .padding(16)
        .background(shape.fill(Color.orange.opacity(0.08)))
        .overlay(shape.strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
    }
}

private struct AccessibilityTipCard: View {
    let needsPermission: Bool
    let onGrant: () -> Void
    let onRefresh: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "bolt.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("开启真正「点一下直达」", "Enable true one-click launch"))
                    .font(.callout.weight(.semibold))
                Text(needsPermission
                     ? L10n.t(
                        "授予辅助功能权限后，将自动跳过系统的「以本人身份登录 → 连接」确认窗口，无需每次再点一次。",
                        "Grant Accessibility access to automatically confirm macOS's \"Log in as yourself → Connect\" dialog on every launch."
                     )
                     : L10n.t(
                        "辅助功能已就绪，点击启用即可自动跳过「以本人身份登录 → 连接」确认窗口。",
                        "Accessibility is ready — enable auto-confirm to skip \"Log in as yourself → Connect\" automatically."
                     ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(needsPermission ? L10n.t("前往授权…", "Grant Access…") : L10n.t("立即开启", "Enable"), action: onGrant)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                if needsPermission {
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("重新检测权限", "Re-check permission"))
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("暂时隐藏", "Dismiss"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(shape.fill(Color.accentColor.opacity(0.07)))
        .overlay(shape.strokeBorder(Color.accentColor.opacity(0.2), lineWidth: 1))
    }
}

private struct SetupCard: View {
    let isBusy: Bool
    let onSetup: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 30))
                .foregroundStyle(.tint)
                .frame(width: 40)

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("先完成一次性初始化", "Finish the one-time setup"))
                        .font(.headline)
                    Text(L10n.t(
                        "副号会在仅限本机访问的独立会话里运行。初始化只需一次管理员授权，随时可以在设置中完整卸载。",
                        "Each account runs in its own session that only this Mac can reach. Setup takes one administrator approval and can be fully removed in Settings."
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 5) {
                    bullet(L10n.t("启用屏幕共享，并锁定为仅 127.0.0.1 可访问（5900–5902）", "Turn on Screen Sharing, locked to 127.0.0.1 (ports 5900–5902)"))
                    bullet(L10n.t("安装受保护的运行脚本、钥匙串助手与开机自动恢复", "Install the protected runtime, Keychain helper, and startup daemon"))
                    bullet(L10n.t("安装 applestorebox 命令行入口", "Install the applestorebox command"))
                }

                HStack(spacing: 10) {
                    Button(action: onSetup) {
                        Text(isBusy ? L10n.t("正在初始化…", "Setting Up…") : L10n.t("一键初始化", "Set Up Now"))
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isBusy)
                    if isBusy {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(shape.fill(Color.accentColor.opacity(0.08)))
        .overlay(shape.strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1))
    }

    private func bullet(_ text: String) -> some View {
        Label {
            Text(text).font(.callout)
        } icon: {
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tint)
        }
    }
}

private struct AddFirstAccountCard: View {
    let isReady: Bool
    let isBusy: Bool
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 5) {
                Text(L10n.t("添加第一个副号", "Add your first account"))
                    .font(.headline)
                Text(L10n.t(
                    "每个 Apple ID 对应一个隐藏的本地用户。只需在它的窗口里登录一次，之后无需密码、无需二次验证即可一键直达。",
                    "Each Apple ID gets its own hidden local user. Sign in once in its window — after that, no passwords and no two-factor prompts."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 22) {
                step(1, L10n.t("创建副号", "Create"))
                step(2, L10n.t("登录一次 Apple ID", "Sign in once"))
                step(3, L10n.t("随时一键直达", "One click, any time"))
            }
            .padding(.top, 2)

            Button(action: onAdd) {
                HStack(spacing: 7) {
                    TemplateIcon(name: "AddAccountTemplate", fallbackSymbol: "plus", size: 15)
                    Text(L10n.t("添加副号", "Add Account"))
                        .fontWeight(.medium)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .controlSize(.large)
            .disabled(!isReady || isBusy)

            if !isReady {
                Text(L10n.t("请先完成上方的一次性初始化", "Finish the setup above first"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 26)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text("\(number)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Color.accentColor, in: Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
