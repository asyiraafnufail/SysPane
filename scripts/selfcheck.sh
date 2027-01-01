#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if xcrun --sdk macosx --show-sdk-platform-path >/dev/null 2>&1; then
    echo "==> Running CoreSelfCheck via SwiftPM..."
    swift build && swift run CoreSelfCheck
    exit 0
fi

echo "==> SwiftPM PlatformPath unavailable (standalone CLT); compiling CoreSelfCheck via swiftc..."
SDK="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
OUT_DIR="$ROOT_DIR/build/selfcheck"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

CORE_SOURCES=()
while IFS= read -r -d '' file; do
    CORE_SOURCES+=("$file")
done < <(find "$ROOT_DIR/Sources/Core" -name '*.swift' -print0 | sort -z)

if [[ ${#CORE_SOURCES[@]} -eq 0 ]]; then
    echo "No Swift source files found under Sources/Core" >&2
    exit 1
fi

EXTRA_MODULE_ARGS=()
EXTRA_LINK_ARGS=(-framework IOKit -framework CoreFoundation -framework AppKit)
if [[ -d "$ROOT_DIR/Sources/CSmartBridge" ]]; then
    for cfile in "$ROOT_DIR"/Sources/CSmartBridge/*.c; do
        [[ -f "$cfile" ]] || continue
        obj="$OUT_DIR/$(basename "${cfile%.c}").o"
        clang -c -std=c11 -Wall -Wextra \
            -arch "$ARCH" \
            -isysroot "$SDK" \
            -mmacosx-version-min=13.0 \
            -I "$ROOT_DIR/Sources/CSmartBridge/include" \
            "$cfile" \
            -o "$obj"
        EXTRA_LINK_ARGS+=("$obj")
    done
    EXTRA_MODULE_ARGS+=(-I "$ROOT_DIR/Sources/CSmartBridge/include")
fi

swiftc \
    -parse-as-library \
    -emit-module \
    -emit-library \
    -module-name SysPaneCore \
    -target "${ARCH}-apple-macosx13.0" \
    -sdk "$SDK" \
    "${EXTRA_MODULE_ARGS[@]}" \
    "${CORE_SOURCES[@]}" \
    "${EXTRA_LINK_ARGS[@]}" \
    -o "$OUT_DIR/libSysPaneCore.dylib" \
    -emit-module-path "$OUT_DIR/SysPaneCore.swiftmodule" \
    -Xlinker -install_name -Xlinker "@rpath/libSysPaneCore.dylib"

swiftc \
    -target "${ARCH}-apple-macosx13.0" \
    -sdk "$SDK" \
    "${EXTRA_MODULE_ARGS[@]}" \
    -I "$OUT_DIR" \
    -L "$OUT_DIR" \
    -lSysPaneCore \
    -Xlinker -rpath -Xlinker "@executable_path" \
    "$ROOT_DIR/Sources/CoreSelfCheck/main.swift" \
    -o "$OUT_DIR/CoreSelfCheck"

"$OUT_DIR/CoreSelfCheck"
