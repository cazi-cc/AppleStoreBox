#!/usr/bin/env python3
"""Applies exported non-secret host macOS UX/HID preferences inside a sandbox user session.

Defense-in-depth: even though the host exporter only writes whitelisted keys,
this guest applier independently enforces a strict whitelist of non-secret UX/HID
keys and domains before invoking `defaults import`.
"""

import os
import plistlib
import subprocess
import sys

SNAPSHOT = "/Users/Shared/AppleStoreBox/host-prefs/snapshot.plist"
STAMP_FILE = "/Users/Shared/AppleStoreBox/host-prefs/stamp"
APPLIED_STAMP = os.path.expanduser("~/.applestorebox_applied_prefs_stamp")
ACTIVATE_SETTINGS = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

ALLOWED_GLOBAL_KEYS = {
    "com.apple.mouse.linear",
    "com.apple.mouse.scaling",
    "com.apple.mouse.doubleClickThreshold",
    "com.apple.scrollwheel.scaling",
    "com.apple.swipescrolldirection",
    "com.apple.trackpad.scaling",
    "com.apple.trackpad.forceClick",
    "com.apple.springing.enabled",
    "com.apple.springing.delay",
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
    "NSNavPanelExpandedStateForSaveMode",
}

ALLOWED_BYHOST_PREFIXES = (
    "com.apple.keyboard.modifiermapping",
    "com.apple.trackpad.",
    "com.apple.mouse.",
)

ALLOWED_FULL_DOMAINS = {
    "com.apple.AppleMultitouchMouse",
    "com.apple.driver.AppleBluetoothMultitouch.mouse",
    "com.apple.AppleMultitouchTrackpad",
    "com.apple.driver.AppleBluetoothMultitouch.trackpad",
    "com.apple.symbolichotkeys",
}

ALLOWED_FILTERED_DOMAINS = {
    "com.apple.HIToolbox": {
        "AppleEnabledInputSources",
        "AppleSelectedInputSources",
        "AppleCurrentKeyboardLayoutInputSourceID",
        "AppleInputSourceHistory",
    },
    "com.apple.universalaccess": {
        "mouseDriverCursorSize",
        "reduceMotion",
        "reduceTransparency",
        "increaseContrast",
    },
    "com.apple.dock": {
        "autohide",
        "orientation",
        "tilesize",
        "magnification",
        "largesize",
        "show-recents",
    },
}


def filter_snapshot(snap):
    """Return strictly sanitized (global_dict, byhost_dict, domains_dict) from a raw snapshot."""
    raw_global = snap.get("global") or {}
    safe_global = {
        k: v for k, v in raw_global.items()
        if isinstance(k, str) and k in ALLOWED_GLOBAL_KEYS
    } if isinstance(raw_global, dict) else {}

    raw_byhost = snap.get("byHostGlobal") or {}
    safe_byhost = {
        k: v for k, v in raw_byhost.items()
        if isinstance(k, str) and k.lower().startswith(ALLOWED_BYHOST_PREFIXES)
    } if isinstance(raw_byhost, dict) else {}

    raw_domains = snap.get("domains") or {}
    safe_domains = {}
    if isinstance(raw_domains, dict):
        for dom, values in raw_domains.items():
            if not isinstance(dom, str) or not isinstance(values, dict):
                continue
            if dom in ALLOWED_FULL_DOMAINS:
                safe_domains[dom] = dict(values)
            elif dom in ALLOWED_FILTERED_DOMAINS:
                allowed = ALLOWED_FILTERED_DOMAINS[dom]
                filtered = {k: v for k, v in values.items() if k in allowed}
                if filtered:
                    safe_domains[dom] = filtered

    return safe_global, safe_byhost, safe_domains


def defaults_export(domain, current_host=False):
    cmd = ["/usr/bin/defaults"]
    if current_host:
        cmd.append("-currentHost")
    cmd += ["export", domain, "-"]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if proc.returncode != 0 or not proc.stdout:
        return {}
    try:
        return plistlib.loads(proc.stdout)
    except Exception:
        return {}


def defaults_import(domain, data, current_host=False):
    cmd = ["/usr/bin/defaults"]
    if current_host:
        cmd.append("-currentHost")
    cmd += ["import", domain, "-"]
    payload = plistlib.dumps(data, fmt=plistlib.FMT_XML)
    subprocess.run(cmd, input=payload, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def main():
    force = "--force" in sys.argv
    if not os.path.isfile(SNAPSHOT):
        return 0

    current_stamp = ""
    if os.path.isfile(STAMP_FILE):
        with open(STAMP_FILE, "r", encoding="utf-8") as f:
            current_stamp = f.read().strip()

    if not force and current_stamp and os.path.isfile(APPLIED_STAMP):
        with open(APPLIED_STAMP, "r", encoding="utf-8") as f:
            if f.read().strip() == current_stamp:
                return 0

    with open(SNAPSHOT, "rb") as f:
        snap = plistlib.load(f)

    safe_global, safe_byhost, safe_domains = filter_snapshot(snap)

    if safe_global:
        cur = defaults_export("NSGlobalDomain", current_host=False)
        cur.update(safe_global)
        defaults_import("NSGlobalDomain", cur, current_host=False)

    if safe_byhost:
        cur_bh = defaults_export("NSGlobalDomain", current_host=True)
        cur_bh.update(safe_byhost)
        defaults_import("NSGlobalDomain", cur_bh, current_host=True)

    dock_changed = False
    for domain, updates in safe_domains.items():
        if not updates:
            continue
        cur_dom = defaults_export(domain, current_host=False)
        before = dict(cur_dom)
        cur_dom.update(updates)
        if domain == "com.apple.dock" and cur_dom != before:
            dock_changed = True
        defaults_import(domain, cur_dom, current_host=False)

    if os.path.isfile(ACTIVATE_SETTINGS):
        subprocess.run([ACTIVATE_SETTINGS, "-u"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

    if dock_changed:
        subprocess.run(["/usr/bin/killall", "Dock"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

    if current_stamp:
        with open(APPLIED_STAMP, "w", encoding="utf-8") as f:
            f.write(current_stamp + "\n")

    return 0


if __name__ == "__main__":
    sys.exit(main())
