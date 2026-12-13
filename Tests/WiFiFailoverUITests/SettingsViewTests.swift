import SwiftUI
import Testing
import WiFiFailoverCore
import WiFiFailoverUI

@MainActor
struct SettingsViewTests {
    @Test(arguments: [FailoverSettings(), FailoverSettings(mainSSID: "Home", fallbackSSID: "Phone")])
    func settingsRenderOffscreen(_ settings: FailoverSettings) throws {
        let view = SettingsView(
            settings: settings,
            save: { _ in Issue.record("Offscreen rendering should never save settings.") },
            canDiscoverNetworks: settings.validationError == nil,
            knownNetworks: { ["Home", "Phone"] },
            scanNetworks: { ["Nearby"] },
            launchAtLogin: .constant(false)
        )
        let renderer = ImageRenderer(content: view)
        let image = try #require(renderer.cgImage)

        #expect(image.width >= 580)
        #expect(image.height > 0)
    }
}
