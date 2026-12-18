/// Keeps each Wi-Fi network's password, keyed by SSID. The real adapter uses the
/// app's own Keychain items; tests use an in-memory fake.
public protocol WiFiPasswordStore: Sendable {
    /// The saved password, or nil when none is saved.
    func password(for ssid: String) async throws -> String?
    /// Saves the password. Passing nil deletes the saved one.
    func setPassword(_ password: String?, for ssid: String) async throws
}
