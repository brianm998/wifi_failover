public protocol WiFiController: Sendable {
    func currentSSID() async -> String?

    /// Returns once the Mac is associated with the requested network.
    func join(ssid: String) async throws
}

/// Checks internet reachability through the main SSID while the engine is on
/// fallback. If the check temporarily changes networks, it restores fallback
/// before returning. The result must reflect connectivity through main.
public protocol MainLineChecker: Sendable {
    func checkMainLine(ssid: String) async -> Health
}
