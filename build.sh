#!/bin/bash
set -e

echo "=== Building Orivo in Release mode ==="
# The standalone Command Line Tools may lack the SwiftUI macro plugin.
if [ -z "${DEVELOPER_DIR:-}" ] && [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
VERSION="$(cat VERSION)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "=== Packaging Orivo.app ==="
STAGING="$(mktemp -d .build/orivo-package.XXXXXX)"
APP_DIR="$STAGING/Orivo.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"

mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"
mkdir -p "$FRAMEWORKS_DIR"

# Copy binary
cp "$BIN_DIR/Orivo" "$MACOS_DIR/Orivo"

# The installed app must work after SwiftPM's build directory disappears.
LAMPA_SOURCE="Sources/Orivo/Resources/Lampa"
LAMPA_DEST="$RESOURCES_DIR/Lampa"
for asset in index.html app.min.js css/app.css vender/jquery/jquery.js; do
    if [ ! -s "$LAMPA_SOURCE/$asset" ]; then
        echo "Missing or empty Lampa resource: $asset" >&2
        exit 1
    fi
done
rsync -a --checksum --delete "$LAMPA_SOURCE/" "$LAMPA_DEST/"
diff -qr "$LAMPA_SOURCE" "$LAMPA_DEST"

MPV_DYLIB="${MPV_DYLIB:-}"
if [ -z "$MPV_DYLIB" ]; then
    for candidate in \
        "/opt/homebrew/opt/mpv/lib/libmpv.2.dylib" \
        "/usr/local/opt/mpv/lib/libmpv.2.dylib" \
        "/Applications/IINA.app/Contents/Frameworks/libmpv.2.dylib"; do
        if [ -f "$candidate" ]; then
            MPV_DYLIB="$candidate"
            break
        fi
    done
fi

if [ -z "$MPV_DYLIB" ]; then
    echo "Error: libmpv.2.dylib was not found. Install mpv with Homebrew or set MPV_DYLIB=/path/to/libmpv.2.dylib"
    exit 1
fi

# Copy libmpv and its Homebrew dylib dependencies into the bundle
cp "$MPV_DYLIB" "$FRAMEWORKS_DIR/libmpv.2.dylib"
chmod u+w "$FRAMEWORKS_DIR/libmpv.2.dylib"

# Copy Sparkle.framework from .build
SPARKLE_FRAMEWORK_PATH=$(find .build -name "Sparkle.framework" -type d | head -n 1)
if [ -n "$SPARKLE_FRAMEWORK_PATH" ] && [ -d "$SPARKLE_FRAMEWORK_PATH" ]; then
    echo "=== Copying Sparkle.framework into the bundle ==="
    cp -R "$SPARKLE_FRAMEWORK_PATH" "$FRAMEWORKS_DIR/"
else
    echo "Error: Sparkle.framework was not found in .build. Make sure swift build succeeded."
    exit 1
fi

copy_homebrew_dependency() {
    local dependency="$1"
    case "$dependency" in
        /opt/homebrew/*|/usr/local/*)
            ;;
        *)
            return
            ;;
    esac

    if [ ! -f "$dependency" ]; then
        return
    fi

    local destination="$FRAMEWORKS_DIR/$(basename "$dependency")"
    if [ ! -f "$destination" ]; then
        echo "Bundling $(basename "$dependency")"
        cp "$dependency" "$destination"
        chmod u+w "$destination"
        dylib_queue+=("$destination")
    fi
}

dylib_queue=("$FRAMEWORKS_DIR/libmpv.2.dylib")
processed_dylibs=""
queue_index=0

while [ "$queue_index" -lt "${#dylib_queue[@]}" ]; do
    dylib="${dylib_queue[$queue_index]}"
    queue_index=$((queue_index + 1))

    case "$processed_dylibs" in
        *"|$dylib|"*) continue ;;
    esac
    processed_dylibs="$processed_dylibs|$dylib|"

    while IFS= read -r dependency; do
        copy_homebrew_dependency "$dependency"
    done < <(otool -L "$dylib" | awk 'NR > 1 { print $1 }')
done

rewrite_homebrew_dependencies() {
    local target="$1"
    while IFS= read -r dependency; do
        case "$dependency" in
            /opt/homebrew/*|/usr/local/*)
                local bundled_dependency="$FRAMEWORKS_DIR/$(basename "$dependency")"
                if [ -f "$bundled_dependency" ]; then
                    install_name_tool -change "$dependency" "@rpath/$(basename "$dependency")" "$target"
                fi
                ;;
        esac
    done < <(otool -L "$target" | awk 'NR > 1 { print $1 }')
}

# Ensure the executable can locate bundled libraries inside the Frameworks folder.
install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/Orivo" || true

for dylib in "$FRAMEWORKS_DIR"/*.dylib; do
    install_name_tool -id "@rpath/$(basename "$dylib")" "$dylib"
    rewrite_homebrew_dependencies "$dylib"
done
rewrite_homebrew_dependencies "$MACOS_DIR/Orivo"

# Generate AppIcon.icns if icon.jpg exists
if [ -f "icon.jpg" ]; then
    echo "=== Generating AppIcon.icns ==="
    mkdir -p AppIcon.iconset
    sips -s format png -z 16 16     icon.jpg --out AppIcon.iconset/icon_16x16.png > /dev/null 2>&1
    sips -s format png -z 32 32     icon.jpg --out AppIcon.iconset/icon_16x16@2x.png > /dev/null 2>&1
    sips -s format png -z 32 32     icon.jpg --out AppIcon.iconset/icon_32x32.png > /dev/null 2>&1
    sips -s format png -z 64 64     icon.jpg --out AppIcon.iconset/icon_32x32@2x.png > /dev/null 2>&1
    sips -s format png -z 128 128   icon.jpg --out AppIcon.iconset/icon_128x128.png > /dev/null 2>&1
    sips -s format png -z 256 256   icon.jpg --out AppIcon.iconset/icon_128x128@2x.png > /dev/null 2>&1
    sips -s format png -z 256 256   icon.jpg --out AppIcon.iconset/icon_256x256.png > /dev/null 2>&1
    sips -s format png -z 512 512   icon.jpg --out AppIcon.iconset/icon_256x256@2x.png > /dev/null 2>&1
    sips -s format png -z 512 512   icon.jpg --out AppIcon.iconset/icon_512x512.png > /dev/null 2>&1
    sips -s format png -z 1024 1024 icon.jpg --out AppIcon.iconset/icon_512x512@2x.png > /dev/null 2>&1
    
    iconutil -c icns AppIcon.iconset
    mv AppIcon.icns "$RESOURCES_DIR/AppIcon.icns"
    rm -rf AppIcon.iconset
fi

# Create Info.plist
cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Orivo</string>
    <key>CFBundleIdentifier</key>
    <string>com.orivo.manager</string>
    <key>CFBundleName</key>
    <string>Orivo</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>VERSION_PLACEHOLDER</string>
    <key>CFBundleVersion</key>
    <string>VERSION_PLACEHOLDER</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
    <key>SUFeedURL</key>
    <string>https://raw.githubusercontent.com/stepan163s/orivo/main/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>hkDESdlTEljk93R3ORlVc5K2KnCTa0Zfj5qnsQNBl9g=</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
</dict>
</plist>
EOF

# Derive the deployment floor from every packaged native library, including mpv dependencies.
MIN_OS="$(python3 - "$MACOS_DIR/Orivo" "$FRAMEWORKS_DIR"/*.dylib "$FRAMEWORKS_DIR/Sparkle.framework/Sparkle" <<'PYOS'
import re, subprocess, sys
output = subprocess.check_output(["otool", "-l", *sys.argv[1:]], text=True)
levels = re.findall(r"^\s*minos\s+([0-9.]+)", output, re.M)
if not levels: raise SystemExit("Cannot determine macOS deployment floor")
print(max(["13.0", *levels], key=lambda v:tuple(map(int,v.split(".")))))
PYOS
)"
for key in CFBundleVersion CFBundleShortVersionString; do
    plutil -replace "$key" -string "$VERSION" "$CONTENTS_DIR/Info.plist"
done
plutil -replace LSMinimumSystemVersion -string "$MIN_OS" "$CONTENTS_DIR/Info.plist"
echo "Orivo $VERSION requires macOS $MIN_OS"
echo "=== Code-signing Orivo.app ==="
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
rsync -a --checksum --delete "$APP_DIR/" Orivo.app/
codesign --verify --deep --strict Orivo.app
# Only discard this invocation's generated staging bundle after verification.
python3 - "$STAGING" <<'PYREMOVE'
from pathlib import Path
import sys, shutil
staging = Path(sys.argv[1])
assert staging.parent == Path(".build") and staging.name.startswith("orivo-package.")
shutil.rmtree(staging)
PYREMOVE

echo "=== Orivo.app created successfully! ==="
