/// Monotonic time for measuring health windows and retry delays.
public protocol Clock: Sendable {
    var now: Duration { get async }
    func sleep(for duration: Duration) async throws
}

public struct SystemClock: Clock {
    private let clock = ContinuousClock()
    private let origin = ContinuousClock.now

    public init() {}

    public var now: Duration { origin.duration(to: clock.now) }

    public func sleep(for duration: Duration) async throws {
        try await clock.sleep(for: duration)
    }
}
