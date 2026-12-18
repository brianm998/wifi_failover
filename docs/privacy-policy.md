---
title: Wi-Fi Failover Privacy Policy
---

# Wi-Fi Failover Privacy Policy

Wi-Fi Failover does not collect personal data, use analytics or advertising, or
send reports to the developer. You can use the app without an account.

## Settings and Wi-Fi access

The app saves your settings on your Mac. These include the main and fallback
Wi-Fi names you select, the connectivity check and switch timing, and your
notification preference. macOS manages the optional launch-at-login setting.

macOS requires Location Services permission to read Wi-Fi network names.
Wi-Fi Failover uses that permission to identify the connected network and
help you choose and join networks. It does not request or store your location
coordinates. The Wi-Fi names in your settings stay on your Mac.
For protected networks, it connects with passwords you enter in Settings. The app
keeps them only in its own macOS Keychain items on your Mac, and never in its
settings, files or logs.

## Internet connectivity checks

To tell whether the main connection reaches the internet, including when
checking whether it has recovered, Wi-Fi Failover sends HTTPS HEAD requests
to these addresses:

- Apple: `https://www.apple.com/library/test/success.html`
- Google: `https://www.gstatic.com/generate_204`

These requests have no body and do not include your Wi-Fi names, passwords,
location, or app settings. Apple and Google can see the source IP address
and standard request headers, as with other web requests. These checks are
the only requests the app sends over the internet.

For privacy questions, visit the [Wi-Fi Failover project on GitHub](https://github.com/brianm998/wifi_failover).
