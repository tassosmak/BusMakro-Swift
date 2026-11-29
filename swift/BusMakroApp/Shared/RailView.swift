import BusMakroKit
import Combine
import MapKit
import SwiftUI

/// Metro and tram: the lines and stations on the map, and a station's next trains in the panel.
/// Trains have no live positions, so the times are STASY's timetable (marked "scheduled").

extension Rail {
    /// The newest timetable the phone has: the one shipped with the app (Rail.json, from
    /// tools/build_rail.py), or a later one downloaded by `refresh()`.
    /// Per city, and kept only once loaded: a memo that kept an empty answer (asked once too early)
    /// left the metro out of the trip planner for the whole run.
    nonisolated(unsafe) private static var loaded: [City: Rail] = [:]
    private static let loadLock = NSLock()
    static var shared: Rail? {
        let city = City.current
        loadLock.lock(); if let r = loaded[city] { loadLock.unlock(); return r }; loadLock.unlock()
        let r = load(for: city)
        if let r { loadLock.lock(); loaded[city] = r; loadLock.unlock() }
        NSLog("BusMakro rail for %@: %@", city.rawValue, r == nil ? "none" : "\(r!.stations.count) stations")
        return r
    }

    private static func load(for city: City) -> Rail? {
        // Thessaloniki: its metro's lines and stations (tools/thess_metro.py), no timetable
        guard city.isAthens else {
            guard city == .thessaloniki else { return nil }  // citybus.gr cities: buses only
            return Bundle.main.url(forResource: "ThessRail", withExtension: "json")
                .flatMap { try? Data(contentsOf: $0) }.flatMap { try? Rail.load($0) }
        }
        let shipped = Bundle.main.url(forResource: "Rail", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? Rail.load($0) }
        let saved = (try? Data(contentsOf: savedURL)).flatMap { try? Rail.load($0) }
        guard let saved, newer(saved, than: shipped) else { return shipped }
        return saved
    }

    /// Rebuilt from STASY's feed every week by a GitHub Action and published with the website.
    private static let remote = URL(string: "https://tassosmak.github.io/BusMakro-Swift/rail.json")!
    private static var savedURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("rail.json")
    }

    private static func newer(_ a: Rail, than b: Rail?) -> Bool {
        (a.valid?.last ?? "") > (b?.valid?.last ?? "")
    }

    /// Once a week: fetch the published timetable and keep it when it runs later than ours (used
    /// from the next launch, so nothing changes under you).
    static func refresh() async {
        let key = "railChecked"
        if let last = UserDefaults.standard.object(forKey: key) as? Date, Date().timeIntervalSince(last) < 7 * 86_400 { return }
        let req = URLRequest(url: remote, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200, let got = try? Rail.load(data) else { return }
        UserDefaults.standard.set(Date(), forKey: key)
        guard newer(got, than: shared) else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: savedURL, options: .atomic)
    }
}

extension Rail.Station {
    var shown: String { Names.place(name, nameEnglish) }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

extension Rail.Line {
    var tint: Color { Color(hex: color) }
    var shown: String { Names.greek ? name : nameEnglish }
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0x666666
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// "#RRGGBB", for keeping a picked colour in the settings.
    var hex: String {
        let r = resolve(in: EnvironmentValues())
        func c(_ x: Float) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r.red), c(r.green), c(r.blue))
    }
}

extension Model {
    func openStation(_ id: String) {
        searchActive = false
        withAnimation { screen = .station(id) }
    }

    /// Stations whose name matches the search (Greek or Latin letters).
    var stationResults: [(id: String, station: Rail.Station)] {
        let q = Translit.normalize(searchText)
        guard q.count >= 2, let rail = Rail.shared else { return [] }
        var out: [(id: String, station: Rail.Station)] = []
        for (id, s) in rail.stations where Translit.normalize(s.name).contains(q) || Translit.normalize(s.nameEnglish).contains(q) {
            out.append((id, s))
        }
        out.sort { $0.station.name < $1.station.name }
        return Array(out.prefix(5))
    }
}

