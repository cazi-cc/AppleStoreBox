import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @ObservedObject var controller: AppleStoreBoxController
    let onOpenMainWindow: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            if !controller.health.isInfraReady {
                Button {
                    controller.installOrRepairInfra()
                } label: {
                    Label(
                        L10n.t("首次使用：点击初始化安全隔离环境", "First run: Initialize isolation environment"),
                        systemImage: "wrench.and.screwdriver.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(controller.isBusyAdminAction)
            }

            Divider()

            VStack(spacing: 6) {
                ForEach(controller.config.profiles) { profile in
                    MenuBarProfileRow(
                        profile: profile,
                        state: controller.state(for: profile),
                        defaultAction: controller.config.settings.defaultAction,
                        onOpenStore: { controller.openProfile(profile, target: .store) },
                        onOpenSubscriptions: { controller.openProfile(profile, target: .subscriptions) },
                        onRelease: { controller.releaseProfile(profile) }
                    )
                }
            }

            if let banner = controller.statusBanner {
                Text(banner)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 4)
            }

            Divider()

            footerBar
        }
        .padding(12)
        .frame(width: 356)
        .onAppear {
            controller.reloadFromDisk()
            controller.refreshHealth()
        }
    }

    private var headerBar: some View {
        HStack {
            Label("AppleStoreBox", systemImage: "bag.fill")
                .font(.headline)
            Spacer()
            HStack(spacing: 4) {
                Circle()
                    .fill(controller.health.isInfraReady ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(controller.health.isInfraReady
                     ? L10n.t("5900 仅回环", "5900 Loopback")
                     : L10n.t("待初始化", "Needs Setup"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button(action: onOpenMainWindow) {
                Label(L10n.t("主窗口", "Window"), systemImage: "macwindow")
            }
            .buttonStyle(.borderless)

            Button {
                controller.syncHostPreferences(silent: false)
            } label: {
                Label(L10n.t("同步键鼠", "Sync HID"), systemImage: "computermouse")
            }
            .buttonStyle(.borderless)

            Spacer()

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help(L10n.t("偏好设置（切换主力入口形态）", "Settings (switch entry mode)"))

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help(L10n.t("退出 AppleStoreBox", "Quit AppleStoreBox"))
        }
        .font(.caption)
    }
}

private struct MenuBarProfileRow: View {
    let profile: StoreProfile
    let state: SessionRuntimeState
    let defaultAction: LaunchTarget
    let onOpenStore: () -> Void
    let onOpenSubscriptions: () -> Void
    let onRelease: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(profile.badgeText)
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .frame(width: 40, height: 26)
                .background(
                    profile.isSandbox ? AnyShapeStyle(.blue.gradient) : AnyShapeStyle(.orange.gradient),
                    in: RoundedRectangle(cornerRadius: 6)
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(profile.displayName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if state == .active || state == .launching {
                        Circle()
                            .fill(state == .active ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                    }
                }
                Text(subtitleText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if defaultAction == .subscriptions {
                    onOpenSubscriptions()
                } else {
                    onOpenStore()
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Button(L10n.t("商店", "Store"), action: onOpenStore)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(L10n.t("订阅", "Subs"), action: onOpenSubscriptions)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                if profile.isSandbox && state == .active {
                    Button(action: onRelease) {
                        Image(systemName: "eject.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("立即注销释放该副号内存", "Log out sandbox session to reclaim RAM"))
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }

    private var subtitleText: String {
        if !profile.isSandbox {
            return L10n.t("本机直开 · \(profile.alias)", "Host · \(profile.alias)")
        }
        switch state {
        case .idle:
            return L10n.t("\(profile.regionName) · \(profile.alias) · 免 2FA", "\(profile.regionName) · \(profile.alias) · Zero-2FA")
        case .launching:
            return L10n.t("正在唤醒虚拟会话…", "Starting virtual session…")
        case .active:
            return L10n.t("虚拟窗口运行中", "Virtual window active")
        case .releasing:
            return L10n.t("正在释放内存…", "Reclaiming RAM…")
        }
    }
}
