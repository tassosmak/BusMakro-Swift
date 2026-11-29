import BusMakroKit
import CoreLocation
import MapKit
import Foundation
import Observation
import SwiftUI
import Network

/// The app's state, mirroring the Mac app: home (nearby stops / favourites) → a stop's lines.
@MainActor @Observable
final class Model: NSObject, CLLocationManagerDelegate {
    enum Screen: Equatable { case home, stop(Stop), line(String, Stop?), station(String) }
    enum LineTab: Hashable { case arrivals, route, timetable }
    enum HomeTab: Hashable { case nearby, favourites }

    var screen: Screen = .home {
        // which way the panel moves: deeper (home → stop → line) or back
        didSet { navForward = Self.depth(screen) >= Self.depth(oldValue) }
    }
    @ObservationIgnored var navForward = true
    static func depth(_ s: Screen) -> Int {
        switch s { case .home: 0; case .stop, .station: 1; case .line: 2 }
    }
    var homeTab: HomeTab = .nearby
    /// The stops near you; at launch the ones from last time, until your location and the network answer.
    var stops: [Stop] = Model.loadStops("nearby")
    var lines: [LineSummary] = []
    /// The open stop's and line's state, new for each one (the old one's refresh is stopped).
    var stopScreen = StopScreen() { willSet { stopScreen.task?.cancel() } }
    var lineScreen = LineScreen() {
        willSet {
            lineScreen.task?.cancel()
            // its timetable stays for next time (see LineScreen.Cached)
            if let c = lineScreen.cached { timetableCache[c.timetable.line] = c }
        }
    }
    @ObservationIgnored var timetableCache: [String: LineScreen.Cached] = [:]
    var favourites: [Stop] = Model.loadStops("favorites")
    var recents: [Stop] = Model.loadStops("recents")
    /// Favourite lines (ids such as "040"), in the order you added them.
    var favouriteLines: [String] = UserDefaults.standard.stringArray(forKey: City.current.key("favoriteLines")) ?? []
    var nicknames: [String: String] = Nicknames.all
    var userLocation: CLLocationCoordinate2D?
    // riding detection (RideDetect.swift)
    /// The bus you seem to be on: you've moved with it for two readings.
    var onBoard: OnBoard?
    /// "Wake me" asked for this bus: the line screen opens its stops ahead once it's loaded.
    var askRide: String?
    @ObservationIgnored var rideHits: [String: RideHit] = [:]
    @ObservationIgnored var rideCheckAt = Date.distantPast
    @ObservationIgnored var rideDismissed: Set<String> = []
    var error: String?
    var searchText = ""
    /// The search field is open (focused or holding text): results drop down under it, the panel hides.
    var searchActive = false
    private(set) var stopsOrigin: CLLocationCoordinate2D?
    var centredOnUser = false
    // the buses on the map (MapBuses.swift)
    /// Where each bus is drawn now (moved along its road once a second, see Movement).
    var drawn: [String: CLLocationCoordinate2D] = [:]
    /// The same positions, not observed: what `approaching` reads, so the views using it (the panel, the
    /// arrivals, each bus pin's VoiceOver text) aren't rebuilt every second, only when `approachingStamp` moves.
    @ObservationIgnored var drawnNow: [String: CLLocationCoordinate2D] = [:]
    /// Moves when a bus's minutes or stops away to the chosen stop change (what you'd see).
    var approachingStamp = 0
    @ObservationIgnored var approachingSeen: [String] = []
    /// Where the line's scheduled buses would be (OASA's plan), with no live bus near: drawn faded.
    var plannedDrawn: [String: CLLocationCoordinate2D] = [:]
    var routes: [String: Movement.Route] = [:]
    var holds: [String: Double] = [:]
    /// Feed gliding: when the last fixes came in (the corrections in `holds` fade from then).
    var renewedAt = Date()
    var moveTask: Task<Void, Never>?
    /// Counts the once-a-second moves (the map follows a pinned bus on each).
    var tick = 0
    var stopIndex: StopIndex? {
        // the nearby list came first: now drop the stops no line serves
        didSet { if let ix = stopIndex { stops = stops.filter { !(ix.stops[$0.id]?.lines.isEmpty ?? true) } } }
    }
    var alerts: [ServiceAlert] = []
    /// Kept, so an alert outlives iOS closing the app: saved when alerts come or go or change what they
    /// are (not on every reading's position and road: that rewrote them several times a tick).
    var watches: [String: BusWatch] = [:] { didSet { if SavedWatches.differ(oldValue, watches) { SavedWatches.save(watches) } } }
    var showWelcome = !UserDefaults.standard.bool(forKey: "onboarded")
    var showWhatsNew = WhatsNew.shouldShow(onboarded: UserDefaults.standard.bool(forKey: "onboarded"))
    var showSettings = false
    var showPickBus = false
    var showTrip = false
    /// Your saved Home and Work, for "Take Me Home" / "Take Me to Work"; asked once after the welcome,
    /// set in Settings, or the first time you ask to go there.
    var home: TripPlanner.Place? = Model.loadPlace(.home) { didSet { Model.savePlace(home, .home) } }
    var work: TripPlanner.Place? = Model.loadPlace(.work) { didSet { Model.savePlace(work, .work) } }
    /// Where the trip planner should go when it opens, and which saved place it should first ask for.
    var tripTo: TripPlanner.Place?
    /// Trips you saved in the planner (★), and the one to open there next.
    var savedTrips: [SavedTrip] = SavedTrips.load() { didSet { SavedTrips.save(savedTrips) } }
    var pendingTrip: SavedTrip?
    /// A point for the map to go to (a station's entrance picked in its list).
    var mapFocus: CLLocationCoordinate2D?
    /// The trip being followed step by step ("Follow this trip").
    var followed: FollowedTrip?
    /// The last trip planned (where to, when): shown as a pill on the home screen for a while, so a
    /// closed planner is a tap away again.
    var activeTrip: (from: TripEnd, to: TripPlanner.Place, at: Date)?
    /// The planner's last results, for that trip: shown at once when the pill reopens it, while it plans again.
    @ObservationIgnored var lastTrips: (to: TripPlanner.Place, leaving: Date, trips: [TripPlanner.Trip])?
    /// Where the planner starts from when it opens with `tripTo` (nil: where you are).
    var tripFrom: TripEnd?
    /// The planner opens straight onto the followed trip's map (the home pill, while following).
    var reopenFollowed = false
    @ObservationIgnored var followTask: Task<Void, Never>?
    /// The last trips planned, and the last lines, stations and stops chosen in the search at home.
    var recentTrips: [SavedTrip] = RecentTrips.load() { didSet { RecentTrips.save(recentTrips) } }
    var recentSearches: [RecentSearch] = RecentSearches.load() { didSet { RecentSearches.save(recentSearches) } }
    /// The line browser and the metro map, open.
    var showLineBrowser = false
    var showNotices = false
    var showMetroMap = false
    var pickingPlace: SavedPlace?
    @ObservationIgnored var cachedPlanner: TripPlanner?
    var watchTask: Task<Void, Never>?
    var lineCodes: [String: [(code: String, name: String, nameEnglish: String)]]?
    var masterCodes: [String: String]?
    // follow a bus (the map keeps it centred), buses heading to the open stop, favourites' live times
    var pinned: String? { didSet { if pinned != oldValue { followChanged(from: oldValue, to: pinned) } } }
    var pendingPin: String?
    var favLines: [String: [StopLine]] = [:]
    // offline: no connection at all, or the bus service didn't answer
    var online = true
    var serviceDown = false
    /// When live data last arrived (shown while offline, so you know how old what you see is).
    var lastUpdated: Date?
    let pathMonitor = NWPathMonitor()

