import Foundation

public struct FailoverSettings: Equatable, Sendable {
    public static let checkIntervals = 1...3600
    public static let failureThresholds = 1...100
    public static let stableTimes = 0...86400

    public var mainSSID: String
    public var fallbackSSID: String
    public var checkIntervalSeconds: Int
    public var failuresBeforeFailover: Int
    public var autoSwitchBack: Bool
    public var stableTimeSeconds: Int
    public var notifyOnSwitch: Bool

    public init(
        mainSSID: String = "",
        fallbackSSID: String = "",
        checkIntervalSeconds: Int = 15,
        failuresBeforeFailover: Int = 3,
        autoSwitchBack: Bool = true,
        stableTimeSeconds: Int = 120,
        notifyOnSwitch: Bool = true
    ) {
        self.mainSSID = mainSSID
        self.fallbackSSID = fallbackSSID
        self.checkIntervalSeconds = checkIntervalSeconds
        self.failuresBeforeFailover = failuresBeforeFailover
        self.autoSwitchBack = autoSwitchBack
        self.stableTimeSeconds = stableTimeSeconds
        self.notifyOnSwitch = notifyOnSwitch
    }

    public var validationError: SettingsValidationError? {
        if mainSSID.isEmpty || fallbackSSID.isEmpty { return .missingNetwork }
        if mainSSID == fallbackSSID { return .duplicateNetworks }
        if !Self.checkIntervals.contains(checkIntervalSeconds)
            || !Self.failureThresholds.contains(failuresBeforeFailover)
            || !Self.stableTimes.contains(stableTimeSeconds) {
            return .invalidTiming
        }
        return nil
    }
}

public enum SettingsValidationError: LocalizedError, Equatable {
    case missingNetwork
    case duplicateNetworks
    case invalidTiming

    public var errorDescription: String? {
        switch self {
        case .missingNetwork:
            "Choose or enter both network names."
        case .duplicateNetworks:
            "The main network and fallback hotspot must be different."
        case .invalidTiming:
            "Enter a check interval of 1–3600 seconds, 1–100 failed rounds, and a stable time of 0–86400 seconds."
        }
    }
}

public struct SettingsStore {
    private let defaults: UserDefaults
    private let key = "failoverSettings"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> FailoverSettings {
        let values = defaults.dictionary(forKey: key) ?? [:]
        var settings = FailoverSettings()
        settings.mainSSID = values["mainSSID"] as? String ?? defaults.string(forKey: "mainSSID") ?? ""
        settings.fallbackSSID = values["fallbackSSID"] as? String ?? defaults.string(forKey: "hotspotSSID") ?? ""
        if let interval = values["checkIntervalSeconds"] as? Int, FailoverSettings.checkIntervals.contains(interval) {
            settings.checkIntervalSeconds = interval
        }
        if let failures = values["failuresBeforeFailover"] as? Int, FailoverSettings.failureThresholds.contains(failures) {
            settings.failuresBeforeFailover = failures
        }
        if let stableTime = values["stableTimeSeconds"] as? Int, FailoverSettings.stableTimes.contains(stableTime) {
            settings.stableTimeSeconds = stableTime
        }
        settings.autoSwitchBack = values["autoSwitchBack"] as? Bool ?? settings.autoSwitchBack
        settings.notifyOnSwitch = values["notifyOnSwitch"] as? Bool ?? settings.notifyOnSwitch
        return settings
    }

    public func save(_ settings: FailoverSettings) throws(SettingsValidationError) {
        if let error = settings.validationError {
            throw error
        }
        defaults.set([
            "mainSSID": settings.mainSSID,
            "fallbackSSID": settings.fallbackSSID,
            "checkIntervalSeconds": settings.checkIntervalSeconds,
            "failuresBeforeFailover": settings.failuresBeforeFailover,
            "autoSwitchBack": settings.autoSwitchBack,
            "stableTimeSeconds": settings.stableTimeSeconds,
            "notifyOnSwitch": settings.notifyOnSwitch,
        ], forKey: key)
    }
}
