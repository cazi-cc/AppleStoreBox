#!/bin/bash

set -u

USER_NAME="$(id -un)"
USER_UID="$(id -u)"
RUNTIME_DIR="/Library/Application Support/AppleStoreBox"
SHARED_DIR="/Users/Shared/AppleStoreBox"
INTENT_FILE="$SHARED_DIR/intent_${USER_NAME}"
LOGOUT_FILE="$SHARED_DIR/logout_${USER_NAME}"
PREFS_STAMP_FILE="$SHARED_DIR/host-prefs/stamp"
APPLY_PREFS="$RUNTIME_DIR/apply-host-prefs.py"

apply_prefs() {
  if [[ -x "$APPLY_PREFS" ]]; then
    /usr/bin/python3 "$APPLY_PREFS" >/dev/null 2>&1 || true
  fi
}

dispatch_intent() {
  local raw mode
  raw=""
  if [[ -f "$INTENT_FILE" ]]; then
    raw="$(cat "$INTENT_FILE" 2>/dev/null || true)"
  fi
  mode="$(printf '%s' "$raw" | awk '{print $1}')"
  if [[ "$mode" == "subscriptions" ]]; then
    /usr/bin/open "macappstores://apps.apple.com/account/subscriptions" >/dev/null 2>&1 \
      || /usr/bin/open "itms-apps://apps.apple.com/account/subscriptions" >/dev/null 2>&1 \
      || /usr/bin/open -a "App Store" >/dev/null 2>&1 || true
  else
    /usr/bin/open -a "App Store" >/dev/null 2>&1 || true
  fi
}

# 1. Apply host mouse/keyboard/scroll/input/appearance immediately on session login
apply_prefs

# 2. Allow Aqua session to finish initializing, then launch requested App Store view
sleep 1.2
last_intent=""
if [[ -f "$INTENT_FILE" ]]; then
  last_intent="$(cat "$INTENT_FILE" 2>/dev/null || true)"
fi
dispatch_intent

# Re-apply once after WindowServer settles so HID acceleration & modifier maps stick cleanly
sleep 1.0
if [[ -x "$APPLY_PREFS" ]]; then
  /usr/bin/python3 "$APPLY_PREFS" --force >/dev/null 2>&1 || true
fi

last_prefs_stamp=""
if [[ -f "$PREFS_STAMP_FILE" ]]; then
  last_prefs_stamp="$(cat "$PREFS_STAMP_FILE" 2>/dev/null || true)"
fi

# 3. Lightweight watch loop for live intent updates, live preference sync, and clean logout
while true; do
  if [[ -f "$LOGOUT_FILE" ]]; then
    rm -f "$LOGOUT_FILE"
    /usr/bin/osascript -e 'tell application "App Store" to quit' >/dev/null 2>&1 || true
    sleep 0.5
    /usr/bin/osascript -e 'tell application "loginwindow" to «event aevtrlgo»' >/dev/null 2>&1 || true
    sleep 1.0
    /bin/launchctl bootout "gui/${USER_UID}" >/dev/null 2>&1 || true
    exit 0
  fi

  if [[ -f "$PREFS_STAMP_FILE" ]]; then
    cur_stamp="$(cat "$PREFS_STAMP_FILE" 2>/dev/null || true)"
    if [[ -n "$cur_stamp" && "$cur_stamp" != "$last_prefs_stamp" ]]; then
      last_prefs_stamp="$cur_stamp"
      apply_prefs
    fi
  fi

  if [[ -f "$INTENT_FILE" ]]; then
    cur_intent="$(cat "$INTENT_FILE" 2>/dev/null || true)"
    if [[ -n "$cur_intent" && "$cur_intent" != "$last_intent" ]]; then
      last_intent="$cur_intent"
      dispatch_intent
    fi
  fi

  sleep 1
done
