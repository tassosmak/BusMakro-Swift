import Foundation

/// Greek cities' urban buses (Patras, Heraklion, Larissa, Volos…) from citybus.gr, the system many
/// urban KTEL companies use: stops, lines, routes, live arrivals with bus positions, and timetables.
/// An experiment behind a Debug flag (City.citybus): the API isn't public; the app reads the same
/// access the city's citybus.gr page uses, from that page, each launch (nothing kept in the code).
public enum CityBus {
    /// A city on citybus.gr: its subdomain, its names, and where its centre is.
    public struct Place: Sendable, Hashable, Identifiable {
        public var id: String { slug }
        public let slug: String, name: String, nameEnglish: String
        public let lat: Double, lon: Double
    }

    public static let places: [Place] = [
        .init(slug: "patra", name: "Πάτρα", nameEnglish: "Patras", lat: 38.2466, lon: 21.7346),
        .init(slug: "irakleio", name: "Ηράκλειο", nameEnglish: "Heraklion", lat: 35.3387, lon: 25.1442),
        .init(slug: "larisa", name: "Λάρισα", nameEnglish: "Larissa", lat: 39.6390, lon: 22.4191),
        .init(slug: "volos", name: "Βόλος", nameEnglish: "Volos", lat: 39.3622, lon: 22.9420),
        .init(slug: "ioannina", name: "Ιωάννινα", nameEnglish: "Ioannina", lat: 39.6650, lon: 20.8537),
        .init(slug: "chania", name: "Χανιά", nameEnglish: "Chania", lat: 35.5138, lon: 24.0180),
        .init(slug: "corfu", name: "Κέρκυρα", nameEnglish: "Corfu", lat: 39.6243, lon: 19.9217),
        .init(slug: "kavala", name: "Καβάλα", nameEnglish: "Kavala", lat: 40.9376, lon: 24.4129),
        .init(slug: "serres", name: "Σέρρες", nameEnglish: "Serres", lat: 41.0855, lon: 23.5476),
        .init(slug: "trikala", name: "Τρίκαλα", nameEnglish: "Trikala", lat: 39.5557, lon: 21.7679),
        .init(slug: "lamia", name: "Λαμία", nameEnglish: "Lamia", lat: 38.8990, lon: 22.4340),
        .init(slug: "chalkida", name: "Χαλκίδα", nameEnglish: "Chalkida", lat: 38.4636, lon: 23.5941),
        .init(slug: "kozani", name: "Κοζάνη", nameEnglish: "Kozani", lat: 40.3007, lon: 21.7887),
        .init(slug: "katerini", name: "Κατερίνη", nameEnglish: "Katerini", lat: 40.2719, lon: 22.5025),
        .init(slug: "veroia", name: "Βέροια", nameEnglish: "Veria", lat: 40.5238, lon: 22.2028),
        .init(slug: "komotini", name: "Κομοτηνή", nameEnglish: "Komotini", lat: 41.1224, lon: 25.4066),
        .init(slug: "xanthi", name: "Ξάνθη", nameEnglish: "Xanthi", lat: 41.1349, lon: 24.8880),
        .init(slug: "alexandroupoli", name: "Αλεξανδρούπολη", nameEnglish: "Alexandroupoli", lat: 40.8457, lon: 25.8739),
        .init(slug: "drama", name: "Δράμα", nameEnglish: "Drama", lat: 41.1505, lon: 24.1467),
        .init(slug: "agrinio", name: "Αγρίνιο", nameEnglish: "Agrinio", lat: 38.6214, lon: 21.4078),
        .init(slug: "arta", name: "Άρτα", nameEnglish: "Arta", lat: 39.1600, lon: 20.9850),
        .init(slug: "kastoria", name: "Καστοριά", nameEnglish: "Kastoria", lat: 40.5193, lon: 21.2687),
        .init(slug: "ptolemaida", name: "Πτολεμαΐδα", nameEnglish: "Ptolemaida", lat: 40.5150, lon: 21.6780),
        .init(slug: "naousa", name: "Νάουσα", nameEnglish: "Naousa", lat: 40.6292, lon: 22.0680),
        .init(slug: "mesologgi", name: "Μεσολόγγι", nameEnglish: "Missolonghi", lat: 38.3687, lon: 21.4295),
        .init(slug: "mitilini", name: "Μυτιλήνη", nameEnglish: "Mytilene", lat: 39.1067, lon: 26.5547),
        .init(slug: "salamina", name: "Σαλαμίνα", nameEnglish: "Salamis", lat: 37.9640, lon: 23.4930),
    ]

