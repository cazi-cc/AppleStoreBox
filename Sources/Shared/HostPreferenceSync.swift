import Foundation

struct HostPreferenceSyncSummary: Equatable {
    let exportedAt: Date
    let globalKeyCount: Int
    let byHostKeyCount: Int
    let domainCount: Int
}

/// Exports strictly non-secret host macOS input, mouse, trackpad, keyboard remap,
/// input source, language, appearance, and Dock preferences into
/// `/Users/Shared/AppleStoreBox/host-prefs/snapshot.plist` so every sandbox user
/// inherits the exact feel of the main desktop automatically without admin prompts.
enum HostPreferenceSync {
    static let globalDomainWhitelist: [String] = [
        // Mouse & scroll & trackpad
        "com.apple.mouse.linear",
        "com.apple.mouse.scaling",
        "com.apple.mouse.doubleClickThreshold",
        "com.apple.scrollwheel.scaling",
        "com.apple.swipescrolldirection",
        "com.apple.trackpad.scaling",
        "com.apple.trackpad.forceClick",
        "com.apple.springing.enabled",
        "com.apple.springing.delay",
        // Keyboard & text behavior
        "KeyRepeat",
        "InitialKeyRepeat",
        "ApplePressAndHoldEnabled",
        "com.apple.keyboard.fnState",
        "AppleKeyboardUIMode",
        "NSAutomaticSpellingCorrectionEnabled",
        "NSAutomaticCapitalizationEnabled",
        "NSAutomaticPeriodSubstitutionEnabled",
        "NSAutomaticQuoteSubstitutionEnabled",
        "NSAutomaticDashSubstitutionEnabled",
        // Language, locale, appearance & UI comfort
        "AppleLanguages",
        "AppleLocale",
        "AppleInterfaceStyle",
        "AppleInterfaceStyleSwitchesAutomatically",
        "AppleAccentColor",
        "AppleHighlightColor",
        "AppleShowScrollBars",
        "AppleReduceDesktopTinting",
        "AppleICUForce24HourTime",
        "AppleMeasurementUnits",
        "AppleMetricUnits",
        "AppleTemperatureUnit",
        "NSNavPanelExpandedStateForSaveMode"
    ]

    static let fullSafeDomains: [String] = [
        "com.apple.AppleMultitouchMouse",
        "com.apple.driver.AppleBluetoothMultitouch.mouse",
        "com.apple.AppleMultitouchTrackpad",
        "com.apple.driver.AppleBluetoothMultitouch.trackpad",
        "com.apple.symbolichotkeys"
    ]

    static let filteredDomains: [String: [String]] = [
        "com.apple.HIToolbox": [
            "AppleEnabledInputSources",
            "AppleSelectedInputSources",
            "AppleCurrentKeyboardLayoutInputSourceID",
            "AppleInputSourceHistory"
        ],
        "com.apple.universalaccess": [
            "mouseDriverCursorSize",
            "reduceMotion",
            "reduceTransparency",
            "increaseContrast"
        ],
        "com.apple.dock": [
            "autohide",
            "orientation",
            "tilesize",
            "magnification",
            "largesize",
            "show-recents"
        ]
    ]

    @discardableResult
    static func exportFromCurrentUser(
        outputDir: URL = AppleStoreBoxPaths.hostPrefsDir
    ) throws -> HostPreferenceSyncSummary {
        let fm = FileManager.default
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let globalDict = exportDomain("NSGlobalDomain")
        var safeGlobal: [String: Any] = [:]
        for key in globalDomainWhitelist {
            if let val = globalDict[key] {
                safeGlobal[key] = val
            }
        }

        let byHostSafe = exportSafeByHostGlobalPreferences()

        var domainsDict: [String: [String: Any]] = [:]
        for domain in fullSafeDomains {
            let exported = exportDomain(domain)
            if !exported.isEmpty {
                domainsDict[domain] = exported
            }
        }
        for (domain, allowedKeys) in filteredDomains {
            let exported = exportDomain(domain)
            var filtered: [String: Any] = [:]
            for key in allowedKeys {
                if let val = exported[key] {
                    filtered[key] = val
                }
            }
            if !filtered.isEmpty {
                domainsDict[domain] = filtered
            }
        }

        let now = Date()
        let stamp = String(Int(now.timeIntervalSince1970 * 1000))
        let snapshot: [String: Any] = [
            "version": 1,
            "stamp": stamp,
            "hardwareUUID": currentHardwareUUID() ?? "",
            "global": safeGlobal,
            "byHostGlobal": byHostSafe,
            "domains": domainsDict
        ]

        let plistData = try PropertyListSerialization.data(
            fromPropertyList: snapshot,
            format: .xml,
            options: 0
        )
        let snapshotURL = outputDir.appendingPathComponent("snapshot.plist")
        let stampURL = outputDir.appendingPathComponent("stamp")
        try plistData.write(to: snapshotURL, options: .atomic)
        try "\(stamp)\n".write(to: stampURL, atomically: true, encoding: .utf8)

        // Ensure sandbox users in group `staff` can read both files
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: snapshotURL.path)
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: stampURL.path)

        return HostPreferenceSyncSummary(
            exportedAt: now,
            globalKeyCount: safeGlobal.count,
            byHostKeyCount: byHostSafe.count,
            domainCount: domainsDict.count
        )
    }

    private static func exportDomain(_ domain: String) -> [String: Any] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["export", domain, "-"]
        let stdout = Pipe()
        proc.standardOutput = stdout
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0, !data.isEmpty else { return [:] }
            if let plist = try PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any] {
                return plist
            }
        } catch {
            return [:]
        }
        return [:]
    }

    private static func exportSafeByHostGlobalPreferences() -> [String: Any] {
        let byHostDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/ByHost", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: byHostDir,
            includingPropertiesForKeys: nil
        ) else {
            return [:]
        }

        let targetPrefix = ".GlobalPreferences."
        let matching = files.filter {
            $0.lastPathComponent.hasPrefix(targetPrefix) && $0.pathExtension == "plist"
        }
        guard let plistURL = matching.first,
              let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ) as? [String: Any]
        else {
            return [:]
        }

        var result: [String: Any] = [:]
        for (key, value) in dict {
            let lower = key.lowercased()
            if lower.hasPrefix("com.apple.keyboard.modifiermapping")
                || lower.hasPrefix("com.apple.trackpad.")
                || lower.hasPrefix("com.apple.mouse.") {
                result[key] = value
            }
        }
        return result
    }

    static func currentHardwareUUID() -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        proc.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]
        let stdout = Pipe()
        proc.standardOutput = stdout
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            for line in text.split(separator: "\n") {
                if line.contains("IOPlatformUUID") {
                    let parts = line.split(separator: "\"")
                    if let last = parts.last, last.count >= 32 {
                        return String(last)
                    }
                }
            }
        } catch {
            return nil
        }
        return nil
    }
}
