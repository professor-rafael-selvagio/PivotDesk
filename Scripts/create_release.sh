#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_VERSION="1.0.0"
BUILD_NUMBER="1"
if [[ -f "version.env" ]]; then
    # shellcheck source=/dev/null
    source "version.env"
fi

./Scripts/package_app.sh

ZIP_NAME="PivotDesk-v${APP_VERSION}.zip"
ZIP_PATH="build/${ZIP_NAME}"
SHA_PATH="${ZIP_PATH}.sha256"

rm -f "${ZIP_PATH}" "${SHA_PATH}"
ditto -c -k --sequesterRsrc --keepParent build/PivotDesk.app "${ZIP_PATH}"
(cd build && shasum -a 256 "${ZIP_NAME}") > "${SHA_PATH}"

TAG="v${APP_VERSION}"
if gh release view "${TAG}" >/dev/null 2>&1; then
    gh release upload "${TAG}" "${ZIP_PATH}" "${SHA_PATH}" --clobber
else
    gh release create "${TAG}" "${ZIP_PATH}" "${SHA_PATH}" \
        --title "PivotDesk v${APP_VERSION}" \
        --notes "PivotDesk v${APP_VERSION} — Segunda tela vertical para macOS via Apple Sidecar. Autor: Rafael Selvagio."
fi
