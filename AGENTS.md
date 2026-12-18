# Notes for agents working on Wi-Fi Failover

## What this is
A macOS 15+ menu bar app (SwiftUI `MenuBarExtra`, no Dock icon). It keeps the
Mac on a preferred Wi-Fi network while that network really reaches the
internet, falls back to a phone hotspot when it doesn't, and switches back once
the main line has been stable for a set time.

## Layout
- `Sources/WiFiFailoverCore`: pure logic (connectivity checks, the switching
  state machine, settings). It must not touch CoreWLAN, the network or the UI
  directly. Those go behind protocols (e.g. `WiFiController`,
  `ConnectivityProbe`, `Clock`) so tests can use fakes.
- The app target (menu bar UI, settings window, real CoreWLAN / Network
  framework adapters) is added by the starter tasks.
- `Tests/`: Swift Testing (`import Testing`) unit tests.

## Commands
- Build: `make build` (`swift build`)
- Test: `make test` (`swift test`)

## Rules
- Tests must never change this Mac's Wi-Fi, reach the network, or show
  anything on screen. Use fakes for Wi-Fi, probes and time. Render any UI in
  tests offscreen (`ImageRenderer`). No XCUITest.
- "Main is down" means the internet is unreachable (several probes fail), not
  that the Wi-Fi association dropped. Use hysteresis so a flapping line doesn't
  make the app bounce between networks.
- Store Wi-Fi passwords only in the app's own Keychain items (generic password,
  service `com.brianm998.WiFiFailover.wifi`, account = SSID). Never put them in
  settings, UserDefaults, files or logs.
- The Developer ID DMG is unsandboxed. The Mac App Store build configuration
  uses App Sandbox. See the [sandbox spike](docs/sandbox-spike.md) for the
  on-device Wi-Fi and Keychain checks required for App Store distribution.
- Keep the deployment target at macOS 15 so the app builds on both Xcode 26
  (macOS 15) and Xcode 27 (macOS 27).

## Releases

The MASON train `wifi_failover` is defined in `.mason/release.toml` and reads the
release version from `CFBundleShortVersionString` in `Resources/Info.plist`.
CI alone sets `CFBundleVersion` from MASON's build number. Keep
`LSMinimumSystemVersion` two-part (for example, `15.0`).

## Filing work for the pipeline

If you file a task that already contains the plan (the files to change, the
approach and the acceptance criteria), mark it explored so the pipeline skips
its exploring step: pass `explored: true` to `file_proposal`, or `--explored` to
`mason task add`, or put `explored: true` in the task's front matter. Only do
this when the task body really is the plan. Run `mason help filing` for details.