/// A line's badge: "M1" in its colour, or "T6" for the tram.
struct RailBadge: View {
    let line: String
    var small = false
    var body: some View {
        Text(line)
            .font(.system(size: small ? 10 : 13, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            .frame(minWidth: small ? 22 : 34).frame(height: small ? 16 : 28).padding(.horizontal, small ? 2 : 6)
            .modifier(TintedGlass(color: Rail.shared?.line(line)?.tint ?? .gray, radius: small ? 5 : Style.badgeRadius))
            .accessibilityLabel(Text(Rail.shared?.line(line)?.shown ?? line))
    }
}

/// A station on the map: a white square with the colour of its (first) line.
struct StationPin: View {
    let station: Rail.Station
    var selected = false
    var body: some View {
        let tram = station.lines.allSatisfy { $0.hasPrefix("T") }
        Image(systemName: tram ? "tram.fill" : "m.square.fill")
            .font(.system(size: selected ? 15 : 11, weight: .bold))
            .foregroundStyle(Rail.shared?.line(station.lines.first ?? "")?.tint ?? .gray)
            .frame(width: selected ? 26 : 18, height: selected ? 26 : 18)
            .background(.white, in: RoundedRectangle(cornerRadius: selected ? 7 : 5))
            .overlay(RoundedRectangle(cornerRadius: selected ? 7 : 5).stroke(selected ? Color.orange : .black.opacity(0.15), lineWidth: selected ? 2.5 : 1))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .animation(.smooth(duration: 0.25), value: selected)
            .frame(width: 40, height: 40).contentShape(Rectangle())
    }
}

/// The panel for a station: its lines, then the next trains each way.
struct StationContent: View {
    @Bindable var model: Model
    let id: String
    @State private var now = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        if let rail = Rail.shared, let st = rail.stations[id] {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(st.lines, id: \.self) { RailBadge(line: $0, small: true) }
                    if let m = model.userLocation.map({ Geo.distance($0.latitude, $0.longitude, st.lat, st.lon) }) {
                        Spacer()
                        Text(Geo.format(metres: m)).font(.scaled(11)).foregroundStyle(.subtle)
                    }
                }
                if rail.frequencyOnly {
                    service(rail, st)
                } else if rail.isOutOfDate(now) && Flags.on(.railFrequencies) {
                    frequencies(rail, st)
                } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        let groups = grouped(rail.next(at: id, from: now, count: 4))
                        if groups.isEmpty {
                            Text("No more trains today.").font(.scaled(12)).foregroundStyle(.subtle).padding(.top, 20)
                        }
                        ForEach(Array(groups.enumerated()), id: \.element.key) { i, g in
                            TrainCard(line: g.line, to: g.to, departures: g.deps).appearing(i)
                        }
                        Text(rail.isOutOfDate(now)
                             ? "Times from STASY's last published timetable (to \(Self.until(rail))): today's trains can differ. Trains have no live data."
                             : "Scheduled times from STASY's timetable: trains have no live data.")
                            .font(.scaled(10)).foregroundStyle(.subtle).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity).padding(.top, 6)
                    }
                }
                }
            }
            .onReceive(timer) { now = $0 }
        }
    }

    /// The timetable's last day, "31 October" (it said "summer 2026" whatever the feed).
    static func until(_ rail: Rail) -> String {
        guard let v = rail.valid?.last, v.count == 8, let y = Int(v.prefix(4)), let m = Int(v.dropFirst(4).prefix(2)), let d = Int(v.suffix(2)),
              let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d)) else { return "?" }
        return date.formatted(.dateTime.day().month(.wide))
    }

    private static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = OASAClient.athens; return f }()

    /// A metro with no timetable (Thessaloniki's): whether trains run now and about how often, then
    /// each line and direction from here, in the same cards as Athens's next trains.
    private func service(_ rail: Rail, _ st: Rail.Station) -> some View {
        let s = ThessMetro.service(at: now), open = ThessMetro.isOpen(at: now)
        let next = now < s.first ? s.first : ThessMetro.service(at: s.last.addingTimeInterval(60)).first
        let every = rail.headway(at: id).map { $0 == 4.5 ? "4½" : String(Int($0)) }
        return ScrollView {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: open ? "clock.fill" : "moon.zzz.fill").font(.scaled(17))
                        .foregroundStyle(open ? Color.liveText : Color.laterText).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(open ? (every.map { String(localized: "A train about every \($0) min") } ?? String(localized: "Trains running"))
                                  : String(localized: "Closed"))
                            .font(.scaled(15, .semibold, design: .rounded))
                        Text(open ? String(localized: "Last trains around \(Self.hm.string(from: s.last))")
                                  : String(localized: "First train \(Self.hm.string(from: next))"))
                            .font(.scaled(11)).foregroundStyle(.subtle)
                    }
                    Spacer()
                }
                .padding(10)
                .card()
                .accessibilityElement(children: .combine)
                ForEach(st.lines, id: \.self) { lid in
                    ForEach(rail.line(lid)?.dirs.filter { $0.stations.last != id } ?? [], id: \.d) { dir in
                        let to = Names.place(dir.to, rail.stations.values.first { $0.name == dir.to }?.nameEnglish)
                        HStack(spacing: 10) {
                            RailBadge(line: lid)
                            Text("→ \(to)").font(.scaled(13, .semibold))
                            Spacer()
                        }
                        .padding(10)
                        .card()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Speak.join([rail.line(lid)?.shown ?? lid, String(localized: "towards \(to)")]))
                    }
                }
                Text("THEMA publishes no timetable: how often trains run and the hours are from its announced service. Trains have no live data.")
                    .font(.scaled(10)).foregroundStyle(.subtle).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.top, 6)
            }
        }
    }

    /// STASY's timetable has run out: how often each line runs here, not exact (wrong) times.
    private func frequencies(_ rail: Rail, _ st: Rail.Station) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(st.lines, id: \.self) { lid in
                    ForEach(rail.line(lid)?.dirs.filter { $0.stations.last != id } ?? [], id: \.d) { dir in
                        HStack(spacing: 10) {
                            RailBadge(line: lid)
                            Text("→ \(Names.place(dir.to, rail.stations.values.first { $0.name == dir.to }?.nameEnglish))")
                                .font(.scaled(13, .semibold))
                            Spacer()
                            if let n = rail.every(id, line: lid, direction: dir.d, at: now) {
                                Text("every ~\(n) min").font(.scaled(15, .semibold, design: .rounded)).monospacedDigit()
                            }
                        }
                        .padding(10)
                        .card()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Speak.join([rail.line(lid)?.shown ?? lid,
                                                        String(localized: "towards \(Names.place(dir.to, rail.stations.values.first { $0.name == dir.to }?.nameEnglish))"),
                                                        rail.every(id, line: lid, direction: dir.d, at: now).map { String(localized: "about every \(Speak.minutes($0))") }]))
                    }
                }
                Text("STASY hasn't published this season's timetable yet, so these are how often trains run, not exact times.")
                    .font(.scaled(10)).foregroundStyle(.subtle).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.top, 6)
            }
        }
    }

    private func grouped(_ deps: [Rail.Departure]) -> [(key: String, line: String, to: String, deps: [Rail.Departure])] {
        var order: [String] = [], by: [String: [Rail.Departure]] = [:]
        for d in deps {
            let k = "\(d.line)|\(d.direction)"
            if by[k] == nil { order.append(k) }
            by[k, default: []].append(d)
        }
        return order.map { k in (k, by[k]![0].line, by[k]![0].to, by[k]!) }
    }
}