    /// The city chosen in Debug (its slug); set once at launch.
    nonisolated(unsafe) public static var slug = "patra"
    public static var place: Place { places.first { $0.slug == slug } ?? places[0] }
}

/// citybus.gr's API for the chosen city: what each answer is, and its conversion to the app's models.
public actor CityBusClient {
    public static let shared = CityBusClient()

    struct Access { let api: String, token: String, agency: String }
    private var access: Access?
    private var stopsCache: [StopDTO]?
    private var linesCache: [LineDTO]?
    /// The buses seen in the last arrivals of each stop, by id: their positions, for the map.
    private var seen: [String: Vehicle] = [:]

    struct StopDTO: Codable { let code: String; let name: String; let latitude: Double; let longitude: Double; let lineCodes: [String]? }
    struct RouteDTO: Codable { let code: String; let name: String; let direction: Int? }
    struct LineDTO: Codable { let code: String; let name: String; let color: String?; let routes: [RouteDTO]? }
    struct LiveDTO: Decodable {
        struct V: Decodable {
            let lineCode: String; let routeCode: String?; let routeName: String?
            let latitude: String?; let longitude: String?
            let departureMins: Int?; let departureSeconds: Int?; let vehicleCode: String?
        }
        let vehicles: [V]?
    }
    struct PointsDTO: Decodable { struct P: Decodable { let sequence: Int; let latitude: String; let longitude: String }; let routeCode: String; let routePoints: [P] }
    struct SeqDTO: Decodable { let sequence: Int; let code: String }
    struct TripDTO: Decodable { let routeCode: String; let tripTimeHour: Int; let tripTimeMinute: Int }

    /// The city page's API address, access token and agency number (as its own site reads them).
    func ensureAccess() async throws -> Access {
        if let access { return access }
        var req = URLRequest(url: URL(string: "https://\(CityBus.slug).citybus.gr/el/stops")!, timeoutInterval: 15)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let html = String(decoding: data, as: UTF8.self)
        func value(_ name: String, _ pattern: String) -> String? {
            Alerts.groups(Alerts.rx(name + pattern), html).first?[1] ?? nil
        }
        guard let token = value("token", #"\s*=\s*'([^']+)'"#), let agency = value("agencyCode", #"\s*=\s*(\d+)"#) else {
            throw URLError(.userAuthenticationRequired)
        }
        let a = Access(api: value("apiUrl", #"\s*=\s*'([^']+)'"#) ?? "https://rest.citybus.gr", token: token, agency: agency)
        access = a
        return a
    }

    func get<T: Decodable>(_ path: String, as: T.Type, retry: Bool = true) async throws -> T {
        let a = try await ensureAccess()
        var req = URLRequest(url: URL(string: "\(a.api)/api/v1/el/\(a.agency)/\(path)")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("Bearer \(a.token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && retry { access = nil; return try await get(path, as: T.self, retry: false) }  // the page's token changed
        guard code == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Saved for a day (stops and lines change rarely), and used however old without a signal.
    func cached<T: Codable>(_ name: String, _ fetch: () async throws -> T) async throws -> T {
        let file = City.current.caches.appendingPathComponent("\(name).json")
        if let at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(at) < 86_400, let d = try? JSONDecoder().decode(T.self, from: Data(contentsOf: file)) { return d }
        do {
            let fresh = try await fetch()
            try? JSONEncoder().encode(fresh).write(to: file, options: .atomic)
            return fresh
        } catch {
            if let d = try? JSONDecoder().decode(T.self, from: Data(contentsOf: file)) { return d }
            throw error
        }
    }

    func allStops() async throws -> [StopDTO] {
        if let stopsCache { return stopsCache }
        let s = try await cached("cb_stops") { try await get("stops", as: [StopDTO].self) }
        stopsCache = s
        return s
    }

    func allLines() async throws -> [LineDTO] {
        if let linesCache { return linesCache }
        let l = try await cached("cb_lines") { try await get("lines", as: [LineDTO].self) }
        linesCache = l
        return l
    }

    // MARK: the app's models

    public func lines() async throws -> [LineSummary] {
        try await allLines().map { LineSummary(id: $0.code, name: $0.name) }
    }

    /// A line's routes: each one's stops in order and its shape on the roads.
    public func detail(line: String) async throws -> LineDetail {
        guard let l = try await allLines().first(where: { $0.code == line }) else { throw URLError(.fileDoesNotExist) }
        let stops = Dictionary(try await allStops().map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
        let points = (try? await get("lines/\(line)/points", as: [PointsDTO].self)) ?? []
        var variants: [String: LineDetail.Variant] = [:], info: [String: LineDetail.StopInfo] = [:]
        for r in l.routes ?? [] {
            let seq = ((try? await get("routes/\(r.code)/sequence", as: [SeqDTO].self)) ?? []).sorted { $0.sequence < $1.sequence }.map(\.code)
            let shape = (points.first { $0.routeCode == r.code }?.routePoints ?? []).sorted { $0.sequence < $1.sequence }
                .compactMap { p in Double(p.latitude).flatMap { la in Double(p.longitude).map { [la, $0] } } }
            for c in seq { if let s = stops[c] { info[c] = .init(name: s.name, lat: s.latitude, lon: s.longitude) } }
            let headsign = r.name.split(separator: "-").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? r.name
            variants[r.code] = .init(headsign: headsign, shape: shape, stops: seq.filter { info[$0] != nil })
        }
        return LineDetail(id: line, variants: variants, stops: info)
    }

    /// Every stop with the lines that serve it (the stop index: search, nearby, the trip planner).
    public func stopIndex() async throws -> [String: (name: String, lat: Double, lon: Double, lines: [String])] {
        Dictionary(try await allStops().map { ($0.code, ($0.name, $0.latitude, $0.longitude, $0.lineCodes ?? [])) }, uniquingKeysWith: { a, _ in a })
    }

    /// A stop's lines: the buses on their way with minutes (and where they are), the rest listed.
    public func stopLines(stopID: String, names: [String: LineSummary] = [:]) async throws -> [StopLine] {
        let live = try await get("stops/live/\(stopID)", as: LiveDTO.self).vehicles ?? []
        let served = try await allStops().first { $0.code == stopID }?.lineCodes ?? []
        var order: [String] = [], rows: [String: StopLine] = [:]
        func row(_ l: String) {
            guard rows[l] == nil else { return }
            order.append(l)
            rows[l] = StopLine(line: l, name: names[l]?.name ?? "", nameEnglish: "", lineCode: "", routeCodes: [], arrivalsMinutes: [], vehicles: [])
        }
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value.positionAt ?? now) < 600 }  // gone off the road
        for v in live.sorted(by: { ($0.departureMins ?? 0) * 60 + ($0.departureSeconds ?? 0) < ($1.departureMins ?? 0) * 60 + ($1.departureSeconds ?? 0) }) {
            row(v.lineCode)
            let id = v.vehicleCode ?? "\(v.lineCode)-\(v.departureMins ?? 0)"
            rows[v.lineCode]!.arrivalsMinutes.append(max(0, v.departureMins ?? 0))
            rows[v.lineCode]!.vehicles.append(id)
            if let la = v.latitude.flatMap(Double.init), let lo = v.longitude.flatMap(Double.init) {
                seen[id] = Vehicle(id: id, latitude: la, longitude: lo, bearing: nil, positionAt: now, variant: v.routeCode)
            }
        }
        for l in served { row(l) }
        return order.compactMap { rows[$0] }
    }

    /// The buses of a line last seen on their way to a stop (citybus.gr gives positions only there).
    public func live(line: String) -> LineLive {
        LineLive(line: line, vehicles: seen.values.filter { $0.variant.map { v in linesCache?.first { $0.code == line }?.routes?.contains { $0.code == v } ?? false } ?? false })
    }

    /// A line's timetable on a day: each route's departures from its first stop.
    public func timetable(line: String, on day: Date) async throws -> [Timetable] {
        guard let l = try await allLines().first(where: { $0.code == line }) else { return [] }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let iso = (cal.component(.weekday, from: day) + 5) % 7 + 1  // 1 Monday … 7 Sunday
        let start = cal.startOfDay(for: day)
        var columns: [(String, [Date])] = []
        for r in (l.routes ?? []).prefix(2) {
            guard let first = ((try? await get("routes/\(r.code)/sequence", as: [SeqDTO].self)) ?? []).min(by: { $0.sequence < $1.sequence })?.code else { continue }
            let trips = (try? await get("trips/stop/\(first)/day/\(iso)", as: [TripDTO].self)) ?? []
            let times = trips.filter { $0.routeCode == r.code }.map { start.addingTimeInterval(Double($0.tripTimeHour * 3600 + $0.tripTimeMinute * 60)) }.sorted()
            columns.append((r.name, times))
        }
        guard !columns.isEmpty else { return [] }
        let name = columns.count > 1 ? columns[0].0 : (columns.first?.0 ?? l.name)
        return [Timetable(code: line, name: name, nameEnglish: "", go: columns[0].1, come: columns.count > 1 ? columns[1].1 : [])]
    }
}
