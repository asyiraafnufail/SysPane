#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/SysPane.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
PRODUCT_NAME="SysPane"

MODE="local"
CREATE_DMG=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --local)
            MODE="local"
            shift
            ;;
        --universal)
            MODE="universal"
            shift
            ;;
        --dmg)
            CREATE_DMG=1
            shift
            ;;
        -h|--help)
            cat <<'EOF'
Usage: ./scripts/build-app.sh [--local | --universal] [--dmg]

Options:
  --local      Build host architecture only (default)
  --universal  Build arm64 + x86_64 and combine with lipo
  --dmg        Package build/SysPane.app into a compressed DMG + SHA256SUMS.txt
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

cd "$ROOT_DIR"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT_DIR/Resources/Info.plist")
if [[ -z "$VERSION" ]]; then
    echo "Failed to read CFBundleShortVersionString from Resources/Info.plist" >&2
    exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

if [[ "$MODE" == "universal" ]]; then
    echo "==> Building $PRODUCT_NAME for arm64..."
    swift build -c release --arch arm64 --product "$PRODUCT_NAME"
    echo "==> Building $PRODUCT_NAME for x86_64..."
    swift build -c release --arch x86_64 --product "$PRODUCT_NAME"

    ARM64_BIN="$(swift build -c release --arch arm64 --show-bin-path)/$PRODUCT_NAME"
    X86_64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/$PRODUCT_NAME"

    echo "==> Combining binaries with lipo..."
    lipo -create -output "$MACOS_DIR/$PRODUCT_NAME" "$ARM64_BIN" "$X86_64_BIN"
    lipo -info "$MACOS_DIR/$PRODUCT_NAME"
    ARCH_TAG="universal"
else
    if xcrun --sdk macosx --show-sdk-platform-path >/dev/null 2>&1; then
        echo "==> Building $PRODUCT_NAME (local host arch via SwiftPM)..."
        swift build -c release --product "$PRODUCT_NAME"
        BIN_DIR="$(swift build -c release --show-bin-path)"
        cp "$BIN_DIR/$PRODUCT_NAME" "$MACOS_DIR/$PRODUCT_NAME"
    else
        echo "==> SwiftPM PlatformPath unavailable (standalone CLT); building $PRODUCT_NAME via swiftc..."
        SDK="$(xcrun --show-sdk-path)"
        HOST_ARCH="$(uname -m)"
        OBJ_DIR="$BUILD_DIR/obj"
        rm -rf "$OBJ_DIR"
        mkdir -p "$OBJ_DIR"

        CORE_SOURCES=()
        while IFS= read -r -d '' file; do
            CORE_SOURCES+=("$file")
        done < <(find "$ROOT_DIR/Sources/Core" -name '*.swift' -print0 | sort -z)

        APP_SOURCES=()
        while IFS= read -r -d '' file; do
            APP_SOURCES+=("$file")
        done < <(find "$ROOT_DIR/Sources/App" -name '*.swift' -print0 | sort -z)

        EXTRA_MODULE_ARGS=()
        EXTRA_LINKER_OBJS=()
        if [[ -d "$ROOT_DIR/Sources/CSmartBridge" ]]; then
            for cfile in "$ROOT_DIR"/Sources/CSmartBridge/*.c; do
                [[ -f "$cfile" ]] || continue
                cobj="$OBJ_DIR/$(basename "${cfile%.c}").o"
                clang -c -O2 -std=c11 -Wall -Wextra \
                    -arch "$HOST_ARCH" \
                    -isysroot "$SDK" \
                    -mmacosx-version-min=13.0 \
                    -I "$ROOT_DIR/Sources/CSmartBridge/include" \
                    "$cfile" -o "$cobj"
                EXTRA_LINKER_OBJS+=(-Xlinker "$cobj")
            done
            EXTRA_MODULE_ARGS+=(-I "$ROOT_DIR/Sources/CSmartBridge/include")
        fi

        echo "==> Compiling SysPaneCore module..."
        swiftc -O -parse-as-library -whole-module-optimization \
            -emit-module -emit-object \
            -module-name SysPaneCore \
            -target "${HOST_ARCH}-apple-macosx13.0" \
            -sdk "$SDK" \
            "${EXTRA_MODULE_ARGS[@]}" \
            "${CORE_SOURCES[@]}" \
            -emit-module-path "$OBJ_DIR/SysPaneCore.swiftmodule" \
            -o "$OBJ_DIR/SysPaneCore.o"

        echo "==> Compiling SysPane app binary..."
        swiftc -O -parse-as-library -whole-module-optimization \
            -target "${HOST_ARCH}-apple-macosx13.0" \
            -sdk "$SDK" \
            -I "$OBJ_DIR" \
            "${EXTRA_MODULE_ARGS[@]}" \
            "${APP_SOURCES[@]}" \
            -Xlinker "$OBJ_DIR/SysPaneCore.o" \
            "${EXTRA_LINKER_OBJS[@]}" \
            -framework SwiftUI -framework AppKit -framework IOKit -framework CoreFoundation \
            -Xlinker -dead_strip \
            -o "$MACOS_DIR/$PRODUCT_NAME"
    fi
    ARCH_TAG="$(uname -m)"
fi

chmod +x "$MACOS_DIR/$PRODUCT_NAME"
strip -x "$MACOS_DIR/$PRODUCT_NAME"

echo "==> Copying Info.plist and localizations..."
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

for lproj in "$ROOT_DIR"/Resources/*.lproj; do
    if [[ -d "$lproj" ]]; then
        cp -R "$lproj" "$RESOURCES_DIR/"
    fi
done

if [[ -d "$ROOT_DIR/Resources/AppIcon.iconset" ]]; then
    echo "==> Compiling AppIcon.icns via iconutil..."
    iconutil -c icns -o "$RESOURCES_DIR/AppIcon.icns" "$ROOT_DIR/Resources/AppIcon.iconset"
fi

echo "==> Code signing ($SIGN_IDENTITY)..."
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Built: $APP_BUNDLE"

if [[ "$CREATE_DMG" -eq 1 ]]; then
    DMG_NAME="SysPane-${VERSION}-${ARCH_TAG}.dmg"
    DMG_PATH="$BUILD_DIR/$DMG_NAME"
    DMG_STAGE="$BUILD_DIR/dmg-staging"

    rm -rf "$DMG_STAGE" "$DMG_PATH"
    mkdir -p "$DMG_STAGE"
    cp -R "$APP_BUNDLE" "$DMG_STAGE/"
    ln -s /Applications "$DMG_STAGE/Applications"

    echo "==> Creating $DMG_PATH..."
    hdiutil create -volname "SysPane" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH"
    rm -rf "$DMG_STAGE"

    (cd "$BUILD_DIR" && shasum -a 256 "$DMG_NAME" > SHA256SUMS.txt)
    echo "==> Checksum written to $BUILD_DIR/SHA256SUMS.txt"
fi
