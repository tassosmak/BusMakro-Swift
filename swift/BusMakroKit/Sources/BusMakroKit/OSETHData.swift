import Compression
import Foundation

/// Thessaloniki's lines, routes, stops and timetables straight from OSETH's open GTFS feed on
/// data.gov.gr (the Thessaloniki Transport Authority's own data), not through staseis-rt. Live buses
/// and arrivals still come from staseis-rt: OASTH's live API needs a key we don't have.
///
/// OSETH publishes a new release every couple of weeks. The newest one is found through
/// data.gov.gr's catalogue (CKAN), downloaded once (~9 MB), and turned into one small file per line
/// in the city's caches folder; looked for again once a day. A release whose dates have passed is
/// still used for the timetable, by the same weekday (as staseis-rt does).
public actor OSETHData {
    public static let shared = OSETHData()

    static let dataset = "42c9a7da-c86c-48b1-914c-f340e8bef00d"
    private var dir: URL { City.thessaloniki.caches.appendingPathComponent("oseth", isDirectory: true) }
    private var building: Task<Void, Error>?

    struct Index: Codable {
        let version: String
        let lines: [LineSummary]
        /// service id → the dates it runs ("yyyyMMdd").
        let services: [String: [String]]
    }
    struct LineFile: Codable {
        let detail: LineDetail
        /// Each trip's first departure: direction (0/1), service id, minutes after midnight.
        let departures: [Departure]
        let headsigns: [String: String]  // direction → headsign
    }
    struct Departure: Codable { let d: Int; let s: String; let m: Int }

    private var index: Index?
    private var lineFiles: [String: LineFile] = [:]

    // MARK: Asked by the app

    /// Every line, from OSETH (nil when the feed can't be had: the caller falls back to staseis-rt).
    public func lines() async -> [LineSummary]? { try? await ready().lines }

    public func detail(line: String) async -> LineDetail? { (try? await file(line))?.detail }

    /// A line's departures on a day, each way, as one Timetable.
    public func timetable(line: String, on day: Date = Date()) async -> [Timetable]? {
        guard let ix = try? await ready(), let f = try? await file(line) else { return nil }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let df = DateFormatter(); df.dateFormat = "yyyyMMdd"; df.timeZone = OASAClient.athens
        let used = Set(f.departures.map(\.s))
        var running = Self.running(on: df.string(from: day), ix, used)
        if running.isEmpty {
            // past the release's dates (or before them): the latest day in it on the same weekday
            let weekday = cal.component(.weekday, from: day)
            let days = Set(used.flatMap { ix.services[$0] ?? [] }).compactMap(df.date(from:))
                .filter { cal.component(.weekday, from: $0) == weekday }.sorted()
            if let d = days.last { running = Self.running(on: df.string(from: d), ix, used) }
        }
        let start = cal.startOfDay(for: day)
        func times(_ dir: Int) -> [Date] {
            f.departures.filter { $0.d == dir && running.contains($0.s) }.map { start.addingTimeInterval(Double($0.m) * 60) }.sorted()
        }
        let go = times(0), come = times(1)
        guard !go.isEmpty || !come.isEmpty else { return [] }
        let name = [f.headsigns["0"], f.headsigns["1"]].compactMap { $0 }.joined(separator: " / ")
        return [Timetable(code: line, name: name, nameEnglish: "", go: go, come: come)]
    }

    private static func running(on date: String, _ ix: Index, _ used: Set<String>) -> Set<String> {
        Set(used.filter { ix.services[$0]?.contains(date) ?? false })
    }

    // MARK: The feed

    /// The built data, building it the first time (or when a newer release is out, checked daily).
    private func ready() async throws -> Index {
        if index == nil, let d = try? Data(contentsOf: dir.appendingPathComponent("index.json")) {
            index = try? JSONDecoder().decode(Index.self, from: d)
        }
        let checked = dir.appendingPathComponent("checked")
        let last = (try? checked.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if index == nil || Date().timeIntervalSince(last) > 86_400 {
            if let b = building { try await b.value } else {
                let t = Task { try await self.refresh() }
                building = t
                defer { building = nil }
                do { try await t.value } catch { if index == nil { throw error } }  // an older build still serves
            }
        }
        guard let index else { throw URLError(.cannotLoadFromNetwork) }
        return index
    }

    private func file(_ line: String) async throws -> LineFile {
        _ = try await ready()
        if let f = lineFiles[line] { return f }
        let url = dir.appendingPathComponent("lines").appendingPathComponent(Self.safe(line) + ".json")
        let f = try JSONDecoder().decode(LineFile.self, from: Data(contentsOf: url))
        lineFiles[line] = f
        return f
    }

    static func safe(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }

    /// The newest release from data.gov.gr; downloaded and built only if it isn't the one we have.
    private func refresh() async throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let (version, url) = try await Self.latest()
        FileManager.default.createFile(atPath: dir.appendingPathComponent("checked").path, contents: Data())
        if index?.version == version { return }
        let (zip, resp) = try await URLSession.shared.data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let built = try await Task.detached(priority: .utility) { try Self.build(zip: zip, version: version) }.value
        try write(built)
    }

    /// data.gov.gr's catalogue: the dataset's newest GTFS zip and when it was published.
    static func latest() async throws -> (String, URL) {
        let api = URL(string: "https://data.gov.gr/api/3/action/package_show?id=\(dataset)")!
        let (data, _) = try await URLSession.shared.data(for: URLRequest(url: api, timeoutInterval: 20))
        struct Answer: Decodable { struct R: Decodable { let url: String?; let created: String? }; struct P: Decodable { let resources: [R] }; let result: P }
        let r = try JSONDecoder().decode(Answer.self, from: data).result.resources
            .filter { ($0.url ?? "").hasSuffix("gtfs.zip") && $0.created != nil }
            .max { $0.created! < $1.created! }
        guard let r, let u = r.url.flatMap(URL.init(string:)) else { throw URLError(.resourceUnavailable) }
        return (r.created!, u)
    }

    struct Built { let index: Index; let files: [String: LineFile] }

    private func write(_ b: Built) throws {
        let lines = dir.appendingPathComponent("lines", isDirectory: true)
        try? FileManager.default.removeItem(at: lines)
        try FileManager.default.createDirectory(at: lines, withIntermediateDirectories: true)
        for (id, f) in b.files {
            try JSONEncoder().encode(f).write(to: lines.appendingPathComponent(Self.safe(id) + ".json"), options: .atomic)
        }
        try JSONEncoder().encode(b.index).write(to: dir.appendingPathComponent("index.json"), options: .atomic)
        index = b.index
        lineFiles = [:]
    }

    // MARK: GTFS → the app's shapes

    static func build(zip: Data, version: String) throws -> Built {
        let entries = try Zip.entries(zip)
        // each table row by row (stop_times has ~660,000: all at once as dictionaries was too much memory)
        func each(_ name: String, required: Bool = true, _ body: (CSV.Row) -> Void) throws {
            guard let e = entries[name] else { if required { throw URLError(.cannotDecodeContentData) }; return }
            CSV.each(try Zip.extract(e, from: zip), body)
        }
        // English names, by the Greek text they translate
        var en: [String: [String: String]] = [:]  // table.field → greek → english
        try each("translations.txt", required: false) { r in
            guard (r["language"] ?? "").hasPrefix("en") else { return }
            en["\(r["table_name"] ?? "").\(r["field_name"] ?? "")", default: [:]][r["field_value"] ?? ""] = r["translation"]
        }
        // stops
        var stops: [String: LineDetail.StopInfo] = [:]
        try each("stops.txt") { r in
            guard let id = r["stop_id"], let lat = Double(r["stop_lat"] ?? ""), let lon = Double(r["stop_lon"] ?? "") else { return }
            stops[id] = LineDetail.StopInfo(name: r["stop_name"] ?? "", lat: lat, lon: lon)
        }
        // routes → lines (a line has a route per direction)
        var lineOf: [String: String] = [:], names: [String: (String, String?)] = [:], order: [String] = []
        try each("routes.txt") { r in
            guard let rid = r["route_id"], let line = r["route_short_name"], !line.isEmpty else { return }
            lineOf[rid] = line
            if names[line] == nil {
                let n = r["route_long_name"] ?? ""
                names[line] = (n, en["routes.route_long_name"]?[n]); order.append(line)
            }
        }
        // trips
        struct Trip { let line: String; let service: String; let dir: Int; let headsign: String; let shape: String }
        var trips: [String: Trip] = [:]
        try each("trips.txt") { r in
            guard let tid = r["trip_id"], let line = r["route_id"].flatMap({ lineOf[$0] }) else { return }
            trips[tid] = Trip(line: line, service: r["service_id"] ?? "", dir: Int(r["direction_id"] ?? "") ?? 0,
                              headsign: r["trip_headsign"] ?? "", shape: r["shape_id"] ?? tid)
        }
        // one trip per shape gives that variant's stops
        var sample: [String: String] = [:]  // shape → trip
        for (tid, t) in trips where sample[t.shape] == nil { sample[t.shape] = tid }
        let sampled = Set(sample.values)
        // stop times: each trip's first departure; the sampled trips' stops in order
        var first: [String: (seq: Int, m: Int)] = [:], seqStops: [String: [(Int, String)]] = [:]
        try each("stop_times.txt") { r in
            guard let tid = r["trip_id"], trips[tid] != nil, let seq = Int(r["stop_sequence"] ?? "") else { return }
            if first[tid].map({ seq < $0.seq }) ?? true, let m = minutes(r["departure_time"] ?? r["arrival_time"] ?? "") { first[tid] = (seq, m) }
            if sampled.contains(tid), let s = r["stop_id"] { seqStops[tid, default: []].append((seq, s)) }
        }
        // shapes
        var shapes: [String: [(Int, Double, Double)]] = [:]
        try each("shapes.txt") { r in
            guard let id = r["shape_id"], let lat = Double(r["shape_pt_lat"] ?? ""), let lon = Double(r["shape_pt_lon"] ?? ""),
                  let seq = Int(r["shape_pt_sequence"] ?? "") else { return }
            shapes[id, default: []].append((seq, lat, lon))
        }
        // services
        var services: [String: [String]] = [:]
        try each("calendar_dates.txt", required: false) { r in
            guard r["exception_type"] == "1" else { return }
            if let s = r["service_id"], let d = r["date"] { services[s, default: []].append(d) }
        }
        // per line
        var files: [String: LineFile] = [:]
        let byLine = Dictionary(grouping: trips, by: { $0.value.line })
        for (line, ts) in byLine {
            var variants: [String: LineDetail.Variant] = [:], used: [String: LineDetail.StopInfo] = [:], heads: [String: String] = [:]
            for shape in Set(ts.map(\.value.shape)) {
                guard let tid = sample[shape], let t = trips[tid] else { continue }
                let ids = (seqStops[tid] ?? []).sorted { $0.0 < $1.0 }.map(\.1)
                for i in ids { used[i] = stops[i] }
                let pts = (shapes[shape] ?? []).sorted { $0.0 < $1.0 }.map { [$0.1, $0.2] }
                variants[shape] = LineDetail.Variant(headsign: t.headsign, shape: pts, stops: ids)
                if heads[String(t.dir)] == nil { heads[String(t.dir)] = t.headsign }
            }
            let deps = ts.compactMap { tid, t in first[tid].map { Departure(d: t.dir, s: t.service, m: $0.m) } }
            files[line] = LineFile(detail: LineDetail(id: line, variants: variants, stops: used), departures: deps, headsigns: heads)
        }
        let lines = order.filter { files[$0] != nil }.map { LineSummary(id: $0, name: names[$0]?.0 ?? "", nameEnglish: names[$0]?.1) }
        return Built(index: Index(version: version, lines: lines, services: services), files: files)
    }

    /// "25:10:00" → 1510 (GTFS times run past midnight).
    static func minutes(_ t: String) -> Int? {
        let p = t.split(separator: ":").compactMap { Int($0) }
        return p.count >= 2 ? p[0] * 60 + p[1] : nil
    }
}

