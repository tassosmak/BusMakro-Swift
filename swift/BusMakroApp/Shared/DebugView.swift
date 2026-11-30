import BusMakroKit
import CoreLocation
import SwiftUI
import UserNotifications
import WidgetKit

/// Developer tools, in the ☰ menu of Debug builds only (the ones Xcode installs on your phone).
/// Release builds, the App Store ones, leave this whole file out. Not translated on purpose.
struct DebugView: View {
    @State private var commuteTick = 0
    @Bindable var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var sent = false
    @AppStorage("debugStopsSpan") private var stopsSpan = Model.defaultStopsSpan
    @AppStorage(BadNetwork.key) private var badNetwork = BadNetwork.off.rawValue
    @AppStorage("pinsNoClusters") private var pinsNoClusters = false
    @AppStorage("pinsNoSizing") private var pinsNoSizing = false
    @AppStorage("pinsMinGroup") private var pinsMinGroup = 3
    @AppStorage("pinsClusterFrom") private var pinsClusterFrom = 0.012
    @AppStorage("pinsCells") private var pinsCells = 10.0
    @AppStorage("pinsSmallest") private var pinsSmallest = 0.68
    @AppStorage("citybusCity") private var citybusCity = "patra"

    private static let syntagma = CLLocationCoordinate2D(latitude: 37.9755, longitude: 23.7348)

    /// A made-up bus alert with a map: the 040 down Panepistimiou from Omonoia to Syntagma.
    static func testActivity() {
        let road = [[37.98410, 23.72800], [37.98260, 23.73010], [37.98060, 23.73300], [37.97880, 23.73440], [37.97580, 23.73510]]
        LiveBus.update("TEST", watch: BusWatch(line: "040", stop: "400022", stopName: "Σύνταγμα", stops: 2),
                       stopsAway: 4, seconds: 360, walk: 5, then: 14, next: "Πανεπιστήμιο")
        LiveMap.update(bus: "TEST", route: road, stop: CLLocationCoordinate2D(latitude: 37.9758, longitude: 23.7351),
                       at: CLLocationCoordinate2D(latitude: 37.9841, longitude: 23.7280))
    }

