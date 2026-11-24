import Foundation

/// Which city's buses the app shows. Athens is the app; Thessaloniki is an experiment behind a
/// Debug feature flag: its lines, routes, stops and timetables from OSETH's open GTFS on data.gov.gr
/// (OSETHData), its live buses and arrivals from the staseis-rt instance for Thessaloniki.
public enum City: String, Sendable {
    case athens, thessaloniki
    /// Another Greek city's urban buses from citybus.gr (which one: CityBus.slug). An experiment.
    case citybus

    /// Set at launch, before anything is loaded; the app switches it when you pick another city.
    nonisolated(unsafe) public static var current: City = .athens

    /// The app's city, for its widgets and other extensions, through their App Group.
    public static let group = "group.com.tassosmak.busmakro"
    public static var shared: City {
        get { UserDefaults(suiteName: group)?.string(forKey: "city").flatMap(City.init(rawValue:)) ?? .athens }
        set { UserDefaults(suiteName: group)?.set(newValue.rawValue, forKey: "city") }
    }

    public var isAthens: Bool { self == .athens }
    public var isCityBus: Bool { self == .citybus }

    /// This city's own name for keys and folders (each citybus.gr city its own).
    var folder: String { self == .citybus ? "citybus-\(CityBus.slug)" : rawValue }

    /// A stored setting's name for this city: Athens keeps the names it always had (widgets, Siri and
    /// existing users read them); another city gets its own, so favourites, recents and saved trips
    /// never mix between cities.
    public func key(_ name: String) -> String { isAthens ? name : "\(folder).\(name)" }

    var liveBase: URL {
        switch self {
        case .athens: URL(string: "https://transit.haroldpoi.dev")!
        case .thessaloniki: URL(string: "https://transit-thess.haroldpoi.dev")!
        case .citybus: URL(string: "https://rest.citybus.gr")!  // unused: CityBusClient
        }
    }

    var staticBase: URL {
        switch self {
        // where staseis-rt's API.md says the static data lives (its old athens-transit-rt Pages 404 since the rename)
        case .athens: URL(string: "https://angelospk.github.io/staseis-rt/static/v1")!
        case .thessaloniki: URL(string: "https://transit-thess.haroldpoi.dev/static/v1")!
        case .citybus: URL(string: "https://rest.citybus.gr")!  // unused: CityBusClient
        }
    }

    /// The same static data on the live server, when GitHub Pages can't be had.
    var staticMirror: URL? { self == .athens ? URL(string: "https://transit.haroldpoi.dev/static/v1")! : nil }

    /// Where the map opens without a location fix.
    public var center: (lat: Double, lon: Double) {
        switch self {
        case .athens: (37.9755, 23.7348)
        case .thessaloniki: (40.6326, 22.9409)
        case .citybus: (CityBus.place.lat, CityBus.place.lon)
        }
    }

    /// Whether a place is in or around the city (about 45 km from its centre): testing another city
    /// from far away, the map and the nearby list stay on the city rather than following you.
    /// A stop's lines and next buses from this city's source (OASA in Athens, staseis-rt in Thessaloniki).
    public func stopLines(_ stopID: String) async throws -> [StopLine] {
        switch self {
        case .athens: try await OASAClient().stopLines(stopID: stopID)
        case .thessaloniki: try await Self.thessStopLines(stopID)
        case .citybus: try await CityBusClient.shared.stopLines(stopID: stopID, names: [:])
        }
    }

    /// Thessaloniki's arrivals: OSETH's own (its website's live data) first, staseis-rt if that fails.
    public static func thessStopLines(_ stopID: String, names: [String: LineSummary] = [:]) async throws -> [StopLine] {
        if let l = try? await OSETHLive.shared.stopLines(stopID: stopID), !l.isEmpty { return l }
        return try await ThessClient().stopLines(stopID: stopID, names: names)
    }

    public func contains(_ lat: Double, _ lon: Double) -> Bool { Geo.distance(lat, lon, center.lat, center.lon) < 45_000 }

    /// Cached files: Athens keeps the folder it always had; another city gets its own, so the two
    /// never mix (a stop index, line routes, the line list).
    public var caches: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        guard self != .athens else { return base }
        let dir = base.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// Thessaloniki's arrivals, from the staseis-rt instance (worked out there from OASTH's live buses and
/// the timetable, with delays); its timetables from OSETH's open GTFS (OSETHData), staseis-rt as the fallback.
public struct ThessClient: Sendable {
    let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    private func get(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        var c = URLComponents(url: City.thessaloniki.liveBase.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query }
        let (data, resp) = try await session.data(for: URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10))
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private struct StopAnswer: Decodable {
        struct Arrival: Decodable {
            let line: String
            let headsign: String?
            let vehicle: String?
            let eta_s: Double?
            let at: Double?
            let source: String?
            let scheduled: Double?
        }
        let lines: [String]?
        let arrivals: [Arrival]?
    }

