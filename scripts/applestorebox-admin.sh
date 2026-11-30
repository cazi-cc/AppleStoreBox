#!/bin/bash

set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "applestorebox-admin.sh must run as root via macOS Authorization Services." >&2
  exit 1
fi

RUNTIME_DIR="/Library/Application Support/AppleStoreBox"
SHARED_DIR="/Users/Shared/AppleStoreBox"
PRIOR_ACL_FILE="$RUNTIME_DIR/prior-screensharing-acl"
PF_ANCHOR_NAME="dev.applestorebox.loopback"
PF_ANCHOR_FILE="/etc/pf.anchors/$PF_ANCHOR_NAME"
PF_BACKUP="/etc/pf.conf.applestorebox.bak"
PF_DAEMON_PLIST="/Library/LaunchDaemons/dev.applestorebox.pf.plist"
AGENT_LABEL="dev.applestorebox.agent"
ACTIVE_LANG=""

CALLER_USER_HINT=""

is_valid_host_user() {
  local u="${1:-}"
  [[ -n "$u" && "$u" != "root" && "$u" != "loginwindow" && "$u" != _* && "$u" != applestorebox_* ]] \
    && id "$u" >/dev/null 2>&1
}

primary_host_user() {
  if is_valid_host_user "$CALLER_USER_HINT"; then
    printf '%s' "$CALLER_USER_HINT"
    return
  fi

  local dev_user
  dev_user="$(stat -f '%Su' /dev/console 2>/dev/null || true)"
  if is_valid_host_user "$dev_user"; then
    printf '%s' "$dev_user"
    return
  fi

  # When a virtual Screen Sharing session (`applestorebox_*`) was recently active,
  # macOS loginwindow reassigns /dev/console to that sandbox user. Fall back to the
  # active non-sandbox desktop Finder owner, then to the primary admin user.
  local finder_user
  finder_user="$(ps -axo user=,comm= 2>/dev/null | awk '$2 ~ /Finder\.app\/Contents\/MacOS\/Finder$/ && $1 !~ /^applestorebox_/ && $1 != "root" && $1 !~ /^_/ {print $1; exit}' || true)"
  if is_valid_host_user "$finder_user"; then
    printf '%s' "$finder_user"
    return
  fi

  local admin_members member uid
  admin_members="$(dscl . -read /Groups/admin GroupMembership 2>/dev/null | sed 's/^GroupMembership: *//' || true)"
  for member in $admin_members; do
    if is_valid_host_user "$member"; then
      uid="$(id -u "$member" 2>/dev/null || echo 0)"
      if [[ "$uid" -ge 500 ]]; then
        printf '%s' "$member"
        return
      fi
    fi
  done
}

primary_host_uid() {
  local u
  u="$(primary_host_user)"
  if [[ -n "$u" ]]; then
    id -u "$u" 2>/dev/null || true
  fi
}

user_home_dir() {
  local user="$1"
  local home
  home="$(dscl . -read "/Users/$user" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)"
  if [[ -n "$home" ]]; then
    printf '%s' "$home"
  else
    printf '/Users/%s' "$user"
  fi
}

resolve_lang() {
  local explicit="${1:-}"
  if [[ "$explicit" == zh* || "$explicit" == ZH* ]]; then
    printf 'zh'
    return
  fi
  if [[ "$explicit" == en* || "$explicit" == EN* ]]; then
    printf 'en'
    return
  fi
  # Read the primary host user's real GlobalPreferences directly as root (no sudo needed)
  local host_user home plist detected
  host_user="$(primary_host_user)"
  detected=""
  if [[ -n "$host_user" && "$host_user" != "root" ]]; then
    home="$(user_home_dir "$host_user")"
    plist="$home/Library/Preferences/.GlobalPreferences.plist"
    if [[ -f "$plist" ]]; then
      detected="$(/usr/bin/plutil -extract AppleLanguages.0 raw "$plist" 2>/dev/null || true)"
    fi
  fi
  if [[ "$detected" == zh* || "$detected" == ZH* ]]; then
    printf 'zh'
  else
    printf 'en'
  fi
}

