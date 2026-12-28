#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_VERSION="1.0.0"
BUILD_NUMBER="1"
if [[ -f "version.env" ]]; then
    # shellcheck source=/dev/null
    source "version.env"
fi

if [[ ! -f "Assets/AppIcon.icns" ]]; then
    bash Scripts/build_icon.sh
fi

CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache \
SWIFT_MODULE_CACHE_PATH=/tmp/swift-module-cache \
swift build -c release --disable-sandbox --scratch-path /tmp/siderotate-build --product SideRotate

BIN_PATH=""
if [[ -f "/tmp/siderotate-build/out/Products/Release/SideRotate" ]]; then
    BIN_PATH="/tmp/siderotate-build/out/Products/Release/SideRotate"
elif [[ -f "/tmp/siderotate-build/arm64-apple-macosx/release/SideRotate" ]]; then
    BIN_PATH="/tmp/siderotate-build/arm64-apple-macosx/release/SideRotate"
else
    BIN_DIR="$(CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFT_MODULE_CACHE_PATH=/tmp/swift-module-cache swift build -c release --disable-sandbox --scratch-path /tmp/siderotate-build --show-bin-path)"
    BIN_PATH="${BIN_DIR}/SideRotate"
fi

if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: Built SideRotate binary not found at ${BIN_PATH}" >&2
    exit 1
fi

APP_DIR="build/PivotDesk.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/PivotDesk"
chmod +x "${MACOS_DIR}/PivotDesk"

cp "Assets/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>PivotDesk</string>
    <key>CFBundleDisplayName</key>
    <string>PivotDesk</string>
    <key>CFBundleIdentifier</key>
    <string>com.pivotdesk.app</string>
    <key>CFBundleExecutable</key>
    <string>PivotDesk</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>NSHumanReadableCopyright</key>
    <string>© 2026 Rafael Selvagio</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>PivotDesk precisa da permissão de Gravação de Tela para capturar a área de trabalho virtual vertical e exibi-la rotacionada no iPad via Sidecar.</string>
</dict>
</plist>
EOF

DEFAULT_SIGNING_IDENTITY="PivotDesk Signing"
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"

if [[ -z "${SIGN_IDENTITY}" ]]; then
    if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"${DEFAULT_SIGNING_IDENTITY}\""; then
        SIGN_IDENTITY="${DEFAULT_SIGNING_IDENTITY}"
    elif security find-identity -p codesigning 2>/dev/null | grep -Fq "\"${DEFAULT_SIGNING_IDENTITY}\""; then
        SIGN_IDENTITY="${DEFAULT_SIGNING_IDENTITY}"
        echo "Warning: '${DEFAULT_SIGNING_IDENTITY}' found in Keychain but is not marked as trusted (Always Trust)." >&2
    else
        SIGN_IDENTITY="-"
    fi
fi

if [[ "${SIGN_IDENTITY}" == "-" ]]; then
    echo "Signing ${APP_DIR} with ad-hoc identity (-)"
else
    echo "Signing ${APP_DIR} with identity: ${SIGN_IDENTITY}"
fi

codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_DIR}"
echo "Packaged ${APP_DIR}"
