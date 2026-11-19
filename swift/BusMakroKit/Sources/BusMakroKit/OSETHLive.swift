import Foundation

/// Thessaloniki's live arrivals and buses from OSETH's own website (oseth.com.gr/{el|en}/telematics-api),
/// the data its passenger pages and the OSETH Bus app show: each trip's minutes to a stop with the bus's
/// position, and each route's buses. It needs no key, but it isn't a documented API, so it's asked
/// gently: few requests (a stop's answer is reused for 10 s, the route list for a day), a User-Agent
/// that says it's BusMakro, and staseis-rt as the fallback when it fails.
public actor OSETHLive {
    public static let shared = OSETHLive()

    static let base = URL(string: "https://oseth.com.gr")!
    static var lang: String { Locale.preferredLanguages.first?.hasPrefix("el") ?? false ? "el" : "en" }
    let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    private func get(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        var c = URLComponents(url: Self.base.appendingPathComponent("\(Self.lang)/telematics-api/\(path)"), resolvingAgainstBaseURL: false)!
        c.queryItems = query + [URLQueryItem(name: "language", value: Self.lang)]
        var r = URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.setValue("BusMakro (iOS app; https://tassosmak.github.io/BusMakro-Swift/)", forHTTPHeaderField: "User-Agent")
        let (d, resp) = try await session.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return d
    }

    // MARK: A stop's arrivals

    struct StopAnswer: Decodable {
        struct Route: Decodable { let id: String; let shortName: String; let longName: String? }
        struct Trip: Decodable {
            struct Bus: Decodable { let id: String; let latitude: Double?; let longitude: Double? }
            let headsign: String?
            let route: Route
            let arrivalInMinutes: Int?
            let monitored: Bool?
            let vehicle: Bus?
        }
        let routes: [Route]?
        let trips: [Trip]?
    }
    struct Envelope<T: Decodable>: Decodable { let data: T }

    private var stopCache: [String: (at: Date, lines: [StopLine])] = [:]

    /// The lines at a stop with their next buses: live minutes for the buses on the road (each with its
    /// vehicle), the timetable's next one for a line with none on the road yet.
    public func stopLines(stopID: String) async throws -> [StopLine] {
        if let c = stopCache[stopID], Date().timeIntervalSince(c.at) < 10 { return c.lines }
        let f = DateFormatter(); f.dateFormat = "dd/MM/yyyy HH:mm:ss"; f.timeZone = OASAClient.athens
        let a = try JSONDecoder().decode(Envelope<StopAnswer>.self,
                                         from: try await get("stop/\(stopID)/timetable", [URLQueryItem(name: "date", value: f.string(from: Date()))])).data
        var order: [String] = [], rows: [String: StopLine] = [:]
        func row(_ r: StopAnswer.Route) -> StopLine {
            rows[r.shortName] ?? StopLine(line: r.shortName, name: r.longName ?? "", nameEnglish: "", lineCode: "", routeCodes: [], arrivalsMinutes: [], vehicles: [])
        }
        for r in a.routes ?? [] where rows[r.shortName] == nil {
            var l = row(r); l.routeCodes.append(r.id); rows[r.shortName] = l; order.append(r.shortName)
        }
        let now = Date()
        for t in (a.trips ?? []).sorted(by: { ($0.arrivalInMinutes ?? .max) < ($1.arrivalInMinutes ?? .max) }) {
            guard let m = t.arrivalInMinutes, m >= 0, m <= 120 else { continue }
            var l = row(t.route)
            if rows[t.route.shortName] == nil { order.append(t.route.shortName) }
            // a bus on the road for it: live minutes; none yet: the timetable's (the first only)
            if let v = t.vehicle?.id, t.vehicle?.latitude != nil {
                l.arrivalsMinutes.append(m); l.vehicles.append(v)
            } else if l.arrivalsMinutes.isEmpty, l.scheduled == nil {
                let at = now.addingTimeInterval(Double(m) * 60)
                l.scheduled = Scheduled(depart: at, arrive: at)
            }
            rows[t.route.shortName] = l
        }
        // a line with buses on the road shows those, not also a timetable time
        for (k, l) in rows where !l.arrivalsMinutes.isEmpty { rows[k]?.scheduled = nil }
        let lines = order.compactMap { rows[$0] }
            .sorted { ($0.arrivalsMinutes.first ?? $0.scheduled.map { Int($0.arrive.timeIntervalSinceNow / 60) } ?? .max)
                    < ($1.arrivalsMinutes.first ?? $1.scheduled.map { Int($0.arrive.timeIntervalSinceNow / 60) } ?? .max) }
        stopCache[stopID] = (Date(), lines)
        return lines
    }

    // MARK: A line's buses

    struct RouteList: Decodable {
        struct Route: Decodable {
            struct Head: Decodable { let routeId: String; let shapeId: String }
            let shortName: String
            let tripHeadsigns: [Head]?
        }
        let routes: [Route]
    }
    struct RouteInfo: Decodable {
        struct Bus: Decodable { let id: String; let latitude: Double; let longitude: Double; let bearing: Double? }
        let vehicles: [Bus]?
    }

    private var directions: [String: [(route: String, shape: String)]] = [:]
    private var directionsAt: Date?

    /// Each line's directions (route id and shape id), from the route list, kept for a day.
    private func directions(of line: String) async throws -> [(route: String, shape: String)] {
        if directionsAt == nil || Date().timeIntervalSince(directionsAt!) > 86_400 {
            let list = try JSONDecoder().decode(Envelope<RouteList>.self,
                                                from: try await get("route", [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "size", value: "1000")])).data
            var d: [String: [(String, String)]] = [:]
            for r in list.routes {
                for h in r.tripHeadsigns ?? [] where !(d[r.shortName] ?? []).contains(where: { $0.1 == h.shapeId }) {
                    d[r.shortName, default: []].append((h.routeId, h.shapeId))
                }
            }
            directions = d; directionsAt = Date()
        }
        return directions[line] ?? []
    }

    /// The buses of a line now, on each of its directions; their variant is the direction's shape id,
    /// the same as the routes from OSETH's GTFS (OSETHData), so they sit on the line's road on the map.
    public func live(line: String) async throws -> LineLive {
        let dirs = try await directions(of: line)
        guard !dirs.isEmpty else { throw URLError(.resourceUnavailable) }
        let now = Date()
        var buses: [Vehicle] = [], failed = 0
        await withTaskGroup(of: [Vehicle]?.self) { group in
            for d in dirs {
                group.addTask {
                    guard let data = try? await self.get("route/\(d.route)/info", [URLQueryItem(name: "shapeId", value: d.shape)]),
                          let info = try? JSONDecoder().decode(Envelope<RouteInfo>.self, from: data).data else { return nil }
                    return (info.vehicles ?? []).map { Vehicle(id: $0.id, latitude: $0.latitude, longitude: $0.longitude, bearing: $0.bearing, positionAt: now, variant: d.shape) }
                }
            }
            for await b in group { if let b { buses += b } else { failed += 1 } }
        }
        if failed == dirs.count { throw URLError(.cannotLoadFromNetwork) }
        // a bus can be listed on two directions (at a terminus): once
        var seen = Set<String>()
        return LineLive(line: line, vehicles: buses.filter { seen.insert($0.id).inserted })
    }
}
