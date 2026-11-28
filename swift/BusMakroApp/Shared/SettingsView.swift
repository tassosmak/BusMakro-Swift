import BusMakroKit
import SwiftUI
import UserNotifications

/// Settings, kept to a few choices as on the Mac: language, map style, recent stops, notifications.
struct SettingsView: View {
    @Bindable var model: Model
    @AppStorage("mapStyle") private var mapStyle = "system"
    @AppStorage("showRecents") private var showRecents = true
    @AppStorage("map3D") private var map3D = false
    @AppStorage("showStops") private var showStops = true
    @AppStorage("favColor") private var favColor = Style.favouriteColor
    @AppStorage("showBuses") private var showBuses = true
    @AppStorage("showMetro") private var showMetro = true
    @AppStorage("showTram") private var showTram = true
    @AppStorage("showSuburban") private var showSuburban = true
    @AppStorage(AlertNotices.enabledKey) private var alertNotices = true
    @Environment(\.dismiss) private var dismiss
    @State private var picking: SavedPlace?
    @Environment(\.openURL) private var openURL
    /// Metres a minute on foot (0: the average, 75); walking times and trips use it.
    @AppStorage("walkPace") private var walkPace = 0.0

    var body: some View {
        NavigationStack {
            Form {
                if CitySwitch.shared.choices.count > 1 {
                    Section {
                        Picker("City", selection: Binding(get: { CitySwitch.shared.city }, set: { c in dismiss(); CitySwitch.shared.switchTo(c) })) {
                            ForEach(CitySwitch.shared.choices, id: \.self) { c in Text(c.title).tag(c) }
                        }
                    } footer: {
                        Text("Its own favourites, recent stops and saved trips. Chosen by itself the first time, from where you are.")
                    }
                }
                Section("General") {
                    // iPhone apps follow iOS's own per-app language setting
                    Button("Language") { openSettings() }
                    Button("Notifications") { openSettings() }
                    Toggle("Notify me about service changes on my lines", isOn: $alertNotices)
                    if model.hiddenCount > 0 {
                        Button(String(localized: "Show Hidden Notices (\(model.hiddenCount))")) { model.hiddenAlerts = [] }
                    }
                }
                Section("Recent Stops") {
                    Toggle("Show recent stops under the search bar", isOn: $showRecents)
                    Button("Clear Recent Stops", role: .destructive) { model.clearRecents() }
                        .disabled(model.recents.isEmpty)
                }
                Section("Trips") {
                    ForEach(SavedPlace.allCases) { k in
                        Button { picking = k } label: {
                            LabeledContent(k.title, value: model[place: k]?.name ?? String(localized: "Not set"))
                        }
                        .foregroundStyle(.primary)
                        .swipeActions { if model[place: k] != nil { Button("Remove", role: .destructive) { model[place: k] = nil } } }
                        .contextMenu { if model[place: k] != nil { Button("Remove", role: .destructive) { model[place: k] = nil } } }
                    }
                    Picker("Walking pace", selection: $walkPace) {
                        Text("Relaxed").tag(60.0)
                        Text("Average").tag(0.0)
                        Text("Brisk").tag(90.0)
                    }
                    .onChange(of: walkPace) { model.cachedPlanner = nil }
                }
                Section("Map") {
                    Picker("Map Style", selection: $mapStyle) {
                        Text("Match System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    Toggle("3D Buildings", isOn: $map3D)
                    ColorPicker("Favourite Stops", selection: Binding(get: { Color(hex: favColor) }, set: { favColor = $0.hex }),
                                supportsOpacity: false)
                }
                Section("Show on Map") {
                    Toggle("Bus Stops", isOn: $showStops)
                    Toggle("Live Buses", isOn: $showBuses)
                    Toggle("Metro", isOn: $showMetro)
                    if City.current.isAthens { Toggle("Tram", isOn: $showTram) }
                    if Flags.on(.suburban) { Toggle("Suburban Railway", isOn: $showSuburban) }
                }
                Section {
                    Button("Show Welcome") { dismiss(); model.showWelcome = true }
                    if WhatsNew.notes[WhatsNew.version] != nil { Button("What's New") { dismiss(); model.showWhatsNew = true } }
                }
                Section {
                    Link("Privacy Policy", destination: URL(string: "https://tassosmak.github.io/BusMakro-Swift/privacy.html")!)
                    Link("Website", destination: URL(string: "https://tassosmak.github.io/BusMakro-Swift/")!)
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    // iOS's crash and battery reports, kept on the phone: shared only if you choose to
                    if !Diagnostics.shared.reports.isEmpty, let report = Diagnostics.shared.bundle() {
                        ShareLink("Share Diagnostic Reports", item: report)
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text(City.current.isCityBus ? "Stops, lines, live arrivals, bus positions and timetables from citybus.gr (an experiment, Debug builds only). BusMakro is an independent app, not affiliated with citybus.gr or the city's bus company." : City.current.isAthens
                         ? "Arrivals, routes and timetables from OASA's telematics; metro and tram timetables from STASY (data.gov.gr); live bus positions via the open-source athens-transit-rt project. BusMakro is an independent app, not affiliated with OASA or STASY."
                         : "Lines, routes, stops and timetables from OSETH's open data (data.gov.gr); live buses and arrivals from OASTH via the open-source staseis-rt project; notices and fares from OSETH; metro stations, tracks and accessibility © OpenStreetMap contributors. BusMakro is an independent app, not affiliated with OASTH, OSETH or THEMA.")
                }
            }
            .sheet(item: $picking) { k in
                NavigationStack {
                    PlaceSearch(model: model, allowHere: false) { choice in
                        if case .place(let p) = choice { model[place: k] = p }
                        picking = nil
                    }
                    .navigationTitle(k.title)
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = nil } } }
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func openSettings() {
        #if os(iOS)
        if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) }
        #else
        if let u = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { openURL(u) }
        #endif
    }
}
