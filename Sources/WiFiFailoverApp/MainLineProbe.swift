import WiFiFailoverCore

/// Temporarily joins main so the probes use that line, then restores the hotspot.
struct MainLineProbe: MainLineChecker {
    let controller: any WiFiController
    let fallbackSSID: String
    let probes: [any ConnectivityProbe]

    func checkMainLine(ssid: String) async -> Health {
        let health: Health
        do {
            try await controller.join(ssid: ssid)
            health = await HealthMonitor(probes: probes, failedRoundsBeforeDown: 1).check()
        } catch {
            health = .down
        }

        // Finish restoring the hotspot even if monitoring was cancelled.
        await Task {
            try? await controller.join(ssid: fallbackSSID)
        }.value
        return health
    }
}
