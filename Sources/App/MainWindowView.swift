import AppKit
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var controller: AppleStoreBoxController
    let onOpenSettings: () -> Void

    @State private var selection: StoreProfile.ID?
    @State private var showAddSheet = false
    @State private var editingProfile: StoreProfile?
    @State private var pendingDelete: StoreProfile?

    private var selectedProfile: StoreProfile? {
        if let selection, let found = controller.config.profiles.first(where: { $0.id == selection }) {
            return found
        }
        return controller.config.profiles.first
    }

    var body: some View {
        splitLayout
            .sheet(isPresented: $showAddSheet) {
                AddSandboxProfileSheet(controller: controller)
            }
            .sheet(item: $editingProfile) { profile in
                EditProfileSheet(profile: profile, controller: controller)
            }
            .alert(L10n.t("移除副号账号？", "Remove Sandbox Account?"), isPresented: deleteAlertBinding, presenting: pendingDelete) { profile in
                Button(L10n.t("仅从列表移除（保留系统用户）", "Remove from List Only (Keep User)")) {
                    controller.removeSandboxProfile(profile, deleteSystemUser: false)
                    pendingDelete = nil
                }
                Button(L10n.t("彻底删除副号及系统隐藏用户", "Delete Account & Hidden macOS User"), role: .destructive) {
                    controller.removeSandboxProfile(profile, deleteSystemUser: true)
                    pendingDelete = nil
                }
                Button(L10n.t("取消", "Cancel"), role: .cancel) {
                    pendingDelete = nil
                }
            } message: { profile in
                Text(L10n.t(
                    "将移除「\(profile.displayName)」（本地用户 \(profile.localUsername)）。彻底删除需一次管理员授权。",
                    "This removes \"\(profile.displayName)\" (local user \(profile.localUsername)). Deleting the local macOS user requires administrator authorization."
                ))
            }
            .alert(L10n.t("提示", "Notice"), isPresented: errorAlertBinding) {
                Button(L10n.t("好", "OK"), role: .cancel) { controller.alertError = nil }
            } message: {
                Text(controller.alertError ?? "")
            }
            .onAppear {
                controller.reloadFromDisk()
                controller.refreshHealth()
                if selection == nil {
                    selection = controller.config.profiles.first?.id
                }
            }
    }

    private var splitLayout: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 330)
        } detail: {
            detailArea
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    controller.syncHostPreferences(silent: false)
                } label: {
                    Label(L10n.t("同步键鼠与外观", "Sync Host HID"), systemImage: "computermouse")
                }
                .help(L10n.t(
                    "立即把主账号指针加速、滚轮方向、键盘改键、输入法与外观无感同步给所有副号",
                    "Sync pointer acceleration, scroll direction, keyboard remaps, input sources, and appearance to all sandbox users"
                ))

                Button(action: onOpenSettings) {
                    Label(L10n.t("偏好设置", "Settings"), systemImage: "gearshape")
                }
                .help(L10n.t("更改主力入口形态（菜单栏 / 主窗口 / CLI）", "Configure entry mode, sync, memory, and security"))
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    showAddSheet = true
                } label: {
                    Label(L10n.t("新增副号", "Add Account"), systemImage: "plus")
                }
                .disabled(controller.isBusyAdminAction)
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                Section(L10n.t("App Store 账号", "App Store Accounts")) {
                    ForEach(controller.config.profiles) { profile in
                        SidebarProfileRow(
                            profile: profile,
                            state: controller.state(for: profile)
                        )
                        .tag(profile.id)
                        .contextMenu {
                            Button(L10n.t("打开 App Store", "Open App Store")) { controller.openProfile(profile, target: .store) }
                            Button(L10n.t("直达订阅管理", "Open Subscriptions")) { controller.openProfile(profile, target: .subscriptions) }
                            if profile.isSandbox {
                                Divider()
                                Button(L10n.t("释放虚拟会话内存", "Release Session RAM")) { controller.releaseProfile(profile) }
                            }
                            Divider()
                            Button(L10n.t("编辑显示信息", "Edit Info")) { editingProfile = profile }
                            if profile.isSandbox {
                                Button(L10n.t("移除副号", "Remove Account"), role: .destructive) { pendingDelete = profile }
                            }
                        }
                    }
                }
            }

            Divider()

            securityFooter
        }
    }

    private var securityFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: controller.health.isInfraReady ? "lock.shield.fill" : "exclamationmark.shield")
                    .foregroundStyle(controller.health.isInfraReady ? .green : .orange)
                Text(controller.health.isInfraReady
                     ? L10n.t("5900 仅回环锁定", "5900 Loopback Locked")
                     : L10n.t("隔离环境待初始化", "Setup Required"))
                    .font(.caption.weight(.medium))
                Spacer()
                Button {
                    controller.refreshHealth()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            Text(L10n.t(
                "入口模式：\(controller.config.settings.presentationMode.displayName)",
                "Mode: \(controller.config.settings.presentationMode.displayName)"
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(12)
        .background(.windowBackground)
    }

    @ViewBuilder
    private var detailArea: some View {
        if let profile = selectedProfile {
            ProfileDetailView(
                profile: profile,
                state: controller.state(for: profile),
                health: controller.health,
                processStats: controller.health.activeSandboxProcesses[profile.localUsername],
                settings: controller.config.settings,
                statusBanner: controller.statusBanner,
                isBusyAdmin: controller.isBusyAdminAction,
                onInitInfra: { controller.installOrRepairInfra() },
                onOpenStore: { controller.openProfile(profile, target: .store) },
                onOpenSubscriptions: { controller.openProfile(profile, target: .subscriptions) },
                onSyncPrefs: { controller.syncHostPreferences(silent: false) },
                onRelease: { controller.releaseProfile(profile) },
                onEdit: { editingProfile = profile },
                onDelete: { pendingDelete = profile }
            )
        } else {
            ContentUnavailableView(L10n.t("选择一个 App Store 账号", "Select an App Store Account"), systemImage: "bag")
        }
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { controller.alertError != nil },
            set: { if !$0 { controller.alertError = nil } }
        )
    }
}

