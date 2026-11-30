#!/bin/bash

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TEST_DIR="$PROJECT_DIR/.build/tests"
ARCH="$(uname -m)"
SDK_PATH="${APPLESTOREBOX_SDK_PATH:-}"
if [[ -z "$SDK_PATH" ]]; then
  default_sdk="$(xcrun --show-sdk-path)"
  if [[ "$default_sdk" == *"/CommandLineTools/"* ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ]]; then
    SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
  else
    SDK_PATH="$default_sdk"
  fi
fi

rm -rf "$TEST_DIR"
mkdir -p "$TEST_DIR"

echo "==> 1/4 Checking shell, Python & AppleScript syntax..."
bash -n "$PROJECT_DIR/scripts/session-agent.sh"
bash -n "$PROJECT_DIR/scripts/applestorebox-admin.sh"
bash -n "$PROJECT_DIR/scripts/build.sh"
python3 -m py_compile "$PROJECT_DIR/scripts/apply-host-prefs.py"
/usr/bin/osacompile -o "$TEST_DIR/admin-run.scpt" "$PROJECT_DIR/scripts/admin-run.applescript"

echo "==> 2/4 Testing guest preference applier defense-in-depth whitelist..."
python3 - "$PROJECT_DIR/scripts" <<'PY'
import importlib.util, os, sys

spec = importlib.util.spec_from_file_location(
    "apply_host_prefs",
    os.path.join(sys.argv[1], "apply-host-prefs.py"),
)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

raw = {
    "global": {
        "com.apple.mouse.linear": True,
        "com.apple.swipescrolldirection": False,
        "AppleIDPassword": "MUST_BE_DROPPED",
        "EvilArbitraryKey": "MUST_BE_DROPPED",
    },
    "byHostGlobal": {
        "com.apple.keyboard.modifiermapping.1133-50503-0": [{"a": 1}],
        "com.apple.trackpad.scrollBehavior": 2,
        "com.apple.iCloud.secret": "MUST_BE_DROPPED",
    },
    "domains": {
        "com.apple.HIToolbox": {
            "AppleEnabledInputSources": [{"InputSourceKind": "Keyboard Layout"}],
            "UntrustedExtraKey": "MUST_BE_DROPPED",
        },
        "com.apple.security.keychain": {
            "secret": "MUST_BE_DROPPED",
        },
        "com.apple.dock": {
            "autohide": True,
            "persistent-apps": ["MUST_BE_DROPPED"],
        },
    },
}

g, bh, doms = mod.filter_snapshot(raw)
assert g == {"com.apple.mouse.linear": True, "com.apple.swipescrolldirection": False}, g
assert set(bh.keys()) == {"com.apple.keyboard.modifiermapping.1133-50503-0", "com.apple.trackpad.scrollBehavior"}, bh
assert set(doms.keys()) == {"com.apple.HIToolbox", "com.apple.dock"}, doms
assert list(doms["com.apple.HIToolbox"].keys()) == ["AppleEnabledInputSources"]
assert list(doms["com.apple.dock"].keys()) == ["autohide"]
print("Defense-in-depth preference whitelist test PASSED.")
PY

echo "==> 3/4 Checking helper compilation (OpenDirectory & Keychain)..."
swiftc -target "${ARCH}-apple-macosx15.0" -sdk "$SDK_PATH" -framework OpenDirectory \
  "$PROJECT_DIR/Sources/Helper/set-user-password.swift" -o "$TEST_DIR/set-user-password"
swiftc -suppress-warnings -target "${ARCH}-apple-macosx15.0" -sdk "$SDK_PATH" -framework Security \
  "$PROJECT_DIR/Sources/Helper/store-vnc-keychain.swift" -o "$TEST_DIR/store-vnc-keychain"

echo "==> 4/4 Compiling & executing Swift unit tests..."
cat > "$TEST_DIR/TestMain.swift" <<'SWIFT'
import Foundation