/// One line and direction at a station: "M1 → Κηφισιά" and its next trains.
struct TrainCard: View {
    let line: String, to: String
    let departures: [Rail.Departure]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // the largest text sizes: stacked, so the name and times get the whole width
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            RailBadge(line: line)
            VStack(alignment: .leading, spacing: 2) {
                Text("→ \(Names.place(to, Rail.shared?.stations.values.first { $0.name == to }?.nameEnglish))")
                    .font(.scaled(13, .semibold))
                Text(departures.dropFirst().map { $0.at.formatted(date: .omitted, time: .shortened) }.joined(separator: " · "))
                    .font(.scaled(11)).foregroundStyle(.subtle)
            }
            if !typeSize.isAccessibilitySize { Spacer() }
            if let first = departures.first {
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
                    Text(first.minutes == 0 ? String(localized: "Now") : String(localized: "\(first.minutes) min"))
                        .font(.scaled(17, .semibold, design: .rounded)).monospacedDigit()
                    Text(first.at.formatted(date: .omitted, time: .shortened)).font(.scaled(10)).foregroundStyle(.subtle)
                }
            }
        }
        .padding(10)
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Speak.join([Rail.shared?.line(line)?.shown ?? line,
                                        String(localized: "towards \(Names.place(to, Rail.shared?.stations.values.first { $0.name == to }?.nameEnglish))")]))
        .accessibilityValue(Speak.join([departures.first.map { $0.minutes == 0 ? String(localized: "leaving now") : String(localized: "in \(Speak.minutes($0.minutes)), at \(Speak.time($0.at))") },
                                        departures.count > 1 ? String(localized: "then \(departures.dropFirst().map { Speak.time($0.at) }.joined(separator: ", "))") : nil,
                                        String(localized: "scheduled")]))
    }
}

