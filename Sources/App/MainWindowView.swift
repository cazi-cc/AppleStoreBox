import AppKit
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var controller: AppleStoreBoxController
    @ObservedObject var ui: AppUIState
    let openSettings: (SettingsPane) -> Void

    @State private var editingProfile: StoreProfile?
    @State private var pendingDelete: StoreProfile?
    @State private var showHealth = false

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

                if !hasSandbox {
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
                "「\(profile.displayName)」对应本机隐藏用户 \(profile.localUsername)。删除隐藏用户会清除其中的 Apple ID 登录状态，需要一次管理员授权；仅从列表移除则保留该用户，之后可重新添加。",
                "\"\(profile.displayName)\" uses the hidden local user \(profile.localUsername). Deleting the user also removes its Apple ID sign-in and needs administrator approval; removing from the list keeps the user so you can add it back later."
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
                Label(L10n.t("添加副号", "Add Account"), systemImage: "plus")
            }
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
        let ready = health.isInfraReady
        let color: Color = ready ? .green : .orange
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: ready ? "lock.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundStyle(color)
                Text(ready ? L10n.t("隔离环境正常", "Isolation Ready") : L10n.t("需要初始化", "Setup Needed"))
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
                Button(health.isInfraReady ? L10n.t("重新部署", "Repair") : L10n.t("一键初始化", "Set Up")) {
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
                    bullet(L10n.t("启用屏幕共享，并锁定为仅 127.0.0.1 可访问", "Turn on Screen Sharing, locked to 127.0.0.1"))
                    bullet(L10n.t("安装受保护的运行脚本与开机自动恢复", "Install the protected runtime and restore-at-startup daemon"))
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

            Button(L10n.t("添加副号…", "Add Account…"), action: onAdd)
                .buttonStyle(.borderedProminent)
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
