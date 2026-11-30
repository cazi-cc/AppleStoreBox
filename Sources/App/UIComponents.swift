import AppKit
import SwiftUI

// MARK: - Shared UI state

/// Window-level UI state that AppKit menus (status menu, main menu) can drive.
@MainActor
final class AppUIState: ObservableObject {
    @Published var showAddSheet = false
}

enum SettingsPane: Int, CaseIterable, Identifiable {
    case general
    case sync
    case cli
    case security

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .general: return L10n.t("通用", "General")
        case .sync: return L10n.t("显示与同步", "Display & Sync")
        case .cli: return L10n.t("命令行", "Command Line")
        case .security: return L10n.t("安全", "Security")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .sync: return "arrow.triangle.2.circlepath"
        case .cli: return "terminal"
        case .security: return "lock.shield"
        }
    }
}

// MARK: - Model presentation helpers

extension LaunchTarget {
    var shortName: String {
        switch self {
        case .store: return "App Store"
        case .subscriptions: return L10n.t("订阅管理", "Subscriptions")
        }
    }

    var actionTitle: String {
        switch self {
        case .store: return L10n.t("打开 App Store", "Open App Store")
        case .subscriptions: return L10n.t("直达订阅管理", "Open Subscriptions")
        }
    }

    var symbol: String {
        switch self {
        case .store: return "bag"
        case .subscriptions: return "creditcard"
        }
    }

    var templateIconName: String {
        switch self {
        case .store: return "StoreActionTemplate"
        case .subscriptions: return "SubscriptionsActionTemplate"
        }
    }

    var other: LaunchTarget {
        self == .store ? .subscriptions : .store
    }
}

extension PresentationMode {
    var shortName: String {
        switch self {
        case .both: return L10n.t("菜单栏 + 窗口", "Menu Bar + Window")
        case .menuBarOnly: return L10n.t("仅菜单栏", "Menu Bar Only")
        case .windowOnly: return L10n.t("仅窗口", "Window Only")
        }
    }

    var symbol: String {
        switch self {
        case .both: return "menubar.dock.rectangle"
        case .menuBarOnly: return "menubar.rectangle"
        case .windowOnly: return "macwindow"
        }
    }
}

extension SessionRuntimeState {
    var shortLabel: String {
        switch self {
        case .idle: return L10n.t("未启动", "Idle")
        case .launching: return L10n.t("正在启动", "Starting")
        case .active: return L10n.t("运行中", "Running")
        case .releasing: return L10n.t("正在释放", "Releasing")
        }
    }

    var isLive: Bool {
        self == .active || self == .launching
    }
}

enum StoreRegion {
    /// Common App Store storefronts, roughly ordered by how often people keep a secondary account there.
    static let presets: [String] = [
        "US", "JP", "HK", "TW", "KR", "SG", "GB", "CA", "AU", "DE", "FR", "TR",
        "IN", "MY", "TH", "VN", "PH", "ID", "NG", "PK", "AR", "BR", "MX", "CN",
    ]

    private static let chineseShortNames: [String: String] = [
        "US": "美区", "JP": "日区", "HK": "港区", "TW": "台区", "KR": "韩区", "SG": "新加坡区",
        "GB": "英区", "CA": "加拿大区", "AU": "澳区", "DE": "德区", "FR": "法区", "TR": "土区",
        "IN": "印度区", "MY": "马来西亚区", "TH": "泰区", "VN": "越南区", "PH": "菲律宾区",
        "ID": "印尼区", "NG": "尼日利亚区", "PK": "巴基斯坦区", "AR": "阿根廷区", "BR": "巴西区",
        "MX": "墨西哥区", "CN": "国区",
    ]

    static func normalized(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func isCountryCode(_ code: String) -> Bool {
        let c = normalized(code)
        return c.count == 2 && c.unicodeScalars.allSatisfy { $0.value >= 65 && $0.value <= 90 }
    }

    static func flag(for code: String) -> String? {
        let c = normalized(code)
        guard isCountryCode(c) else { return nil }
        var result = ""
        for scalar in c.unicodeScalars {
            guard let indicator = UnicodeScalar(127_397 + scalar.value) else { return nil }
            result.unicodeScalars.append(indicator)
        }
        return result
    }

    static func localizedName(for code: String) -> String {
        let c = normalized(code)
        if L10n.isChinese {
            switch c {
            case "HK": return "中国香港"
            case "TW": return "中国台湾"
            case "MO": return "中国澳门"
            case "CN": return "中国大陆"
            default: break
            }
        }
        let locale = Locale(identifier: L10n.isChinese ? "zh-Hans" : "en")
        return locale.localizedString(forRegionCode: c) ?? c
    }

    static func suggestedDisplayName(code: String, regionName: String) -> String {
        let c = normalized(code)
        if L10n.isChinese {
            if let short = chineseShortNames[c] { return "\(short)账号" }
            let name = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? "副号" : "\(name)账号"
        }
        if c.isEmpty { return "Secondary Account" }
        return "\(c) Account"
    }
}

extension StoreProfile {
    var flagEmoji: String? {
        StoreRegion.flag(for: regionCode)
    }

