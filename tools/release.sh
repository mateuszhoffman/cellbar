#!/usr/bin/env bash
# Builds the public download into build/release. Signed without a certificate: an Apple Development
# signature contains the developer's email address. Stripped: debug info contains their home folder.
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(sed -nE 's/.*MARKETING_VERSION: "(.*)"/\1/p' project.yml)"
out="build/release"
stage="$(mktemp -d)"
mkdir -p "$out"

xcodegen generate >/dev/null
xcodebuild -project Cellbar.xcodeproj -scheme Cellbar -configuration Release -derivedDataPath build/public \
  -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES clean build >build/release.log 2>&1 \
  || { grep 'error:' build/release.log; exit 1; }

app="build/public/Build/Products/Release/Cellbar.app"
codesign --verify --strict "$app"
if codesign -dvv "$app" 2>&1 | grep -q '^Authority='; then echo "Signed with a personal certificate: stopping." >&2; exit 1; fi
if grep -raqE "$HOME|Apple Development:" "$app"; then echo "Personal data in the app: stopping." >&2; exit 1; fi

cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Cellbar -srcfolder "$stage" -format UDZO "$out/Cellbar-$version.dmg"
ditto -c -k --norsrc --keepParent "$app" "$out/Cellbar-$version.zip"
cd "$out"
shasum -a 256 "Cellbar-$version.dmg" "Cellbar-$version.zip" | tee SHA256SUMS.txt
