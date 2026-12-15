#!/bin/bash
set -euo pipefail
sdk=$1
if ! command -v xcodegen >/dev/null; then
  export HOMEBREW_NO_AUTO_UPDATE=1
  brew install xcodegen
fi
cat LICENSE build/core/THIRD_PARTY_NOTICES > App/Licenses.txt
xcodegen generate
product="$PWD/build/products"
flags=(CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=)
if [[ "$sdk" == iphonesimulator ]]; then flags=(CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-); fi
xcodebuild -project Magpie.xcodeproj -target Magpie -configuration Release -sdk "$sdk" \
  -quiet ARCHS=arm64 ONLY_ACTIVE_ARCH=YES "${flags[@]}" \
  CONFIGURATION_BUILD_DIR="$product" build
app="$product/Magpie.app"
plutil -p "$app/Info.plist"
xcrun vtool -show-build "$app/Magpie"
if [[ "$sdk" == iphoneos ]]; then
  test ! -e "$app/_CodeSignature"
  test ! -e "$app/embedded.mobileprovision"
  test -f "$app/Assets.car"
  test -f "$app/Licenses.txt"
  mkdir -p build/Payload
  cp -R "$app" build/Payload/
  (cd build && zip -qry Magpie_1.0.0_unsigned.ipa Payload && shasum -a 256 *.ipa)
else
  bash scripts/check.sh "$app"
fi