    /// Stable per-account accent (CC Switch-style color identity); host main stays neutral.
    var tint: Color {
        guard isSandbox else { return .gray }
        let palette: [Color] = [.blue, .indigo, .purple, .pink, .orange, .teal, .green, .cyan, .mint, .brown, .red]
        var hash: UInt32 = 5381
        for byte in alias.utf8 {
            hash = (hash &* 33) &+ UInt32(byte)
        }
        return palette[Int(hash % UInt32(palette.count))]
    }

    var subtitleLine: String {
        if isSandbox {
            let region = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
            return region.isEmpty ? alias : "\(region) · \(alias)"
        }
        return L10n.t("当前登录的 Apple ID · \(alias)", "Apple ID signed in on this Mac · \(alias)")
    }
}

extension InfraHealthStatus {
    struct Check: Identifiable {
        let id: String
        let title: String
        let detail: String
        let ok: Bool
    }

    var checks: [Check] {
        [
            Check(
                id: "runtime",
                title: L10n.t("受保护的运行环境", "Protected runtime"),
                detail: runtimeInstalled && !runtimeScriptsUpToDate
                    ? L10n.t("检测到新版运行脚本，请点击「更新运行脚本」同步最新版本", "Newer runtime scripts are bundled — click Update Runtime to apply")
                    : L10n.t("root:wheel 0755 · /Library/Application Support/AppleStoreBox", "root:wheel 0755 · /Library/Application Support/AppleStoreBox"),
                ok: runtimeInstalled && runtimeScriptsUpToDate
            ),
            Check(
                id: "vnc",
                title: L10n.t("本机屏幕共享", "Local Screen Sharing"),
                detail: L10n.t("由 launchd 托管，用于打开副号窗口", "Managed by launchd; used to open account windows"),
                ok: screenSharingListening
            ),
            Check(
                id: "pf",
                title: L10n.t("仅本机访问锁", "Loopback-only lock"),
                detail: L10n.t("pf 规则阻断一切非 127.0.0.1 的 5900–5902 入站", "pf blocks all non-127.0.0.1 traffic to ports 5900–5902"),
                ok: pfLoopbackLocked
            ),
            Check(
                id: "daemon",
                title: L10n.t("开机自动恢复", "Restore at startup"),
                detail: L10n.t("LaunchDaemon 在重启后重新加载访问锁", "A LaunchDaemon reloads the lock after restart"),
                ok: pfLaunchDaemonInstalled
            ),
        ]
    }
}

// MARK: - Visual building blocks

struct ProfileTile: View {
    let profile: StoreProfile
    var size: CGFloat = 44

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        ZStack {
            shape.fill(profile.tint.opacity(0.15))
            shape.strokeBorder(profile.tint.opacity(0.28), lineWidth: 0.75)
            glyph
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var glyph: some View {
        if let flag = profile.flagEmoji {
            Text(flag)
                .font(.system(size: size * 0.56))
        } else if !profile.isSandbox {
            Image(systemName: "laptopcomputer")
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(.secondary)
        } else {
            Text(String(profile.badgeText.prefix(3)))
                .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
                .foregroundStyle(profile.tint)
        }
    }
}

struct SessionChip: View {
    let profile: StoreProfile
    let state: SessionRuntimeState
    let rssMB: Double?

    var body: some View {
        HStack(spacing: 5) {
            indicator
            Text(text)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(color.opacity(0.12), in: Capsule())
        .fixedSize()
    }

    @ViewBuilder
    private var indicator: some View {
        switch (profile.isSandbox, state) {
        case (true, .launching), (true, .releasing):
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.8)
                .frame(width: 10, height: 10)
        case (true, .active):
            Circle().fill(color).frame(width: 6, height: 6)
        default:
            EmptyView()
        }
    }

    private var text: String {
        guard profile.isSandbox else { return L10n.t("本机", "This Mac") }
        if state == .active, let rssMB, rssMB > 0 {
            return "\(state.shortLabel) · \(Int(rssMB.rounded())) MB"
        }
        return state.shortLabel
    }

