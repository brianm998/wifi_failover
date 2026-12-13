#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."

make app sandbox-probe

app="build/Wi-Fi Failover.app"
probe="build/Wi-Fi Failover (Sandboxed).app"
entitlements="$(mktemp)"
trap 'rm -f "$entitlements"' EXIT

codesign --verify --strict "$app"
codesign --verify --strict "$probe"

test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = com.brianm998.WiFiFailover
test "$(plutil -extract CFBundleIdentifier raw "$probe/Contents/Info.plist")" = com.brianm998.WiFiFailover.sandboxprobe

codesign -d --entitlements - "$app" > "$entitlements"
test ! -s "$entitlements"

codesign -d --entitlements - "$probe" > "$entitlements"
for entitlement in com.apple.security.app-sandbox \
    com.apple.security.network.client com.apple.security.personal-information.location; do
    value="$(/usr/libexec/PlistBuddy -c "Print :$entitlement" "$entitlements")"
    test "$value" = true
    printf '%s = %s\n' "$entitlement" "$value"
done
