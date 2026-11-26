import Foundation

/// Every stop of every line, for searching by name (OASA has no stop-name search). Built from the
/// static line files, then cached for a day, as the Mac app's stop_index.py.
public struct StopIndex: Sendable {
    public struct Entry: Sendable, Codable {
        public let name: String
        public let lat: Double
        public let lon: Double
        public var lines: [String]
        var norm: String?
    }
    /// One way of a line: its stops in order (for the trip planner).
    public struct Route: Sendable, Codable {
        public let line: String
        public let headsign: String
        public let stops: [String]
    }
    public let stops: [String: Entry]
    /// Every line's variants, from the same files (empty in an index cached before routes were kept).
    public var routes: [Route] = []

    public init(stops: [String: Entry], routes: [Route] = []) { self.stops = stops; self.routes = routes }

    static var cacheURL: URL {
        City.current.caches.appendingPathComponent("stop_index.json")
    }
    static var routesURL: URL { cacheURL.deletingLastPathComponent().appendingPathComponent("line_routes.json") }
    static let maxAge: TimeInterval = 24 * 3600

    /// The last saved index, however old (for Siri and Shortcuts, which shouldn't download it all).
    public static func cached() -> StopIndex? {
        guard let data = try? Data(contentsOf: cacheURL),
              let stops = try? JSONDecoder().decode([String: Entry].self, from: data) else { return nil }
        return StopIndex(stops: stops, routes: (try? JSONDecoder().decode([Route].self, from: Data(contentsOf: routesURL))) ?? [])
    }

    /// The index shipped in the app for a city other than Athens (`thessaloniki_stop_index.json` and
    /// `thessaloniki_line_routes.json`), so its stops show at once on the first launch.
    public static func bundled() -> StopIndex? {
        guard !City.current.isAthens,
              let s = Bundle.main.url(forResource: "\(City.current.rawValue)_stop_index", withExtension: "json"),
              let stops = try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: s)) else { return nil }
        let r = Bundle.main.url(forResource: "\(City.current.rawValue)_line_routes", withExtension: "json")
        return StopIndex(stops: stops, routes: r.flatMap { try? JSONDecoder().decode([Route].self, from: Data(contentsOf: $0)) } ?? [])
    }

    /// From the cache when it is fresh, else downloaded (one file per line, 8 at a time). Another city
    /// doesn't wait for that: its last index (or the one in the app) now, a new one downloaded behind.
    public static func load(lines: [String], transit: TransitClient = TransitClient()) async throws -> StopIndex {
        if City.current.isCityBus {
            let s = try await CityBusClient.shared.stopIndex()
            return StopIndex(stops: s.mapValues { Entry(name: $0.name, lat: $0.lat, lon: $0.lon, lines: $0.lines, norm: Translit.normalize($0.name)) })
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: cacheURL.path),
           let date = attrs[.modificationDate] as? Date, Date().timeIntervalSince(date) < maxAge,
           let data = try? Data(contentsOf: cacheURL),
           let stops = try? JSONDecoder().decode([String: Entry].self, from: data),
           let routes = try? JSONDecoder().decode([Route].self, from: Data(contentsOf: routesURL)) {
            return StopIndex(stops: stops, routes: routes)
        }
        // older than a day: the saved one now (it's what there is offline, and stops rarely change), a new one in the background
        if let old = cached() ?? (City.current.isAthens ? nil : bundled()), !old.stops.isEmpty {
            Task.detached(priority: .utility) { _ = try? await download(lines: lines, transit: transit) }
            return old
        }
        return try await download(lines: lines, transit: transit)
    }

    /// Every line's file, 8 at a time, into a new index (saved for a day when nearly all came).
    static func download(lines: [String], transit: TransitClient) async throws -> StopIndex {
        var stops: [String: Entry] = [:], routes: [Route] = [], failed = 0
        try await withThrowingTaskGroup(of: (String, LineDetail?).self) { group in
            var it = lines.makeIterator()
            func add() { if let id = it.next() { group.addTask { (id, try? await transit.detail(line: id)) } } }
            for _ in 0..<8 { add() }
            while let (id, detail) = try await group.next() {
                add()
                guard let detail else { failed += 1; continue }
                routes += detail.variants.values.map { Route(line: id, headsign: $0.headsign, stops: $0.stops) }
                for (sid, s) in detail.stops {
                    var e = stops[sid] ?? Entry(name: s.name, lat: s.lat, lon: s.lon, lines: [], norm: nil)
                    if !e.lines.contains(id) { e.lines.append(id) }
                    stops[sid] = e
                }
            }
        }
        // no signal (most lines failed): the last saved index, however old, beats a partial one
        if stops.isEmpty || failed > lines.count / 2, let saved = cached(), !saved.stops.isEmpty { return saved }
        if stops.isEmpty { throw URLError(.cannotLoadFromNetwork) }
        if failed <= lines.count / 20 {  // don't keep an incomplete index for a day
            let normed = stops.mapValues { var e = $0; e.norm = Translit.normalize(e.name); return e }
            try? JSONEncoder().encode(routes).write(to: routesURL)
            try? JSONEncoder().encode(normed).write(to: cacheURL)
            return StopIndex(stops: normed, routes: routes)
        }
        return StopIndex(stops: stops, routes: routes)
    }

    /// Stops whose name contains the query, best first: exact name, then word starts, then anywhere.
    public func search(_ query: String, limit: Int = 20) -> [(id: String, entry: Entry)] {
        let q = Translit.normalize(query)
        guard !q.isEmpty else { return [] }
        var exact: [(String, Entry)] = [], starts: [(String, Entry)] = [], contains: [(String, Entry)] = []
        for (sid, e) in stops {
            let n = e.norm ?? Translit.normalize(e.name)
            if n == q { exact.append((sid, e)) }
            else if n.hasPrefix(q) || n.contains(" " + q) { starts.append((sid, e)) }
            else if n.contains(q) || q == sid { contains.append((sid, e)) }
        }
        let byName: ((String, Entry), (String, Entry)) -> Bool = { $0.1.name < $1.1.name }
        return (exact.sorted(by: byName) + starts.sorted(by: byName) + contains.sorted(by: byName))
            .prefix(limit).map { (id: $0.0, entry: $0.1) }
    }
}
