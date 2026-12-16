#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

product=WiFiFailoverApp
app="build/Wi-Fi Failover.app"
sign_options=(--force --sign -)

if [[ "${1:-}" == "--sandboxed" && $# == 1 ]]; then
    app="build/Wi-Fi Failover (Sandboxed).app"
    sign_options+=(--entitlements scripts/spike/sandbox.entitlements)
elif [[ $# != 0 ]]; then
    printf 'Usage: %s [--sandboxed]\n' "$0" >&2
    exit 2
fi

swift build --configuration release --product "$product"
bin_dir="$(swift build --configuration release --show-bin-path)"

mkdir -p build
staging="$(mktemp -d 'build/bundle.XXXXXX')"
trap 'rm -rf "$staging"' EXIT
staged_app="$staging/${app##*/}"

mkdir -p "$staged_app/Contents/MacOS"
cp "$bin_dir/$product" "$staged_app/Contents/MacOS/$product"
cp Resources/Info.plist "$staged_app/Contents/Info.plist"
if [[ "${1:-}" == "--sandboxed" ]]; then
    plutil -replace CFBundleIdentifier -string com.brianm998.WiFiFailover.sandboxprobe "$staged_app/Contents/Info.plist"
fi
codesign "${sign_options[@]}" "$staged_app"

rm -rf "$app"
mv "$staged_app" "$app"
printf 'Built %s\n' "$app"
