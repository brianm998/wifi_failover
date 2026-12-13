import CoreWLAN
import Dispatch
import Foundation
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
            throw JoinError.networkNotFound(ssid)
        }
        try Task.checkCancellation()

        let password = network.supportsSecurity(.none)
            ? nil
            : try savedPassword(for: network.ssidData ?? Data(ssid.utf8), ssid: ssid)
        try Task.checkCancellation()
        try interface.associate(to: network, password: password)
    }

    private func savedPassword(for ssidData: Data, ssid: String) throws -> String {
        let domains: [CWKeychainDomain] = [.user, .system]
        var lookupError: OSStatus?
        for domain in domains {
            var password: NSString?
            let status = CWKeychainFindWiFiPassword(domain, ssidData, &password)
            if status == errSecSuccess, let password { return password as String }
            if status != errSecSuccess && status != errSecItemNotFound {
                lookupError = lookupError ?? status
            }
        }
        if let lookupError {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(lookupError))
        }
        throw JoinError.noSavedPassword(ssid)
    }

    private enum JoinError: LocalizedError {
        case noInterface
        case networkNotFound(String)
        case noSavedPassword(String)

        var errorDescription: String? {
            switch self {
            case .noInterface:
                "No Wi-Fi interface is available."
            case .networkNotFound(let ssid):
                "Could not find “\(ssid)” in the Wi-Fi scan."
            case .noSavedPassword(let ssid):
                "No saved password for “\(ssid)”. Join it once using the macOS Wi-Fi menu."
            }
        }
    }
}
