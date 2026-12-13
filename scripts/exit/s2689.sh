#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."

derived_data="$(mktemp -d "${TMPDIR:-/tmp}/wifi-failover-xcode.XXXXXX")"
trap 'rm -rf "$derived_data"' EXIT

make project
for configuration in Release AppStore; do
    xcodebuild -project WiFiFailover.xcodeproj -scheme WiFiFailover \
        -configuration "$configuration" -destination 'generic/platform=macOS' \
        -derivedDataPath "$derived_data" -disableAutomaticPackageResolution \
        CODE_SIGNING_ALLOWED=NO build

    contents="$derived_data/Build/Products/$configuration/Wi-Fi Failover.app/Contents"
    plist="$contents/Info.plist"
    executable="$(plutil -extract CFBundleExecutable raw -o - "$plist")"
    architectures="$(/usr/bin/lipo -archs "$contents/MacOS/$executable")"
    printf '%s architectures: %s\n' "$configuration" "$architectures"
    [[ "$architectures" == 'arm64 x86_64' || "$architectures" == 'x86_64 arm64' ]]
    [[ "$(plutil -extract LSApplicationCategoryType raw -o - "$plist")" == public.app-category.utilities ]]
    [[ "$(plutil -extract ITSAppUsesNonExemptEncryption raw -o - "$plist")" == false ]]
    plutil -lint -- "$contents/Resources/PrivacyInfo.xcprivacy"
done

make app
