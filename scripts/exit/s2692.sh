#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."

scratch="$(mktemp -d "${TMPDIR:-/tmp}/wifi-failover-icon.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

check_png_sizes() {
    local directory="$1" points scale pixels png dimensions
    for points in 16 32 128 256 512; do
        for scale in 1 2; do
            pixels=$((points * scale))
            png="$directory/icon_${points}x${points}@${scale}x.png"
            dimensions="$(sips -g pixelWidth -g pixelHeight "$png")"
            if [[ "$dimensions" != *"pixelWidth: $pixels"$'\n  '"pixelHeight: $pixels" ]]; then
                printf 'Expected a %s×%s PNG:\n%s\n' "$pixels" "$pixels" "$dimensions" >&2
                return 1
            fi
        done
    done
    printf 'Verified all 10 PNG dimensions in %s\n' "$directory"
}

check_png_sizes Resources/Assets.xcassets/AppIcon.appiconset
swift scripts/generate_icon.swift "$scratch/AppIcon.appiconset"
check_png_sizes "$scratch/AppIcon.appiconset"

make project
xcodebuild -project WiFiFailover.xcodeproj -scheme WiFiFailover \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$scratch/DerivedData" -disableAutomaticPackageResolution \
    CODE_SIGNING_ALLOWED=NO build

contents="$scratch/DerivedData/Build/Products/Release/Wi-Fi Failover.app/Contents"
if [[ -s "$contents/Resources/AppIcon.icns" ]]; then
    printf 'Release bundle contains AppIcon.icns\n'
else
    test -s "$contents/Resources/Assets.car"
    test "$(plutil -extract CFBundleIconName raw -o - "$contents/Info.plist")" = AppIcon
    printf 'Release bundle contains Assets.car and declares AppIcon\n'
fi
