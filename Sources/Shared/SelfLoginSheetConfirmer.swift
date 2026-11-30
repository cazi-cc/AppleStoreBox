import AppKit
import ApplicationServices
import Foundation

/// Watches `Screen Sharing.app` via native macOS Accessibility (`AXUIElement`) API
/// (no AppleScript / System Events Automation permission needed) and instantly confirms
/// the "Log in as yourself: <sandbox_user>" session-choice dialog in any macOS language.
///
/// Safety guarantees:
/// - Only targets windows belonging to `com.apple.ScreenSharing`.
/// - Only acts when a radio button explicitly contains the exact sandbox `targetUser`
///   (`applestorebox_*`) and does NOT match "Ask/Request permission to view display".
/// - Never clicks "Request permission to view display" or Back/Cancel buttons.
enum SelfLoginSheetConfirmer {
    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPrompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        requestAccessibilityPrompt()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private static let askPermissionKeywords: [String] = [
        "请求权限", "要求權限", "ask for permission", "request permission", "ask to share",
    ]

    private static let cancelKeywords: Set<String> = [
        "取消", "返回", "停止", "cancel", "back", "stop",
    ]

    private static let connectKeywords: Set<String> = [
        "连接", "連線", "connect", "接続", "연결", "verbinden", "se connecter", "conectar", "connetti",
    ]

    static func confirmInBackground(for username: String) {
        guard AXIsProcessTrusted(), username.hasPrefix("applestorebox_") else { return }

        DispatchQueue.global(qos: .userInitiated).async {
            // Poll at 50ms for up to 12 seconds so the dialog disappears almost instantaneously.
            for _ in 0..<240 {
                if tryConfirmOnce(for: username) {
                    return
                }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
    }

    private static func tryConfirmOnce(for targetUser: String) -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenSharing")
        guard !apps.isEmpty else { return false }

        for app in apps {
            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            let windows = copyElementArray(appEl, attribute: kAXWindowsAttribute as CFString)
            for window in windows {
                if tryConfirmContainer(window, targetUser: targetUser) {
                    return true
                }
                for sheet in copyElementArray(window, attribute: "AXSheets" as CFString) {
                    if tryConfirmContainer(sheet, targetUser: targetUser) {
                        return true
                    }
                }
            }
        }
        return false
    }

    private static func tryConfirmContainer(_ container: AXUIElement, targetUser: String) -> Bool {
        var radios: [AXUIElement] = []
        var buttons: [AXUIElement] = []
        collectControls(in: container, depth: 0, radios: &radios, buttons: &buttons)

        guard let selfLoginRadio = radios.first(where: { radio in
            let text = elementLabel(radio)
            guard text.contains(targetUser) else { return false }
            let lower = text.lowercased()
            return !askPermissionKeywords.contains(where: { lower.contains($0) })
        }) else {
            return false
        }

        // Ensure the self-login radio button is selected before clicking Connect.
        if !isRadioSelected(selfLoginRadio) {
            _ = AXUIElementPerformAction(selfLoginRadio, kAXPressAction as CFString)
            Thread.sleep(forTimeInterval: 0.06)
        }

        // Prefer the dialog's default button (blue primary button) if it is not Cancel/Back.
        if let defaultBtn = copyElement(container, attribute: kAXDefaultButtonAttribute as CFString) {
            let titleLower = elementLabel(defaultBtn).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !cancelKeywords.contains(titleLower), isEnabled(defaultBtn) {
                if AXUIElementPerformAction(defaultBtn, kAXPressAction as CFString) == .success {
                    return true
                }
            }
        }

        // Fallback: explicitly match localized Connect button titles.
        if let connectBtn = buttons.first(where: { btn in
            let titleLower = elementLabel(btn).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return connectKeywords.contains(titleLower) && isEnabled(btn)
        }) {
            if AXUIElementPerformAction(connectBtn, kAXPressAction as CFString) == .success {
                return true
            }
        }

        return false
    }

    private static func collectControls(
        in element: AXUIElement,
        depth: Int,
        radios: inout [AXUIElement],
        buttons: inout [AXUIElement]
    ) {
        guard depth <= 12 else { return }
        if let role = copyString(element, attribute: kAXRoleAttribute as CFString) {
            if role == (kAXRadioButtonRole as String) {
                radios.append(element)
            } else if role == (kAXButtonRole as String) {
                buttons.append(element)
            }
        }
        let children = copyElementArray(element, attribute: kAXChildrenAttribute as CFString)
        for child in children {
            collectControls(in: child, depth: depth + 1, radios: &radios, buttons: &buttons)
        }
    }

    private static func elementLabel(_ element: AXUIElement) -> String {
        var parts: [String] = []
        for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute] {
            if let s = copyString(element, attribute: attr as CFString), !s.isEmpty {
                parts.append(s)
            }
        }
        return parts.joined(separator: " ")
    }

    private static func isRadioSelected(_ radio: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(radio, kAXValueAttribute as CFString, &value) == .success,
              let num = value as? NSNumber
        else {
            return false
        }
        return num.intValue == 1
    }

    private static func isEnabled(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value) == .success,
              let num = value as? NSNumber
        else {
            return true
        }
        return num.boolValue
    }

    private static func copyString(_ element: AXUIElement, attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private static func copyElement(_ element: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let raw = value,
              CFGetTypeID(raw) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (raw as! AXUIElement)
    }

    private static func copyElementArray(_ element: AXUIElement, attribute: CFString) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let array = value as? [AXUIElement]
        else {
            return []
        }
        return array
    }
}
