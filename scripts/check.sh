#!/bin/bash
set -euo pipefail
mkdir -p build/proof
id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS-27-" in k for d in v if d["name"] in ("iPhone 17", "iPhone 18 Pro")))')
echo "Device: $id"
xcrun simctl boot "$id"
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" "$1"
bid=io.github.louisvuittonty.magpie
data=$(xcrun simctl get_app_container "$id" "$bid" data)
xcrun simctl status_bar "$id" override --time '9:41' --batteryState charged --batteryLevel 100 || true
xcrun simctl launch --stdout="$PWD/build/out" --stderr="$PWD/build/err" "$id" "$bid" -verify -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
trap 'tail -60 build/err || true; xcrun simctl io "$id" screenshot build/proof/last.png || true' EXIT
python3 -u Tests/check.py "$id" "$data" | tee build/proof/validation.txt
