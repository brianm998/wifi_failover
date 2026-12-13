import Foundation
import WiFiFailoverCore

/// Checks whether any configured endpoint responds to HEAD with a 2xx status.
/// Prefer HTTPS endpoints so a captive portal cannot impersonate the endpoint
/// with a successful HTTP response.
struct HTTPProbe: ConnectivityProbe {
    private let urls: [URL]
    private let session: URLSession

    init(urls: [URL], timeout: TimeInterval = 3) {
        precondition(!urls.isEmpty)
        precondition(timeout.isFinite && timeout > 0)
        self.urls = urls

        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        session = URLSession(configuration: configuration)
    }

    func check() async -> ProbeResult {
        let clock = ContinuousClock()
        let start = clock.now
        return await withTaskGroup(of: Bool.self) { group in
            for url in urls {
                group.addTask { await respondsToHEAD(at: url) }
            }

            for await succeeded in group where succeeded {
                group.cancelAll()
                return .success(latency: start.duration(to: clock.now))
            }
            return .failure(latency: start.duration(to: clock.now))
        }
    }

    private func respondsToHEAD(at url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        do {
            let (_, response) = try await session.data(for: request, delegate: RejectRedirects())
            guard let response = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(response.statusCode)
        } catch {
            return false
        }
    }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