t_msg() {
  local zh="$1"
  local en="$2"
  if [[ "$ACTIVE_LANG" == "zh" ]]; then
    printf '%s' "$zh"
  else
    printf '%s' "$en"
  fi
}

validate_sandbox_username() {
  local user="$1"
  if [[ ! "$user" =~ ^applestorebox_[a-z0-9_]{1,20}$ ]]; then
    t_msg "拒绝操作非 applestorebox 沙盒用户名：$user" "Refusing non-applestorebox username: $user" >&2
    printf '\n' >&2
    exit 64
  fi
}

wipe_file() {
  local path="$1"
  if [[ -n "$path" && -f "$path" && ! -L "$path" ]]; then
    dd if=/dev/zero of="$path" bs=64 count=1 conv=notrunc >/dev/null 2>&1 || true
    rm -f "$path" || true
  fi
}

install_agent_for_user() {
  local user="$1"
  local home prod_ver build_ver user_prefs agent_plist
  home="$(user_home_dir "$user")"
  prod_ver="$(sw_vers -productVersion)"
  build_ver="$(sw_vers -buildVersion)"
  user_prefs="$home/Library/Preferences/com.apple.SetupAssistant.plist"

  mkdir -p "$home/Library/Preferences" "$home/Library/LaunchAgents"

  defaults write "$user_prefs" DidSeeCloudSetup -bool true
  defaults write "$user_prefs" DidSeeSiriSetup -bool true
  defaults write "$user_prefs" DidSeePrivacy -bool true
  defaults write "$user_prefs" DidSeeTouchIDSetup -bool true
  defaults write "$user_prefs" DidSeeAppearanceSetup -bool true
  defaults write "$user_prefs" DidSeeApplePaySetup -bool true
  defaults write "$user_prefs" DidSeeScreenTime -bool true
  defaults write "$user_prefs" DidSeeActivationLock -bool true
  defaults write "$user_prefs" DidSeeTrueTonePrivacy -bool true
  defaults write "$user_prefs" DidSeeAccessibility -bool true
  defaults write "$user_prefs" DidSeeTermsOfAddress -bool true
  defaults write "$user_prefs" DidSeeIntelligence -bool true
  defaults write "$user_prefs" SkipFirstLoginOptimization -bool true
  defaults write "$user_prefs" LastSeenCloudProductVersion -string "$prod_ver"
  defaults write "$user_prefs" LastSeenBuddyBuildVersion -string "$build_ver"

  agent_plist="$home/Library/LaunchAgents/${AGENT_LABEL}.plist"
  cat > "$agent_plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${AGENT_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${RUNTIME_DIR}/session-agent.sh</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
</dict>
</plist>
PLIST

  chown "$user:staff" "$home/Library" "$home/Library/Preferences" "$home/Library/LaunchAgents" "$user_prefs" "$agent_plist" 2>/dev/null || true
  chmod 644 "$agent_plist"
}

save_prior_screensharing_acl_once() {
  if [[ -f "$PRIOR_ACL_FILE" ]]; then
    return 0
  fi
  local members
  members="$(dscl . -read /Groups/com.apple.access_screensharing GroupMembership 2>/dev/null | sed 's/^GroupMembership: *//' || true)"
  printf '%s\n' "$members" > "$PRIOR_ACL_FILE"
  chown root:wheel "$PRIOR_ACL_FILE"
  chmod 600 "$PRIOR_ACL_FILE"
}

ensure_screensharing_acl_group() {
  if ! dscl . -read /Groups/com.apple.access_screensharing >/dev/null 2>&1; then
    /usr/sbin/dseditgroup -o create -n . -r "Screensharing Service ACL" com.apple.access_screensharing
  fi
}

