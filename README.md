# Wi-Fi Failover

[![CI](https://github.com/brianm998/wifi_failover/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/brianm998/wifi_failover/actions/workflows/ci.yml)

A macOS menu bar app that keeps your Mac online when your main internet
connection is flaky.

You choose two Wi-Fi networks:

- **Main**: your home router, used whenever it really reaches the internet.
- **Fallback**: a phone's personal hotspot, used while the main line is down.

The app checks the internet often, not just the Wi-Fi signal, because a dead
cable line usually leaves the router's Wi-Fi up. When the main connection
stops reaching the internet, it joins the hotspot. When the main line has been
healthy again for a while (2 minutes by default), it switches back. The menu
bar icon always shows which network is in use and how it is doing.

## Download

Download `WiFiFailover-<version>.dmg` from [GitHub Releases](https://github.com/brianm998/wifi_failover/releases).
Open the DMG and drag Wi-Fi Failover into Applications. The Mac App Store link
will be added here when the listing is live.

For release operators, see the [release runbook](docs/releasing.md).

## Requirements

- macOS 15 or later
- Xcode 26 or later (Swift 6)
- Join the hotspot once by hand, so its password is in your Keychain
- Allow Location Services when asked (macOS requires it to read Wi-Fi names)

## Build and test

```sh
make build   # swift build
make test    # swift test
make app     # creates build/Wi-Fi Failover.app
```

## Status

Open `build/Wi-Fi Failover.app` to use the menu bar item and grant Location
Services. Enter the main and hotspot network names in the app's Settings to
start monitoring. While on the hotspot, recovery checks briefly rejoin the
main network to test its internet connection.

### Check a real Wi-Fi switch by hand

1. On a Mac with Wi-Fi, join the target hotspot in the macOS Wi-Fi menu to
   save its password. Reconnect to your main network and keep the hotspot
   available.
2. Build with `make app`, quit any running copy, and launch the bundle with
   `open "build/Wi-Fi Failover.app" --args --join-ssid "Your Hotspot Name"`.
3. Deny the first-launch Location Services request and verify that the app menu
   directs you to Location Services in System Settings. Enable access there.
4. Select **Join Your Hotspot Name** in the app menu. If Keychain asks for
   access to the saved Wi-Fi item, allow it. Verify that the app reports
   success and the macOS Wi-Fi menu shows the hotspot as the current network.
