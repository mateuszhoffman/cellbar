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
  -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES clean build >build/release.log 2>&1 \
  || { grep 'error:' build/release.log; exit 1; }

app="build/public/Build/Products/Release/Cellbar.app"
codesign --verify --deep --strict "$app"
# Read first, then compare. In "codesign | grep -q", grep can leave early, and pipefail then turns a match into a miss.
signed="$(codesign -dvv "$app" 2>&1)"
[[ "$signed" != *Authority=* ]] || { echo "Signed with a personal certificate: stopping." >&2; exit 1; }
if grep -raqE "$HOME|Apple Development:" "$app"; then echo "Personal data in the app: stopping." >&2; exit 1; fi

cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Cellbar -srcfolder "$stage" -format UDZO "$out/Cellbar-$version.dmg"
ditto -c -k --norsrc --keepParent "$app" "$out/Cellbar-$version.zip"
cd "$out"
shasum -a 256 "Cellbar-$version.dmg" "Cellbar-$version.zip" | tee SHA256SUMS.txt

# The feed the app reads. The signature comes from the private key "cellbar" in the keychain of whoever releases.
signature="$("$OLDPWD/build/public/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" --account cellbar "Cellbar-$version.zip")"
notes="$(awk -v v="## $version " 'index($0, v) == 1 {on = 1; next} /^## / {on = 0} on && /^- / {sub(/^- /, ""); gsub(/&/, "\\&amp;"); gsub(/</, "\\&lt;"); print "<li>" $0 "</li>"}' "$OLDPWD/CHANGELOG.md")"
[[ "$signature" == *edSignature=* && -n "$notes" ]] || { echo "No signature, or no changelog entry for $version: stopping." >&2; exit 1; }
cat >appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Cellbar</title>
    <item>
      <title>$version</title>
      <pubDate>$(LC_ALL=C date -u -R)</pubDate>
      <sparkle:version>$version</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <description><![CDATA[<ul>$notes</ul>]]></description>
      <enclosure url="https://github.com/mateuszhoffman/cellbar/releases/download/v$version/Cellbar-$version.zip" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
XML
xmllint --noout appcast.xml
echo "Upload all four files to the release v$version: the .dmg, the .zip, SHA256SUMS.txt and appcast.xml."
