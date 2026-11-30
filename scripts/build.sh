#!/bin/bash

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build"
INSTALL_APP_DIR="/Applications"
ARCHIVE_DIR=""
NO_INSTALL=0
ARCH="$(uname -m)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-install)
      NO_INSTALL=1
      shift
      ;;
    --install-dir)
      INSTALL_APP_DIR="${2:?missing --install-dir value}"
      shift 2
      ;;
    --archive-dir)
      ARCHIVE_DIR="${2:?missing --archive-dir value}"
      shift 2
      ;;
    --arch)
      ARCH="${2:?missing --arch value}"
      shift 2
      ;;
    *)
      if [[ "$INSTALL_APP_DIR" == "/Applications" && -z "$ARCHIVE_DIR" && "$1" != -* ]]; then
        INSTALL_APP_DIR="$1"
      elif [[ -z "$ARCHIVE_DIR" && "$1" != -* ]]; then
        ARCHIVE_DIR="$1"
      else
        echo "Unknown option: $1" >&2
        exit 64
      fi
      shift
      ;;
  esac
done

SDK_PATH="${APPLESTOREBOX_SDK_PATH:-}"
if [[ -z "$SDK_PATH" ]]; then
  default_sdk="$(xcrun --show-sdk-path)"
  # On CommandLineTools-only hosts with macOS 27 SDK, SwiftUI @State requires
  # Xcode's SwiftUIMacros plugin; fall back to bundled MacOSX26 SDK if present.
  if [[ "$default_sdk" == *"/CommandLineTools/"* ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ]]; then
    SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
  else
    SDK_PATH="$default_sdk"
  fi
fi

VERSION="1.2.2"
BUILD_NUM="5"
BUNDLE_ID="dev.applestorebox.app"
CLI_DIR="$HOME/.local/bin"

APP_BUNDLE="$BUILD_DIR/AppleStoreBox.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
HELPERS_DIR="$CONTENTS_DIR/Helpers"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
INFRA_DIR="$RESOURCES_DIR/Infra"

rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$HELPERS_DIR" "$INFRA_DIR" \
  "$RESOURCES_DIR/en.lproj" "$RESOURCES_DIR/zh-Hans.lproj" "$RESOURCES_DIR/zh-Hant.lproj"

echo "==> [1/6] Checking script syntax..."
chmod +x "$PROJECT_DIR/scripts/apply-host-prefs.py" "$PROJECT_DIR/scripts/session-agent.sh" "$PROJECT_DIR/scripts/applestorebox-admin.sh"
bash -n "$PROJECT_DIR/scripts/session-agent.sh"
bash -n "$PROJECT_DIR/scripts/applestorebox-admin.sh"
python3 -m py_compile "$PROJECT_DIR/scripts/apply-host-prefs.py"
/usr/bin/osacompile -o "$BUILD_DIR/admin-run.scpt" "$PROJECT_DIR/scripts/admin-run.applescript"

echo "==> [2/6] Compiling AppleStoreBox.app ($ARCH)..."
swiftc \
  -O \
  -target "${ARCH}-apple-macosx15.0" \
  -sdk "$SDK_PATH" \
  -module-name AppleStoreBox \
  -framework SwiftUI \
  -framework AppKit \
  -framework Network \
  -framework Security \
  -framework ApplicationServices \
  "$PROJECT_DIR/Sources/Shared/L10n.swift" \
  "$PROJECT_DIR/Sources/Shared/AppleStoreBoxModels.swift" \
  "$PROJECT_DIR/Sources/Shared/AppleStoreBoxConfigStore.swift" \
  "$PROJECT_DIR/Sources/Shared/HostPreferenceSync.swift" \
  "$PROJECT_DIR/Sources/Shared/LoopbackRelay.swift" \
  "$PROJECT_DIR/Sources/Shared/SandboxCredentialHelper.swift" \
  "$PROJECT_DIR/Sources/Shared/SelfLoginSheetConfirmer.swift" \
  "$PROJECT_DIR/Sources/App/AppleStoreBoxController.swift" \
  "$PROJECT_DIR/Sources/App/UIComponents.swift" \
  "$PROJECT_DIR/Sources/App/AccountCard.swift" \
  "$PROJECT_DIR/Sources/App/AccountSheets.swift" \
  "$PROJECT_DIR/Sources/App/MainWindowView.swift" \
  "$PROJECT_DIR/Sources/App/SettingsWindow.swift" \
  "$PROJECT_DIR/Sources/App/StatusMenuController.swift" \
  "$PROJECT_DIR/Sources/App/AppleStoreBoxApp.swift" \
  -o "$MACOS_DIR/AppleStoreBox"

