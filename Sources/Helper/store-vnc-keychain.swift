import Foundation
import Security

/// Stores or removes the local loopback VNC Internet Password in the current user's
/// macOS login Keychain with ACL explicitly trusting Apple's Screen Sharing.app.
/// Secrets are read strictly from stdin and never appear in argv, files, or logs.
///
/// Usage:
///   store-vnc-keychain set <server:port> <username> <label>   (reads password from stdin)
///   store-vnc-keychain delete <server:port> <username>

private func fourCC(_ s: String) -> UInt32 {
    var result: UInt32 = 0
    for b in s.utf8.prefix(4) {
        result = (result << 8) | UInt32(b)
    }
    return result
}

private func isChineseLang() -> Bool {
    if let env = ProcessInfo.processInfo.environment["APPLESTOREBOX_LANG"]?.lowercased() {
        if env.hasPrefix("zh") { return true }
        if env.hasPrefix("en") { return false }
    }
    return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
}

private func msg(_ zh: String, _ en: String) -> String {
    isChineseLang() ? zh : en
}

private func deleteExisting(server: String, account: String) {
    // Delete any matching internet password item (both VNC protocol and generic)
    let baseQuery: [String: Any] = [
        kSecClass as String: kSecClassInternetPassword,
        kSecAttrServer as String: server,
        kSecAttrAccount as String: account,
    ]
    _ = SecItemDelete(baseQuery as CFDictionary)

    // Also delete via SecKeychainFindInternetPassword in case legacy attributes differ
    var itemRef: SecKeychainItem?
    let serverUTF8 = Array(server.utf8)
    let accountUTF8 = Array(account.utf8)
    let findStatus = serverUTF8.withUnsafeBufferPointer { sBuf in
        accountUTF8.withUnsafeBufferPointer { aBuf in
            SecKeychainFindInternetPassword(
                nil,
                UInt32(sBuf.count),
                sBuf.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) },
                0,
                nil,
                UInt32(aBuf.count),
                aBuf.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) },
                0,
                nil,
                0,
                .any,
                .any,
                nil,
                nil,
                &itemRef
            )
        }
    }
    if findStatus == errSecSuccess, let itemRef {
        _ = SecKeychainItemDelete(itemRef)
    }
}

private func storeItem(server: String, account: String, label: String, secret: Data) -> OSStatus {
    deleteExisting(server: server, account: account)

    var trustedApps: [SecTrustedApplication] = []
    for path in [
        "/System/Applications/Utilities/Screen Sharing.app",
        "/System/Library/CoreServices/RemoteManagement/SSInvitationAgent.app",
    ] {
        var appRef: SecTrustedApplication?
        if SecTrustedApplicationCreateFromPath(path, &appRef) == errSecSuccess, let appRef {
            trustedApps.append(appRef)
        }
    }

    var access: SecAccess?
    let accessStatus = SecAccessCreate(label as CFString, trustedApps as CFArray, &access)
    guard accessStatus == errSecSuccess else {
        return accessStatus
    }

    let desc = "Network Password"
    var vncCode = fourCC("vnc ")
    var aaplCode = fourCC("aapl")
    var portVal: UInt32 = 0

    var serverBytes = Array(server.utf8)
    var accountBytes = Array(account.utf8)
    var labelBytes = Array(label.utf8)
    var descBytes = Array(desc.utf8)
    let secretBytes = Array(secret)

    return serverBytes.withUnsafeMutableBytes { sBuf in
        accountBytes.withUnsafeMutableBytes { aBuf in
            labelBytes.withUnsafeMutableBytes { lBuf in
                descBytes.withUnsafeMutableBytes { dBuf in
                    secretBytes.withUnsafeBytes { pBuf in
                        withUnsafeMutableBytes(of: &vncCode) { vncBuf in
                            withUnsafeMutableBytes(of: &aaplCode) { aaplBuf in
                                withUnsafeMutableBytes(of: &portVal) { portBuf in
                                    var attrs = [
                                        SecKeychainAttribute(tag: fourCC("srvr"), length: UInt32(sBuf.count), data: sBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("acct"), length: UInt32(aBuf.count), data: aBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("labl"), length: UInt32(lBuf.count), data: lBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("desc"), length: UInt32(dBuf.count), data: dBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("ptcl"), length: 4, data: vncBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("type"), length: 4, data: vncBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("crtr"), length: 4, data: aaplBuf.baseAddress),
                                        SecKeychainAttribute(tag: fourCC("port"), length: 4, data: portBuf.baseAddress),
                                    ]
                                    return attrs.withUnsafeMutableBufferPointer { attrBuf in
                                        var attrList = SecKeychainAttributeList(count: UInt32(attrBuf.count), attr: attrBuf.baseAddress)
                                        var itemRef: SecKeychainItem?
                                        return SecKeychainItemCreateFromContent(
                                            SecItemClass(rawValue: fourCC("inet"))!,
                                            &attrList,
                                            UInt32(pBuf.count),
                                            pBuf.baseAddress,
                                            nil,
                                            access,
                                            &itemRef
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let action = args.first else {
    fputs("Usage: store-vnc-keychain {set <server:port> <username> <label>|delete <server:port> <username>}\n", stderr)
    exit(64)
}

switch action {
case "set":
    guard args.count >= 4 else {
        fputs("Usage: store-vnc-keychain set <server:port> <username> <label>\n", stderr)
        exit(64)
    }
    let server = args[1]
    let account = args[2]
    let label = args[3]
    let rawData = FileHandle.standardInput.readDataToEndOfFile()
    guard var password = String(data: rawData, encoding: .utf8) else {
        fputs(msg("无效的 UTF-8 密码输入\n", "Invalid UTF-8 password input\n"), stderr)
        exit(65)
    }
    while password.last == "\n" || password.last == "\r" {
        password.removeLast()
    }
    guard !password.isEmpty else {
        fputs(msg("密码不能为空\n", "Password must not be empty\n"), stderr)
        exit(66)
    }
    let status = storeItem(server: server, account: account, label: label, secret: Data(password.utf8))
    if status != errSecSuccess {
        let desc = (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)"
        fputs(msg("写入本机钥匙串失败：\(desc)\n", "Failed to store VNC credential in Keychain: \(desc)\n"), stderr)
        exit(1)
    }

case "delete":
    guard args.count >= 3 else {
        fputs("Usage: store-vnc-keychain delete <server:port> <username>\n", stderr)
        exit(64)
    }
    deleteExisting(server: args[1], account: args[2])

default:
    fputs("Unknown action: \(action)\n", stderr)
    exit(64)
}
