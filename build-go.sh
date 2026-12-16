#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-simulator}" in
    simulator|iphonesimulator) sdk=iphonesimulator; suffix=-simulator ;;
    device|iphoneos) sdk=iphoneos; suffix= ;;
    *) echo "usage: $0 [simulator|device]" >&2; exit 2 ;;
esac
dest="ios/Generated/$sdk"
mkdir -p "$dest"
SDKROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" \
GOOS=ios GOARCH=arm64 CGO_ENABLED=1 \
CC="$(xcrun --sdk "$sdk" --find clang) -target arm64-apple-ios18.0$suffix" \
go build -trimpath -tags nolocalllm -buildmode=c-archive -o "$dest/libaegirsodessy.a" .