echo "==> [3/6] Compiling applestorebox CLI, OpenDirectory & Keychain helpers..."
swiftc \
  -O \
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
  "$PROJECT_DIR/Sources/Shared/LoopbackRelay.swift" \
  "$PROJECT_DIR/Sources/Shared/SandboxCredentialHelper.swift" \
  "$PROJECT_DIR/Sources/Shared/SelfLoginSheetConfirmer.swift" \
  "$PROJECT_DIR/Sources/CLI/AppleStoreBoxCLI.swift" \
  -o "$HELPERS_DIR/applestorebox"

swiftc \
  -O \
  -target "${ARCH}-apple-macosx15.0" \
  -sdk "$SDK_PATH" \
  -framework OpenDirectory \
  "$PROJECT_DIR/Sources/Helper/set-user-password.swift" \
  -o "$INFRA_DIR/set-user-password"

# SecKeychainItemCreateFromContent is required to match Screen Sharing.app's native "vnc " protocol FourCC & ACL.
swiftc \
  -O \
  -suppress-warnings \
  -target "${ARCH}-apple-macosx15.0" \
  -sdk "$SDK_PATH" \
  -framework Security \
  "$PROJECT_DIR/Sources/Helper/store-vnc-keychain.swift" \
  -o "$INFRA_DIR/store-vnc-keychain"

echo "==> [4/6] Bundling self-contained Infra scripts, Localizations, AppIcon.icns & Info.plist..."
cp "$PROJECT_DIR/scripts/applestorebox-admin.sh" "$INFRA_DIR/applestorebox-admin.sh"
cp "$PROJECT_DIR/scripts/session-agent.sh" "$INFRA_DIR/session-agent.sh"
cp "$PROJECT_DIR/scripts/apply-host-prefs.py" "$INFRA_DIR/apply-host-prefs.py"
cp "$PROJECT_DIR/scripts/admin-run.applescript" "$INFRA_DIR/admin-run.applescript"
chmod 755 "$INFRA_DIR/applestorebox-admin.sh" "$INFRA_DIR/session-agent.sh" "$INFRA_DIR/apply-host-prefs.py" "$INFRA_DIR/set-user-password" "$INFRA_DIR/store-vnc-keychain"
chmod 644 "$INFRA_DIR/admin-run.applescript"

cat > "$RESOURCES_DIR/en.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "AppleStoreBox";
"CFBundleName" = "AppleStoreBox";
"NSHumanReadableCopyright" = "MIT License · AppleStoreBox Contributors";
"NSAppleEventsUsageDescription" = "AppleStoreBox uses macOS Authorization Services only when you initialize isolation or manage hidden sandbox accounts.";
STRINGS

cat > "$RESOURCES_DIR/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "AppleStoreBox";
"CFBundleName" = "AppleStoreBox";
"NSHumanReadableCopyright" = "MIT 开源协议 · AppleStoreBox Contributors";
"NSAppleEventsUsageDescription" = "AppleStoreBox 仅在你初始化隔离环境或增删隐藏副号时调用 macOS 系统管理员授权服务。";
STRINGS

