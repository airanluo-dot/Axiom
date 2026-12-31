#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
CONFIGURATION="${1:-debug}"
case "$CONFIGURATION" in
  debug) XCODE_CONFIGURATION=Debug ;;
  release) XCODE_CONFIGURATION=Release ;;
  *) echo 'Configuration must be debug or release.' >&2; exit 2 ;;
esac
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo 'Axiom.app requires an Apple Silicon Mac with the macOS 27 SDK.' >&2
  exit 1
fi
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
if [[ "${SDK_VERSION%%.*}" -lt 27 ]]; then
  echo "macOS SDK 27 or newer required; found $SDK_VERSION" >&2
  exit 1
fi
python3 script/version.py
python3 script/verify_swiftmath.py
python3 script/build_native_math.py
# A native application target performs ExtractAppIntentsMetadata and preserves
# its real bundle output. The CLI/MCP remain products of the same local package.
XCODE_DATA="$ROOT_DIR/.build/Xcode"
xcodebuild -project Axiom.xcodeproj -scheme AxiomMac \
  -configuration "$XCODE_CONFIGURATION" -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$XCODE_DATA" CODE_SIGNING_ALLOWED=NO build
swift build -c "$CONFIGURATION" --product axiom --arch arm64
swift build -c "$CONFIGURATION" --product axiom-mcp --arch arm64
BUILD_PATH="$(swift build -c "$CONFIGURATION" --arch arm64 --show-bin-path)"
APP_BUNDLE="$ROOT_DIR/dist/Axiom.app"
STAGE_DIR="$(mktemp -d "$ROOT_DIR/.axiom-stage.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT
CONTENTS="$STAGE_DIR/Axiom.app/Contents"
XCODE_APP="$XCODE_DATA/Build/Products/$XCODE_CONFIGURATION/Axiom.app"
[[ -x "$XCODE_APP/Contents/MacOS/Axiom" ]] || { echo 'Xcode did not produce Axiom.app.' >&2; exit 1; }
ditto "$XCODE_APP" "$STAGE_DIR/Axiom.app"
python3 script/document_handlers.py "$XCODE_APP/Contents/Info.plist" "$CONTENTS/Info.plist"
mkdir -p "$CONTENTS/Resources" "$CONTENTS/Helpers"
cp "$BUILD_PATH/axiom" "$CONTENTS/Helpers/axiom"
cp "$BUILD_PATH/axiom-mcp" "$CONTENTS/Helpers/axiom-mcp"
for RESOURCE in "$BUILD_PATH"/*.bundle; do
  [[ -d "$RESOURCE" ]] || continue
  NAME="$(basename "$RESOURCE")"
  if [[ ! -d "$CONTENTS/Resources/$NAME" ]]; then cp -R "$RESOURCE" "$CONTENTS/Resources/"; fi
done
python3 script/installed_docs.py install "$CONTENTS/Resources"
python3 script/bundle_native_math.py "$STAGE_DIR/Axiom.app"
FORMULA_CACHE="$ROOT_DIR/artifacts/formula-model-probe/model"
FORMULA_COMPILED="$ROOT_DIR/artifacts/formula-model/compiled"
if [[ ! -d "$FORMULA_CACHE" ]]; then
  python3 script/prepare_formula_model_probe.py
fi
if [[ -d "$FORMULA_COMPILED" ]]; then
  python3 script/bundle_formula_model.py --model-cache "$FORMULA_CACHE" \
    --reuse-compiled "$FORMULA_COMPILED" --output "$CONTENTS/Resources/FormulaRecognition"
else
  python3 script/bundle_formula_model.py --model-cache "$FORMULA_CACHE" \
    --output "$CONTENTS/Resources/FormulaRecognition"
fi
python3 - "$CONTENTS/Resources" <<'PY'
from pathlib import Path
import sys
resources = Path(sys.argv[1])
fonts = list(resources.rglob('mathFonts.bundle'))
if not any((folder/'latinmodern-math.otf').is_file() and
           (folder/'latinmodern-math.plist').is_file() for folder in fonts):
    raise SystemExit('The actual app is missing its native SwiftMath font resources.')
PY
IDENTITY="${AXIOM_SIGNING_IDENTITY:--}"
for EXECUTABLE in "$CONTENTS/Helpers/axiom" "$CONTENTS/Helpers/axiom-mcp"; do
  if [[ "$IDENTITY" == - ]]; then codesign --force --sign - "$EXECUTABLE";
  else codesign --force --options runtime --timestamp --sign "$IDENTITY" "$EXECUTABLE"; fi
done
if [[ "$IDENTITY" == - ]]; then codesign --force --sign - "$STAGE_DIR/Axiom.app";
else codesign --force --options runtime --timestamp --sign "$IDENTITY" "$STAGE_DIR/Axiom.app"; fi
codesign --verify --deep --strict "$STAGE_DIR/Axiom.app"
mkdir -p dist
if [[ -d "$APP_BUNDLE" ]]; then rm -rf "$APP_BUNDLE"; fi
mv "$STAGE_DIR/Axiom.app" "$APP_BUNDLE"
"$APP_BUNDLE/Contents/Helpers/axiom" --version
printf '%s\n' "$APP_BUNDLE"