    /// Map pins: clustering and sizing (the flag "Stop clusters and pin sizes").
    private var mapPinsSection: some View {
                Section {
                    Toggle("Clusters", isOn: Binding(get: { !pinsNoClusters }, set: { pinsNoClusters = !$0 }))
                    Toggle("Smaller pins zoomed out", isOn: Binding(get: { !pinsNoSizing }, set: { pinsNoSizing = !$0 }))
                    Stepper("Fewest stops in a bubble: \(pinsMinGroup)", value: $pinsMinGroup, in: 2...8)
                    VStack(alignment: .leading) {
                        Text("Bubbles from a map \(String(format: "%.3f", pinsClusterFrom))° tall (~\(String(format: "%.1f", pinsClusterFrom * 111)) km)")
                        Slider(value: $pinsClusterFrom, in: 0.005...0.06, step: 0.001)
                    }
                    VStack(alignment: .leading) {
                        Text("Grid: \(Int(pinsCells)) cells top to bottom (more: finer, more bubbles)")
                        Slider(value: $pinsCells, in: 4...20, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("Pins zoomed out: \(Int(pinsSmallest * 100))% of full size")
                        Slider(value: $pinsSmallest, in: 0.4...1, step: 0.02)
                    }
                    Button("Back to defaults") { pinsNoClusters = false; pinsNoSizing = false; pinsMinGroup = 3; pinsClusterFrom = 0.012; pinsCells = 10; pinsSmallest = 0.68 }
                } header: { Text("Map pins") } footer: { Text(Flags.on(.mapClusters) ? "Applies on the next map move." : "Turn on Feature Flags → Stop clusters and pin sizes first.") }
    }

    @State private var watchResult: String?
    @State private var downloading = false

    var body: some View {
        NavigationStack {
            Form {
                Section("State") {
                    info("Build", "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    info("Screen", "\(model.screen)")
                    info("Online", model.online ? "yes" : "no")
                    info("Service down", model.serviceDown ? "yes" : "no")
                    info("Location", model.userLocation.map { String(format: "%.5f, %.5f", $0.latitude, $0.longitude) } ?? "none")
                    info("Nearby stops", "\(model.stops.count)")
                    info("Lines", "\(model.lines.count)")
                    info("Stop index", model.stopIndex == nil ? "not loaded" : "loaded")
                    info("Live buses", "\(model.lineScreen.vehicles.count) on line · \(model.stopScreen.buses.count) at stop")
                    info("Alerts", "\(model.alerts.count)")
                    info("Bus alerts set", "\(model.watches.count)")
                    info("Favourites / recents", "\(model.favourites.count) / \(model.recents.count)")
                }
                Section {
                    VStack(alignment: .leading) {
                        Text("Bus stops show up to a map \(String(format: "%.3f", stopsSpan))° tall (~\(Int((stopsSpan * 111).rounded())) km)")
                        Slider(value: $stopsSpan, in: 0.01...0.15, step: 0.005)
                    }
                    Button("Back to default (\(String(format: "%.2f", Model.defaultStopsSpan)))") { stopsSpan = Model.defaultStopsSpan }
                    Picker("citybus.gr city", selection: $citybusCity) {
                        ForEach(CityBus.places) { Text($0.nameEnglish).tag($0.slug) }
                    }
                } header: { Text("Map") } footer: { Text("Smaller: zoom in more before stops appear. Larger: they show from further out (more pins). Applies on the next map move.") }
                Section {
                    Picker("Network", selection: $badNetwork) {
                        ForEach(BadNetwork.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }
                    Button(downloading ? "Downloading the network…" : "Download the whole network now") {
                        downloading = true
                        Task { await NetworkDownload.run(anyNetwork: true); downloading = false }
                    }.disabled(downloading)
                    info("Network last downloaded", NetworkDownload.last?.formatted(date: .abbreviated, time: .shortened) ?? "never")
                } header: { Text("Bad network") } footer: { Text("Every request waits, fails or both, to see how the app copes on a weak signal. Applies to the next request; remember to turn it off.") }
                mapPinsSection
                Section("Simulate") {
                    Button("Pretend I'm at Syntagma") {
                        model.userLocation = Self.syntagma
                        Task { await model.loadStops(near: Self.syntagma, force: true) }
                        dismiss()
                    }
                    Toggle("Offline", isOn: $model.online.inverted)
                    Toggle("Service down banner", isOn: $model.serviceDown)
                    Button(sent ? "Sent — lock the phone to see it" : "Test notification in 5 s") { testNotification() }
                    Button("Test Live Activity (040, 4 stops, 6 min, 5 min walk)") { Self.testActivity() }
                    #if DEBUG
                    Button("Test trip Live Activity (040, 3 stops left)") { TripLive.test() }
                    #endif
                    Button("Test Live Activity: leave now, 2 stops") {
                        LiveBus.update("TEST", watch: BusWatch(line: "040", stop: "400022", stopName: "Σύνταγμα", stops: 2),
                                       stopsAway: 2, seconds: 240, walk: 5, leave: true, then: 12, next: "Σύνταγμα")
                    }
                    Button("End test Live Activity") { LiveBus.end("TEST", arrived: true) }
                }
                Section("Features") {
                    NavigationLink {
                        FlagsView()
                    } label: {
                        LabeledContent("Feature Flags", value: Flags.shared.overrides.isEmpty ? "as shipped" : "\(Flags.shared.overrides.count) changed")
                    }
                }
                if Flags.on(.appleWatch) {
                    Section("Apple Watch") {
                        LabeledContent("Status", value: WatchSync.shared.status)
                        Button("Force sync favourites to the Watch") { watchResult = WatchSync.shared.forceSync() }
                        if let watchResult { Text(watchResult).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                Section("Was this right?") {
                    let r = ArrivalFeedback.all
                    LabeledContent("Ratings", value: "\(r.count) · \(r.filter(\.good).count) right")
                }
                Section("Commutes") {
                    let _ = commuteTick
                    LabeledContent("Learned", value: Commutes.learned().map { "\($0.time) \($0.stop.name)" }.joined(separator: ", ").ifEmpty("none"))
                    LabeledContent("Showing now", value: Commutes.now().map { "\($0.time) \($0.stop.name)" } ?? "none")
                    LabeledContent("Opens (6 weeks)", value: Commutes.counts.prefix(4).map { "\($0.name) ×\($0.n)" }.joined(separator: ", ").ifEmpty("none"))
                    Toggle("Show the usual stop at any time", isOn: Binding(get: { UserDefaults.standard.bool(forKey: Commutes.anyTimeKey) },
                                                                           set: { UserDefaults.standard.set($0, forKey: Commutes.anyTimeKey); commuteTick += 1 }))
                    // force one of your stops to be "the usual" now
                    Menu("Force a usual stop") {
                        ForEach(model.favourites + model.recents.filter { r in !model.favourites.contains { $0.id == r.id } }) { s in
                            Button(s.title) { Commutes.forced = .init(stop: s, minute: Commutes.minute(.now)); commuteTick += 1 }
                        }
                    }
                    if let f = Commutes.forced {
                        Button("Stop forcing \(f.stop.name)") { Commutes.forced = nil; commuteTick += 1 }
                    }
                    Button("Reset learned stops", role: .destructive) { Commutes.reset(); commuteTick += 1 }
                    // three past weekdays at this time, at the nearest stop: the card shows at once
                    Button("Pretend I take a bus here every weekday") {
                        guard let s = model.stops.first else { return }
                        var d = Date(), n = 0
                        while n < 3 { d = d.addingTimeInterval(-86_400); if Commutes.weekday(d) { Commutes.note(s, at: d); n += 1 } }
                    }
                }
                Section("Widgets") {
                    NavigationLink("Preview the Home Screen widgets") { WidgetPreview() }
                }
                Section("Reset") {
                    Button("Show the welcome screen") { dismiss(); model.showWelcome = true }
                    Button("Show What's New") { dismiss(); model.showWhatsNew = true }
                    Button("Reload everything") { Task { await model.retry() }; dismiss() }
                    Button("Clear favourites", role: .destructive) {
                        model.favourites = []; Model.saveStops([], "favorites")
                    }
                    Button("Clear recent stops", role: .destructive) { model.clearRecents() }
                    Button("Reset all settings", role: .destructive) {
                        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
                    }
                }
            }
            .navigationTitle("Debug")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func info(_ name: String, _ value: String) -> some View {
        LabeledContent(name) { Text(value).font(.system(.footnote, design: .monospaced)).textSelection(.enabled) }
    }

    private func testNotification() {
        let content = UNMutableNotificationContent()
        content.title = "BusMakro test"
        content.body = "Notifications work."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "debug-test", content: content, trigger: trigger))
        sent = true
    }
}

/// Turn features on or off on this device (Debug builds only).
private struct FlagsView: View {
    @State private var flags = Flags.shared
    @State private var query = ""
    /// Open categories (all closed at first; a search opens the ones with matches).
    @State private var open: Set<FlagCategory> = []

    private func matches(_ f: Flag) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return [f.title, f.note, f.rawValue, f.category.title].contains { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        Form {
            Section("Looks") { HomeTabsPicker(); BusButtonPicker() }
            ForEach(FlagCategory.allCases) { cat in
                let shown = Flag.allCases.filter { $0.category == cat && matches($0) }
                if !shown.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: Binding(get: { !query.isEmpty || open.contains(cat) },
                                                            set: { if $0 { open.insert(cat) } else { open.remove(cat) } })) {
                            ForEach(shown) { row($0) }
                        } label: {
                            let changed = shown.filter(flags.isOverridden).count
                            HStack {
                                Label(cat.title, systemImage: cat.symbol)
                                Spacer()
                                if changed > 0 { Text("\(changed) changed").font(.caption.weight(.semibold)).foregroundStyle(.orange) }
                                Text("\(shown.filter(flags.value).count)/\(shown.count) on").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
            }
            if Flag.allCases.allSatisfy({ !matches($0) }) {
                Text("No flags match \"\(query)\"").foregroundStyle(.secondary)
            }
            Section {
            } footer: {
                Text("Changes apply at once and stay on this device. TestFlight and App Store builds always use the shipped value.")
            }
            Section {
                Button("Reset to shipped values", role: .destructive) { flags.reset() }
                    .disabled(flags.overrides.isEmpty)
            }
        }
        .navigationTitle("Feature Flags")
        .searchable(text: $query, prompt: "Search flags")
        .animation(.smooth, value: query)
    }

    private func row(_ flag: Flag) -> some View {
        Toggle(isOn: Binding(get: { flags.value(flag) }, set: { flags.set(flag, $0) })) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(flag.title)
                    if flags.isOverridden(flag) {
                        Text("changed").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    }
                }
                Text(flag.note).font(.caption).foregroundStyle(.secondary)
                Text("Shipped: \(flag.shipped ? "on" : "off")").font(.caption2).foregroundStyle(.subtle)
            }
        }
    }
}

private extension Bool {
    var inverted: Bool { get { !self } set { self = !newValue } }
}

/// Debug tools: only in Debug builds from Xcode; never in TestFlight or the App Store.
enum DebugTools {
    static let available: Bool = {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }()
}

/// The Home Screen widgets' faces at their real sizes, with sample buses.
private struct WidgetPreview: View {
    private static func r(_ l: String, _ d: String, _ m: Int, _ t: Int?) -> WidgetFace.Row { .init(line: l, destination: d, minutes: m, then: t) }
    private let one = WidgetFace.Stop(id: "1", title: "SYNTAGMA", rows: [r("040", "Syntagma", 2, 14), r("550", "P. Faliro", 6, 21),
        r("A2", "Voula", 9, 24), r("224", "Kaisariani", 12, 30), r("E14", "Peiraias", 15, nil), r("025", "Ano Kypseli", 19, 41)])
    private let two = WidgetFace.Stop(id: "2", title: "OMONIA", rows: [r("049", "Omonia", 3, 17), r("B12", "Ano Liosia", 8, 26), r("A10", "Nea Erythraia", 11, nil)])
    private let three = WidgetFace.Stop(id: "3", title: "PANEPISTIMIO", rows: [r("022", "Kypseli", 0, 12), r("060", "Lycabettus", 7, nil)])
    private let four = WidgetFace.Stop(id: "4", title: "EVANGELISMOS", rows: [])

    private func tile(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ v: () -> some View) -> some View {
        v().padding(16).frame(width: w, height: h)
            .background(Color(uiColor: .secondarySystemGroupedBackground)).clipShape(RoundedRectangle(cornerRadius: Style.sheetRadius, style: .continuous))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 18) {
                    tile(170, 170) { WidgetStopsFace(stops: [one], family: .systemSmall, fetched: .now) }
                    tile(170, 170) { WidgetEmptyFace(family: .systemSmall) }
                }
                tile(364, 170) { WidgetStopsFace(stops: [one], family: .systemMedium, fetched: .now) }
                tile(364, 170) { WidgetStopsFace(stops: [one, two], family: .systemMedium, fetched: .now) }
                tile(364, 382) { WidgetStopsFace(stops: [one], family: .systemLarge, fetched: .now) }
                tile(364, 382) { WidgetStopsFace(stops: [one, two, three, four], family: .systemLarge, fetched: .now) }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Widgets")
    }
}
