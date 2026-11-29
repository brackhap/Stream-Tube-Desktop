#!/usr/bin/env bash
# Assemble StreamTube.app (+ optional DMG) on macOS.
#   scripts/package-macos.sh [--dmg] [--target <triple>] [--identity <codesign-id>]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BUNDLE_ID="${BUNDLE_ID:-com.streamtube.app}"
VERSION="${VERSION:-$(grep -m1 '^version' Cargo.toml | sed -E 's/.*"([^"]+)".*/\1/')}"
IDENTITY="${IDENTITY:--}"          # "-" = ad-hoc signing; pass a Developer ID for distribution
DMG=0
TARGET="${TARGET:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dmg) DMG=1; shift ;;
        --target) TARGET="$2"; shift 2 ;;
        --identity) IDENTITY="$2"; shift 2 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

HOST_TRIPLE="$(rustc -vV | sed -n 's/^host: //p')"
TARGET="${TARGET:-$HOST_TRIPLE}"
case "$TARGET" in
    aarch64-apple-darwin) ARCH=arm64 ;;
    x86_64-apple-darwin)  ARCH=x86_64 ;;
    *)                    ARCH="$TARGET" ;;
esac

APP_NAME="StreamTube"
OUT="dist/$APP_NAME.app"
echo "==> cargo build --release --target $TARGET"
cargo build --release --target "$TARGET"

BIN="target/$TARGET/release/streamtube"
[[ -x "$BIN" ]] || { echo "missing binary $BIN" >&2; exit 1; }

echo "==> assembling $OUT"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" "$OUT/Contents/Frameworks"
cp "$BIN" "$OUT/Contents/MacOS/streamtube"

# Info.plist
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" \
    packaging/macos/Info.plist > "$OUT/Contents/Info.plist"

# ---- app icon (.icns) ----
make_icns() {
    local src="$1" dst="$2" tmp
    tmp="$(mktemp -d)"
    local set="$tmp/AppIcon.iconset"
    mkdir -p "$set"
    local s
    for s in 16 32 128 256 512; do
        sips -z $s $s "$src" --out "$set/icon_${s}x${s}.png" >/dev/null 2>&1 || true
        sips -z $((s*2)) $((s*2)) "$src" --out "$set/icon_${s}x${s}@2x.png" >/dev/null 2>&1 || true
    done
    iconutil -c icns "$set" -o "$dst" 2>/dev/null || { echo "iconutil failed" >&2; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
}
if [[ -f assets/logo.png ]]; then
    make_icns assets/logo.png "$OUT/Contents/Resources/AppIcon.icns" || echo "warning: could not build AppIcon.icns" >&2
fi

# ---- libmpv ----
EXE="$OUT/Contents/MacOS/streamtube"
FW="$OUT/Contents/Frameworks"
find_mpv() {
    local name
    for name in libmpv.2.dylib libmpv.dylib; do
        for dir in /opt/homebrew/lib /usr/local/lib /opt/local/lib "$HOME/lib"; do
            if [[ -f "$dir/$name" ]]; then echo "$dir/$name"; return 0; fi
        done
    done
    return 1
}
if MPV="$(find_mpv)"; then
    echo "==> bundling $MPV"
    # libmpv is dlopen'd at runtime, not linked, so dylibbundler can't see it
    # from the executable. Work on a temp copy, then place the relocated libmpv.
    MPVNAME="$(basename "$MPV")"
    if [[ "$MPVNAME" != libmpv.2.dylib ]]; then MPVNAME=libmpv.2.dylib; fi
    if command -v dylibbundler >/dev/null 2>&1; then
        MPTMP="$(mktemp -d)"
        cp "$MPV" "$MPTMP/$MPVNAME"
        dylibbundler -od -b -x "$EXE" -x "$MPTMP/$MPVNAME" -d "$FW" -p @executable_path/../Frameworks >/dev/null 2>&1 || true
        cp "$MPTMP/$MPVNAME" "$FW/$MPVNAME"
        rm -rf "$MPTMP"
    else
        cp "$MPV" "$FW/$MPVNAME"
        echo "    (dylibbundler not found; libmpv's own deps must come from Homebrew - see README)" >&2
    fi
    install_name_tool -id @rpath/libmpv.2.dylib "$FW/$MPVNAME" 2>/dev/null || true
else
    echo "warning: libmpv.2.dylib not found; app will need 'brew install mpv' at runtime" >&2
fi

# ---- dedup LC_RPATH (dyld aborts on duplicate rpaths) ----
# dylibbundler adds @executable_path/../Frameworks/ repeatedly; cargo adds its own.
python3 "$ROOT/scripts/macos_dedup_rpath.py" "$EXE" || true
python3 "$ROOT/scripts/macos_dedup_rpath.py" "$FW/libmpv.2.dylib" 2>/dev/null || true

# ---- code signing ----
echo "==> codesign (identity: $IDENTITY)"
ENT="packaging/macos/streamtube.entitlements"
codesign --force --timestamp=none --options runtime --entitlements "$ENT" --deep --sign "$IDENTITY" "$OUT" 2>/dev/null \
    || codesign --force --deep --sign "$IDENTITY" "$OUT"

echo "==> $OUT"

# ---- optional DMG ----
if [[ "$DMG" == "1" ]]; then
    DMG_OUT="dist/$APP_NAME-$VERSION-macos-$ARCH.dmg"
    echo "==> creating $DMG_OUT"
    rm -f "$DMG_OUT"
    hdiutil create -volname "$APP_NAME" -srcfolder "$OUT" -ov -format UDZO "$DMG_OUT" >/dev/null
    echo "==> $DMG_OUT"
fi
