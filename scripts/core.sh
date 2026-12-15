#!/bin/bash
set -euo pipefail
sdk=$1
case "$sdk" in
    iphoneos) target=arm64-apple-ios27.0 ;;
    iphonesimulator) target=arm64-apple-ios27.0-simulator ;;
    *) exit 1 ;;
esac
export GOOS=ios GOARCH=arm64 CGO_ENABLED=1
export CC="$(xcrun -sdk "$sdk" -f clang)" CXX="$(xcrun -sdk "$sdk" -f clang++)"
export SDKROOT="$(xcrun --sdk "$sdk" --show-sdk-path)"
export CGO_CFLAGS="-isysroot $SDKROOT -target $target -O2" CGO_LDFLAGS="-isysroot $SDKROOT -target $target"
export CGO_CXXFLAGS="$CGO_CFLAGS"
mkdir -p "build/$sdk"
cd build/core
go build -mod=readonly -trimpath -tags nogui -buildmode=c-archive -ldflags='-s -w' -o "../$sdk/libMagpie.a" ./iosbridge
ls -lh "../$sdk/"libMagpie.*
