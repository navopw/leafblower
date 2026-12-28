#!/usr/bin/env bash
# Builds build/Leafblower.app for this Mac. With --dmg, builds it for Apple silicon and Intel and packs
# it into build/Leafblower.dmg, which needs Python 3.11 or later. With --release NOTES.md, also puts
# everything that belongs on GitHub into build/release, with those release notes in the update window.
# That needs the key for signing updates, which is in the keychain under the account "leafblower", and the
# certificate "Leafblower Release" with its private key.
# A relative path to the notes starts at this folder.
#
# Other builds are signed ad hoc, and macOS takes each of them for a new app. Set CODESIGN_IDENTITY to a
# certificate from your keychain, so macOS remembers granted permissions across builds.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"

app=build/Leafblower.app
identity=${CODESIGN_IDENTITY:--}
# The SHA-1 of the certificate for releases. macOS ties Full Disk Access to it, so with another one everyone
# has to grant it again. It is not a secret: every release contains the certificate, without the private key.
release_certificate=9EDECDA5AB9F8F47BBDAD18E5152DA7FBAE2EA85
notes=
case "${1:-}" in
  "" | --dmg) ;;
  --release)
    notes=${2:-}
    [ -f "$notes" ] || { echo "There is no file $notes in $PWD. Usage: ./build.sh --release NOTES.md" >&2; exit 64; }
    identity=$release_certificate
    security find-identity -p codesigning | grep "$identity" > /dev/null || {
      echo 'The certificate "Leafblower Release" is not in the keychain. Import it from the backup, do not make a new one.' >&2; exit 1; } ;;
  *) echo "Usage: ./build.sh [--dmg | --release NOTES.md]" >&2; exit 64 ;;
esac

# Sparkle installs updates. To change the version, also change the SHA-256 of its release on GitHub.
sparkle_version=2.11.1
sparkle_sha256=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
sparkle=build/sparkle-$sparkle_version
mkdir -p build
if [ ! -d "$sparkle" ]; then
  curl -fsSL -o build/sparkle.tar.xz "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle_version/Sparkle-$sparkle_version.tar.xz"
  echo "$sparkle_sha256  build/sparkle.tar.xz" | shasum -a 256 -c - > /dev/null
  rm -rf build/sparkle.new
  mkdir build/sparkle.new
  tar -xJf build/sparkle.tar.xz -C build/sparkle.new
  mv build/sparkle.new "$sparkle"
  rm build/sparkle.tar.xz
fi

blood pkg fetch
if [ -n "${1:-}" ]; then
  blood build --target aarch64-apple-darwin -o build/leafblower-arm64
  blood build --target x86_64-apple-darwin -o build/leafblower-x86_64
  lipo -create build/leafblower-arm64 build/leafblower-x86_64 -output build/leafblower
else
  blood build -o build/leafblower
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp build/leafblower "$app/Contents/MacOS/"
cp -R "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
version=$(sed -n 's/^ *version: "\(.*\)"/\1/p' package.blood)
sed "s/VERSION/$version/" assets/Info.plist > "$app/Contents/Info.plist"
# Whole paths, because actool hands them to a process that may have been started in another folder.
xcrun actool "$PWD/assets/Leafblower.icon" --compile "$PWD/$app/Contents/Resources" \
  --app-icon Leafblower --include-all-app-icons \
  --platform macosx --target-device mac --minimum-deployment-target 15.0 \
  --output-partial-info-plist "$PWD/build/icon-info.plist" --errors --warnings > /dev/null
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"

if [ -n "${1:-}" ]; then
  [ -x build/venv/bin/dmgbuild ] || { python3 -m venv build/venv && build/venv/bin/pip -q --disable-pip-version-check install dmgbuild==2.0.0; }
  rm -f build/Leafblower.dmg
  build/venv/bin/dmgbuild -s assets/dmg/settings.py Leafblower build/Leafblower.dmg > /dev/null
  echo "Built build/Leafblower.dmg"
fi

if [ -n "$notes" ]; then
  url=https://github.com/navopw/leafblower/releases
  rm -rf build/release
  mkdir build/release
  cp build/Leafblower.dmg build/release/
  cp "$notes" build/release/Leafblower.md
  # Without --account, it would look for the key that all other apps share.
  "$sparkle/bin/generate_appcast" --account leafblower --embed-release-notes \
    --download-url-prefix "$url/download/v$version/" --full-release-notes-url "$url" build/release
  # With the wrong key it only warns, but the app would refuse to install the update.
  grep -q 'sparkle:edSignature="' build/release/appcast.xml || { rm -rf build/release; echo "The update is not signed." >&2; exit 1; }
  rm build/release/Leafblower.md
  echo "Built build/release"
fi
