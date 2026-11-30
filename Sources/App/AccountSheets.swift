import SwiftUI

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Shared chrome for the add / edit sheets: live preview header, grouped form, action bar.
private struct AccountSheetScaffold<FormContent: View>: View {
    let title: String
    let preview: StoreProfile
    let footnote: String?
    let confirmTitle: String
    let canConfirm: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @ViewBuilder let form: () -> FormContent

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ProfileTile(profile: preview, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(preview.displayName)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    Text(preview.subtitleLine)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .animation(.snappy(duration: 0.2), value: preview)

            Divider()

            Form(content: form)
                .formStyle(.grouped)

            Divider()

            HStack(spacing: 10) {
                if let footnote {
                    Text(footnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button(L10n.t("取消", "Cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConfirm)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Add

struct AddAccountSheet: View {
    @ObservedObject var controller: AppleStoreBoxController
    @Environment(\.dismiss) private var dismiss

    private static let customTag = "__custom__"

    @State private var regionChoice = "US"
    @State private var customCode = ""
    @State private var customName = ""
    @State private var displayName = ""
    @State private var alias = ""
    @State private var note = ""
    @State private var nameEdited = false
    @State private var aliasEdited = false

    private var isCustomRegion: Bool { regionChoice == Self.customTag }

    private var regionCode: String {
        isCustomRegion ? StoreRegion.normalized(customCode) : regionChoice
    }

    private var regionName: String {
        isCustomRegion ? customName.trimmed : StoreRegion.localizedName(for: regionChoice)
    }

    private var cleanedAlias: String { AppleStoreBoxConfigStore.sanitizeAlias(alias) }
    private var username: String { AppleStoreBoxConfigStore.suggestedSandboxUsername(for: cleanedAlias) }

    private var aliasIssue: String? {
        let profiles = controller.config.profiles
        if cleanedAlias.isEmpty {
            return L10n.t("请填写简称。", "Enter a short alias.")
        }
        if !AppleStoreBoxConfigStore.isValidAlias(cleanedAlias) {
            return ConfigStorageError.invalidAlias.localizedDescription
        }
        if profiles.contains(where: { $0.alias == cleanedAlias }) {
            return ConfigStorageError.duplicateAlias(cleanedAlias).localizedDescription
        }
        if !AppleStoreBoxConfigStore.isValidUsername(username) {
            return L10n.t("简称太长，最多 10 个字符。", "Alias is too long (10 characters max).")
        }
        if profiles.contains(where: { $0.localUsername == username }) {
            return ConfigStorageError.duplicateUsername(username).localizedDescription
        }
        return nil
    }

    private var canCreate: Bool {
        aliasIssue == nil
            && !displayName.trimmed.isEmpty
            && controller.health.runtimeInstalled
            && !controller.isBusyAdminAction
    }

    private var preview: StoreProfile {
        StoreProfile(
            alias: cleanedAlias.isEmpty ? "—" : cleanedAlias,
            displayName: displayName.trimmed.isEmpty ? L10n.t("新副号", "New Account") : displayName.trimmed,
            regionCode: regionCode,
            regionName: regionName,
            kind: .sandboxUser,
            localUsername: username
        )
    }

    var body: some View {
        AccountSheetScaffold(
            title: L10n.t("添加副号", "Add Account"),
            preview: preview,
            footnote: L10n.t("创建时需要一次管理员授权。", "Creating needs one administrator approval."),
            confirmTitle: L10n.t("创建副号", "Create Account"),
            canConfirm: canCreate,
            onCancel: { dismiss() },
            onConfirm: create
        ) {
            if !controller.health.runtimeInstalled {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.t("需要先完成一次性初始化", "Finish the one-time setup first"))
                            FormCaption(L10n.t("初始化完成后即可创建副号。", "You can create accounts once setup is complete."))
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
                    }
                    Button(L10n.t("立即初始化", "Set Up Now")) {
                        controller.installOrRepairInfra()
                        dismiss()
                    }
                    .disabled(controller.isBusyAdminAction)
                }
            }

            Section(L10n.t("地区", "Region")) {
                Picker(L10n.t("App Store 地区", "App Store region"), selection: $regionChoice) {
                    ForEach(StoreRegion.presets, id: \.self) { code in
                        Text("\(StoreRegion.flag(for: code) ?? "")  \(StoreRegion.localizedName(for: code))")
                            .tag(code)
                    }
                    Divider()
                    Text(L10n.t("其他地区…", "Other…")).tag(Self.customTag)
                }
                if isCustomRegion {
                    TextField(L10n.t("地区代码", "Region code"), text: $customCode, prompt: Text(L10n.t("如 NZ", "e.g. NZ")))
                    TextField(L10n.t("地区名称", "Region name"), text: $customName, prompt: Text(L10n.t("如 新西兰", "e.g. New Zealand")))
                }
            }

            Section {
                TextField(
                    L10n.t("显示名称", "Display name"),
                    text: Binding(get: { displayName }, set: { displayName = $0; nameEdited = true }),
                    prompt: Text(L10n.t("如 美区账号", "e.g. US Account"))
                )
                VStack(alignment: .leading, spacing: 4) {
                    TextField(
                        L10n.t("简称", "Alias"),
                        text: Binding(get: { alias }, set: { alias = $0; aliasEdited = true }),
                        prompt: Text("us")
                    )
                    if let aliasIssue, aliasEdited || !alias.isEmpty {
                        Text(aliasIssue)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                LabeledContent(L10n.t("隐藏的本地用户", "Hidden local user")) {
                    Text(username)
                        .monospaced()
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text(L10n.t("账号", "Account"))
            } footer: {
                FormCaption(L10n.t(
                    "简称用于命令行，例如 applestorebox subs \(cleanedAlias.isEmpty ? "us" : cleanedAlias)。",
                    "The alias is used on the command line, e.g. applestorebox subs \(cleanedAlias.isEmpty ? "us" : cleanedAlias)."
                ))
            }

            Section(L10n.t("备注", "Note")) {
                TextField(
                    L10n.t("备注", "Note"),
                    text: $note,
                    prompt: Text(L10n.t("可选，例如：Apple Music 家庭订阅", "Optional, e.g. Apple Music family plan"))
                )
            }

            Section(L10n.t("创建之后", "What happens next")) {
                NumberedStep(number: 1, text: L10n.t(
                    "系统仅请求一次管理员授权，自动生成随机窗口密码并写入本机钥匙串，全程无需手动设密或输密。",
                    "macOS asks once for administrator approval, then auto-generates a strong window password and saves it to Keychain — no password typing needed."
                ))
                NumberedStep(number: 2, text: L10n.t(
                    "点卡片上的「订阅管理」，在弹出的窗口中登录一次这个 Apple ID。",
                    "Click Subscriptions on its card and sign in to this Apple ID once in the window that opens."
                ))
                NumberedStep(number: 3, text: L10n.t(
                    "之后无需密码、无需二次验证，随时一键直达。",
                    "From then on: no passwords, no two-factor prompts — one click."
                ))
            }
        }
        .frame(width: 540, height: 540)
        .onAppear { applySuggestions() }
        .onChange(of: regionChoice) { _, _ in applySuggestions() }
        .onChange(of: customCode) { _, _ in applySuggestions() }
        .onChange(of: customName) { _, _ in applySuggestions() }
    }

    private func applySuggestions() {
        if !nameEdited {
            displayName = StoreRegion.suggestedDisplayName(code: regionCode, regionName: regionName)
        }
        if !aliasEdited {
            alias = suggestedAlias(for: regionCode)
        }
    }

    private func suggestedAlias(for code: String) -> String {
        let base = String(code.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8))
        let stem = base.isEmpty ? "acct" : base
        let taken = Set(controller.config.profiles.map(\.alias))
        if !taken.contains(stem) { return stem }
        for n in 2...99 where !taken.contains("\(stem)\(n)") {
            return "\(stem)\(n)"
        }
        return stem
    }

    private func create() {
        guard canCreate else { return }
        controller.addSandboxProfile(
            alias: cleanedAlias,
            displayName: displayName,
            regionCode: regionCode,
            regionName: regionName,
            note: note
        )
        dismiss()
    }
}

// MARK: - Edit

struct EditAccountSheet: View {
    let profile: StoreProfile
    @ObservedObject var controller: AppleStoreBoxController
    @Environment(\.dismiss) private var dismiss

    @State private var displayName: String
    @State private var regionCode: String
    @State private var regionName: String
    @State private var note: String
    @State private var errorText: String?

    init(profile: StoreProfile, controller: AppleStoreBoxController) {
        self.profile = profile
        self.controller = controller
        _displayName = State(initialValue: profile.localizedDisplayName)
        _regionCode = State(initialValue: profile.regionCode)
        _regionName = State(initialValue: profile.regionName)
        _note = State(initialValue: profile.localizedNote)
    }

    private var preview: StoreProfile {
        var copy = profile
        copy.displayName = displayName.trimmed.isEmpty ? profile.displayName : displayName.trimmed
        copy.regionCode = StoreRegion.normalized(regionCode)
        copy.regionName = regionName.trimmed
        return copy
    }

    var body: some View {
        AccountSheetScaffold(
            title: L10n.t("编辑信息", "Edit Details"),
            preview: preview,
            footnote: nil,
            confirmTitle: L10n.t("保存", "Save"),
            canConfirm: !displayName.trimmed.isEmpty,
            onCancel: { dismiss() },
            onConfirm: save
        ) {
            Section(L10n.t("显示", "Display")) {
                TextField(L10n.t("显示名称", "Display name"), text: $displayName)
                TextField(L10n.t("地区代码", "Region code"), text: $regionCode, prompt: Text(L10n.t("两位国家代码，如 US", "Two-letter code, e.g. US")))
                TextField(L10n.t("地区名称", "Region name"), text: $regionName)
            }

            Section(L10n.t("备注", "Note")) {
                TextField(L10n.t("备注", "Note"), text: $note, prompt: Text(L10n.t("可选", "Optional")))
            }

            Section {
                LabeledContent(L10n.t("简称", "Alias")) {
                    Text(profile.alias).monospaced().textSelection(.enabled)
                }
                LabeledContent(L10n.t("本地用户", "Local user")) {
                    Text(profile.localUsername).monospaced().textSelection(.enabled)
                }
                if profile.isSandbox {
                    LabeledContent(L10n.t("本机回环端口", "Loopback port")) {
                        Text(verbatim: "127.0.0.1:\(profile.relayPort)").monospaced().textSelection(.enabled)
                    }
                }
            } header: {
                Text(L10n.t("标识", "Identity"))
            } footer: {
                FormCaption(L10n.t("这些标识与本机用户绑定，创建后不可修改。", "These are tied to the local user and can't be changed."))
            }

            if let errorText {
                Section {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .frame(width: 500, height: 480)
    }

    private func save() {
        do {
            try controller.updateProfileMetadata(
                profile,
                displayName: displayName,
                regionCode: regionCode,
                regionName: regionName,
                note: note
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
