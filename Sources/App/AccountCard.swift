import AppKit
import SwiftUI

/// One App Store account in the main window. The default action is the prominent button
/// and also runs on double-click, mirroring a single click in the menu bar menu.
struct AccountCard: View {
    let profile: StoreProfile
    let state: SessionRuntimeState
    let rssMB: Double?
    let defaultAction: LaunchTarget
    let isBusy: Bool
    let onOpen: (LaunchTarget) -> Void
    let onRelease: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 14) {
            ProfileTile(profile: profile, size: 46)

            VStack(alignment: .leading, spacing: 4) {
                Text(profile.localizedDisplayName)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 7) {
                    SessionChip(profile: profile, state: state, rssMB: rssMB)
                    Text(profile.subtitleLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !profile.localizedNote.isEmpty {
                    Text(profile.localizedNote)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .help(profile.localizedNote)
                }
            }

            Spacer(minLength: 8)

            actionButtons
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .cardSurface(highlight: highlight)
        .overlay {
            if isHovering {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.025))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) {
            guard !isBusy else { return }
            onOpen(defaultAction)
        }
        .contextMenu { menuItems }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(profile.localizedDisplayName)
    }

    private var highlight: Color? {
        guard profile.isSandbox else { return nil }
        switch state {
        case .active: return .green
        case .launching: return .orange
        case .idle, .releasing: return nil
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            if profile.isSandbox && state.isLive {
                Button(action: onRelease) {
                    Image(systemName: "eject")
                }
                .help(L10n.t("注销该副号会话并释放内存", "Log out this session and free its memory"))
                .disabled(isBusy)
            }

            ForEach([defaultAction.other, defaultAction], id: \.self) { target in
                actionButton(for: target)
            }

            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.t("更多操作", "More"))
        }
        .controlSize(.regular)
    }

    @ViewBuilder
    private func actionButton(for target: LaunchTarget) -> some View {
        let button = Button {
            onOpen(target)
        } label: {
            Label {
                Text(target.shortName)
            } icon: {
                TemplateIcon(name: target.templateIconName, fallbackSymbol: target.symbol, size: 15)
            }
        }
        .disabled(isBusy)
        .help(target.actionTitle)

        if target == defaultAction {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button {
            onOpen(.subscriptions)
        } label: {
            Label {
                Text(LaunchTarget.subscriptions.actionTitle)
            } icon: {
                TemplateIcon(name: LaunchTarget.subscriptions.templateIconName, fallbackSymbol: LaunchTarget.subscriptions.symbol, size: 15)
            }
        }
        .disabled(isBusy)

        Button {
            onOpen(.store)
        } label: {
            Label {
                Text(LaunchTarget.store.actionTitle)
            } icon: {
                TemplateIcon(name: LaunchTarget.store.templateIconName, fallbackSymbol: LaunchTarget.store.symbol, size: 15)
            }
        }
        .disabled(isBusy)

        if profile.isSandbox {
            Button(action: onRelease) {
                Label(L10n.t("注销并释放内存", "Log Out & Free Memory"), systemImage: "eject")
            }
            .disabled(!state.isLive || isBusy)
        }

        Divider()

        Menu {
            ForEach(cliCommands, id: \.self) { command in
                Button(command) { copyToPasteboard(command) }
            }
        } label: {
            Label(L10n.t("拷贝命令行", "Copy Command"), systemImage: "terminal")
        }

        Button(action: onEdit) {
            Label(L10n.t("编辑信息…", "Edit Details…"), systemImage: "pencil")
        }

        if profile.isSandbox {
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label(L10n.t("移除副号…", "Remove Account…"), systemImage: "trash")
            }
            .disabled(isBusy)
        }
    }

    private var cliCommands: [String] {
        var commands = [
            "applestorebox subs \(profile.alias)",
            "applestorebox open \(profile.alias)",
        ]
        if profile.isSandbox {
            commands.append("applestorebox stop \(profile.alias)")
        }
        return commands
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
