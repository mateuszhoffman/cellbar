#!/usr/bin/env bash
# The definition of done: builds the app and runs the tests. Logs: build/check-*.log
set -uo pipefail
cd "$(dirname "$0")" || exit 1
mkdir -p build
fail=0

step() {
  local name="$1" log="build/check-$2.log"; shift 2
  if "$@" >"${log}" 2>&1; then
    printf 'PASS  %s\n' "${name}"
  else
    printf 'FAIL  %s (%s)\n' "${name}" "${log}"
    grep -E 'error:|failed' "${log}" | sort -u | head -20
    fail=1
  fi
}

xc=(xcodebuild -project Cellbar.xcodeproj -derivedDataPath build)
step "project" project xcodegen generate
step "app and tests" mac "${xc[@]}" -scheme CellbarTests -destination 'platform=macOS,arch=arm64' test
step "translations" strings python3 tools/check-strings.py Sources/Localizable.xcstrings build/Build/Intermediates.noindex/Cellbar.build/Debug/Cellbar.build
step "release build" release "${xc[@]}" -scheme Cellbar -configuration Release -destination 'platform=macOS,arch=arm64' build
exit "${fail}"
