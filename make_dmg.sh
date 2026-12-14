#!/bin/bash

# Build a distributable DMG: universal WAYD.app + shortcut to /Applications
set -e
cd "$(dirname "$0")"

APP_NAME="WAYD"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
DMG_NAME="${APP_NAME}-${VERSION}.dmg"

./build.sh --universal

echo "💿 Creating ${DMG_NAME}..."
STAGING=$(mktemp -d)
cp -R "${APP_NAME}.app" "${STAGING}/"
ln -s /Applications "${STAGING}/Applications"

rm -f "${DMG_NAME}"
hdiutil create -volname "${APP_NAME} ${VERSION}" -srcfolder "${STAGING}" -ov -format UDZO "${DMG_NAME}" > /dev/null
rm -rf "${STAGING}"

echo "✅ Created ${DMG_NAME}"
