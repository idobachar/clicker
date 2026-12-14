#!/bin/zsh
# בונה את "קליקר למק", חותם ב-Developer ID, שולח ל-notarization של אפל ויוצר DMG להפצה.
# פעם ראשונה (חד-פעמי):
#   1. Xcode ← Settings ← Accounts ← Manage Certificates ← + ← "Developer ID Application"
#   2. סיסמה ייעודית לאפליקציה: appleid.apple.com ← Sign-In and Security ← App-Specific Passwords
#   3. xcrun notarytool store-credentials clicker-notary --apple-id <המייל> --team-id 6R6WU3R8XA
# שימוש:  ./release/release-mac.sh
set -e -o pipefail
cd "$(dirname "$0")/../ios-app"
TEAM_ID="${TEAM_ID:-6R6WU3R8XA}"
PROFILE="${NOTARY_PROFILE:-clicker-notary}"
OUT="build/release-mac"
rm -rf "$OUT" && mkdir -p "$OUT"
# App Store Connect API key (used when Xcode has no Apple account signed in).
ASC_KEY_ID="${ASC_KEY_ID:-399P376FHD}"
ASC_ISSUER="${ASC_ISSUER:-e79f3658-50ce-4181-8603-3ad17a51475e}"
ASC_KEY="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
AUTH=()
[[ -f "$ASC_KEY" ]] && AUTH=(-authenticationKeyPath "$ASC_KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER")
xcodegen generate >/dev/null

echo "🔨 Archive..."
xcodebuild -project SlideClicker.xcodeproj -scheme MacClicker -configuration Release \
  -archivePath "$OUT/Clicker.xcarchive" DEVELOPMENT_TEAM="$TEAM_ID" archive -quiet

cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST

echo "✍️  Developer ID export..."
xcodebuild -exportArchive -archivePath "$OUT/Clicker.xcarchive" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates "${AUTH[@]}" -quiet
APP="$OUT/export/Clicker.app"
codesign --verify --deep --strict "$APP"

echo "💿 DMG..."
mkdir -p "$OUT/dmg" && cp -R "$APP" "$OUT/dmg/" && ln -s /Applications "$OUT/dmg/Applications"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="$OUT/Clicker-$VERSION.dmg"
hdiutil create -volname "Clicker" -srcfolder "$OUT/dmg" -ov -format UDZO "$DMG" >/dev/null
codesign --sign "Developer ID Application" --timestamp "$DMG"

echo "📨 Notarization (כמה דקות)..."
if [[ -f "$ASC_KEY" ]]; then
  xcrun notarytool submit "$DMG" --key "$ASC_KEY" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER" --wait
else
  xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
fi
xcrun stapler staple "$DMG"
spctl -a -t open --context context:primary-signature -v "$DMG"
echo "✅ מוכן להפצה: $(pwd)/$DMG"
