# Releasing Wi-Fi Failover

## Start a release

The [MASON release train](../.mason/release.toml) is named `wifi_failover`.
The release version is the three-part `CFBundleShortVersionString` in
[`Resources/Info.plist`](../Resources/Info.plist). MASON allocates an increasing
build number for the train and creates tag `v{version}-{build}`, for example
`v0.1.0-1`. The release script uses that build number for `CFBundleVersion`
during packaging and restores the source plist when it exits.

Start a build from the Wi-Fi Failover release train in the MASON monitor or
from the command line.

```sh
mason release start wifi_failover
```

MASON checks the release gates, creates the private GitHub draft and its
release notes, and pushes the tag that triggers the Release workflow. Follow
the build in the monitor. The train expects `WiFiFailover-{version}.dmg` on the
draft before it reports `ready`.

A nightly schedule would live in the project's machine-local MASON
registration. Check the monitor for any registered time. The repository
defines no nightly trigger.

## Dry run on GitHub

In GitHub Actions, open **Release**, select **Run workflow**, and choose the
ref to test. Supply a numeric **build** (for example, `0`) and leave **dry_run**
enabled. Leave **version** blank to use the plist value, or enter that same
value explicitly. Download the unsigned DMG from the run's `dmg` artifact.
The dry run skips signing, notarization, and the draft upload.

## Workflow jobs

| Job | Result |
| --- | --- |
| `prepare` | Validates the version against the plist, resolves the build number, tag, and dry-run flag, and checks the Apple secrets for a signed run. |
| `ci` | Runs the reusable CI workflow, which builds and tests the Swift package on macOS. |
| `dmg` | Builds `WiFiFailover-{version}.dmg` as the `dmg` artifact. On a release run it signs the unsandboxed app and DMG with Developer ID, notarizes both, and staples their tickets. If the job fails, it uploads available logs as `release-logs`. |
| `upload` | Verifies the tag's GitHub release is a draft and attaches the DMG to it. This job is skipped on a dry run. |

The [Release workflow](../.github/workflows/release.yml) currently ships the
DMG. The sandboxed [`AppStore` configuration](../project.yml) is in place.
The planned TestFlight job will upload a signed App Store build to App Store
Connect when the workflow and MASON destination are wired up.

## Owner publication steps

MASON handles private delivery. The owner performs both public steps.

1. Once the train reports `ready`, open the matching draft in GitHub Releases.
   Verify the tag, notes, and DMG, then select **Publish release**.
2. Once TestFlight delivery is available, wait for Apple to process the upload.
   In App Store Connect, select the matching version and build number for the
   Mac app version, complete the required listing and review information, and
   submit it for App Store review. Use the version's release settings to
   control when it goes live after approval.

## Signing credentials

The train checks for these repository secrets before a release. GitHub Actions
supplies its own job token for attaching the DMG to the draft.

| Secret | Purpose |
| --- | --- |
| `APPLE_CERTIFICATE_P12_BASE64` | Base64-encoded Developer ID Application certificate and private key. |
| `APPLE_CERTIFICATE_PASSWORD` | Password for importing the PKCS#12 file. |
| `KEYCHAIN_PASSWORD` | Password for the temporary signing keychain on the runner. |
| `APPLE_TEAM_ID` | Apple Developer team that owns the signing identity. |
| `APPLE_API_KEY_P8_BASE64` | Base64-encoded App Store Connect API private key used by `notarytool`. |
| `APPLE_API_KEY_ID` | ID of that API key. |
| `APPLE_API_ISSUER_ID` | Issuer ID of the App Store Connect API key. |

The App Store Connect API key needs the **Admin** role when used for App Store
cloud signing.

## Failed or unconfirmed builds

Find the build by its tag in the MASON monitor and open the corresponding
GitHub Actions run.

| MASON outcome | What to do |
| --- | --- |
| `failed-before-upload` | Fix the failure in the gate or job log. MASON removes any tag and draft it created and reverts the release bump if one was made. Start another build of the same version with the next build number. |
| `failed-after-upload` | Check which uploads reached their destinations. MASON keeps the tag and marks the draft failed. Retry the failed jobs for the same tag and draft when the provider supports it. If a rerun is unavailable, start another build of the same version with the next build number. |
| `unconfirmed` | Keep the tag and draft while checking the existing Actions run and its destinations. Resume watching the same tag in MASON so it can confirm the outcome before you start another build. |

For notarization failures, download the `release-logs` artifact from the DMG job
or look in `dist/logs/` for a local run. The `notary-app.json` and
`notary-dmg.json` files record the respective submissions. Check the matching
`notary-*-stderr.log` and, when available, `notary-*-details.log` for Apple's
diagnostics. To retrieve the full log by submission ID, use the same App Store
Connect API credentials that submitted it.

```sh
xcrun notarytool log "$submission_id" --key "$api_key_path" \
  --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID"
```

## Local builds

Use a Mac with Xcode 26 or later and XcodeGen. Run the commands from the
repository root.

```sh
make dmg
```

This calls [`scripts/release.sh --dmg`](../scripts/release.sh) with
`DRY_RUN=1`, the version from the plist, and `BUILD_NUMBER=0`. It leaves an
unsigned DMG in `dist/`. To reproduce signed DMG packaging locally, provide
the signing credentials listed above, set `VERSION` to the plist version and
`BUILD_NUMBER` to the build being reproduced, and run
`DRY_RUN=0 scripts/release.sh --dmg`. This mode contacts Apple's notarization
service and leaves the signed DMG in `dist/`. Draft upload runs in GitHub
Actions.

Local App Store packaging is planned as a `scripts/release.sh --appstore` dry
run. The script currently accepts `--dmg` only. You can check the App Store
configuration by creating an unsigned archive.

```sh
make project
xcodebuild -project WiFiFailover.xcodeproj -scheme WiFiFailover \
  -configuration AppStore -destination 'generic/platform=macOS' \
  -archivePath build/WiFiFailover-AppStore.xcarchive \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  CODE_SIGNING_ALLOWED=NO archive
```

For on-device validation of Wi-Fi association and Keychain access, see the
[sandbox probe procedure](sandbox-spike.md).
