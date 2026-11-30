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

console_user() {
  stat -f '%Su' /dev/console 2>/dev/null || true
}

console_uid() {
  stat -f '%u' /dev/console 2>/dev/null || true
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
  local host_user detected
  host_user="$(console_user)"
  detected=""
  if [[ -n "$host_user" && "$host_user" != "root" ]]; then
    detected="$(/usr/bin/sudo -H -u "$host_user" /usr/bin/defaults read -g AppleLanguages 2>/dev/null | sed -n '2{s/[" ,]//g;p;}' || true)"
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
  local host_user="$2"
  local username="$3"
  local fullname="$4"
  local lang="$5"

  /bin/launchctl asuser "$host_uid" /usr/bin/sudo -H -u "$host_user" /usr/bin/osascript - "$username" "$fullname" "$lang" <<'OSA'
on run argv
    set u to item 1 of argv
    set f to item 2 of argv
    set lang to item 3 of argv
    if lang starts with "zh" then
        set promptMsg to "未能自动写入本机钥匙串，请为隐藏副号「" & f & "」（" & u & "）设置一个本机窗口密码：" & return & return & "• 仅用于首次打开本机虚拟窗口时勾选“记住密码”，之后永久免输" & return & "• 与 Apple ID 密码无关，不会写入日志或文件"
        set dlgTitle to "AppleStoreBox 新增副号"
        return text returned of (display dialog promptMsg with title dlgTitle default answer "" with hidden answer buttons {"取消", "确定"} default button "确定" cancel button "取消")
    else
        set promptMsg to "Could not save to your Keychain automatically. Set a local macOS window password for hidden sandbox account \"" & f & "\" (" & u & "):" & return & return & "• Used only once when connecting to the local virtual window (tick Remember in Keychain)" & return & "• Separate from your Apple ID password; never logged or stored on disk"
        set dlgTitle to "AppleStoreBox — Add Sandbox Account"
        return text returned of (display dialog promptMsg with title dlgTitle default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel")
    end if
end run
OSA
}

delete_keychain_entry_best_effort() {
  local host_uid="$1"
  local host_user="$2"
  local username="$3"
  local port="$4"
  if [[ -n "$host_uid" && "$host_uid" != "0" && -n "$host_user" && "$host_user" != "root" && -n "$port" && -x "$RUNTIME_DIR/store-vnc-keychain" ]]; then
    /bin/launchctl asuser "$host_uid" /usr/bin/sudo -H -u "$host_user" \
      "$RUNTIME_DIR/store-vnc-keychain" delete "127.0.0.1:${port}" "$username" >/dev/null 2>&1 || true
  fi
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
    done

    t_msg "AppleStoreBox 安全隔离环境部署完成。" "AppleStoreBox infrastructure installed cleanly."
    printf '\n'
    ;;

  add-user)
    username="${1:?missing username}"
    fullname="${2:-$username}"
    # Backward-compatible optional arguments: [relayPort] [lang]
    relay_port=""
    lang_arg=""
    if [[ "${3:-}" =~ ^[0-9]+$ ]]; then
      relay_port="${3}"
      lang_arg="${4:-}"
    else
      lang_arg="${3:-}"
    fi
    ACTIVE_LANG="$(resolve_lang "$lang_arg")"
    validate_sandbox_username "$username"

    host_uid="$(console_uid)"
    host_user="$(console_user)"
    if [[ -z "$host_uid" || "$host_uid" == "0" || -z "$host_user" || "$host_user" == "root" ]]; then
      t_msg "未检测到活跃的桌面登录用户，无法完成本机凭据配置。" "No active GUI console user detected to configure local credentials." >&2
      printf '\n' >&2
      exit 1
    fi

    pw=""
    keychain_saved=0

    # Preferred zero-friction path: generate a strong 28-char random local password in memory
    # and store it directly in the console user's login Keychain trusted for Screen Sharing.app.
    if [[ -n "$relay_port" && -x "$RUNTIME_DIR/store-vnc-keychain" ]]; then
      pw="$(/usr/bin/openssl rand -base64 36 | /usr/bin/tr -dc 'A-Za-z0-9' | /usr/bin/head -c 28 || true)"
      if [[ "${#pw}" -ge 16 ]]; then
        if printf '%s' "$pw" | /bin/launchctl asuser "$host_uid" /usr/bin/sudo -H -u "$host_user" \
            env APPLESTOREBOX_LANG="$ACTIVE_LANG" \
            "$RUNTIME_DIR/store-vnc-keychain" set "127.0.0.1:${relay_port}" "$username" "AppleStoreBox (${fullname})" >/dev/null 2>&1; then
          keychain_saved=1
        else
          pw=""
        fi
      else
        pw=""
      fi
    fi

    # Graceful fallback (e.g., locked Keychain or caller omitted port): properly localized dialog.
    if [[ "$keychain_saved" -ne 1 ]]; then
      if ! pw="$(prompt_password_interactive "$host_uid" "$host_user" "$username" "$fullname" "$ACTIVE_LANG" 2>/dev/null)"; then
        echo "APPLESTOREBOX_CANCELLED" >&2
        exit 125
      fi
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
      if [[ "$keychain_saved" -eq 1 ]]; then
        delete_keychain_entry_best_effort "$host_uid" "$host_user" "$username" "$relay_port"
      fi
      exit 1
    fi
    unset pw

    install_agent_for_user "$username"

    ensure_screensharing_acl_group
    save_prior_screensharing_acl_once
    /usr/sbin/dseditgroup -o edit -a "$username" -t user com.apple.access_screensharing
    # Exclude the primary console user from Screen Sharing ACL so only isolated sandbox users may log in
    if [[ -n "$host_user" && "$host_user" != "$username" && "$host_user" != "root" ]]; then
      /usr/sbin/dseditgroup -o edit -d "$host_user" -t user com.apple.access_screensharing >/dev/null 2>&1 || true
    fi

    if [[ "$keychain_saved" -eq 1 ]]; then
      echo "CREATED_WITH_KEYCHAIN:${username}"
    else
      echo "CREATED_MANUAL_PASSWORD:${username}"
    fi
    ;;

  remove-user)
    username="${1:?missing username}"
    relay_port=""
    lang_arg=""
    if [[ "${2:-}" =~ ^[0-9]+$ ]]; then
      relay_port="${2}"
      lang_arg="${3:-}"
    else
      lang_arg="${2:-}"
    fi
    ACTIVE_LANG="$(resolve_lang "$lang_arg")"
    validate_sandbox_username "$username"
    home="$(user_home_dir "$username")"
    host_uid="$(console_uid)"
    host_user="$(console_user)"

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
    delete_keychain_entry_best_effort "$host_uid" "$host_user" "$username" "$relay_port"
    t_msg "已移除沙盒用户：$username" "Removed sandbox user: $username"
    printf '\n'
    ;;

  uninstall-all)
    ACTIVE_LANG="$(resolve_lang "${1:-}")"
    host_uid="$(console_uid)"
    host_user="$(console_user)"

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
      # Clean up associated loopback VNC Keychain items best-effort
      for p in $(seq 15901 15925); do
        delete_keychain_entry_best_effort "$host_uid" "$host_user" "$u" "$p"
      done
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
    echo "Usage: applestorebox-admin.sh {install-infra <infra_dir> [lang]|add-user <username> <displayName> [port] [lang]|remove-user <username> [port] [lang]|uninstall-all [lang]}" >&2
    exit 64
    ;;
esac
