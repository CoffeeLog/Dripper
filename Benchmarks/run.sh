#!/bin/bash
set -euo pipefail
work=$(mktemp -d)
for package in "$@"; do
    swift build -c release --package-path "$package"
    lib=$(swift build -c release --package-path "$package" --show-bin-path)
    swiftc -swift-version 6 -O -whole-module-optimization -parse-as-library -target arm64-apple-macosx14.0 \
        -I "$lib" -L "$lib" -lDripper "$(dirname "$0")/Station.swift" -o "$work/bench"
    echo "$package (create_ns, pour_ns, read_ns, live_blocks, live_bytes, bytes_with_storage)"
    "$work/bench"
    [[ "${REFRESH:-0}" == 1 ]] || continue
    swiftc -swift-version 6 -O -whole-module-optimization -parse-as-library -target arm64-apple-macosx14.0 \
        -I "$lib" -L "$lib" -lDripper "$(dirname "$0")/Refresh.swift" -o "$work/refresh"
    echo "$package (serial_1000_ms, replace_1000_ms)"
    "$work/refresh"
done
