# App Sandbox Wi-Fi probe

Use the App Store Connect owner-action task to track this manual check. Run both
bundles on the same Mac with Wi-Fi and Location Services enabled. Join the
hotspot once in the macOS Wi-Fi menu to save its password, then reconnect to the
main network. Keep the hotspot available throughout the check.

## Build and verify the signature

```sh
make app
make sandbox-probe
codesign -d --entitlements - "build/Wi-Fi Failover (Sandboxed).app"
```

The sandboxed bundle has identifier
`com.brianm998.WiFiFailover.sandboxprobe`. Its ad-hoc signature should show
`com.apple.security.app-sandbox`, `com.apple.security.network.client`, and
`com.apple.security.personal-information.location` set to true.

## Run the probe

Quit any running copies of Wi-Fi Failover. Replace `<hotspot>` with the same
saved hotspot name in each command. Allow the Location Services prompt for each
bundle if asked, and allow any Keychain prompt for the saved Wi-Fi item. The
probe proceeds after the initial location decision or after 60 seconds. If the
location prompt times out, resolve it and repeat the run.

First run each bundle without association. Record the report from the alert and
dismiss it to quit the probe.

```sh
open "build/Wi-Fi Failover.app" --args --sandbox-probe "<hotspot>"
open "build/Wi-Fi Failover (Sandboxed).app" --args --sandbox-probe "<hotspot>"
```

Then test the existing join path. Start on the main Wi-Fi network before **each**
run so the app attempts association. Verify the result in the macOS Wi-Fi menu.

```sh
open "build/Wi-Fi Failover.app" --args --sandbox-probe "<hotspot>" --join-ssid
open "build/Wi-Fi Failover (Sandboxed).app" --args --sandbox-probe "<hotspot>" --join-ssid
```

To retrieve the reports, run this command within five minutes and look for the
`sandbox-probe` category.

```sh
log show --predicate 'subsystem == "com.brianm998.WiFiFailover"' --last 5m
```

| Observation | Unsandboxed | Sandboxed |
| --- | --- | --- |
| `APP_SANDBOX_CONTAINER_ID` present or absent | | |
| Current SSID available or nil | | |
| Scan count or error domain and code | | |
| User Keychain OSStatus | | |
| System Keychain OSStatus | | |
| Join result or error domain and code | | |
| macOS Wi-Fi menu confirms hotspot after join | | |

## Release decision

- Drop the App Store build if the sandbox blocks the required Wi-Fi operations.
- The “never store Wi-Fi passwords” rule has been lifted for both builds. The
  app keeps its own copy of each network's password in its own Keychain item
  and passes it when it joins, because macOS does not let the app use the
  password it saved itself. Verify association with the supplied password.
