#!/usr/bin/env bash
# Builds build/Leafblower.app for this Mac. With --dmg, builds it for Apple silicon and Intel and packs
# it into build/Leafblower.dmg, which needs Python 3.11 or later.
#
# Set CODESIGN_IDENTITY to a certificate from your keychain, so macOS remembers
# granted permissions across builds.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"

app=build/Leafblower.app
mkdir -p build
blood pkg fetch
if [ "${1:-}" = --dmg ]; then
  blood build --target aarch64-apple-darwin -o build/leafblower-arm64
  blood build --target x86_64-apple-darwin -o build/leafblower-x86_64
  lipo -create build/leafblower-arm64 build/leafblower-x86_64 -output build/leafblower
else
  blood build -o build/leafblower
fi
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

if [ "${1:-}" = --dmg ]; then
  [ -x build/venv/bin/dmgbuild ] || { python3 -m venv build/venv && build/venv/bin/pip -q --disable-pip-version-check install dmgbuild==2.0.0; }
  rm -f build/Leafblower.dmg
  build/venv/bin/dmgbuild -s assets/dmg/settings.py Leafblower build/Leafblower.dmg > /dev/null
  echo "Built build/Leafblower.dmg"
fi
