#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    printf '%s\n' "This build requires Apple silicon macOS with Xcode." >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/Rewind-Mac"
OUT="${1:-$ROOT/dist}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/rewind-native.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Rewind Agent.app"
RESOURCES="$APP/Contents/Resources"
mkdir -p "$APP/Contents/MacOS" "$RESOURCES"

cd "$PKG"
swift build -c release --arch arm64
swift build -c release --arch arm64 --product rewind-cli
BIN="$(swift build -c release --arch arm64 --show-bin-path)"

install -m 755 "$BIN/Rewind" "$APP/Contents/MacOS/Rewind"
install -m 755 "$BIN/rewind-cli" "$APP/Contents/MacOS/rewind-cli"
cp "$PKG/Info.plist" "$APP/Contents/Info.plist"
cp "$PKG/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
for resource in "$PKG"/Resources/Home/*.jpg "$PKG"/Resources/Home/*.png; do
    if [[ -f "$resource" ]]; then cp "$resource" "$RESOURCES/"; fi
done
for bundle in "$BIN"/*.bundle; do
    if [[ -d "$bundle" ]]; then ditto "$bundle" "$RESOURCES/$(basename "$bundle")"; fi
done
cp "$ROOT/LICENSE" "$RESOURCES/LICENSE.txt"
cp "$ROOT/THIRD-PARTY-NOTICES.md" "$RESOURCES/THIRD-PARTY-NOTICES.md"
cp "$ROOT/Companion/LICENSE" "$RESOURCES/MEDIA-STUDIO-LICENSE.txt"
python3 "$ROOT/Companion/build.py" "$RESOURCES/rewind-agent.pyz"
python3 "$RESOURCES/rewind-agent.pyz" --help >/dev/null
plutil -lint "$APP/Contents/Info.plist"

xattr -cr "$APP"
if [[ -n "${REWIND_SIGN_ID:-}" ]]; then
    codesign --force --deep --sign "$REWIND_SIGN_ID" --entitlements "$PKG/Rewind.entitlements" --options runtime --timestamp "$APP"
else
    codesign --force --deep --sign - --entitlements "$PKG/Rewind.entitlements" --options runtime --timestamp=none "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"
ditto -c -k --keepParent "$APP" "$STAGE/rewind-agent-macos-arm64.zip"
mv -f "$STAGE/rewind-agent-macos-arm64.zip" "$OUT/rewind-agent-macos-arm64.zip"
printf 'Built %s\n' "$OUT/rewind-agent-macos-arm64.zip"
