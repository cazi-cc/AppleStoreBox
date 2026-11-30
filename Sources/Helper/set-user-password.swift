import Foundation
import OpenDirectory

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

guard CommandLine.arguments.count == 2 else {
    fputs(msg(
        "用法: set-user-password <用户名>（从标准输入读取密码）\n",
        "Usage: set-user-password <username> (reads password from stdin)\n"
    ), stderr)
    exit(64)
}

let username = CommandLine.arguments[1]
let data = FileHandle.standardInput.readDataToEndOfFile()
guard var password = String(data: data, encoding: .utf8) else {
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

do {
    let session = ODSession.default()
    let node = try ODNode(session: session, name: "/Local/Default")
    let record = try node.record(
        withRecordType: kODRecordTypeUsers,
        name: username,
        attributes: nil
    )
    try record.changePassword(nil, toPassword: password)
} catch {
    fputs(msg(
        "设置用户密码失败：\(error.localizedDescription)\n",
        "Failed to set password: \(error.localizedDescription)\n"
    ), stderr)
    exit(1)
}
