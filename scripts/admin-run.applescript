-- Self-contained macOS Authorization Services helper for AppleStoreBox.
-- Credentials are handled solely by macOS SecurityAgent and never enter logs, files, or stdout.
-- Usage: osascript admin-run.applescript '<prompt>' /absolute/path/to/executable [args...]
on run argv
    if (count of argv) < 2 then error "Usage: action prompt, absolute executable path, arguments" number 64
    set actionPrompt to item 1 of argv
    set executablePath to item 2 of argv
    if executablePath does not start with "/" then error "Executable must be an absolute path" number 64
    if actionPrompt is "" then error "Action prompt must not be empty" number 64

    set commandText to quoted form of executablePath
    if (count of argv) > 2 then
        repeat with argVal in items 3 thru -1 of argv
            set commandText to commandText & " " & quoted form of (contents of argVal)
        end repeat
    end if

    return do shell script commandText with administrator privileges with prompt actionPrompt
end run
