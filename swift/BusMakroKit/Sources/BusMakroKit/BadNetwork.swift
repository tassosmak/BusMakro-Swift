import Foundation

/// A developer tool: makes every request slow, lossy or offline, to see how the app copes on a bad
/// connection (a crowded metro, the edge of town). Set from the Debug menu; off in the App Store app
/// (nothing there sets it).
public enum BadNetwork: String, CaseIterable, Sendable {
    case off
    /// A 3G-like link: 2 to 5 s before each answer.
    case slow
    /// A weak signal: 1 to 4 s, and a third of requests fail.
    case lossy
    /// Signal that comes and goes: 20 s working, 15 s with nothing.
    case flaky
    /// No connection at all.
    case offline

    public static let key = "debugBadNetwork"
    public static var current: BadNetwork { BadNetwork(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .off }

    public var title: String {
        switch self {
        case .off: "Off"
        case .slow: "Slow (2–5 s)"
        case .lossy: "Lossy (1–4 s, ⅓ fail)"
        case .flaky: "Flaky (20 s on / 15 s off)"
        case .offline: "Offline"
        }
    }

    /// Puts the simulator in front of every request (the shared session and the sessions made from `config`).
    public static func install() {
        URLProtocol.registerClass(BadNetworkProtocol.self)
    }

    static func protocols(_ c: URLSessionConfiguration) {
        c.protocolClasses = [BadNetworkProtocol.self] + (c.protocolClasses ?? [])
    }

    /// What happens to the next request: wait this long, then fail or go ahead.
    func plan() -> (delay: TimeInterval, fail: Bool) {
        switch self {
        case .off: (0, false)
        case .slow: (.random(in: 2...5), false)
        case .lossy: (.random(in: 1...4), Double.random(in: 0..<1) < 0.33)
        case .flaky: Int(Date().timeIntervalSince1970) % 35 < 20 ? (.random(in: 0.3...1.5), false) : (.random(in: 2...6), true)
        case .offline: (0.2, true)
        }
    }
}

final class BadNetworkProtocol: URLProtocol, @unchecked Sendable {
    private static let mark = "BadNetworkPassed"
    /// The real requests, on a session without this protocol (no loop).
    private static let real = URLSession(configuration: .default)
    private var work: Task<Void, Never>?

    override class func canInit(with request: URLRequest) -> Bool {
        BadNetwork.current != .off && property(forKey: mark, in: request) == nil
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (delay, fail) = BadNetwork.current.plan()
        let req = (request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        Self.setProperty(true, forKey: Self.mark, in: req)
        let timeout = request.timeoutInterval
        work = Task { [weak self] in
            try? await Task.sleep(for: .seconds(min(delay, timeout)))
            guard let self, !Task.isCancelled else { return }
            if fail || delay >= timeout {
                self.client?.urlProtocol(self, didFailWithError: URLError(delay >= timeout ? .timedOut : .notConnectedToInternet))
                return
            }
            do {
                let (data, resp) = try await Self.real.data(for: req as URLRequest)
                self.client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            } catch {
                self.client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() { work?.cancel() }
}