private func check(_ cond: @autoclosure () throws -> Bool, _ msg: String) rethrows {
    if !(try cond()) {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

@main
struct AppleStoreBoxTests {
    static func main() {
        do {
            // 1. Config persistence, validation, and port allocation (machine-independent)
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("applestorebox-test-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let cfgStore = AppleStoreBoxConfigStore(configURL: tmpDir.appendingPathComponent("config.json"))
            var cfg = cfgStore.loadOrInitialize()
            check(cfg.profiles.contains(where: { $0.kind == .hostMain && $0.alias == "main" }), "missing hostMain profile")
            check(AppleStoreBoxConfigStore.isValidAlias("us"), "us should be valid alias")
            check(AppleStoreBoxConfigStore.isValidAlias("jp-2"), "jp-2 should be valid alias")
            check(!AppleStoreBoxConfigStore.isValidAlias("US Space"), "space alias should be rejected")
            check(!AppleStoreBoxConfigStore.isValidAlias("../evil"), "path traversal alias must be rejected")
            check(AppleStoreBoxConfigStore.suggestedSandboxUsername(for: "jp-sub") == "applestorebox_jp_sub", "username suggestion mismatch")
            check(AppleStoreBoxConfigStore.isValidUsername("applestorebox_jp_sub"), "valid sandbox username rejected")
            check(!AppleStoreBoxConfigStore.isValidUsername("123bad"), "digit-leading username must be rejected")

            let nextPort = AppleStoreBoxConfigStore.nextAvailablePort(in: cfg.profiles)
            check(nextPort >= 15901 && !cfg.profiles.map(\.relayPort).contains(nextPort), "port collision")

            cfg.settings.presentationMode = .menuBarOnly
            cfg.settings.displayQuality = .fullQuality
            cfg.settings.autoLogoutOnClose = true
            cfg.settings.autoConfirmSelfLoginSheet = true
            try cfgStore.save(cfg)
            let reloaded = cfgStore.loadOrInitialize()
            check(reloaded.settings.presentationMode == .menuBarOnly, "presentationMode failed to persist")
            check(reloaded.settings.displayQuality == .fullQuality, "displayQuality failed to persist")
            check(reloaded.settings.autoLogoutOnClose == true, "autoLogoutOnClose failed to persist")
            check(reloaded.settings.autoConfirmSelfLoginSheet == true, "autoConfirmSelfLoginSheet failed to persist")

            // 2. Host preference export structure & zero-secret guarantee (portable to CI runners)
            let prefsOut = tmpDir.appendingPathComponent("host-prefs", isDirectory: true)
            let summary = try HostPreferenceSync.exportFromCurrentUser(outputDir: prefsOut)
            check(summary.globalKeyCount >= 0 && summary.domainCount >= 0, "invalid export counts")

            let snapURL = prefsOut.appendingPathComponent("snapshot.plist")
            let stampURL = prefsOut.appendingPathComponent("stamp")
            check(FileManager.default.fileExists(atPath: snapURL.path), "snapshot.plist missing")
            check(FileManager.default.fileExists(atPath: stampURL.path), "stamp file missing")

            let data = try Data(contentsOf: snapURL)
            let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
            check((plist?["version"] as? Int) == 1, "snapshot version mismatch")
            check(plist?["global"] is [String: Any], "missing global dict")
            check(plist?["byHostGlobal"] is [String: Any], "missing byHostGlobal dict")
            check(plist?["domains"] is [String: Any], "missing domains dict")

            let xmlText = String(decoding: data, as: UTF8.self).lowercased()
            check(!xmlText.contains("password"), "snapshot must not contain password keys")
            check(!xmlText.contains("icloud"), "snapshot must not contain iCloud keys")
            check(!xmlText.contains("authkit"), "snapshot must not contain authkit keys")

            // 3. Subscriptions URL schemes, DisplayQuality URL builder & multi-session fallback
            check(AppleStoreBoxSubscriptionsURL.primary.scheme == "macappstores", "primary must be macappstores")
            check(AppleStoreBoxSubscriptionsURL.fallback.scheme == "itms-apps", "fallback must be itms-apps")
            check(AppleStoreBoxIdentifiers.appBundleID == "dev.applestorebox.app", "unexpected bundle id")

            let hpSingle = DisplayQuality.highPerformance.vncURL(username: "applestorebox_us", port: 15901, otherActiveSandboxSessions: false)?.absoluteString
            if DisplayQuality.supportsHighPerformanceHost {
                check(hpSingle == "vnc://applestorebox_us@127.0.0.1:15901?quality=high&numVirtualDisplays=1", "expected high performance URL, got \(hpSingle ?? "nil")")
            } else {
                check(hpSingle == "vnc://applestorebox_us@127.0.0.1:15901?quality=full&numVirtualDisplays=0", "expected Intel fallback to full quality")
            }
            let hpSecond = DisplayQuality.highPerformance.vncURL(username: "applestorebox_jp", port: 15902, otherActiveSandboxSessions: true)?.absoluteString
            check(hpSecond == "vnc://applestorebox_jp@127.0.0.1:15902?quality=full&numVirtualDisplays=0", "2nd concurrent session must fall back to fullQuality")
            let fullURL = DisplayQuality.fullQuality.vncURL(username: "applestorebox_us", port: 15901)?.absoluteString
            check(fullURL == "vnc://applestorebox_us@127.0.0.1:15901?quality=full&numVirtualDisplays=0", "fullQuality URL mismatch")
            let adaptURL = DisplayQuality.adaptive.vncURL(username: "applestorebox_us", port: 15901)?.absoluteString
            check(adaptURL == "vnc://applestorebox_us@127.0.0.1:15901?quality=adaptive&numVirtualDisplays=0", "adaptive URL mismatch")

            // 4. L10n override & dynamic hostMain localization check
            let mainDefaultZh = StoreProfile(
                alias: "main",
                displayName: "主力账号（本机）",
                regionCode: "MAIN",
                regionName: "当前 Mac 主力",
                kind: .hostMain,
                localUsername: "tester",
                note: "直接打开本机当前桌面 App Store，零切换开销。"
            )
            let customMain = StoreProfile(
                alias: "main",
                displayName: "My Custom Main",
                regionCode: "MAIN",
                regionName: "Host",
                kind: .hostMain,
                localUsername: "tester",
                note: "Custom note"
            )
            if let lang = ProcessInfo.processInfo.environment["APPLESTOREBOX_LANG"] {
                if lang == "en" {
                    check(L10n.languageCode == "en", "expected en")
                    check(L10n.t("中文", "English") == "English", "L10n en mismatch")
                    check(mainDefaultZh.localizedDisplayName == "Main Account (Host)", "hostMain default name failed to adapt to en")
                    check(customMain.localizedDisplayName == "My Custom Main", "custom hostMain name must stay unchanged")
                } else if lang == "zh" {
                    check(L10n.languageCode == "zh", "expected zh")
                    check(L10n.t("中文", "English") == "中文", "L10n zh mismatch")
                    check(mainDefaultZh.localizedDisplayName == "主力账号（本机）", "hostMain default name failed to adapt to zh")
                }
            }

            // 5. SandboxCredentialHelper CSPRNG & atomic 0600 ephemeral password file lifecycle
            let pw1 = SandboxCredentialHelper.generateRandomPassword()
            let pw2 = SandboxCredentialHelper.generateRandomPassword()
            check(pw1.count == 28 && pw2.count == 28 && pw1 != pw2, "random password generation failed")
            var capturedPath = ""
            let readBack = try SandboxCredentialHelper.withEphemeralPasswordFile(pw1) { url -> String in
                capturedPath = url.path
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
                check(perms == 0o600, "ephemeral password file must be 0600, got \(String(perms, radix: 8))")
                return try String(contentsOf: url, encoding: .utf8)
            }
            check(readBack == pw1, "ephemeral password file content mismatch")
            check(!FileManager.default.fileExists(atPath: capturedPath), "ephemeral password file must be deleted on exit")

            print("ALL APPLESTOREBOX UNIT TESTS PASSED (5 suites, lang=\(L10n.languageCode)).")
        } catch {
            fputs("UNEXPECTED TEST ERROR: \(error)\n", stderr)
            exit(1)
        }
    }
}
SWIFT

swiftc \
  -target "${ARCH}-apple-macosx15.0" \
  -sdk "$SDK_PATH" \
  -framework AppKit \
  -framework Network \
  -framework Security \
  -framework ApplicationServices \
  "$PROJECT_DIR/Sources/Shared/L10n.swift" \
  "$PROJECT_DIR/Sources/Shared/AppleStoreBoxModels.swift" \
  "$PROJECT_DIR/Sources/Shared/AppleStoreBoxConfigStore.swift" \
  "$PROJECT_DIR/Sources/Shared/HostPreferenceSync.swift" \
  "$PROJECT_DIR/Sources/Shared/SandboxCredentialHelper.swift" \
  "$PROJECT_DIR/Sources/Shared/SelfLoginSheetConfirmer.swift" \
  "$TEST_DIR/TestMain.swift" \
  -o "$TEST_DIR/applestorebox-tests"

APPLESTOREBOX_LANG=zh "$TEST_DIR/applestorebox-tests"
APPLESTOREBOX_LANG=en "$TEST_DIR/applestorebox-tests"
