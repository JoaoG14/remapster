#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release -Xswiftc -Osize
products=$(swift build -c release --show-bin-path)
app="$PWD/.build/Remapster.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Remapster" "$app/Contents/MacOS/Remapster"
strip -S -x "$app/Contents/MacOS/Remapster"
cp Info.plist "$app/Contents/"
# Only the .icns ships; the compiled asset catalog would add ~1.5 MB for the same flat icon.
icons="$PWD/.build/icon"
rm -rf "$icons" && mkdir -p "$icons"
xcrun actool AppIcon.icon --compile "$icons" --platform macosx \
  --target-device mac --minimum-deployment-target 14.0 --app-icon AppIcon \
  --output-partial-info-plist "$icons/info.plist" >/dev/null
cp "$icons/AppIcon.icns" "$app/Contents/Resources/"
identity=${CODE_SIGN_IDENTITY:-$(git config --local --get remapster.signingIdentity 2>/dev/null || true)}
codesign --force --options runtime --sign "${identity:--}" "$app"
printf '%s\n' "$app"
