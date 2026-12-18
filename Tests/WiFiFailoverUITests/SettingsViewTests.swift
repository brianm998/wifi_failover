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

    @Test(arguments: [true, false])
    func passwordRowsRenderOffscreen(saved: Bool) throws {
        let view = SettingsView(
            settings: FailoverSettings(mainSSID: "Home", fallbackSSID: "Phone"),
            save: { _ in },
            canDiscoverNetworks: false,
            knownNetworks: { [] },
            scanNetworks: { [] },
            launchAtLogin: .constant(false),
            rendersStaticControls: true,
            initialPasswordStatus: ["Home": saved, "Phone": saved]
        )
        let image = try #require(ImageRenderer(content: view).cgImage)
        #expect(image.height > 0)
    }

    @Test func typedPasswordIsSavedAndEmptyOneIsNot() async throws {
        let store = FakePasswordStore(["Home": "old"])
        try await SettingsView.commitPasswords(
            [(ssid: "Home", password: ""), (ssid: "Phone", password: "secret")],
            save: { try await store.setPassword($1, for: $0) }
        )
        #expect(try await store.password(for: "Home") == "old")
        #expect(try await store.password(for: "Phone") == "secret")
    }
}

actor FakePasswordStore: WiFiPasswordStore {
    private var values: [String: String]
    init(_ values: [String: String] = [:]) { self.values = values }
    func password(for ssid: String) async throws -> String? { values[ssid] }
    func setPassword(_ password: String?, for ssid: String) async throws { values[ssid] = password }
}
