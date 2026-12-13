public enum Health: Equatable, Sendable {
    case healthy
    case degraded
    case down
}

/// Evaluates the current connection using independent probes in each round.
public actor HealthMonitor {
    private let probes: [any ConnectivityProbe]
    private let minimumHealthySuccesses: Int
    private let failedRoundsBeforeDown: Int
    private var consecutiveFailedRounds = 0
    private var activeRound: Task<Health, Never>?

    /// By default every probe must pass for a healthy round. A round with any
    /// success clears the failure streak. Discard the monitor when the
    /// connection changes so the new connection starts with a fresh streak.
    public init(
        probes: [any ConnectivityProbe],
        minimumHealthySuccesses: Int? = nil,
        failedRoundsBeforeDown: Int = 3
    ) {
        let minimumHealthySuccesses = minimumHealthySuccesses ?? probes.count
        precondition(minimumHealthySuccesses > 0 && minimumHealthySuccesses <= probes.count)
        precondition(failedRoundsBeforeDown > 0)
        self.probes = probes
        self.minimumHealthySuccesses = minimumHealthySuccesses
        self.failedRoundsBeforeDown = failedRoundsBeforeDown
    }

    nonisolated func freshForConnection() -> HealthMonitor {
        HealthMonitor(
            probes: probes,
            minimumHealthySuccesses: minimumHealthySuccesses,
            failedRoundsBeforeDown: failedRoundsBeforeDown
        )
    }

    /// Concurrent callers share one round, which counts once toward the threshold.
    public func check() async -> Health {
        if let activeRound {
            return await activeRound.value
        }

        let round = Task<Health, Never> {
            let successes = await countSuccessfulProbes()
            activeRound = nil

            if successes == 0 {
                if consecutiveFailedRounds < failedRoundsBeforeDown {
                    consecutiveFailedRounds += 1
                }
                return consecutiveFailedRounds == failedRoundsBeforeDown ? .down : .degraded
            }

            consecutiveFailedRounds = 0
            return successes >= minimumHealthySuccesses ? .healthy : .degraded
        }
        activeRound = round
        return await round.value
    }

    private func countSuccessfulProbes() async -> Int {
        await withTaskGroup(of: ProbeResult.self) { group in
            for probe in probes {
                group.addTask { await probe.check() }
            }

            var successes = 0
            for await result in group {
                if case .success = result {
                    successes += 1
                }
            }
            return successes
        }
    }
}