cat > "$RESOURCES_DIR/zh-Hant.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "AppleStoreBox";
"CFBundleName" = "AppleStoreBox";
"NSHumanReadableCopyright" = "MIT 開源協議 · AppleStoreBox Contributors";
"NSAppleEventsUsageDescription" = "AppleStoreBox 僅在你初始化隔離環境或增刪隱藏副號時呼叫 macOS 系統管理員授權服務。";
STRINGS

swiftc -O -parse-as-library -target "${ARCH}-apple-macosx15.0" -sdk "$SDK_PATH" -framework AppKit -framework WebKit \
  "$PROJECT_DIR/scripts/render-icons.swift" -o "$BUILD_DIR/render-icons"
"$BUILD_DIR/render-icons" "$PROJECT_DIR/Resources/Icons" "$BUILD_DIR/AppIcon.iconset" "$RESOURCES_DIR"
/usr/bin/iconutil -c icns "$BUILD_DIR/AppIcon.iconset" -o "$RESOURCES_DIR/AppIcon.icns"
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>zh-Hans</string>
    <string>zh-Hant</string>
  </array>
  <key>CFBundleDisplayName</key>
  <string>AppleStoreBox</string>
  <key>CFBundleExecutable</key>
  <string>AppleStoreBox</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>AppleStoreBox</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUM}</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>CFBundleURLName</key>
      <string>AppleStoreBox URL</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>applestorebox</string>
      </array>
    </dict>
  </array>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>15.0</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>AppleStoreBox uses macOS Authorization Services only when you initialize isolation or manage hidden sandbox accounts.</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$CONTENTS_DIR/Info.plist"
/usr/bin/plutil -lint "$RESOURCES_DIR/en.lproj/InfoPlist.strings"
/usr/bin/plutil -lint "$RESOURCES_DIR/zh-Hans.lproj/InfoPlist.strings"
/usr/bin/plutil -lint "$RESOURCES_DIR/zh-Hant.lproj/InfoPlist.strings"

echo "==> [5/6] Signing embedded helpers & AppleStoreBox.app..."
/usr/bin/codesign --force --sign - --identifier "dev.applestorebox.password-helper" "$INFRA_DIR/set-user-password"
/usr/bin/codesign --force --sign - --identifier "dev.applestorebox.keychain-helper" "$INFRA_DIR/store-vnc-keychain"
/usr/bin/codesign --force --sign - --identifier "dev.applestorebox.cli" "$HELPERS_DIR/applestorebox"
/usr/bin/codesign \
  --force --sign - \
  --identifier "$BUNDLE_ID" \
  --requirements "=designated => identifier \"$BUNDLE_ID\"" \
  "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> [6/6] Finalizing install / release archive..."
if [[ "$NO_INSTALL" -eq 0 && -n "$INSTALL_APP_DIR" ]]; then
  mkdir -p "$INSTALL_APP_DIR"
  rm -rf "$INSTALL_APP_DIR/AppleStoreBox.app"
  /usr/bin/ditto "$APP_BUNDLE" "$INSTALL_APP_DIR/AppleStoreBox.app"
  /usr/bin/codesign --verify --deep --strict "$INSTALL_APP_DIR/AppleStoreBox.app"

  mkdir -p "$CLI_DIR"
  ln -sfn "$INSTALL_APP_DIR/AppleStoreBox.app/Contents/Helpers/applestorebox" "$CLI_DIR/applestorebox"
  echo "Installed: $INSTALL_APP_DIR/AppleStoreBox.app and $CLI_DIR/applestorebox"
else
  echo "Built app bundle at: $APP_BUNDLE (--no-install)"
fi

if [[ -n "$ARCHIVE_DIR" ]]; then
  mkdir -p "$ARCHIVE_DIR"
  zip_path="$ARCHIVE_DIR/AppleStoreBox-v${VERSION}-macos-${ARCH}.zip"
  rm -f "$zip_path" "$zip_path.sha256"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$zip_path"
  (
    cd "$ARCHIVE_DIR"
    /usr/bin/shasum -a 256 "$(basename "$zip_path")" > "$(basename "$zip_path").sha256"
  )
  echo "Archived: $zip_path"
fi
