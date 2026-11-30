import ApplicationServices
import Foundation

/// Optional helper: when the user explicitly opts in AND grants Accessibility permission,
/// watches `Screen Sharing.app` briefly for the "Log in as yourself / 以本人身份登录"
/// session-choice sheet and selects the isolated self-login radio button automatically.
/// Never clicks "Request permission to view display".
enum SelfLoginSheetConfirmer {
    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPrompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func confirmInBackground(for username: String) {
        guard AXIsProcessTrusted() else { return }
        let escapedUser = username
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let scriptSource = """
        set targetUser to "\(escapedUser)"
        repeat 30 times
            delay 0.4
            tell application "System Events"
                if exists process "Screen Sharing" then
                    tell process "Screen Sharing"
                        repeat with w in windows
                            try
                                set allRadios to {}
                                try
                                    set allRadios to allRadios & (radio buttons of w)
                                end try
                                repeat with rg in radio groups of w
                                    try
                                        set allRadios to allRadios & (radio buttons of rg)
                                    end try
                                end repeat
                                repeat with rb in allRadios
                                    set rbName to ""
                                    try
                                        set rbName to (name of rb as text)
                                    end try
                                    if rbName is "" then
                                        try
                                            set rbName to (title of rb as text)
                                        end try
                                    end if
                                    if ((rbName contains "以本人身份登录") or (rbName contains "Log in as yourself")) and (rbName contains targetUser) then
                                        click rb
                                        delay 0.15
                                        repeat with btn in buttons of w
                                            set btnTitle to ""
                                            try
                                                set btnTitle to (name of btn as text)
                                            end try
                                            if btnTitle is "连接" or btnTitle is "Connect" then
                                                click btn
                                                return "confirmed"
                                            end if
                                        end repeat
                                        key code 36
                                        return "confirmed_key"
                                    end if
                                end repeat
                            end try
                        end repeat
                    end tell
                end if
            end tell
        end repeat
        return "not_seen"
        """

        DispatchQueue.global(qos: .userInitiated).async {
            var errorInfo: NSDictionary?
            if let script = NSAppleScript(source: scriptSource) {
                _ = script.executeAndReturnError(&errorInfo)
            }
        }
    }
}
