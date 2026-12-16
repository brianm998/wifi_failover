import CoreWLAN
import Dispatch
import Foundation
import OSLog
import Security
import WiFiFailoverCore

actor CoreWLANController: WiFiController {
    // CoreWLAN scans, associations, and Keychain reads are blocking.
    private let queue = DispatchSerialQueue(label: "WiFiFailover.CoreWLAN")

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func currentSSID() async -> String? {
        CWWiFiClient.shared().interface()?.ssid()
    }

    func knownNetworkNames() -> [String] {
        guard let interface = CWWiFiClient.shared().interface() else { return [] }
        let profiles = interface.configuration()?.networkProfiles.array ?? []
        let savedNames = profiles.compactMap { ($0 as? CWNetworkProfile)?.ssid }
        return (savedNames + [interface.ssid()].compactMap { $0 }).filter { !$0.isEmpty }
    }

    func scanNetworkNames() throws -> [String] {
        try scanNetworks().compactMap(\.ssid).filter { !$0.isEmpty }
    }

    func scanNetworkCount() throws -> Int {
        try scanNetworks().count
    }

    private func scanNetworks() throws -> Set<CWNetwork> {
        try Task.checkCancellation()
        guard let interface = CWWiFiClient.shared().interface() else {
            throw JoinError.noInterface
        }
        return try interface.scanForNetworks(withSSID: nil)
    }

    func passwordLookupStatuses(for ssid: String) -> (user: OSStatus, system: OSStatus) {
        let ssidData = Data(ssid.utf8)
        func lookupStatus(in domain: CWKeychainDomain) -> OSStatus {
            var password: NSString?
            return CWKeychainFindWiFiPassword(domain, ssidData, &password)
        }
        return (lookupStatus(in: .user), lookupStatus(in: .system))
    }

    func join(ssid: String) async throws {
        try Task.checkCancellation()
        guard let interface = CWWiFiClient.shared().interface() else {
            throw JoinError.noInterface
        }
        if interface.ssid() == ssid { return }

        let networks = try interface.scanForNetworks(withName: ssid)
        guard let network = networks.filter({ $0.ssid == ssid }).max(by: {
            $0.rssiValue < $1.rssiValue
        }) else {
            Self.logger.error("Could not find \(ssid, privacy: .public) in the Wi-Fi scan")
            throw JoinError.networkNotFound(ssid)
        }
        try Task.checkCancellation()

        // Pass no password. macOS joins a network it already knows with the
        // password it stored itself. Reading that password here instead makes
        // macOS ask for an administrator password on every attempt, because the
        // System keychain only lets Apple's Wi-Fi daemon read it.
        do {
            try interface.associate(to: network, password: nil)
            Self.logger.notice("Joined \(ssid, privacy: .public)")
        } catch {
            let nsError = error as NSError
            Self.logger.error(
                "Could not join \(ssid, privacy: .public): \(nsError.domain, privacy: .public) \(nsError.code) \(nsError.localizedDescription, privacy: .public)"
            )
            throw error
        }
    }

    private static let logger = Logger(subsystem: "com.brianm998.WiFiFailover", category: "wifi")

    private enum JoinError: LocalizedError {
        case noInterface
        case networkNotFound(String)

        var errorDescription: String? {
            switch self {
            case .noInterface:
                "No Wi-Fi interface is available."
            case .networkNotFound(let ssid):
                "Could not find “\(ssid)” in the Wi-Fi scan."
            }
        }
    }
}
