import Foundation

struct SandboxProbe {
    let ssid: String?
    let joinSSID: String?

    init?(arguments: ArraySlice<String>) {
        guard let probeOption = arguments.firstIndex(of: "--sandbox-probe") else { return nil }
        func value(after option: ArraySlice<String>.Index) -> String? {
            guard let value = arguments[arguments.index(after: option)...].first,
                  !value.isEmpty, value != "--sandbox-probe", value != "--join-ssid" else { return nil }
            return value
        }
        let probeSSID = value(after: probeOption)
        ssid = probeSSID
        joinSSID = arguments.firstIndex(of: "--join-ssid").flatMap { value(after: $0) ?? probeSSID }
    }

    func report(using controller: CoreWLANController) async -> String {
        guard let ssid else {
            return "Usage: --sandbox-probe <ssid> [--join-ssid [<ssid>]]"
        }
        let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        let hasCurrentSSID = await controller.currentSSID() != nil
        let scan: Result<Int, SandboxProbeReport.Failure>
        do {
            let count = try await controller.scanNetworkCount()
            scan = .success(count)
        } catch {
            scan = .failure(.init(error))
        }
        let statuses = await controller.passwordLookupStatuses(for: ssid)
        let join: Result<Void, SandboxProbeReport.Failure>?
        if let joinSSID {
            do {
                try await controller.join(ssid: joinSSID)
                join = .success(())
            } catch {
                join = .failure(.init(error))
            }
        } else {
            join = nil
        }

        return SandboxProbeReport(
            isSandboxed: isSandboxed,
            hasCurrentSSID: hasCurrentSSID,
            scan: scan,
            userKeychainStatus: statuses.user,
            systemKeychainStatus: statuses.system,
            join: join
        ).formatted
    }
}

struct SandboxProbeReport {
    struct Failure: Error {
        let domain: String
        let code: Int

        init(_ error: any Error) {
            let nsError = error as NSError
            domain = nsError.domain
            code = nsError.code
        }

        var formatted: String { "error \(domain) (\(code))" }
    }

    let isSandboxed: Bool
    let hasCurrentSSID: Bool
    let scan: Result<Int, Failure>
    let userKeychainStatus: Int32
    let systemKeychainStatus: Int32
    let join: Result<Void, Failure>?

    var formatted: String {
        let scanResult: String
        switch scan {
        case .success(let count): scanResult = "\(count) networks"
        case .failure(let error): scanResult = error.formatted
        }

        let joinResult: String
        switch join {
        case .success?: joinResult = "succeeded"
        case .failure(let error)?: joinResult = error.formatted
        case nil: joinResult = "skipped"
        }

        return """
            Sandboxed (APP_SANDBOX_CONTAINER_ID): \(isSandboxed ? "present" : "absent")
            Current SSID: \(hasCurrentSSID ? "available" : "nil")
            Wi-Fi scan: \(scanResult)
            User Keychain OSStatus: \(userKeychainStatus)
            System Keychain OSStatus: \(systemKeychainStatus)
            Join: \(joinResult)
            """
    }
}
