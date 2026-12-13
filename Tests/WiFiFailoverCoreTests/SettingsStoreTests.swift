import Foundation
import Testing
import WiFiFailoverCore

struct SettingsStoreTests {
    @Test func loadsDefaults() throws {
        let defaults = try #require(InMemoryDefaults(suiteName: UUID().uuidString))
        let settings = SettingsStore(defaults: defaults).load()

        #expect(settings.mainSSID.isEmpty)
        #expect(settings.fallbackSSID.isEmpty)
        #expect(settings.checkIntervalSeconds == 15)
        #expect(settings.failuresBeforeFailover == 3)
        #expect(settings.autoSwitchBack)
        #expect(settings.stableTimeSeconds == 120)
        #expect(settings.notifyOnSwitch)
    }

    @Test func roundTripsAllPreferences() throws {
        let defaults = try #require(InMemoryDefaults(suiteName: UUID().uuidString))
        let settings = FailoverSettings(
            mainSSID: "Home",
            fallbackSSID: "Chris’s Phone ",
            checkIntervalSeconds: 20,
            failuresBeforeFailover: 5,
            autoSwitchBack: false,
            stableTimeSeconds: 180,
            notifyOnSwitch: false
        )

        try SettingsStore(defaults: defaults).save(settings)
        #expect(SettingsStore(defaults: defaults).load() == settings)
    }

    @Test func rejectsInvalidSettingsWithoutReplacingSavedValues() throws {
        let defaults = try #require(InMemoryDefaults(suiteName: UUID().uuidString))
        let store = SettingsStore(defaults: defaults)
        let settings = FailoverSettings(mainSSID: "Home", fallbackSSID: "Phone")
        try store.save(settings)

        var invalid = settings
        invalid.fallbackSSID = invalid.mainSSID
        #expect(throws: SettingsValidationError.duplicateNetworks) { try store.save(invalid) }
        invalid.fallbackSSID = ""
        #expect(throws: SettingsValidationError.missingNetwork) { try store.save(invalid) }
        invalid.fallbackSSID = "Phone"
        invalid.checkIntervalSeconds = 0
        #expect(throws: SettingsValidationError.invalidTiming) { try store.save(invalid) }
        #expect(store.load() == settings)
    }

    @Test func readsNetworkNamesSavedByEarlierVersions() throws {
        let defaults = try #require(InMemoryDefaults(suiteName: UUID().uuidString))
        defaults.set("Home", forKey: "mainSSID")
        defaults.set("Phone", forKey: "hotspotSSID")
        let store = SettingsStore(defaults: defaults)

        #expect(store.load() == FailoverSettings(mainSSID: "Home", fallbackSSID: "Phone"))
        try store.save(.init(mainSSID: "Office", fallbackSSID: "Phone"))
        #expect(store.load().mainSSID == "Office")
    }
}

private final class InMemoryDefaults: UserDefaults, @unchecked Sendable {
    private let domain = UUID().uuidString

    deinit {
        removeVolatileDomain(forName: domain)
    }

    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        volatileDomain(forName: domain)[defaultName] as? [String: Any]
    }

    override func string(forKey defaultName: String) -> String? {
        volatileDomain(forName: domain)[defaultName] as? String
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        var values = volatileDomain(forName: domain)
        values[defaultName] = value
        removeVolatileDomain(forName: domain)
        setVolatileDomain(values, forName: domain)
    }
}
