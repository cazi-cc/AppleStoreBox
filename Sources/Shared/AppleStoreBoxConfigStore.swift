import Foundation

enum ConfigStorageError: LocalizedError {
    case duplicateAlias(String)
    case duplicateUsername(String)
    case invalidAlias
    case invalidUsername
    case emptyDisplayName
    case cannotDeleteHostMain

    var errorDescription: String? {
        switch self {
        case .duplicateAlias(let alias):
            return L10n.t("简称 “\(alias)” 已存在，请换一个简称。", "Alias \"\(alias)\" already exists.")
        case .duplicateUsername(let user):
            return L10n.t("本机沙盒用户名 “\(user)” 已存在。", "Local sandbox user \"\(user)\" already exists.")
        case .invalidAlias:
            return L10n.t(
                "简称只能包含小写字母、数字、短横线或下划线（如 us、jp、tr）。",
                "Alias must contain only lowercase letters, digits, hyphens, or underscores (e.g. us, jp, tr)."
            )
        case .invalidUsername:
            return L10n.t(
                "本机沙盒用户名只能包含小写字母、数字和下划线，且以字母开头。",
                "Local sandbox username must start with a letter and use only lowercase letters, digits, or underscores."
            )
        case .emptyDisplayName:
            return L10n.t("请填写账号显示名称。", "Please enter a display name.")
        case .cannotDeleteHostMain:
            return L10n.t("本机主力账号不能删除。", "The host main account cannot be deleted.")
        }
    }
}

struct AppleStoreBoxConfigStore {
    let configURL: URL

    init(configURL: URL = AppleStoreBoxPaths.configFile) {
        self.configURL = configURL
    }

    func loadOrInitialize() -> AppleStoreBoxConfig {
        if let data = try? Data(contentsOf: configURL) {
            let decoder = JSONDecoder()
            if let config = try? decoder.decode(AppleStoreBoxConfig.self, from: data),
               !config.profiles.isEmpty {
                return config
            }
        }

        let initial = Self.defaultConfig()
        try? save(initial)
        return initial
    }

    func save(_ config: AppleStoreBoxConfig) throws {
        let dir = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: .atomic)
    }

    static func defaultConfig() -> AppleStoreBoxConfig {
        let hostUser = NSUserName()
        var profiles: [StoreProfile] = [
            StoreProfile(
                alias: "main",
                displayName: L10n.t("主力账号（本机）", "Main Account (Host)"),
                regionCode: "MAIN",
                regionName: L10n.t("当前 Mac 主力", "Host macOS"),
                kind: .hostMain,
                localUsername: hostUser,
                relayPort: 0,
                note: L10n.t(
                    "直接打开本机当前桌面 App Store，零切换开销。",
                    "Opens the native App Store directly on your primary macOS desktop."
                )
            )
        ]

        // Generically adopt any existing `applestorebox_*` local sandbox users on first launch
        var port: UInt16 = 15901
        for username in discoverExistingSandboxUsers() {
            let rawSuffix = String(username.dropFirst("applestorebox_".count))
            let alias = sanitizeAlias(rawSuffix)
            guard isValidAlias(alias), !profiles.contains(where: { $0.alias == alias }) else { continue }
            let code = String(alias.prefix(4)).uppercased()
            profiles.append(
                StoreProfile(
                    alias: alias,
                    displayName: L10n.t("副号 \(code)", "Account \(code)"),
                    regionCode: code,
                    regionName: code,
                    kind: .sandboxUser,
                    localUsername: username,
                    relayPort: port,
                    note: L10n.t("独立免二次验证虚拟会话", "Isolated zero-2FA virtual session")
                )
            )
            port += 1
        }

        return AppleStoreBoxConfig(version: 1, profiles: profiles, settings: AppleStoreBoxSettings())
    }

    static func discoverExistingSandboxUsers() -> [String] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/dscl")
        proc.arguments = [".", "-list", "/Users"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
                return []
            }
            return text
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.hasPrefix("applestorebox_") }
                .sorted()
        } catch {
            return []
        }
    }

    static func nextAvailablePort(in profiles: [StoreProfile]) -> UInt16 {
        let used = Set(profiles.map(\.relayPort))
        var candidate: UInt16 = 15901
        while used.contains(candidate) && candidate < 15999 {
            candidate += 1
        }
        return candidate
    }

    static func sanitizeAlias(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isValidAlias(_ alias: String) -> Bool {
        guard !alias.isEmpty, alias.count <= 20 else { return false }
        return alias.range(of: "^[a-z0-9][a-z0-9_-]*$", options: .regularExpression) != nil
    }

    static func isValidUsername(_ username: String) -> Bool {
        guard !username.isEmpty, username.count <= 24 else { return false }
        return username.range(of: "^[a-z][a-z0-9_]*$", options: .regularExpression) != nil
    }

    static func suggestedSandboxUsername(for alias: String) -> String {
        let cleaned = sanitizeAlias(alias).replacingOccurrences(of: "-", with: "_")
        return "applestorebox_\(cleaned)"
    }
}
