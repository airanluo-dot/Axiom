#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
./script/package_app.sh release
VERSION="$(python3 script/version.py --field semver)"
FILE_PREFIX="Axiom-$VERSION-macos-arm64"
if [[ -n "${AXIOM_NOTARY_PROFILE:-}" ]]; then
  if [[ -z "${AXIOM_SIGNING_IDENTITY:-}" || "${AXIOM_SIGNING_IDENTITY:-}" == - ]]; then
    echo 'Notarization requires a real Developer ID signing identity.' >&2; exit 1
  fi
  ditto -c -k --keepParent dist/Axiom.app "dist/$FILE_PREFIX-notary.zip"
  xcrun notarytool submit "dist/$FILE_PREFIX-notary.zip" --keychain-profile "$AXIOM_NOTARY_PROFILE" --wait
  xcrun stapler staple dist/Axiom.app
  xcrun stapler validate dist/Axiom.app
  rm "dist/$FILE_PREFIX-notary.zip"
fi
STAGING="$(mktemp -d "$ROOT_DIR/.axiom-dmg.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
cp -R dist/Axiom.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Axiom" -srcfolder "$STAGING" -ov -format UDZO "dist/$FILE_PREFIX.dmg"
ditto -c -k --keepParent dist/Axiom.app "dist/$FILE_PREFIX.zip"
(cd dist && shasum -a 256 "$FILE_PREFIX.dmg" "$FILE_PREFIX.zip" > SHA256SUMS.txt)
python3 script/artifact_manifest.py

