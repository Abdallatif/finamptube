#!/usr/bin/env bash
# Package an ad hoc development build without modifying the Xcode product.
set -euo pipefail

product="${1:-build/macos/Build/Products/Release/FinampTube.app}"
output=$(dirname "$product")
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
stage="$temp/disk"
app="$stage/FinampTube.app"
mkdir "$stage"
ditto "$product" "$app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = com.abdallatif.finamptube
test "$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")" = 13.0

# Ad hoc signatures have no team ID. Allow the app to load its bundled
# frameworks while keeping the sandbox and hardened runtime enabled.
entitlements="$temp/Development.entitlements"
cp "$(dirname "$0")/Runner/Release.entitlements" "$entitlements"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.cs.disable-library-validation bool true' "$entitlements"
codesign --force --sign - --options runtime --entitlements "$entitlements" "$app"
codesign --verify --deep --strict --verbose=2 "$app"

executable="$app/Contents/MacOS/FinampTube"
verify_architectures() {
  local archs
  archs=$(lipo -archs "$1")
  if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
    echo "Expected arm64 and x86_64 in $1, found $archs" >&2
    exit 1
  fi
}

verify_architectures "$executable"
while IFS= read -r -d '' file; do
  if [[ $(file -b "$file") == Mach-O* ]]; then
    verify_architectures "$file"
  fi
done < <(find "$app/Contents/Frameworks" -type f -print0)

# Static signature checks alone cannot detect a library rejected by dyld.
"$executable" &
pid=$!
sleep 10
if ! kill -0 "$pid" 2>/dev/null; then
  echo "FinampTube exited during the launch check." >&2
  exit 1
fi
kill "$pid"
wait "$pid" || true

ln -s /Applications "$stage/Applications"
cd "$output"
hdiutil create -ov -volname FinampTube -srcfolder "$stage" -format UDZO FinampTube.dmg
hdiutil verify FinampTube.dmg
shasum -a 256 FinampTube.dmg > FinampTube.dmg.sha256
