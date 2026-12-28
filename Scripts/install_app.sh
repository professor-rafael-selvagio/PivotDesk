#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ ! -d "build/PivotDesk.app" ]]; then
    bash Scripts/package_app.sh
fi

rm -rf /Applications/PivotDesk.app && ditto build/PivotDesk.app /Applications/PivotDesk.app
echo "Installed /Applications/PivotDesk.app"
