#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# Make sure we are in the project root directory where this script is located
cd "$(dirname "$0")"

echo "🔨 Building WAYD native macOS Menu Bar App..."

# Check if Xcode Command Line Tools are installed (check if swiftc exists)
if ! command -v swiftc &> /dev/null; then
    echo "❌ Error: 'swiftc' compiler not found."
    echo "Please install Xcode Command Line Tools first by running:"
    echo "  xcode-select --install"
    echo "Then try running this script again."
    exit 1
fi

# Define directories
APP_NAME="WAYD"
APP_DIR="${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "📂 Creating App Bundle structure..."
mkdir -p "${MACOS_DIR}"
mkdir -p "${RESOURCES_DIR}"

# Copy Info.plist and Resources
echo "📄 Copying Info.plist and Resources..."
cp Resources/Info.plist "${CONTENTS_DIR}/Info.plist"
if [ -f "Resources/AppIcon.icns" ]; then
    cp Resources/AppIcon.icns "${RESOURCES_DIR}/AppIcon.icns"
fi

# List of source files
SOURCES=(
    "Sources/main.swift"
    "Sources/AppDelegate.swift"
    "Sources/LogManager.swift"
    "Sources/Prefs.swift"
    "Sources/Updater.swift"
    "Sources/Views/PromptView.swift"
    "Sources/Views/HistoryView.swift"
    "Sources/Views/AboutView.swift"
    "Sources/Views/SettingsView.swift"
)

# Find macOS SDK path
SDK_PATH=$(xcrun --show-sdk-path --sdk macosx)

# Must match LSMinimumSystemVersion in Resources/Info.plist
MIN_MACOS="14.0"

if [ "$1" == "--universal" ]; then
    # Universal binary (Apple Silicon + Intel), used for distribution
    echo "⚙️  Compiling universal binary (macOS ${MIN_MACOS}+)..."
    BUILD_TMP=$(mktemp -d)
    for ARCH in arm64 x86_64; do
        swiftc -sdk "${SDK_PATH}" -target "${ARCH}-apple-macos${MIN_MACOS}" -O -o "${BUILD_TMP}/${APP_NAME}-${ARCH}" "${SOURCES[@]}"
    done
    lipo -create -output "${MACOS_DIR}/${APP_NAME}" "${BUILD_TMP}/${APP_NAME}-arm64" "${BUILD_TMP}/${APP_NAME}-x86_64"
    rm -rf "${BUILD_TMP}"
else
    echo "⚙️  Compiling Swift code (macOS ${MIN_MACOS}+)..."
    swiftc -sdk "${SDK_PATH}" -target "$(uname -m)-apple-macos${MIN_MACOS}" -O -o "${MACOS_DIR}/${APP_NAME}" "${SOURCES[@]}"
fi

# Ad-hoc sign the whole bundle (required to run on Apple Silicon)
codesign --force --deep --sign - "${APP_DIR}"

echo "✅ App built successfully!"
echo "🚀 Run the app by running: open ${APP_DIR}"
