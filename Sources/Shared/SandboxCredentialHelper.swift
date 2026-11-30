import Darwin
import Foundation
import Security

/// Handles local loopback VNC credentials natively inside the logged-in user's Aqua session:
/// - Generates cryptographically secure random passwords via `SecRandomCopyBytes`
/// - Stores/deletes VNC credentials directly in the user's login Keychain via `store-vnc-keychain`
///   (no root-to-user `sudo` impersonation, zero `argv` exposure)
/// - Transfers the one-time password to `applestorebox-admin.sh` via an atomic `O_CREAT|O_EXCL|O_NOFOLLOW`
///   `0600` ephemeral file inside macOS's per-user `0700` temp directory, wiped and unlinked on exit.
enum SandboxCredentialHelper {
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")

    static func generateRandomPassword(length: Int = 28) -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in 0..<length {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    static func resolveKeychainHelper() -> URL? {
        let fm = FileManager.default
        let installed = AppleStoreBoxPaths.runtimeDir.appendingPathComponent("store-vnc-keychain")
        if fm.isExecutableFile(atPath: installed.path) {
            return installed
        }
        if let bundled = AppleStoreBoxPaths.bundledInfraDir()?.appendingPathComponent("store-vnc-keychain"),
           fm.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        return nil
    }

    @discardableResult
    static func storeInLoginKeychain(
        server: String,
        username: String,
        label: String,
        password: String
    ) -> Bool {
        guard let helper = resolveKeychainHelper() else { return false }
        let proc = Process()
        proc.executableURL = helper
        proc.arguments = ["set", server, username, label]
        var env = ProcessInfo.processInfo.environment
        env["APPLESTOREBOX_LANG"] = L10n.languageCode
        proc.environment = env

        let inPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()

        do {
            try proc.run()
            if let data = password.data(using: .utf8) {
                inPipe.fileHandleForWriting.write(data)
            }
            try? inPipe.fileHandleForWriting.close()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func deleteFromLoginKeychain(server: String, username: String) {
        guard let helper = resolveKeychainHelper() else { return }
        let proc = Process()
        proc.executableURL = helper
        proc.arguments = ["delete", server, username]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            // Best-effort cleanup
        }
    }

    /// Creates an atomic `0600` non-symlink file in the user's private `0700` temp directory,
    /// invokes `body`, and unconditionally overwrites with zeros and unlinks the file on exit.
    static func withEphemeralPasswordFile<T>(_ password: String, body: (URL) throws -> T) throws -> T {
        let dir = FileManager.default.temporaryDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(".applestorebox-pw-\(UUID().uuidString)")

        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        defer {
            // Overwrite with zeros if still present (admin script normally wipes & unlinks it first)
            if let fh = try? FileHandle(forWritingTo: url) {
                let zeros = Data(repeating: 0, count: max(64, password.utf8.count))
                try? fh.seek(toOffset: 0)
                try? fh.write(contentsOf: zeros)
                try? fh.synchronize()
                try? fh.close()
            }
            _ = Darwin.unlink(url.path)
        }

        let payload = Array(password.utf8)
        let writeOK = payload.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return false }
            var written = 0
            while written < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: written), rawBuf.count - written)
                if n <= 0 { return false }
                written += n
            }
            return true
        }
        _ = Darwin.fchmod(fd, S_IRUSR | S_IWUSR)
        _ = Darwin.close(fd)

        guard writeOK else {
            throw POSIXError(.EIO)
        }

        return try body(url)
    }
}