/// The tram lines' real tracks (RailShapes.json, from OpenStreetMap through tools/rail_shapes.py): STASY's
/// feed has no shapes, and straight lines between tram stops cut across buildings and parks.
/// The metro stays straight between stations (it runs underground).
enum RailShapes {
    static var all: [String: [CLLocationCoordinate2D]] { CityMemo.value("railShapes") {  // per city: a switch of city loads the new one's
        // Thessaloniki: its metro's tracks, from the same file as its stations
        if City.current == .thessaloniki { return Dictionary(Suburban.load("ThessMetro").map { ($0.id, $0.coordinates) }, uniquingKeysWith: { a, _ in a }) }
        guard let url = Bundle.main.url(forResource: "RailShapes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: [[Double]]].self, from: data) else { return [:] }
        return raw.mapValues { $0.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil } }
    } }
}

/// The metro and tram lines on the map: trams along their tracks, the metro straight between stations.
struct RailMapLayer: MapContent {
    let rail: Rail
    let selected: String?
    /// Zoomed far out only the lines show (the station squares would cover them), and the selected one.
    var stations = true
    /// Which kinds to draw ("metro", "tram"): the map's layer options.
    var kinds: Set<String> = ["metro", "tram"]
    let onTap: (String) -> Void

    var body: some MapContent {
        ForEach(rail.lines.filter { kinds.contains($0.kind) }) { line in
            if let dir = line.dirs.first {
                let coords = RailShapes.all[line.id] ?? dir.stations.compactMap { rail.stations[$0]?.coordinate }
                MapPolyline(coordinates: coords).stroke(line.tint.opacity(0.75), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
        }
        ForEach(Array(rail.stations.keys).sorted(), id: \.self) { id in
            if let st = rail.stations[id], (stations && st.lines.contains { l in rail.line(l).map { kinds.contains($0.kind) } ?? false })
                || id == selected {
                Annotation("", coordinate: st.coordinate) {
                    StationPin(station: st, selected: id == selected)
                        .onTapGesture { onTap(id) }
                        .accessibilityLabel(Text("Station \(st.shown)"))
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}