private struct SidebarProfileRow: View {
    let profile: StoreProfile
    let state: SessionRuntimeState

    var body: some View {
        HStack(spacing: 10) {
            Text(profile.badgeText)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 44, height: 30)
                .background(
                    profile.isSandbox ? AnyShapeStyle(.blue.gradient) : AnyShapeStyle(.orange.gradient),
                    in: RoundedRectangle(cornerRadius: 8)
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.displayName)
                        .font(.headline)
                        .lineLimit(1)
                    if state == .active || state == .launching {
                        Circle()
                            .fill(state == .active ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                    }
                }
                Text("\(profile.regionName) · cli: \(profile.alias)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct ProfileDetailView: View {
    let profile: StoreProfile
    let state: SessionRuntimeState
    let health: InfraHealthStatus
    let processStats: (count: Int, rssMB: Double)?
    let settings: AppleStoreBoxSettings
    let statusBanner: String?
    let isBusyAdmin: Bool
    let onInitInfra: () -> Void
    let onOpenStore: () -> Void
    let onOpenSubscriptions: () -> Void
    let onSyncPrefs: () -> Void
    let onRelease: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !health.isInfraReady {
                    onboardingBanner
                }
                headerSection
                actionsSection
                detailsGroup
                cliHintGroup

                if let statusBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.blue)
                        Text(statusBanner)
                            .font(.callout)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(28)
            .frame(maxWidth: 740, alignment: .leading)
        }
        .navigationTitle(profile.displayName)
    }

    private var onboardingBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("首次使用需一次性初始化本机安全隔离环境", "One-Time Local Isolation Setup Required"))
                    .font(.headline)
                Text(L10n.t(
                    "将在 root:wheel 目录部署运行时，启用本机屏幕共享，并用 pf 规则将 5900 端口锁死为仅 127.0.0.1 可访问（可随时在设置中一键卸载）。",
                    "Installs root-owned runtime scripts, enables Screen Sharing, and locks port 5900 strictly to 127.0.0.1 via pf (1-click uninstall anytime)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L10n.t("一键初始化", "Initialize"), action: onInitInfra)
                .buttonStyle(.borderedProminent)
                .disabled(isBusyAdmin)
        }
        .padding(14)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(profile.isSandbox ? AnyShapeStyle(.blue.gradient) : AnyShapeStyle(.orange.gradient))
                Text(profile.badgeText)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
            }
            .frame(width: 76, height: 76)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(profile.displayName)
                        .font(.largeTitle.bold())
                    if !profile.isSandbox {
                        Text(L10n.t("本机主力", "Host Main"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.14), in: Capsule())
                    }
                }
                Text(profile.regionName)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Label(
                    profile.isSandbox
                        ? L10n.t(
                            "独立隐藏沙盒用户（\(profile.localUsername)）· 不存 Apple ID 密码 · 永久免 2FA",
                            "Hidden sandbox user (\(profile.localUsername)) · No Apple ID passwords stored · Zero-2FA"
                        )
                        : L10n.t("本机原生 App Store · 直接拉起零延迟", "Native host App Store · Zero overhead"),
                    systemImage: "checkmark.shield.fill"
                )
                .font(.callout)
                .foregroundStyle(.green)
            }
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button(action: onOpenSubscriptions) {
                    Label(L10n.t("直达订阅管理", "Open Subscriptions"), systemImage: "creditcard")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isBusyAdmin)

                Button(action: onOpenStore) {
                    Label(L10n.t("打开 App Store", "Open App Store"), systemImage: "bag")
                }
                .controlSize(.large)
                .disabled(isBusyAdmin)

                if profile.isSandbox {
                    Button(action: onRelease) {
                        Label(L10n.t("释放会话内存", "Release RAM"), systemImage: "eject")
                    }
                    .controlSize(.large)
                    .disabled(isBusyAdmin)
                }
            }

            HStack(spacing: 10) {
                if profile.isSandbox {
                    Button(action: onSyncPrefs) {
                        Label(L10n.t("同步主账号键鼠与外观", "Sync Host Preferences"), systemImage: "computermouse")
                    }
                }
                Button(L10n.t("编辑信息", "Edit"), action: onEdit)
                Spacer()
                if profile.isSandbox {
                    Button(L10n.t("移除副号", "Remove"), role: .destructive, action: onDelete)
                        .disabled(isBusyAdmin)
                }
            }
        }
    }

    private var detailsGroup: some View {
        GroupBox(L10n.t("隔离会话与同步状态", "Session & Sync Status")) {
            VStack(alignment: .leading, spacing: 8) {
                if profile.isSandbox {
                    LabeledContent(L10n.t("会话状态", "Session State"), value: state.label)
                    LabeledContent(L10n.t("本地回环端点", "Loopback Endpoint"), value: "127.0.0.1:\(profile.relayPort) → 127.0.0.1:5900")
                    if let stats = processStats {
                        LabeledContent(
                            L10n.t("当前后台进程", "Active Processes"),
                            value: stats.count == 0
                                ? L10n.t("0 个（0 MB）", "0 (0 MB)")
                                : L10n.t("\(stats.count) 个（约 \(String(format: "%.0f", stats.rssMB)) MB）", "\(stats.count) (~\(String(format: "%.0f", stats.rssMB)) MB)")
                        )
                    }
                    LabeledContent(
                        L10n.t("关窗自动释放", "Auto Logout on Close"),
                        value: settings.autoLogoutOnClose
                            ? L10n.t("已开启（极致省内存）", "Enabled (Low RAM)")
                            : L10n.t("已关闭（保留热缓存）", "Disabled (Warm Cache)")
                    )
                    LabeledContent(
                        L10n.t("主账号键鼠/输入法同步", "Host HID & UI Sync"),
                        value: settings.autoSyncHostPreferences
                            ? L10n.t("每次打开自动无感同步", "Automatic on Launch")
                            : L10n.t("手动同步", "Manual")
                    )
                } else {
                    LabeledContent(
                        L10n.t("运行模式", "Mode"),
                        value: L10n.t("直接打开当前桌面 App Store，不经过虚拟会话", "Opens native App Store directly on the host desktop")
                    )
                }
                if !profile.note.isEmpty {
                    Divider()
                    Text(profile.note)
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }

    private var cliHintGroup: some View {
        GroupBox(L10n.t("命令行 / 快捷键直达", "CLI & Hotkey Commands")) {
            VStack(alignment: .leading, spacing: 6) {
                Text("applestorebox subs \(profile.alias)")
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Text("applestorebox open \(profile.alias)")
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }
}
