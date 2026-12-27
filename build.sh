#!/usr/bin/env bash
# Builds build/Leafblower.app. Set CODESIGN_IDENTITY to a certificate from your keychain, so macOS
# remembers granted permissions across builds.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"

app=build/Leafblower.app
mkdir -p build
blood pkg fetch
blood build -o build/leafblower
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp build/leafblower "$app/Contents/MacOS/"
version=$(sed -n 's/^ *version: "\(.*\)"/\1/p' package.blood)
sed "s/VERSION/$version/" assets/Info.plist > "$app/Contents/Info.plist"
xcrun actool assets/Leafblower.icon --compile "$app/Contents/Resources" \
  --app-icon Leafblower --include-all-app-icons \
  --platform macosx --target-device mac --minimum-deployment-target 15.0 \
  --output-partial-info-plist build/icon-info.plist --errors --warnings > /dev/null
codesign --force --sign "${CODESIGN_IDENTITY:--}" "$app"
echo "Built $app"
