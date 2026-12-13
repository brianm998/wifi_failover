#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

product=WiFiFailoverApp
app="build/Wi-Fi Failover.app"

swift build --configuration release --product "$product"
bin_dir="$(swift build --configuration release --show-bin-path)"

mkdir -p build
staging="$(mktemp -d 'build/bundle.XXXXXX')"
trap 'rm -rf "$staging"' EXIT
staged_app="$staging/Wi-Fi Failover.app"

mkdir -p "$staged_app/Contents/MacOS"
cp "$bin_dir/$product" "$staged_app/Contents/MacOS/$product"
cp Resources/Info.plist "$staged_app/Contents/Info.plist"
codesign --force --sign - "$staged_app"

rm -rf "$app"
mv "$staged_app" "$app"
printf 'Built %s\n' "$app"