    /// The lines at a stop and their next buses, as the app's StopLine rows: live buses with their
    /// minutes, and a line with none on the road gets its next scheduled time.
    public func stopLines(stopID: String, names: [String: LineSummary] = [:]) async throws -> [StopLine] {
        let a = try JSONDecoder().decode(StopAnswer.self, from: try await get("v1/stops/\(stopID)"))
        let now = Date()
        var order: [String] = [], rows: [String: StopLine] = [:]
        for line in a.lines ?? [] {
            order.append(line)
            let n = names[line]
            rows[line] = StopLine(line: line, name: n?.name ?? "", nameEnglish: n?.nameEnglish ?? "", lineCode: "", routeCodes: [],
                                  arrivalsMinutes: [], vehicles: [])
        }
        // soonest first, so each line's first minutes are its next bus
        let arrivals = (a.arrivals ?? []).sorted { ($0.at ?? now.timeIntervalSince1970 + ($0.eta_s ?? 0)) < ($1.at ?? now.timeIntervalSince1970 + ($1.eta_s ?? 0)) }
        for x in arrivals {
            if rows[x.line] == nil {
                order.append(x.line)
                rows[x.line] = StopLine(line: x.line, name: names[x.line]?.name ?? x.headsign ?? "", nameEnglish: names[x.line]?.nameEnglish ?? "",
                                        lineCode: "", routeCodes: [], arrivalsMinutes: [], vehicles: [])
            }
            let when = x.at.map { Date(timeIntervalSince1970: $0) } ?? now.addingTimeInterval(x.eta_s ?? 0)
            let minutes = max(0, Int((when.timeIntervalSince(now) / 60).rounded()))
            if x.source == "live", let v = x.vehicle, !v.isEmpty {
                rows[x.line]!.arrivalsMinutes.append(minutes)
                rows[x.line]!.vehicles.append(v)
            } else if rows[x.line]!.scheduled == nil, rows[x.line]!.arrivalsMinutes.isEmpty {
                let depart = x.scheduled.map { Date(timeIntervalSince1970: $0) } ?? when
                rows[x.line]!.scheduled = Scheduled(depart: depart, arrive: when)
            }
        }
        // lines with buses coming first, soonest first; then the scheduled ones; then the rest
        return order.compactMap { rows[$0] }.sorted { a, b in
            func key(_ l: StopLine) -> Double {
                if let m = l.arrivalsMinutes.first { return Double(m) }
                if let s = l.scheduled { return 10_000 + s.arrive.timeIntervalSinceNow / 60 }
                return 100_000
            }
            return key(a) < key(b)
        }
    }

    private struct ScheduleAnswer: Decodable {
        struct Direction: Decodable {
            struct Dep: Decodable { let t: String }
            let direction: Int
            let headsign: String?
            let departures: [Dep]
        }
        let directions: [Direction]
    }

    /// A line's timetable on a day (today by default), as one Timetable: departures each way.
    public func timetable(line: String, on day: Date = Date()) async throws -> [Timetable] {
        // OSETH's own GTFS first (its dates past, the same weekday from it); staseis-rt if it can't be had
        if let t = await OSETHData.shared.timetable(line: line, on: day), !t.isEmpty { return t }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = OASAClient.athens
        let a = try JSONDecoder().decode(ScheduleAnswer.self,
                                         from: try await get("v1/lines/\(line)/schedule", query: [URLQueryItem(name: "date", value: f.string(from: day))]))
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let start = cal.startOfDay(for: day)
        func dates(_ d: ScheduleAnswer.Direction?) -> [Date] {
            (d?.departures ?? []).compactMap { dep in
                let p = dep.t.split(separator: ":").compactMap { Int($0) }
                guard p.count >= 2 else { return nil }
                return start.addingTimeInterval(Double(p[0] * 3600 + p[1] * 60))  // "24:30" runs past midnight
            }.sorted()
        }
        let go = a.directions.first { $0.direction == 0 }, come = a.directions.first { $0.direction == 1 }
        guard go != nil || come != nil else { return [] }
        let name = [go?.headsign, come?.headsign].compactMap { $0 }.joined(separator: " / ")
        return [Timetable(code: line, name: name, nameEnglish: "", go: dates(go), come: dates(come))]
    }
}
