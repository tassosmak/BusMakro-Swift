import Foundation

/// A line running a different route from its usual one: OASA's live route data follows its
/// diversions (915 cut short, 730's detour, temporary lines like Χ25), while the timetable data
/// published by staseis-rt (formerly athens-transit-rt) keeps the usual route. Comparing the two
/// shows which stops aren't served right now and which ones are temporary.
public struct RouteChange: Sendable, Equatable {
    /// Usual stops the line doesn't serve now: (stop id, name), in route order.
    public let notServed: [(id: String, name: String)]
    /// Stops it serves now that aren't on its usual route.
    public let temporary: Set<String>

    public init(notServed: [(id: String, name: String)], temporary: Set<String>) {
        self.notServed = notServed; self.temporary = temporary
    }

    public static func == (a: RouteChange, b: RouteChange) -> Bool {
        a.notServed.map(\.id) == b.notServed.map(\.id) && a.temporary == b.temporary && a.temporaryRoutes == b.temporaryRoutes
    }

    /// A temporary route that differs by a stop or two isn't worth a note.
    static let threshold = 2

    /// OASA's route codes for today's temporary routes (shown as "temporary" in the direction picker).
    public var temporaryRoutes: Set<String> = []
    /// The usual routes the temporary ones replace, on the roads (drawn faded under today's on the map).
    public var usualShapes: [[[Double]]] = []
    /// Where the usual stops not served now are: stop id → [latitude, longitude] (crossed out on the map).
    public var notServedAt: [String: [Double]] = [:]

    /// Whether OASA's name for a route marks it as temporary. OASA adds "[ΠΡΟΣΩΡΙΝΗ ΛΟΓΩ ΕΡΓΩΝ]" (or
    /// "Προσωρινή…") to a diversion; its regular short and extended trips say "[ΕΩΣ …]" or "[ΑΠΟ …]"
    /// (810's first bus on to Piraeus, 915 as far as Ierou Lochou), and those are not changes.
    public static func isTemporary(_ description: String) -> Bool {
        description.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "el"))
            .uppercased().contains("ΠΡΟΣΩΡΙΝ")
    }

    /// The change between a line's usual route and what OASA runs now; nil when there's none.
    /// `temporary`: the route codes OASA marks as temporary. Each is set against the usual route it's
    /// most like: the usual stops it skips, and the stops only it serves.
    public static func between(usual: LineDetail, now: LineDetail, temporary: Set<String>) -> RouteChange? {
        let usualStops = Set(usual.variants.values.flatMap(\.stops))
        var missing: [String] = [], added = Set<String>(), temp = Set<String>(), shapes: [[[Double]]] = []
        for (code, v) in now.variants where temporary.contains(code) {
            let mine = Set(v.stops)
            guard let u = usual.variants.values.max(by: { Set($0.stops).intersection(mine).count < Set($1.stops).intersection(mine).count }) else { continue }
            temp.insert(code)
            if !shapes.contains(u.shape) { shapes.append(u.shape) }
            for id in u.stops where !mine.contains(id) && !missing.contains(id) { missing.append(id) }
            added.formUnion(mine.subtracting(usualStops))
        }
        // A stop a regular route still serves today isn't "not served".
        let stillServed = Set(now.variants.filter { !temporary.contains($0.key) }.values.flatMap(\.stops))
        missing.removeAll { stillServed.contains($0) }
        guard !temp.isEmpty, missing.count + added.count >= threshold else { return nil }
        var c = RouteChange(notServed: missing.map { ($0, usual.stops[$0]?.name ?? $0) }, temporary: added)
        c.temporaryRoutes = temp
        c.usualShapes = shapes
        c.notServedAt = Dictionary(uniqueKeysWithValues: missing.compactMap { id in usual.stops[id].map { (id, [$0.lat, $0.lon]) } })
        return c
    }
}

extension OASAClient {
    /// The route codes of a line that OASA marks as temporary in their names.
    public func temporaryRoutes(line: String) async -> Set<String> {
        guard let codes = try? await lineCodes()[line] else { return [] }
        var out: Set<String> = []
        for c in codes {
            for r in (try? await call("webGetRoutes", [c.code])) as? [[String: Any]] ?? [] {
                if let rc = OASAClient.opt(r["RouteCode"]), RouteChange.isTemporary(OASAClient.opt(r["RouteDescr"]) ?? "") { out.insert(rc) }
            }
        }
        return out
    }
}

extension TransitClient {
    /// The usual routes (staseis-rt's static data, built from OASA's timetables).
    public static let usualBase = URL(string: "https://angelospk.github.io/staseis-rt/static/v1")!  // API.md's static data

    /// A line's usual route, kept on the phone for a day. Nil when it can't be had (or for lines
    /// only OASA knows, like the temporary Χ25).
    public func usualDetail(line: String) async -> LineDetail? {
        let saved = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("usual", isDirectory: true)
        let file = saved.appendingPathComponent("\(line.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? line).json")
        if let at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(at) < 86_400, let data = try? Data(contentsOf: file),
           let d = try? JSONDecoder().decode(LineDetail.self, from: data) {
            return d
        }
        let url = Self.usualBase.appendingPathComponent("lines").appendingPathComponent("\(line).json")
        guard let (data, resp) = try? await session.data(for: URLRequest(url: url, timeoutInterval: Self.patience)),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let d = try? JSONDecoder().decode(LineDetail.self, from: data) else { return nil }
        try? FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return d
    }

    /// How a line's route today differs from its usual one (nil: no real change, or unknown).
    public func routeChange(line: String, now: LineDetail) async -> RouteChange? {
        guard City.current.isAthens else { return nil }  // from OASA's route names
        let temporary = await OASAClient().temporaryRoutes(line: line)
        guard !temporary.isEmpty, let usual = await usualDetail(line: line) else { return nil }
        return RouteChange.between(usual: usual, now: now, temporary: temporary)
    }
}
