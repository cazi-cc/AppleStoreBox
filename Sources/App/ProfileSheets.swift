import SwiftUI

struct AddSandboxProfileSheet: View {
    @ObservedObject var controller: AppleStoreBoxController
    @Environment(\.dismiss) private var dismiss

    @State private var alias = ""
    @State private var displayName = ""
    @State private var regionCode = ""
    @State private var regionName = ""
    @State private var note = ""

    private var suggestedUsername: String {
        let cleaned = AppleStoreBoxConfigStore.sanitizeAlias(alias)
        return cleaned.isEmpty ? "applestorebox_<alias>" : AppleStoreBoxConfigStore.suggestedSandboxUsername(for: cleaned)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("新增独立副号沙盒", "Add Isolated Sandbox Account"))
                        .font(.title2.bold())
                    Text(L10n.t(
                        "将自动创建一个锁屏不可见的极简本地用户（不登 iCloud、不存 Apple ID 密码），首次登录后永久免二次验证。",
                        "Creates a hidden standard macOS user (no iCloud, no Apple ID password stored). Sign in once for permanent zero-2FA switching."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "person.crop.circle.badge.plus")
                    .font(.system(size: 32))
                    .foregroundStyle(.blue)
            }
            .padding(20)

            Divider()

            Form {
                Section(L10n.t("账号标识", "Account Identity")) {
                    TextField(L10n.t("简称 / CLI 别名（如 us、jp、tr）", "Short alias for CLI (e.g. us, jp, tr)"), text: $alias)
                    TextField(L10n.t("显示名称（如：日区账号）", "Display name (e.g. Japan Account)"), text: $displayName)
                    TextField(L10n.t("地区代码（如：JP）", "Region code (e.g. JP)"), text: $regionCode)
                    TextField(L10n.t("地区名称（如：日本）", "Region name (e.g. Japan)"), text: $regionName)
                    LabeledContent(L10n.t("将创建的隐藏系统用户", "Hidden macOS user to create"), value: suggestedUsername)
                        .foregroundStyle(.secondary)
                }

                Section(L10n.t("备注（可选）", "Notes (Optional)")) {
                    TextField(L10n.t("例如：用于订阅管理或外区 App 更新", "e.g. Subscriptions & regional apps"), text: $note)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Text(L10n.t(
                    "创建时需一次管理员授权，并设置该隐藏用户的本地窗口密码。",
                    "Requires one administrator prompt and a local window password for the hidden user."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t("创建副号", "Create Account")) {
                    controller.addSandboxProfile(
                        alias: alias,
                        displayName: displayName,
                        regionCode: regionCode,
                        regionName: regionName,
                        note: note
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(alias.trimmingCharacters(in: .whitespaces).isEmpty || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 540, height: 470)
    }
}

struct EditProfileSheet: View {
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
        _displayName = State(initialValue: profile.displayName)
        _regionCode = State(initialValue: profile.regionCode)
        _regionName = State(initialValue: profile.regionName)
        _note = State(initialValue: profile.note)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("编辑账号显示信息", "Edit Account Details"))
                    .font(.title2.bold())
                Spacer()
            }
            .padding(20)

            Divider()

            Form {
                Section(L10n.t("显示信息", "Display Info")) {
                    TextField(L10n.t("账号名称", "Display name"), text: $displayName)
                    TextField(L10n.t("地区代码", "Region code"), text: $regionCode)
                    TextField(L10n.t("地区名称", "Region name"), text: $regionName)
                    LabeledContent(L10n.t("CLI 简称", "CLI Alias"), value: profile.alias)
                    LabeledContent(L10n.t("本地用户", "Local User"), value: profile.localUsername)
                }
                Section(L10n.t("备注", "Notes")) {
                    TextField(L10n.t("备注", "Notes"), text: $note)
                }
                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(L10n.t("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t("保存", "Save")) {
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
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 480, height: 420)
    }
}
