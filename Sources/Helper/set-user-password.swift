import Foundation
import OpenDirectory

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: set-user-password <username> (reads password from stdin)\n", stderr)
    exit(64)
}

let username = CommandLine.arguments[1]
let data = FileHandle.standardInput.readDataToEndOfFile()
guard var password = String(data: data, encoding: .utf8) else {
    fputs("Invalid UTF-8 password input\n", stderr)
    exit(65)
}
while password.last == "\n" || password.last == "\r" {
    password.removeLast()
}
guard !password.isEmpty else {
    fputs("Password must not be empty\n", stderr)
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
    fputs("Failed to set password: \(error.localizedDescription)\n", stderr)
    exit(1)
}
