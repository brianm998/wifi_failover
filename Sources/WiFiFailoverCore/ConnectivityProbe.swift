/// The outcome of one connectivity check and its elapsed time.
public enum ProbeResult: Equatable, Sendable {
    case success(latency: Duration)
    case failure(latency: Duration)

    public var latency: Duration {
        switch self {
        case .success(let latency), .failure(let latency):
            latency
        }
    }
}

public protocol ConnectivityProbe: Sendable {
    func check() async -> ProbeResult
}