ensure_pf_loopback_lock() {
  if [[ ! -f "$PF_BACKUP" ]]; then
    cp -p /etc/pf.conf "$PF_BACKUP"
  fi

  cat > "$PF_ANCHOR_FILE" <<'PF'
# AppleStoreBox: block all non-loopback inbound access to Screen Sharing (standard 5900 + High Performance 5901-5902, IPv4 & IPv6)
block drop in quick on ! lo0 proto { tcp udp } to any port 5900:5902
PF
  chown root:wheel "$PF_ANCHOR_FILE"
  chmod 644 "$PF_ANCHOR_FILE"
  /sbin/pfctl -vnf "$PF_ANCHOR_FILE" >/dev/null

  local need_main_reload=0
  if ! grep -q "anchor \"$PF_ANCHOR_NAME\"" /etc/pf.conf; then
    cat >> /etc/pf.conf <<EOF

# >>> AppleStoreBox loopback-only 5900 >>>
anchor "$PF_ANCHOR_NAME"
load anchor "$PF_ANCHOR_NAME" from "$PF_ANCHOR_FILE"
# <<< AppleStoreBox loopback-only 5900 <<<
EOF
    need_main_reload=1
  fi

  cat > "$PF_DAEMON_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.applestorebox.pf</string>
  <key>ProgramArguments</key>
  <array>
    <string>/sbin/pfctl</string>
    <string>-E</string>
    <string>-f</string>
    <string>/etc/pf.conf</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
PLIST
  chown root:wheel "$PF_DAEMON_PLIST"
  chmod 644 "$PF_DAEMON_PLIST"

  if [[ "$need_main_reload" -eq 1 ]]; then
    /sbin/pfctl -f /etc/pf.conf >/dev/null 2>&1 || true
  else
    /sbin/pfctl -a "$PF_ANCHOR_NAME" -f "$PF_ANCHOR_FILE" >/dev/null 2>&1 || true
  fi
  /bin/launchctl bootout system/dev.applestorebox.pf 2>/dev/null || true
  /bin/launchctl bootstrap system "$PF_DAEMON_PLIST" 2>/dev/null || /sbin/pfctl -E >/dev/null 2>&1 || true
}

