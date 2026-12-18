import Testing
import WiFiFailoverCore

private actor MemoryPasswordStore: WiFiPasswordStore {
    private var values: [String: String] = [:]
    func password(for ssid: String) async throws -> String? { values[ssid] }
    func setPassword(_ password: String?, for ssid: String) async throws { values[ssid] = password }
}

struct WiFiPasswordStoreTests {
    @Test func setReadOverwriteAndDelete() async throws {
        let store = MemoryPasswordStore()
        #expect(try await store.password(for: "Home") == nil)
        try await store.setPassword("one", for: "Home")
        #expect(try await store.password(for: "Home") == "one")
        try await store.setPassword("two", for: "Home")
        #expect(try await store.password(for: "Home") == "two")
        try await store.setPassword(nil, for: "Home")
        #expect(try await store.password(for: "Home") == nil)
    }
}
