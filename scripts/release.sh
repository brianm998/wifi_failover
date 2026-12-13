#!/bin/bash
# Signing credentials must stay out of shell traces, even when invoked with bash -x.
set +x
set -euo pipefail

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

if [[ $# -ne 1 ]]; then
    die "Usage: $0 --dmg"
fi
case "$1" in
    --dmg) ;;
    *) die "Usage: $0 --dmg" ;;
esac

dry_run=false
case "${DRY_RUN:-}" in
    true|1) dry_run=true ;;
esac

required_inputs=(VERSION BUILD_NUMBER)
if ! "$dry_run"; then
    required_inputs+=(
        APPLE_CERTIFICATE_P12_BASE64 APPLE_CERTIFICATE_PASSWORD KEYCHAIN_PASSWORD
        APPLE_TEAM_ID APPLE_API_KEY_P8_BASE64 APPLE_API_KEY_ID APPLE_API_ISSUER_ID
    )
fi
missing=()
for name in "${required_inputs[@]}"; do
    if [[ -z "${!name:-}" ]]; then
        missing+=("$name")
    fi
done
if (( ${#missing[@]} )); then
    die "Missing required environment variables: ${missing[*]}"
fi

cd "$(dirname "$0")/.."
plist=Resources/Info.plist
plist_version="$(plutil -extract CFBundleShortVersionString raw -o - "$plist")"
[[ "$plist_version" == "$VERSION" ]] ||
    die "VERSION ($VERSION) must match CFBundleShortVersionString ($plist_version) in $plist."

work="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/wifi-failover-release.XXXXXX")"
keychain=
old_keychains=()
restore_keychains=false
restore_plist=false
cleanup() {
    local status=$?
    if "$restore_plist"; then
        cp -p "$work/Info.plist" "$plist" || status=1
    fi
    if "$restore_keychains"; then
        security list-keychains -d user -s ${old_keychains[@]+"${old_keychains[@]}"} || status=1
    fi
    if [[ -n "$keychain" ]]; then
        security delete-keychain "$keychain" || status=1
    fi
    rm -rf "$work" || status=1
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

logs=dist/logs
mkdir -p "$logs"
cp -p "$plist" "$work/Info.plist"
restore_plist=true
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$plist"
xcodegen generate

decode_secret() {
    (umask 077; printf '%s' "$1" | base64 -D > "$2")
}

if "$dry_run"; then
    signing_args=(CODE_SIGNING_ALLOWED=NO)
else
    p12="$work/certificate.p12"
    api_key="$work/AuthKey.p8"
    decode_secret "$APPLE_CERTIFICATE_P12_BASE64" "$p12" ||
        die "Could not decode APPLE_CERTIFICATE_P12_BASE64."
    decode_secret "$APPLE_API_KEY_P8_BASE64" "$api_key" ||
        die "Could not decode APPLE_API_KEY_P8_BASE64."

    # Xcode's signing and export steps discover identities in the user search list.
    keychain_list="$(security list-keychains -d user)"
    while IFS= read -r path; do
        [[ -z "$path" ]] || old_keychains+=("$path")
    done < <(printf '%s\n' "$keychain_list" | sed 's/^[[:space:]]*"//; s/"[[:space:]]*$//')

    keychain="$work/release.keychain-db"
    security create-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
    security set-keychain-settings -lut 21600 "$keychain"
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
    security import "$p12" -k "$keychain" -P "$APPLE_CERTIFICATE_PASSWORD" \
        -T /usr/bin/codesign -T /usr/bin/security
    rm -f "$p12"
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s \
        -k "$KEYCHAIN_PASSWORD" "$keychain" >/dev/null
    restore_keychains=true
    security list-keychains -d user -s "$keychain" ${old_keychains[@]+"${old_keychains[@]}"}

    identities="$(security find-identity -v -p codesigning "$keychain")"
    identity_line="$(printf '%s\n' "$identities" | awk -v suffix="($APPLE_TEAM_ID)\"" '
        /"Developer ID Application: / && substr($0, length($0) - length(suffix) + 1) == suffix {
            print
            exit
        }
    ')"
    [[ -n "$identity_line" ]] ||
        die "No Developer ID Application signing identity found for team $APPLE_TEAM_ID."
    identity="$(awk '{print $2}' <<< "$identity_line")"
    identity_name="${identity_line#*\"}"
    identity_name="${identity_name%\"}"
    signing_args=(
        "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" CODE_SIGN_STYLE=Manual
        "CODE_SIGN_IDENTITY=$identity_name" OTHER_CODE_SIGN_FLAGS=--timestamp
    )
    notary_args=(--key "$api_key" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
fi

notarize() {
    local artifact="$1" label="$2" result errors status submission_id
    local submitted=true
    result="$logs/notary-$label.json"
    errors="$logs/notary-$label-stderr.log"
    rm -f "$logs/notary-$label-details.log"
    printf 'Notarizing %s\n' "$(basename "$artifact")"
    xcrun notarytool submit "$artifact" "${notary_args[@]}" --wait --output-format json \
        > "$result" 2> "$errors" || submitted=false
    cat "$errors" >&2

    status="$(plutil -extract status raw -o - "$result" 2>/dev/null)" || status=unknown
    if [[ "$status" == Accepted ]]; then
        "$submitted" || die "notarytool submit failed for $artifact."
        return
    fi
    cat "$result" >&2
    submission_id="$(plutil -extract id raw -o - "$result" 2>/dev/null)" || submission_id=
    if [[ -n "$submission_id" ]]; then
        xcrun notarytool log "$submission_id" "${notary_args[@]}" 2>&1 |
            tee "$logs/notary-$label-details.log" >&2 || true
    fi
    die "Notarization of $artifact ended with status $status."
}

archive="$work/WiFiFailover.xcarchive"
xcodebuild -project WiFiFailover.xcodeproj -scheme WiFiFailover \
    -configuration Release -destination 'generic/platform=macOS' \
    -archivePath "$archive" -derivedDataPath "$work/DerivedData" \
    -disableAutomaticPackageResolution -skipPackageUpdates \
    "${signing_args[@]}" archive 2>&1 | tee "$logs/xcodebuild-archive.log"

app_name="Wi-Fi Failover.app"
staging="$work/staging"
mkdir "$staging"
app="$staging/$app_name"
if "$dry_run"; then
    ditto "$archive/Products/Applications/$app_name" "$app"
else
    export_options="$work/ExportOptions.plist"
    plutil -create xml1 "$export_options"
    plutil -insert method -string developer-id "$export_options"
    plutil -insert teamID -string "$APPLE_TEAM_ID" "$export_options"
    plutil -insert signingStyle -string manual "$export_options"
    plutil -insert signingCertificate -string "$identity" "$export_options"
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
        -exportOptionsPlist "$export_options" 2>&1 | tee "$logs/xcodebuild-export.log"
    ditto "$work/export/$app_name" "$app"
    ditto -c -k --keepParent "$app" "$work/WiFiFailover.zip"
    notarize "$work/WiFiFailover.zip" app
    xcrun stapler staple "$app" 2>&1 | tee "$logs/stapler-app.log"
fi

ln -s /Applications "$staging/Applications"
dmg_name="WiFiFailover-$VERSION.dmg"
dmg="$work/$dmg_name"
hdiutil create -volname "Wi-Fi Failover" -srcfolder "$staging" -format UDZO "$dmg"
if ! "$dry_run"; then
    codesign --sign "$identity" --keychain "$keychain" --timestamp "$dmg"
    notarize "$dmg" dmg
    xcrun stapler staple "$dmg" 2>&1 | tee "$logs/stapler-dmg.log"
fi
mv -f "$dmg" "dist/$dmg_name"
printf 'Created dist/%s\n' "$dmg_name"