    let oasa = OASAClient(), transit = TransitClient()
    let location = CLLocationManager()

    /// The app's model, for what happens outside it (iCloud bringing in another device's favourites).
    static weak var live: Model?

    /// Favourites, nicknames and saved trips again from storage (another device changed them).
    func reloadSaved() {
        favourites = Model.loadStops("favorites")
        favouriteLines = UserDefaults.standard.stringArray(forKey: City.current.key("favoriteLines")) ?? []
        Nicknames.all = UserDefaults.standard.dictionary(forKey: "nicknames") as? [String: String] ?? [:]
        nicknames = Nicknames.all
        savedTrips = SavedTrips.load()
    }

    override init() {
        super.init()
        Model.live = self
        location.delegate = self
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let was = self.online
                self.online = path.status == .satisfied
                if self.online && !was { await self.retry() }  // back online: catch up at once
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "net"))
    }

    /// Whatever is on screen, fetched again (after an error, or the network coming back).
    func retry() async {
        serviceDown = false
        // the line list in the background (it held up everything on screen while it loaded)
        if lines.isEmpty { Task { if let l = try? await transit.lines(), lines.isEmpty { lines = l } } }
        switch screen {
        case .home:
            // a fresh fix first: refreshing with an old location fetched the same stops again
            if let c = location.location?.coordinate { userLocation = c }
            let c = userLocation ?? stopsOrigin
            await withTaskGroup(of: Void.self) { g in
                if let c { g.addTask { await self.loadStops(near: c, force: true) } }
                // a weak signal: the favourites' times only when they're the tab you're looking at
                if !NetHealth.weak || self.homeTab == .favourites { g.addTask { await self.loadFavourites() } }
            }
        case .stop(let s): await loadStopLines(s)
        case .line(let id, _):
            // opened offline, its route never came (and it was taken for "not running"): fetch it now
            if lineScreen.detail == nil, let d = try? await transit.detail(line: id), case .line(id, _) = screen {
                lineScreen.detail = d; lineScreen.missing = false
            }
            await refreshLine(id)
        case .station: break  // timetable only, nothing to fetch
        }
    }

    /// The next live arrivals at every favourite stop (no timetable lookups: kept light).
    func loadFavourites() async {
        await withTaskGroup(of: (String, [StopLine]?).self) { group in
            let names = lineNames
            for f in favourites { group.addTask { (f.id, try? await Model.stopLines(f.id, names: names)) } }
            for await (id, l) in group {
                if let l { favLines[id] = l; ArrivalCache.save(stop: id, l) }
                else if favLines[id] == nil, let saved = ArrivalCache.load(stop: id) { favLines[id] = saved.lines }
            }
        }
    }

    /// A stop's lines and next buses, from the city's source (OASA in Athens, staseis-rt in Thessaloniki, citybus.gr elsewhere).
    nonisolated static func stopLines(_ stopID: String, names: [String: LineSummary] = [:]) async throws -> [StopLine] {
        switch City.current {
        case .athens: try await OASAClient().stopLines(stopID: stopID)
        case .thessaloniki: try await City.thessStopLines(stopID, names: names)
        case .citybus: try await CityBusClient.shared.stopLines(stopID: stopID, names: names)
        }
    }

    /// Line id → its summary, for naming the lines at a stop outside Athens.
    var lineNames: [String: LineSummary] { Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    func start() async {
        if !showWelcome { askLocation() }  // during the welcome, Continue asks (not over it)
        OASAClient.warmUp()  // the connections set up now, not on your first tap
        restoreWatches()  // bus alerts set before iOS closed the app
        Task.detached(priority: .background) { OASAClient.Offline.prune() }  // saved answers untouched in 30 days
        Task.detached(priority: .userInitiated) { StopTimesLoad.load() }  // OASA's planned time at each stop
        // a newer metro/tram timetable, weekly; after the screen's own requests
        if City.current.isAthens { Task.detached(priority: .background) { try? await Task.sleep(for: .seconds(10)); await Rail.refresh(); await StopTimesLoad.refresh() } }
        if alerts.isEmpty { alerts = Alerts.saved() }  // last time's, at once (and all there is offline)
        lines = (try? await transit.lines()) ?? []
        async let index = StopIndex.load(lines: lines.map(\.id))  // for search; cached for a day
        Alerts.greek = Names.greek
        alerts = await Alerts.fetch(known: Set(lines.map(\.id)))
        stopIndex = try? await index
        watchedLines = AlertNotices.watchedLines()
        await AlertNotices.check(alerts, watched: watchedLines)  // new notices about your lines
    }

    /// OASA's notices again: the list in the app, and a notification for the new ones (the list was
    /// filled only at launch, so a notice notified later wasn't in it).
    func refreshAlerts() async {
        let fresh = await Alerts.fetch(known: Set(lines.map(\.id)))
        if !fresh.isEmpty || alerts.isEmpty { alerts = fresh }
        watchedLines = AlertNotices.watchedLines()
        await AlertNotices.check(alerts, watched: watchedLines)
    }

    /// Strikes and whole-network notices (strikes first), and the alerts that name any of `lines`.
    var networkAlerts: [ServiceAlert] { shownAlerts.filter { $0.lines.isEmpty }.sorted { $0.strike && !$1.strike } }
    /// The lines you use (favourite lines and those at favourite stops): their notices are the ones
    /// you're notified about, so they're listed with the network-wide ones.
    var watchedLines: Set<String> = []
    var yourLineAlerts: [ServiceAlert] { shownAlerts.filter { !$0.lines.isEmpty && !$0.lines.isDisjoint(with: watchedLines) } }
    var otherLineAlerts: [ServiceAlert] { shownAlerts.filter { !$0.lines.isEmpty && $0.lines.isDisjoint(with: watchedLines) } }
    /// What the ⚠ button counts: the whole network's notices and your lines'.
    var badgeAlerts: [ServiceAlert] { networkAlerts + yourLineAlerts }

    /// Strike mode: a strike notice about today (or posted today and naming no day).
    var strikesToday: [ServiceAlert] {
        let cal = Commutes.cal
        return shownAlerts.filter { a in
            a.strike && (a.days.isEmpty ? cal.isDateInToday(a.date) : a.days.contains { cal.isDateInToday($0) })
        }
    }
    /// What a strike today stops: the metro and tram for STASY's, the buses for OASA's.
    var strikeModes: Set<TripPlanner.Mode> {
        strikesToday.reduce(into: []) { out, a in if a.source == "stasy" { out.formUnion([.metro, .tram]) } else { out.insert(.bus) } }
    }
    /// Every notice shown (OASA's and STASY's), for the calendar.
    var allAlerts: [ServiceAlert] { shownAlerts }
    func alerts(for lines: [String]) -> [ServiceAlert] { shownAlerts.filter { !$0.lines.isDisjoint(with: lines) } }

    /// The notices you swiped away ("doesn't affect me"): hidden everywhere until shown again in Settings.
    var hiddenAlerts: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "hiddenAlerts") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenAlerts), forKey: "hiddenAlerts") }
    }
    var shownAlerts: [ServiceAlert] { alerts.filter { !hiddenAlerts.contains($0.id) } }
    func hide(_ alert: ServiceAlert) { hiddenAlerts.insert(alert.id) }
    /// Hidden notices that are still current (the others have gone from OASA's feed anyway).
    var hiddenCount: Int { alerts.filter { hiddenAlerts.contains($0.id) }.count }

    // MARK: Search (the bar at the top): lines by number or name, then stops by name
    var lineResults: [LineSummary] {
        let q = Translit.normalize(searchText), k = Translit.lineKey(searchText)
        guard !q.isEmpty else { return [] }
        let hits = lines.filter {
            (!k.isEmpty && Translit.lineKey($0.id).hasPrefix(k)) || (q.count > 2 && Translit.normalize($0.name).contains(q))
        }
        return Array(hits.sorted { (Translit.lineKey($0.id) == k ? 0 : 1) < (Translit.lineKey($1.id) == k ? 0 : 1) }.prefix(8))
    }

    var stopResults: [(stop: Stop, lines: [String])] {
        (stopIndex?.search(searchText) ?? []).map {
            (Stop(id: $0.id, name: $0.entry.name, nameEnglish: "", street: "", latitude: $0.entry.lat, longitude: $0.entry.lon),
             $0.entry.lines)
        }
    }

    // MARK: Stops
    /// Stops near a point. Like the Mac app: only after the map moved at least 400 m (so the list
    /// doesn't change under your finger), nearest first, and left alone when nothing changed.
    func loadStops(near c: CLLocationCoordinate2D, force: Bool = false) async {
        if !force, let o = stopsOrigin, Geo.distance(o.latitude, o.longitude, c.latitude, c.longitude) < 400 { return }
        stopsOrigin = c
        // another city: the nearest stops from its stop index (OASA's closest-stops is Athens only)
        if !City.current.isAthens {
            for _ in 0..<120 where stopIndex == nil { try? await Task.sleep(for: .milliseconds(500)) }
            // a newer request (your fix came while the stops were loading) went out meanwhile: it wins
            guard let index = stopIndex, let o = stopsOrigin, o.latitude == c.latitude, o.longitude == c.longitude else { return }
            // you, when you're in the city; else the map's centre (trying the city from far away)
            let ref = userLocation.flatMap { City.current.contains($0.latitude, $0.longitude) ? $0 : nil } ?? c
            // a quick box first (about ±900 m): the distance only for the stops in it, once each
            let near = index.stops.lazy
                .filter { abs($0.value.lat - c.latitude) < 0.008 && abs($0.value.lon - c.longitude) < 0.011 && !$0.value.lines.isEmpty }
                .map { (id: $0.key, e: $0.value, d: Geo.distance(c.latitude, c.longitude, $0.value.lat, $0.value.lon),
                        r: Geo.distance(ref.latitude, ref.longitude, $0.value.lat, $0.value.lon)) }
                .filter { $0.d < 800 }
                .sorted { $0.r < $1.r }
                .prefix(12)
            let found = near.map { Stop(id: $0.id, name: $0.e.name, nameEnglish: "", street: "", latitude: $0.e.lat, longitude: $0.e.lon) }
            if found.map(\.id) != stops.map(\.id) { stops = found }
            error = nil; serviceDown = false; lastUpdated = .now
            return
        }
        // the stop list on the phone answers at once; OASA's answer (a second or, on a weak signal, ten) refines it
        if let index = await savedIndex() {
            let quick = Self.nearest(index, c)
            if !quick.isEmpty, stops.isEmpty || Geo.distance(c.latitude, c.longitude, stops[0].latitude, stops[0].longitude) > 800 { stops = quick }
        }
        do {
            let found = try await oasa.closestStops(latitude: c.latitude, longitude: c.longitude)
            // a newer request (your fix, the map moved) went out meanwhile: its stops win
            guard let o = stopsOrigin, o.latitude == c.latitude, o.longitude == c.longitude else { return }
            let ref = userLocation ?? c
            let sorted = found.sorted {
                Geo.distance(ref.latitude, ref.longitude, $0.latitude, $0.longitude) < Geo.distance(ref.latitude, ref.longitude, $1.latitude, $1.longitude)
            }
            // stops no line serves any more (OASA still lists some, like Pl. Syntagmatos 60003)
            let served = sorted.filter { s in stopIndex.map { !($0.stops[s.id]?.lines.isEmpty ?? true) } ?? true }
            if served.map(\.id) != stops.map(\.id) { stops = served }
            Model.saveStops(served, "nearby")  // shown at once next launch
            error = nil; serviceDown = false; lastUpdated = .now
        } catch {
            failed(error)
            // no signal: the nearest stops from the stop list saved on the phone
            if let index = await savedIndex() {
                let found = Self.nearest(index, c)
                if !found.isEmpty, found.map(\.id) != stops.map(\.id) { stops = found }
            }
        }
    }

    /// The loaded stop index, else the one saved on the phone (decoded off the main thread: it's several MB).
    func savedIndex() async -> StopIndex? {
        if let stopIndex { return stopIndex }
        return await Task.detached(priority: .userInitiated) { StopIndex.cached() }.value
    }

    /// The 12 served stops nearest a point within 800 m, from the stop list on the phone.
    nonisolated static func nearest(_ index: StopIndex, _ c: CLLocationCoordinate2D) -> [Stop] {
        index.stops.filter { !$0.value.lines.isEmpty && abs($0.value.lat - c.latitude) < 0.008 && abs($0.value.lon - c.longitude) < 0.011 }
            .map { (id: $0.key, e: $0.value, d: Geo.distance(c.latitude, c.longitude, $0.value.lat, $0.value.lon)) }
            .filter { $0.d < 800 }.sorted { $0.d < $1.d }.prefix(12)
            .map { Stop(id: $0.id, name: $0.e.name, nameEnglish: "", street: "", latitude: $0.e.lat, longitude: $0.e.lon) }
    }

    /// Your favourite and usual stops and favourite lines, kept on the phone: their lines, routes and
    /// timetables (each kept a week), so they open at once and still show scheduled times with no signal.
    /// Once a day, in the background, after the screen in front of you has loaded.
    func warmCache() {
        guard City.current.isAthens else { return }
        let key = "warmCacheDay", today = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
        guard UserDefaults.standard.double(forKey: key) != today else { return }
        let stopIDs = Array(Set(favourites.map(\.id) + Commutes.learned().map(\.stop.id))).prefix(20)
        let lineIDs = Array(favouriteLines.prefix(20))
        Task.detached(priority: .background) { [oasa, transit] in
            try? await Task.sleep(for: .seconds(5))  // after what's on screen
            var ok = true
            for id in stopIDs {
                guard let lines = try? await oasa.stopLines(stopID: id) else { ok = false; continue }
                for l in lines { _ = await oasa.scheduledArrival(l, stopID: id) }  // timetable + each route's stops
            }
            let codes = try? await oasa.lineCodes()
            for id in lineIDs {
                if (try? await transit.detail(line: id)) == nil { ok = false }
                if let codes { _ = await oasa.timetable(line: id, codes: codes) }
            }
            if ok { await MainActor.run { UserDefaults.standard.set(today, forKey: key) } }
        }
    }

    /// Zoomed out further than this (about 3 km top to bottom), the map shows no stop pins.
    /// How far out (map height in degrees, ~0.07 ≈ 7 km) bus stops still show. Debug builds can change
    /// it with the slider in Debug → Map; release builds always use the default.
    static let defaultStopsSpan = 0.07
    static var stopsMaxSpan: Double {
        #if DEBUG
        let v = UserDefaults.standard.double(forKey: "debugStopsSpan")
        if v > 0 { return v }
        #endif
        return defaultStopsSpan
    }

    /// The stops inside a map region, nearest its centre first, at most 80 (from the stop index,
    /// so the whole screen is covered, not just the 12 OASA returns around the centre).
    func stops(in region: MKCoordinateRegion) -> [Stop] {
        guard let index = stopIndex, region.span.latitudeDelta <= Self.stopsMaxSpan else { return [] }
        let c = region.center, dLat = region.span.latitudeDelta / 2, dLon = region.span.longitudeDelta / 2
        var found: [(Stop, Double)] = []
        for (id, e) in index.stops where abs(e.lat - c.latitude) <= dLat && abs(e.lon - c.longitude) <= dLon {
            found.append((Stop(id: id, name: e.name, nameEnglish: "", street: "", latitude: e.lat, longitude: e.lon),
                          Geo.distance(c.latitude, c.longitude, e.lat, e.lon)))
        }
        return found.sorted { $0.1 < $1.1 }.prefix(120).map(\.0)  // the wider view: room for more pins (flat pins are cheap)
    }

    /// Metres from you (or nil without a fix).
    func distance(to s: Stop) -> Double? {
        // from another city (Thessaloniki tried from Athens) "303 km" helps no one: no distance
        userLocation.flatMap { City.current.contains($0.latitude, $0.longitude) ? Geo.distance($0.latitude, $0.longitude, s.latitude, s.longitude) : nil }
    }

    /// A request failed: offline (no connection) or the service (it didn't answer properly).
    func failed(_ e: Error) {
        // a request cancelled because you moved on is not a failure (it showed a false "couldn't reach" banner)
        if e is CancellationError || (e as? URLError)?.code == .cancelled { return }
        error = e.localizedDescription
        if (e as? URLError)?.code != .notConnectedToInternet { serviceDown = true }
    }

    func clearRecents() {
        recents = []
        Model.saveStops([], "recents")
    }

    /// Name (or with "" un-name) a favourite stop or line; `key` is "stop:ID" or "line:ID".
    func setNickname(_ name: String, for key: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Nicknames.all[key] = n.isEmpty ? nil : n
        UserDefaults.standard.set(Nicknames.all, forKey: "nicknames")
        nicknames = Nicknames.all  // views that show names redraw
        if key.hasPrefix("stop:") { favourites = favourites; recents = recents }  // quick actions, Spotlight, chips
    }

    func isFavouriteLine(_ id: String) -> Bool { favouriteLines.contains(id) }

    func toggleFavouriteLine(_ id: String) {
        if isFavouriteLine(id) { favouriteLines.removeAll { $0 == id } } else { favouriteLines.append(id) }
        UserDefaults.standard.set(favouriteLines, forKey: City.current.key("favoriteLines"))
    }

    /// Reorder favourites: put `key` ("stop:ID" or "line:ID") where `target` is, or move it by `by` places.
    func moveFavourite(_ key: String, to target: String? = nil, by: Int = 0) {
        func move<T>(_ a: inout [T], _ id: (T) -> String, _ k: String, _ t: String?) {
            guard let from = a.firstIndex(where: { id($0) == k }) else { return }
            let to = t.flatMap { t in a.firstIndex { id($0) == t } } ?? min(max(from + by, 0), a.count - 1)
            guard to != from else { return }
            a.insert(a.remove(at: from), at: to)
        }
        let id = String(key.drop { $0 != ":" }.dropFirst()), t = target.map { String($0.drop { $0 != ":" }.dropFirst()) }
        if key.hasPrefix("stop:") {
            guard target == nil || target!.hasPrefix("stop:") else { return }
            move(&favourites, \.id, id, t); Model.saveStops(favourites, "favorites")
        } else {
            guard target == nil || target!.hasPrefix("line:") else { return }
            move(&favouriteLines, { $0 }, id, t); UserDefaults.standard.set(favouriteLines, forKey: City.current.key("favoriteLines"))
        }
    }

    func isFavourite(_ s: Stop) -> Bool { favourites.contains { $0.id == s.id } }

    func toggleFavourite(_ s: Stop) {
        if isFavourite(s) { favourites.removeAll { $0.id == s.id } } else { favourites.append(s) }
        Model.saveStops(favourites, "favorites")
    }

    // MARK: Location
    /// Location, fast: the last known fix at once, then live updates (requestLocation alone waits
    /// for one accurate fix, which can take many seconds).
    func askLocation() {
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
        location.distanceFilter = 25
        location.requestWhenInUseAuthorization()
        if let c = location.location?.coordinate { userLocation = c }
        location.startUpdatingLocation()
    }

    /// While a bus alert is set, keep location running in the background (the blue pill shows it), so
    /// iOS doesn't suspend the app and the alert's checks go on with the app closed or the phone locked.
    func keepRunningInBackground(_ on: Bool) {
        #if os(iOS)
        location.allowsBackgroundLocationUpdates = on
        location.showsBackgroundLocationIndicator = on
        location.pausesLocationUpdatesAutomatically = !on
        if on { location.startUpdatingLocation() }
        #endif
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        if s != .notDetermined && s != .denied && s != .restricted { manager.startUpdatingLocation() }  // (no "when in use" on Mac)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        let c = l.coordinate
        Task { @MainActor in self.userLocation = c; self.detectRide(l) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: Saved stops (same fields as the Mac app's favourites)
    static func loadPlace(_ k: SavedPlace) -> TripPlanner.Place? {
        guard let d = UserDefaults.standard.dictionary(forKey: k.rawValue), let lat = d["lat"] as? Double, let lon = d["lon"] as? Double
        else { return nil }
        return TripPlanner.Place(id: d["id"] as? String ?? "", name: d["name"] as? String ?? "", lat: lat, lon: lon)
    }

    static func savePlace(_ p: TripPlanner.Place?, _ k: SavedPlace) {
        if let p { UserDefaults.standard.set(["name": p.name, "lat": p.lat, "lon": p.lon, "id": p.id], forKey: k.rawValue) }
        else { UserDefaults.standard.removeObject(forKey: k.rawValue) }
    }

    subscript(place k: SavedPlace) -> TripPlanner.Place? {
        get { k == .home ? home : work }
        set { if k == .home { home = newValue } else { work = newValue } }
    }

    /// From where you are to Home or Work; without one saved, the planner first asks where it is.
    func takeMe(to k: SavedPlace) {
        searchActive = false
        if let p = self[place: k] { tripTo = p } else { pickingPlace = k }
        showTrip = true
    }

    static func loadStops(_ key: String) -> [Stop] {
        (UserDefaults.standard.array(forKey: City.current.key(key)) as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
            return Stop(id: id, name: d["name"] as? String ?? "", nameEnglish: d["name_en"] as? String ?? "",
                        street: d["street"] as? String ?? "", latitude: lat, longitude: lon)
        }
    }

    static func saveStops(_ stops: [Stop], _ key: String) {
        UserDefaults.standard.set(stops.map { ["id": $0.id, "name": $0.name, "name_en": $0.nameEnglish,
                                               "street": $0.street, "lat": $0.latitude, "lon": $0.longitude] }, forKey: City.current.key(key))
    }
}

extension Stop {
    /// Your nickname for it when you gave one ("Home", "Work"), else its name.
    var title: String { Nicknames.all["stop:\(id)"] ?? Names.place(name, nameEnglish) }
}

/// Your own names for favourite stops and lines (long-press one in Favourites → Rename).
/// Keys: "stop:400022", "line:040".
enum Nicknames {
    nonisolated(unsafe) static var all: [String: String] =  // changed only on the main actor (setNickname)
        UserDefaults.standard.dictionary(forKey: "nicknames") as? [String: String] ?? [:]
}

/// Place and line names in the app's language: Greek as-is, or OASA's English name, else a
/// standard (ELOT 743) transliteration (as the Mac app's i18n.name).
enum Names {
    static var greek: Bool { Bundle.main.preferredLocalizations.first == "el" }

    static func place(_ greekName: String, _ english: String?) -> String {
        if greek { return greekName.isEmpty ? (english ?? "") : greekName }  // Greek capitals stay: OASA's have no accents, and "Συνταγμα" is wrong
        let e = (english ?? "").trimmingCharacters(in: .whitespaces)
        if !e.isEmpty { return calm(e) }
        return calm(latin(greekName))
    }

    /// A route name and OASA's note at its end, apart: "Syntagma - Aerol. Athinon [Express]" →
    /// ("Syntagma - Aerol. Athinon", "Express"), so the note can be shown smaller instead of wrapping the name.
    static func routeParts(_ s: String) -> (main: String, note: String?) {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let last = t.last, last == "]" || last == ")",
              let open = t.lastIndex(of: last == "]" ? "[" : "("), open > t.startIndex else { return (t, nil) }
        let main = t[..<open].trimmingCharacters(in: .whitespaces)
        let note = t[t.index(after: open)..<t.index(before: t.endIndex)].trimmingCharacters(in: .whitespaces)
        guard !main.isEmpty, !note.isEmpty else { return (t, nil) }
        return (main, note.prefix(1).uppercased() + note.dropFirst())
    }

    /// OASA's ALL CAPS names in normal case for reading ("SYNTAGMA" → "Syntagma", "AG. FOTEINI" →
    /// "Ag. Foteini"); acronyms like KTEL or IKEA, and words already in mixed case, stay as they are.
    static func calm(_ s: String) -> String {
        s.split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
            let word = String(w)
            guard word == word.uppercased(), word.contains(where: \.isLetter) else { return word }
            let letters = word.filter(\.isLetter)
            if acronyms.contains(letters) { return word }
            // each part after "-", "(" , "/" or "." starts with a capital: "N.SMYRNI" → "N.Smyrni"
            var out = "", start = true
            for c in word.lowercased() {
                out.append(start && c.isLetter ? Character(c.uppercased()) : c)
                if c.isLetter { start = false } else if "-(/.".contains(c) { start = true }
            }
            return out
        }.joined(separator: " ")
    }
    private static let acronyms: Set<String> = ["KTEL", "IKEA", "OAKA", "OTE", "OSE", "OASA", "OSETH", "ATM", "EKAB", "TEI", "IKA", "EOT", "DEI", "AB", "II", "III", "IV"]

    private static func latin(_ greekName: String) -> String {
        // OASA's notes on temporary routes, in words rather than transliterated ("PROSORINI LOGO ERGON")
        var g = greekName.replacingOccurrences(of: "(", with: " (")
        for (el, en) in notes { g = g.replacingOccurrences(of: el, with: " \(en) ") }
        return Translit.latin(g).replacingOccurrences(of: "  ", with: " ").replacingOccurrences(of: "( ", with: "(")
            .replacingOccurrences(of: " )", with: ")").trimmingCharacters(in: .whitespaces)
    }

    private static let notes: [(String, String)] = [
        ("ΠΡΟΣΩΡΙΝΗ ΛΟΓΩ ΕΡΓΩΝ", "temporary, roadworks"), ("ΠΡΟΣΩΡΙΝΗ", "temporary"), ("ΛΟΓΩ ΕΡΓΩΝ", "roadworks"),
        ("ΚΥΚΛΙΚΗ", "circular"),
    ]
}

extension LineSummary {
    var shown: String { Names.place(name, nameEnglish) }
}

/// The places you can save for one-tap trips.
enum SavedPlace: String, CaseIterable, Identifiable {
    case home, work
    var id: String { rawValue }
    var title: String { self == .home ? String(localized: "Home") : String(localized: "Work") }
    var icon: String { self == .home ? "house.fill" : "briefcase.fill" }
    var question: LocalizedStringKey { self == .home ? "Where is Home?" : "Where is Work?" }
    var action: LocalizedStringKey { self == .home ? "Take Me Home" : "Take Me to Work" }
}
