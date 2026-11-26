import Foundation

/// athens-transit-rt (by @angelospk): live buses (`transit.haroldpoi.dev`) and static line data.
public struct TransitClient: Sendable {
    /// The live feed and static data of the city shown (City.current).
    public static var live: URL { City.current.liveBase }
    public static var staticBase: URL { City.current.staticBase }
    let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    /// How long to wait for athens-transit-rt before turning to OASA.
    static let patience: TimeInterval = 8

    func get<T: Decodable>(_ url: URL, as: T.Type, timeout: TimeInterval = patience) async throws -> T {
        // never from the phone's cache: the server says keep answers 67 s, which froze live buses
        // for a minute however often we asked
        let (data, resp) = try await NetHealth.measure { try await session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)) }
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// One line from staseis-rt, reused until its next_update_at.
    func feed(_ line: String) async throws -> LineLive {
        let key = City.current.rawValue + "|" + line
        if let l = await LiveMemo.shared.get(key) { return l }
        // live positions: given up on after 5 s (the last ones stay on the map), once more after a dropped request
        let url = Self.live.appendingPathComponent("v1/lines").appendingPathComponent(line)
        let l: LineLive
        do { l = try await get(url, as: LineLive.self, timeout: 5) }
        catch let e as URLError where OASAClient.offline(e) {  // a dropped request, not a line the feed doesn't have
            try await Task.sleep(for: .seconds(1.5))
            l = try await get(url, as: LineLive.self, timeout: 5)
        }
        await LiveMemo.shared.put(key, l)
        return l
    }

    /// Every line: the static list, plus the lines only OASA knows (some express lines, like Χ25);
    /// OASA's list alone when the static one can't be had.
    public func lines() async throws -> [LineSummary] {
        if City.current.isCityBus { return try await CityBusClient.shared.lines() }
        // Thessaloniki: OSETH's own open data (data.gov.gr) first, staseis-rt if it can't be had
        if City.current == .thessaloniki, let l = await OSETHData.shared.lines(), !l.isEmpty { return l }
        struct Wrapper: Decodable { let lines: [LineSummary] }
        async let main = { () async -> [LineSummary]? in
            if let l = try? await get(Self.staticBase.appendingPathComponent("lines.json"), as: Wrapper.self).lines { return l }
            guard let m = City.current.staticMirror else { return nil }
            return try? await get(m.appendingPathComponent("lines.json"), as: Wrapper.self).lines
        }()
        async let backup = City.current.isAthens ? try? OASAClient().lineList() : nil
        let (a, b) = await (main, backup)
        guard let a else {
            if let b, !b.isEmpty { return b }
            if let saved = Self.savedLines() { return saved }  // no signal: the list from last time
            throw URLError(.cannotConnectToHost)
        }
        let known = Set(a.map(\.id))
        let all = a + (b ?? []).filter { !known.contains($0.id) }
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: Self.linesFile, options: .atomic) }
        return all
    }

    static var linesFile: URL { City.current.caches.appendingPathComponent("all_lines.json") }
    static func savedLines() -> [LineSummary]? {
        (try? Data(contentsOf: linesFile)).flatMap { try? JSONDecoder().decode([LineSummary].self, from: $0) }
    }

    /// The buses of one line right now; from OASA when athens-transit-rt is down, or when the line's
    /// route came from OASA (its variants are OASA's route codes, so the buses must be too).
    public func live(line: String) async throws -> LineLive {
        if City.current.isCityBus { return await CityBusClient.shared.live(line: line) }
        // another city: its feed alone (OASA is Athens)
        if !City.current.isAthens {
            // Thessaloniki: OSETH's own live buses first (its website's data), staseis-rt if that fails
            if City.current == .thessaloniki, let l = try? await OSETHLive.shared.live(line: line) { return l }
            let live = try await feed(line)
            return LineLive(line: line, vehicles: OASAClient.once(live.vehicles))
        }
        if await !OASABackup.shared.isUsed(line) {
            // both at once: athens-transit-rt for each bus's road ahead and pace, OASA for where it is
            let oasa = Task { try? await OASAClient().buses(line: line) }
            do {
                let live = try await feed(line)
                let fixes = await Self.within(3, oasa)
                var out = fresher(live, oasa: fixes)
                // buses OASA sees that the feed doesn't (in November 2026 the feed sent none at all):
                // added on the route they're driving, so arrivals and the map still have them
                let known = Set(out.vehicles.map(\.id))
                let missing = (fixes ?? []).filter { !known.contains($0.id) }
                if !missing.isEmpty, let d = try? await detail(line: line) {
                    out = LineLive(line: line, vehicles: out.vehicles + missing.compactMap { o in
                        LineMath.bestVariant(for: o, detail: d).map { vid in
                            let r = d.variants[vid], first = r?.stops.first.flatMap { d.stops[$0] }
                            return Vehicle(id: o.id, latitude: o.latitude, longitude: o.longitude, bearing: o.bearing, positionAt: o.positionAt, variant: vid)
                                .onRoad(r?.shape ?? [], start: first.map { ($0.lat, $0.lon) })
                        }
                    })
                }
                // and once each, whatever the feed sends
                return LineLive(line: line, vehicles: OASAClient.once(out.vehicles))
            }
            catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
            }
        }
        return LineLive(line: line, vehicles: try await OASAClient().buses(line: line))
    }

    /// A task's result, or nil if it takes longer than `seconds` (OASA slow: the buses show anyway).
    static func within<T: Sendable>(_ seconds: Double, _ task: Task<T?, Never>) async -> T? {
        await withTaskGroup(of: T?.self) { g in
            g.addTask { await task.value }
            g.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }

    /// athens-transit-rt's positions run 1-2 minutes behind OASA's (measured: 70-130 s against
    /// 2-37 s), so every bus takes OASA's fix when it is newer, keeping the feed's road and pace.
    private func fresher(_ live: LineLive, oasa: [Vehicle]?) -> LineLive {
        // feed gliding: the feed's own fixes, so each bus keeps driving its road without OASA's resets
        guard !Movement.feedGliding, let oasa, !oasa.isEmpty else { return live }
        let byID = Dictionary(oasa.map { ($0.id, $0) }, uniquingKeysWith: { a, b in (a.positionAt ?? .distantPast) > (b.positionAt ?? .distantPast) ? a : b })
        return LineLive(line: live.line, vehicles: live.vehicles.map { v in
            guard let o = byID[v.id], let t = o.positionAt, t > (v.positionAt ?? .distantPast) else { return v }
            return v.moved(to: o.latitude, o.longitude, at: t, bearing: o.bearing)
        })
    }
}