prompt_password_interactive() {
  local host_uid="$1"
  local username="$2"
  local fullname="$3"
  local lang="$4"

  # Note: invoke osascript directly inside `launchctl asuser "$host_uid"` (never wrap in `sudo`,
  # which resets macOS Mach bootstrap context and breaks WindowServer access).
  /bin/launchctl asuser "$host_uid" /usr/bin/osascript - "$username" "$fullname" "$lang" <<'OSA'
on run argv
    set u to item 1 of argv
    set f to item 2 of argv
    set lang to item 3 of argv
    if lang starts with "zh" then
        set promptMsg to "请为新增的隐藏副号「" & f & "」（" & u & "）设置一个本机窗口密码：" & return & return & "• 仅用于首次打开本机虚拟窗口时勾选“记住密码”，之后永久免输" & return & "• 与 Apple ID 密码无关，不会写入日志或文件"
        set dlgTitle to "AppleStoreBox 新增副号"
        return text returned of (display dialog promptMsg with title dlgTitle default answer "" with hidden answer buttons {"取消", "确定"} default button "确定" cancel button "取消")
    else
        set promptMsg to "Set a local macOS window password for hidden sandbox account \"" & f & "\" (" & u & "):" & return & return & "• Used only once when connecting to the local virtual window (tick Remember in Keychain)" & return & "• Separate from your Apple ID password; never logged or stored on disk"
        set dlgTitle to "AppleStoreBox — Add Sandbox Account"
        return text returned of (display dialog promptMsg with title dlgTitle default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel")
    end if
end run
OSA
}

cmd="${1:-}"
shift || true

case "$cmd" in
  install-infra)
    infra_src="${1:?missing bundled infra directory}"
    ACTIVE_LANG="$(resolve_lang "${2:-}")"
    mkdir -p "$RUNTIME_DIR" "$SHARED_DIR/host-prefs"

    # Install root-owned executables exclusively into root:wheel 0755 directory
    cp "$infra_src/session-agent.sh" "$RUNTIME_DIR/session-agent.sh"
    cp "$infra_src/apply-host-prefs.py" "$RUNTIME_DIR/apply-host-prefs.py"
    cp "$infra_src/applestorebox-admin.sh" "$RUNTIME_DIR/applestorebox-admin.sh"
    cp "$infra_src/admin-run.applescript" "$RUNTIME_DIR/admin-run.applescript"
    cp "$infra_src/set-user-password" "$RUNTIME_DIR/set-user-password"
    if [[ -f "$infra_src/store-vnc-keychain" ]]; then
      cp "$infra_src/store-vnc-keychain" "$RUNTIME_DIR/store-vnc-keychain"
    fi

    chown root:wheel "$RUNTIME_DIR" \
      "$RUNTIME_DIR/session-agent.sh" \
      "$RUNTIME_DIR/apply-host-prefs.py" \
      "$RUNTIME_DIR/applestorebox-admin.sh" \
      "$RUNTIME_DIR/admin-run.applescript" \
      "$RUNTIME_DIR/set-user-password"
    chmod 755 "$RUNTIME_DIR" \
      "$RUNTIME_DIR/session-agent.sh" \
      "$RUNTIME_DIR/apply-host-prefs.py" \
      "$RUNTIME_DIR/applestorebox-admin.sh" \
      "$RUNTIME_DIR/set-user-password"
    chmod 644 "$RUNTIME_DIR/admin-run.applescript"

    if [[ -f "$RUNTIME_DIR/store-vnc-keychain" ]]; then
      chown root:wheel "$RUNTIME_DIR/store-vnc-keychain"
      chmod 755 "$RUNTIME_DIR/store-vnc-keychain"
    fi

    # Shared data-only IPC directory (sticky bit prevents cross-user deletion/replacement)
    chown root:staff "$SHARED_DIR" "$SHARED_DIR/host-prefs"
    chmod 1775 "$SHARED_DIR"
    chmod 775 "$SHARED_DIR/host-prefs"

    # Clean up any legacy scripts accidentally left in data-only shared dir
    rm -f "$SHARED_DIR/session-agent.sh" "$SHARED_DIR/apply-host-prefs.py" "$SHARED_DIR/applestorebox-admin.sh" "$SHARED_DIR/set-user-password" "$SHARED_DIR/store-vnc-keychain"

    ensure_screensharing_acl_group
    save_prior_screensharing_acl_once
    ensure_pf_loopback_lock

    /bin/launchctl enable system/com.apple.screensharing
    /bin/launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.screensharing.plist 2>/dev/null \
      || /bin/launchctl kickstart -k system/com.apple.screensharing

    for u in $(dscl . -list /Users | grep '^applestorebox_' || true); do
      install_agent_for_user "$u"
      /usr/sbin/dseditgroup -o edit -a "$u" -t user com.apple.access_screensharing >/dev/null 2>&1 || true
    done

    t_msg "AppleStoreBox 安全隔离环境部署完成。" "AppleStoreBox infrastructure installed cleanly."
    printf '\n'
    ;;

  add-user)
    username="${1:?missing username}"
    fullname="${2:-$username}"
    shift 2 || true

    password_file=""
    lang_arg=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --password-file)
          password_file="${2:?missing --password-file value}"
          shift 2
          ;;
        --caller-user)
          CALLER_USER_HINT="${2:?missing --caller-user value}"
          shift 2
          ;;
        zh|en|zh-*|en-*)
          lang_arg="$1"
          shift
          ;;
        *)
          # Ignore legacy positional port arg if passed by an older caller
          shift
          ;;
      esac
    done

    ACTIVE_LANG="$(resolve_lang "$lang_arg")"
    validate_sandbox_username "$username"

    host_user="$(primary_host_user)"
    host_uid="$(primary_host_uid)"
    if [[ -z "$host_uid" || "$host_uid" == "0" || -z "$host_user" || "$host_user" == "root" || "$host_user" == applestorebox_* ]]; then
      wipe_file "$password_file"
      t_msg "未检测到活跃的主力桌面用户，无法完成本机凭据配置。" "No active primary desktop user detected to configure local credentials." >&2
      printf '\n' >&2
      exit 1
    fi

    pw=""
    used_keychain_flow=0

    if [[ -n "$password_file" ]]; then
      # Strictly validate ownership and 0600 permissions before reading the ephemeral secret file
      if [[ ! -f "$password_file" || -L "$password_file" ]]; then
        t_msg "一次性密码通道文件无效。" "Invalid ephemeral password file." >&2
        printf '\n' >&2
        exit 1
      fi
      owner_mode="$(stat -f '%u:%Lp' "$password_file" 2>/dev/null || true)"
      if [[ "$owner_mode" != "${host_uid}:600" && "$owner_mode" != "0:600" ]]; then
        wipe_file "$password_file"
        t_msg "一次性密码通道权限校验未通过（期望 ${host_uid}:600）。" "Ephemeral password file permission check failed." >&2
        printf '\n' >&2
        exit 1
      fi
      pw="$(cat "$password_file" 2>/dev/null || true)"
      wipe_file "$password_file"
      if [[ -z "$pw" ]]; then
        t_msg "一次性密码内容为空。" "Ephemeral password file was empty." >&2
        printf '\n' >&2
        exit 1
      fi
      used_keychain_flow=1
    else
      # Manual fallback when invoked without --password-file: properly localized dialog, real errors surfaced
      err_tmp="$(mktemp /tmp/applestorebox-osa-err.XXXXXX)"
      if ! pw="$(prompt_password_interactive "$host_uid" "$username" "$fullname" "$ACTIVE_LANG" 2>"$err_tmp")"; then
        osa_err="$(cat "$err_tmp" 2>/dev/null || true)"
        rm -f "$err_tmp"
        if [[ "$osa_err" == *"(-128)"* || "$osa_err" == *"User canceled"* || "$osa_err" == *"用户已取消"* || "$osa_err" == *"使用者已取消"* ]]; then
          echo "APPLESTOREBOX_CANCELLED" >&2
          exit 125
        fi
        if [[ -n "$osa_err" ]]; then
          printf '%s\n' "$osa_err" >&2
        else
          t_msg "无法弹出密码设置窗口。" "Could not display password setup dialog." >&2
          printf '\n' >&2
        fi
        exit 1
      fi
      rm -f "$err_tmp"
      if [[ -z "$pw" ]]; then
        echo "APPLESTOREBOX_CANCELLED" >&2
        exit 125
      fi
    fi

    if ! id "$username" >/dev/null 2>&1; then
      next_uid="$(dscl . -list /Users UniqueID | awk '$2 >= 501 && $2 < 60000 {if ($2 > max) max=$2} END {print (max ? max+1 : 502)}')"
      dscl . -create "/Users/$username"
      dscl . -create "/Users/$username" UserShell /bin/zsh
      dscl . -create "/Users/$username" RealName "$fullname"
      dscl . -create "/Users/$username" UniqueID "$next_uid"
      dscl . -create "/Users/$username" PrimaryGroupID 20
      dscl . -create "/Users/$username" NFSHomeDirectory "/Users/$username"
      dscl . -create "/Users/$username" IsHidden 1
      /usr/sbin/createhomedir -c -u "$username" >/dev/null
    else
      dscl . -create "/Users/$username" IsHidden 1
    fi

    if ! printf '%s' "$pw" | env APPLESTOREBOX_LANG="$ACTIVE_LANG" "$RUNTIME_DIR/set-user-password" "$username"; then
      unset pw
      exit 1
    fi
    unset pw

    install_agent_for_user "$username"

    ensure_screensharing_acl_group
    save_prior_screensharing_acl_once
    /usr/sbin/dseditgroup -o edit -a "$username" -t user com.apple.access_screensharing
    # Exclude ONLY the primary non-sandbox host user from Screen Sharing ACL (never another applestorebox_* user)
    if [[ -n "$host_user" && "$host_user" != "$username" && "$host_user" != "root" && "$host_user" != applestorebox_* ]]; then
      /usr/sbin/dseditgroup -o edit -d "$host_user" -t user com.apple.access_screensharing >/dev/null 2>&1 || true
    fi

    if [[ "$used_keychain_flow" -eq 1 ]]; then
      echo "CREATED_WITH_KEYCHAIN:${username}"
    else
      echo "CREATED_MANUAL_PASSWORD:${username}"
    fi
    ;;

  remove-user)
    username="${1:?missing username}"
    shift || true
    lang_arg=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        zh|en|zh-*|en-*) lang_arg="$1" ;;
      esac
      shift
    done
    ACTIVE_LANG="$(resolve_lang "$lang_arg")"
    validate_sandbox_username "$username"
    home="$(user_home_dir "$username")"

    /usr/sbin/dseditgroup -o edit -d "$username" -t user com.apple.access_screensharing 2>/dev/null || true
    if id "$username" >/dev/null 2>&1; then
      target_uid="$(id -u "$username")"
      /bin/launchctl bootout "gui/$target_uid" 2>/dev/null || true
      sleep 1
      /usr/sbin/sysadminctl -deleteUser "$username" 2>/dev/null || {
        dscl . -delete "/Users/$username" 2>/dev/null || true
        rm -rf "$home"
      }
    fi
    rm -rf "$home" "$SHARED_DIR/intent_${username}" "$SHARED_DIR/logout_${username}"
    t_msg "已移除沙盒用户：$username" "Removed sandbox user: $username"
    printf '\n'
    ;;

  uninstall-all)
    ACTIVE_LANG="$(resolve_lang "${1:-}")"
    host_user="$(primary_host_user)"

    /bin/launchctl bootout system/com.apple.screensharing 2>/dev/null || true
    /bin/launchctl disable system/com.apple.screensharing 2>/dev/null || true
    /bin/launchctl bootout system/dev.applestorebox.pf 2>/dev/null || true
    rm -f "$PF_DAEMON_PLIST"

    for u in $(dscl . -list /Users | grep '^applestorebox_' || true); do
      home="$(user_home_dir "$u")"
      /usr/sbin/dseditgroup -o edit -d "$u" -t user com.apple.access_screensharing 2>/dev/null || true
      uid="$(id -u "$u" 2>/dev/null || true)"
      if [[ -n "$uid" ]]; then
        /bin/launchctl bootout "gui/$uid" 2>/dev/null || true
      fi
      /usr/sbin/sysadminctl -deleteUser "$u" 2>/dev/null || {
        dscl . -delete "/Users/$u" 2>/dev/null || true
        rm -rf "$home"
      }
      rm -rf "$home"
    done

    if [[ -f "$PRIOR_ACL_FILE" ]]; then
      prior_members="$(cat "$PRIOR_ACL_FILE" 2>/dev/null || true)"
      for member in $prior_members; do
        /usr/sbin/dseditgroup -o edit -a "$member" -t user com.apple.access_screensharing 2>/dev/null || true
      done
    else
      if [[ -n "$host_user" && "$host_user" != "root" ]]; then
        /usr/sbin/dseditgroup -o edit -a "$host_user" -t user com.apple.access_screensharing 2>/dev/null || true
      fi
    fi

    if [[ -f "$PF_BACKUP" ]]; then
      cp -p "$PF_BACKUP" /etc/pf.conf
      rm -f "$PF_BACKUP"
    fi
    rm -f "$PF_ANCHOR_FILE"
    /sbin/pfctl -f /etc/pf.conf >/dev/null 2>&1 || true

    rm -rf "$SHARED_DIR" "$RUNTIME_DIR"
    t_msg "AppleStoreBox 系统隔离环境已彻底卸载。" "AppleStoreBox system infrastructure completely uninstalled."
    printf '\n'
    ;;

  *)
    echo "Usage: applestorebox-admin.sh {install-infra <infra_dir> [lang]|add-user <username> <displayName> [--password-file <path>] [lang]|remove-user <username> [lang]|uninstall-all [lang]}" >&2
    exit 64
    ;;
esac
