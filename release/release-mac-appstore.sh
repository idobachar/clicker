#!/bin/zsh
# בונה את "קליקר למק" לגרסת Mac App Store (sandbox) ומעלה ל-App Store Connect.
# לפני הפעם הראשונה: ליצור ב-appstoreconnect.apple.com אפליקציית macOS עם ה-Bundle ID
# com.idobachar.slideclicker.mac (ראו RELEASE.md).
# DESTINATION=export ./release/release-mac-appstore.sh  -> רק בונה חבילה מקומית, בלי העלאה.
set -e -o pipefail
cd "$(dirname "$0")/../ios-app"
TEAM_ID="${TEAM_ID:-6R6WU3R8XA}"
DESTINATION="${DESTINATION:-upload}"
OUT="build/release-mac-appstore"
rm -rf "$OUT" && mkdir -p "$OUT"
# App Store Connect API key (used when Xcode has no Apple account signed in).
ASC_KEY_ID="${ASC_KEY_ID:-399P376FHD}"
ASC_ISSUER="${ASC_ISSUER:-e79f3658-50ce-4181-8603-3ad17a51475e}"
ASC_KEY="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
AUTH=()
[[ -f "$ASC_KEY" ]] && AUTH=(-authenticationKeyPath "$ASC_KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER")
xcodegen generate >/dev/null

echo "🔨 Archive (Mac App Store)..."
xcodebuild -project SlideClicker.xcodeproj -scheme MacClicker -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$OUT/Clicker.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM_ID" -allowProvisioningUpdates "${AUTH[@]}" archive -quiet

# Safety: the store build must be sandboxed.
codesign -d --entitlements - "$OUT/Clicker.xcarchive/Products/Applications/Clicker.app" 2>/dev/null \
  | grep -q "com.apple.security.app-sandbox" || { echo "❌ אין sandbox בבנייה, עצירה."; exit 1; }

cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST

echo "⬆️  Export ($DESTINATION)..."
xcodebuild -exportArchive -archivePath "$OUT/Clicker.xcarchive" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates "${AUTH[@]}"
echo "✅ סיום. אחרי העלאה הבנייה תופיע ב-App Store Connect ← TestFlight (macOS)."