/// Just enough ZIP to read a GTFS release: the central directory, and stored or deflated entries.
enum Zip {
    struct Entry { let method: UInt16; let compressed: Int; let size: Int; let offset: Int }

    static func entries(_ d: Data) throws -> [String: Entry] {
        let b = [UInt8](d)
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // the end-of-central-directory record, searched for from the end (a comment may follow it)
        guard b.count > 22, let end = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1)
            .first(where: { u32($0) == 0x0605_4b50 }) else { throw URLError(.cannotDecodeContentData) }
        var p = u32(end + 16), out: [String: Entry] = [:]
        for _ in 0..<u16(end + 10) {
            guard u32(p) == 0x0201_4b50 else { throw URLError(.cannotDecodeContentData) }
            let n = u16(p + 28), m = u16(p + 30), k = u16(p + 32)
            let name = String(decoding: b[(p + 46)..<(p + 46 + n)], as: UTF8.self)
            out[(name as NSString).lastPathComponent] = Entry(method: UInt16(u16(p + 10)), compressed: u32(p + 20), size: u32(p + 24), offset: u32(p + 42))
            p += 46 + n + m + k
        }
        return out
    }

    static func extract(_ e: Entry, from d: Data) throws -> Data {
        let start = d.startIndex + e.offset
        let local = [UInt8](d[start..<(start + 30)])
        let n = Int(local[26]) | Int(local[27]) << 8, m = Int(local[28]) | Int(local[29]) << 8
        let from = start + 30 + n + m
        let src = d[from..<(from + e.compressed)]
        if e.method == 0 { return Data(src) }
        guard e.method == 8 else { throw URLError(.cannotDecodeContentData) }
        var out = Data(count: e.size)
        let got = out.withUnsafeMutableBytes { dst in
            src.withUnsafeBytes { s in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size,
                                          s.bindMemory(to: UInt8.self).baseAddress!, e.compressed, nil, COMPRESSION_ZLIB)
            }
        }
        guard got == e.size else { throw URLError(.cannotDecodeContentData) }
        return out
    }
}

/// CSV rows as dictionaries by header (quotes handled; a BOM dropped).
enum CSV {
    /// One row: its fields, read by column name.
    struct Row {
        let keys: [String: Int]
        let fields: [String]
        subscript(_ k: String) -> String? { keys[k].flatMap { $0 < fields.count ? fields[$0] : nil } }
    }

    static func each(_ data: Data, _ body: (Row) -> Void) {
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var lines = text.split(whereSeparator: \.isNewline).makeIterator()
        guard let head = lines.next() else { return }
        let keys = Dictionary(fields(head).enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        while let l = lines.next() { body(Row(keys: keys, fields: fields(l))) }
    }

    static func fields(_ line: Substring) -> [String] {
        guard line.contains("\"") else { return line.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        var out: [String] = [], cur = "", quoted = false
        for c in line {
            if c == "\"" { quoted.toggle() }
            else if c == ",", !quoted { out.append(cur); cur = "" }
            else { cur.append(c) }
        }
        out.append(cur)
        return out
    }
}
