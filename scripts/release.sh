#!/bin/bash
# Builds the public release: Release build → Developer ID signature → DMG → notarization (PRD 7, stage 3).
#
# One-time setup:
#   1. A "Developer ID Application" certificate of your team in the keychain (Xcode → Settings → Accounts).
#   2. Notarization credentials stored in the keychain:
#        xcrun notarytool store-credentials torrmoz-notary --apple-id <apple id> --team-id <TEAM_ID>
#
#   3. The Sparkle update key in the keychain (account "torrmoz"; created 2026-11-09 by
#      Sparkle's generate_keys). Back it up: generate_keys --account torrmoz -x key.txt
#
# Usage:
#   ./scripts/release.sh                      # GitHub: DaurovT/Torrmoz
#   SIGN_IDENTITY="Apple Development" TEAM_ID=VPJ76776P6 ./scripts/release.sh --skip-notarize   # local check
#
# Result: build/release/TorrMoz-<version>.dmg and build/release/appcast.xml.
# Publish both as assets of the GitHub release "v<version>"; the app checks
# https://github.com/<repo>/releases/latest/download/appcast.xml for updates.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# Public releases are signed by PHARMIQ ACADEMY (decided 2026-11-09).
TEAM_ID="${TEAM_ID:-XQ35SJRLQH}"
GITHUB_REPO="${GITHUB_REPO:-DaurovT/Torrmoz}"
FEED_URL=""
[ -n "$GITHUB_REPO" ] && FEED_URL="https://github.com/$GITHUB_REPO/releases/latest/download/appcast.xml"
IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
NOTARY_PROFILE="${NOTARY_PROFILE:-torrmoz-notary}"
SKIP_NOTARIZE=0
[ "${1:-}" = "--skip-notarize" ] && SKIP_NOTARIZE=1

# The certificate of TEAM_ID whose name starts with IDENTITY (there may be several in the keychain).
resolve_identity() {
    security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "\(.*\)"$/\1|\2/p' |
    while IFS='|' read -r hash name; do
        case "$name" in "$IDENTITY"*) ;; *) continue ;; esac
        team=$(security find-certificate -c "$name" -p | openssl x509 -noout -subject | sed -n 's/.*OU *= *\([A-Z0-9]*\).*/\1/p')
        if [ "$team" = "$TEAM_ID" ]; then echo "$hash"; break; fi
    done
}
SIGN_HASH="$(resolve_identity)"
[ -n "$SIGN_HASH" ] || { echo "No \"$IDENTITY\" certificate for team $TEAM_ID in the keychain" >&2; exit 1; }

VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' project.yml | head -1)"
OUT="$ROOT/build/release"
ARCHIVE="$OUT/TorrMoz.xcarchive"
APP="$OUT/TorrMoz.app"
DMG="$OUT/TorrMoz-$VERSION.dmg"
rm -rf "$OUT" && mkdir -p "$OUT"

echo "==> Project and engine"
xcodegen generate --quiet
[ -f build/lib/libtransmission_all.a ] || ./scripts/build-engine.sh

echo "==> Release build, signed by $IDENTITY ($TEAM_ID)"
xcodebuild archive -quiet \
    -project TorrMoz.xcodeproj -scheme TorrMoz -configuration Release \
    -archivePath "$ARCHIVE" \
    DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_HASH" \
    OTHER_CODE_SIGN_FLAGS="--timestamp" \
    SPARKLE_FEED_URL="$FEED_URL"
cp -R "$ARCHIVE/Products/Applications/TorrMoz.app" "$APP"

# Xcode re-signs Sparkle.framework but not the helper tools inside it, which keep Sparkle's
# own signature without a timestamp; notarization rejects that. Re-sign inside out
# (as Sparkle's docs describe), then the widget extension and the app, keeping their entitlements.
echo "==> Re-signing Sparkle helpers"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
sign() { codesign --force --sign "$SIGN_HASH" --options runtime --timestamp "$@"; }
sign "$SPARKLE/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
sign "$SPARKLE/Autoupdate"
sign "$SPARKLE/Updater.app"
sign "$APP/Contents/Frameworks/Sparkle.framework"
sign --preserve-metadata=entitlements,requirements,flags "$APP/Contents/PlugIns/TorrMozWidgets.appex"
sign --preserve-metadata=entitlements,requirements,flags "$APP"
codesign --verify --deep --strict --verbose=1 "$APP"

echo "==> DMG"
VENV="$ROOT/build/tools/venv"
if [ ! -x "$VENV/bin/dmgbuild" ]; then
    python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet --disable-pip-version-check dmgbuild
fi
"$VENV/bin/dmgbuild" -s Design/DMG/dmg-settings.py \
    -D app="$APP" -D background="$ROOT/Design/DMG/background.tiff" \
    "TorrMoz" "$DMG"
codesign --sign "$SIGN_HASH" --timestamp "$DMG"

if [ "$SKIP_NOTARIZE" = 1 ]; then
    echo "==> Skipped notarization: $DMG"
    exit 0
fi

echo "==> Notarization (usually a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

if [ -n "$GITHUB_REPO" ]; then
    echo "==> Update feed (Sparkle appcast)"
    SPARKLE_BIN="$(find build/DerivedData/SourcePackages/artifacts ~/Library/Developer/Xcode/DerivedData -path '*sparkle/Sparkle/bin/generate_appcast' -type f 2>/dev/null | head -1)"
    [ -n "$SPARKLE_BIN" ] || { echo "Sparkle tools not found; build the project in Xcode once" >&2; exit 1; }
    "$SPARKLE_BIN" --account torrmoz \
        --download-url-prefix "https://github.com/$GITHUB_REPO/releases/download/v$VERSION/" \
        -o "$OUT/appcast.xml" "$OUT"
    echo "==> Ready: $DMG and $OUT/appcast.xml → GitHub release v$VERSION"
else
    echo "==> Ready: $DMG (no GITHUB_REPO, so no auto-update feed)"
fi
