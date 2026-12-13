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

## Requirements

- macOS 15 or later
- Xcode 26 or later (Swift 6)
- Join the hotspot once by hand, so its password is in your Keychain
- Allow Location Services when asked (macOS requires it to read Wi-Fi names)

## Build and test

```sh
make build   # swift build
make test    # swift test
```

## Status

Early development. Run `swift run WiFiFailoverApp` to open the Wi-Fi menu bar
item with the app name and Quit. Network monitoring and switching are planned.