    private var color: Color {
        guard profile.isSandbox else { return .secondary }
        switch state {
        case .idle: return .secondary
        case .launching, .releasing: return .orange
        case .active: return .green
        }
    }
}

struct CardSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var highlight: Color?
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape.fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                shape.strokeBorder(
                    highlight.map { $0.opacity(0.55) } ?? Color(nsColor: .separatorColor),
                    lineWidth: highlight == nil ? 0.5 : 1.2
                )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.05), radius: 2, y: 1)
    }
}

extension View {
    func cardSurface(highlight: Color? = nil, cornerRadius: CGFloat = 14) -> some View {
        modifier(CardSurface(highlight: highlight, cornerRadius: cornerRadius))
    }
}

struct HealthCheckRow: View {
    let check: InfraHealthStatus.Check

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: check.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(check.ok ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title)
                Text(check.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

struct NumberedStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color.accentColor, in: Circle())
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// Secondary explanatory line used under toggles and labels in grouped forms.
struct FormCaption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Activity toast

/// Shows `controller.statusBanner` as a transient capsule instead of a permanent banner.
/// Progress messages (ending with "…") stay until replaced; results fade out after a few seconds.
struct ActivityToastModifier: ViewModifier {
    @ObservedObject var controller: AppleStoreBoxController
    @State private var dismissTask: Task<Void, Never>?

    private var isInProgress: Bool {
        controller.isBusyAdminAction || (controller.statusBanner?.hasSuffix("…") ?? false)
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let text = controller.statusBanner {
                    toast(text)
                        .padding(.bottom, 18)
                        .padding(.horizontal, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.28), value: controller.statusBanner)
            .onChange(of: controller.statusBanner) { _, _ in scheduleDismiss() }
            .onChange(of: controller.isBusyAdminAction) { _, _ in scheduleDismiss() }
            .onAppear { scheduleDismiss() }
    }

    private func toast(_ text: String) -> some View {
        HStack(spacing: 10) {
            if isInProgress {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            Text(text)
                .font(.callout)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if !controller.isBusyAdminAction {
                Button {
                    controller.statusBanner = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("关闭", "Dismiss"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 560)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        guard let text = controller.statusBanner, !isInProgress else { return }
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, controller.statusBanner == text, !isInProgress else { return }
            controller.statusBanner = nil
        }
    }
}

extension View {
    func activityToast(controller: AppleStoreBoxController) -> some View {
        modifier(ActivityToastModifier(controller: controller))
    }
}

// MARK: - Menu images

enum MenuImages {
    /// Renders a flag emoji (or SF Symbol fallback) as a menu item image.
    static func image(for profile: StoreProfile, size: CGFloat = 18) -> NSImage? {
        if let flag = profile.flagEmoji {
            let canvas = NSSize(width: size + 4, height: size + 4)
            return NSImage(size: canvas, flipped: false) { rect in
                let attributed = NSAttributedString(
                    string: flag,
                    attributes: [.font: NSFont.systemFont(ofSize: size)]
                )
                let textSize = attributed.size()
                attributed.draw(at: NSPoint(x: (rect.width - textSize.width) / 2, y: (rect.height - textSize.height) / 2))
                return true
            }
        }
        let symbol = profile.isSandbox ? "person.crop.square" : "laptopcomputer"
        let config = NSImage.SymbolConfiguration(pointSize: size * 0.85, weight: .regular)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: profile.displayName)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    static func symbol(_ name: String, description: String? = nil) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        image?.isTemplate = true
        return image
    }

    static func templateAsset(_ name: String, fallbackSymbol: String, size: CGFloat, description: String? = nil) -> NSImage? {
        if let image = Bundle.main.image(forResource: NSImage.Name(name)) {
            let copy = image.copy() as? NSImage ?? image
            copy.isTemplate = true
            copy.size = NSSize(width: size, height: size)
            copy.accessibilityDescription = description
            return copy
        }
        let image = NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: description)
        image?.isTemplate = true
        return image
    }
}

/// Renders one of AppleStoreBox's bundled monochrome template icons in SwiftUI with SF Symbol fallback.
struct TemplateIcon: View {
    let name: String
    let fallbackSymbol: String
    var size: CGFloat = 15

    var body: some View {
        if let nsImage = MenuImages.templateAsset(name, fallbackSymbol: fallbackSymbol, size: size) {
            Image(nsImage: nsImage)
                .renderingMode(.template)
                .interpolation(.high)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol)
        }
    }
}
