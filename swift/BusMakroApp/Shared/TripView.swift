import BusMakroKit
import CoreLocation
import MapKit
import SwiftUI
import UserNotifications

/// Plan a trip (☰ → Plan a Trip): from here (or anywhere) to a stop, station, address or place.
/// Buses, trolleys, metro and tram, up to two changes; the first wait is the real next arrival.

extension Model {
    var planner: TripPlanner? {
        guard let stopIndex else { return nil }
        if let p = cachedPlanner { return p }
        let rail = Rail.shared
        let p = TripPlanner(index: stopIndex, rail: rail)
        // kept only once it has the metro (a planner made without it offered buses only, all run long)
        if rail != nil || City.current.isCityBus { cachedPlanner = p }
        return p
    }

    /// Swap each trip's typical first wait for the real one: OASA's live arrival at the boarding
    /// stop, or the train timetable. Then fastest first again.
    /// `leaving`: when you set off (now, or a time you chose). OASA predicts buses about an hour
    /// ahead: later than that a bus keeps its typical wait; trains follow their timetable any time.
    func refine(_ trips: [TripPlanner.Trip], leaving: Date = Date()) async -> [TripPlanner.Trip] {
        await Self.refine(trips, leaving: leaving, planner: planner)
    }

    /// 8 pm to 3 am in Athens: when the last bus starts to matter.
    nonisolated static func evening(at when: Date = Date()) -> Bool {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let h = cal.component(.hour, from: when)
        return h >= 20 || h < 3
    }

    /// The same, without the app open (Siri, Shortcuts).
    nonisolated static func refine(_ trips: [TripPlanner.Trip], leaving: Date = Date(), planner: TripPlanner? = nil) async -> [TripPlanner.Trip] {
        let flow = Flags.on(.smartTrips), runOrWait = Flags.on(.smartTrips), lastRide = Flags.on(.smartTrips)
        let ahead = max(0, Int(leaving.timeIntervalSinceNow / 60))  // minutes from now until you set off
        var out: [TripPlanner.Trip] = []
        await withTaskGroup(of: (Int, TripPlanner.Trip).self) { group in
            for (n, trip) in trips.enumerated() {
                group.addTask {
                    var trip = trip
                    // every ride in turn, from when you'd get to its stop: the change's wait is the real
                    // next bus or train then (OASA predicts about an hour ahead), not a typical one
                    var elapsed = ahead
                    for i in trip.legs.indices {
                        let leg = trip.legs[i]
                        if leg.mode == .bus {
                            let lines = try? await Model.stopLines(leg.from.id)
                            let own = lines?.first(where: { $0.line == leg.line })
                            var best = own?.arrivalsMinutes.first(where: { $0 >= elapsed })
                            // Flow: the other lines making the same ride; the wait is the first that comes
                            if flow, let planner, let lines {
                                let others = Set(planner.sameRide(from: leg.from.id, to: leg.to.id, except: leg.line))
                                let also = lines.filter { others.contains($0.line) }
                                    .compactMap { l in l.arrivalsMinutes.first(where: { $0 >= elapsed }).map { TripPlanner.Leg.Also(line: l.line, minutes: $0 - elapsed) } }
                                    .sorted { $0.minutes < $1.minutes }
                                trip.legs[i].also = Array(also.prefix(3))
                                if let a = also.first, best.map({ a.minutes + elapsed < $0 }) ?? true { best = a.minutes + elapsed }
                            }
                            // Run or wait: leaving now, the first ride's bus comes before you'd walk there
                            let isFirstRide = !trip.legs[..<i].contains { $0.mode != .walk }
                            if runOrWait, isFirstRide, ahead == 0, elapsed > 0, let planner,
                               let soon = own?.arrivalsMinutes.first(where: { $0 < elapsed }) {
                                if Double(elapsed) * 0.6 <= Double(soon) {
                                    // running: about 1.6× the pace; the card's times are for this bus (no wait), not the next
                                    trip.legs[i].run = soon
                                    best = elapsed
                                }
                                else if let start = trip.legs.first?.from,
                                        let c = planner.intercept(line: leg.line, at: leg.from.id, busMinutes: soon, from: start, towards: leg.to.id) {
                                    trip.legs[i].catchAt = .init(stop: c.stop, walk: c.walk, bus: c.bus)
                                }
                            }
                            // Last ride home: in the evening, the last bus of the first ride today
                            var offlineOwn: StopLine?
                            if lastRide, own == nil { offlineOwn = (try? await OASAClient().stopLines(stopID: leg.from.id, live: false))?.first(where: { $0.line == leg.line }) }
                            if lastRide, isFirstRide, City.current.isAthens, Self.evening(at: leaving),
                               Calendar.current.isDate(leaving, inSameDayAs: Date()) || leaving.timeIntervalSinceNow < 4 * 3600,
                               let l = own ?? offlineOwn,
                               let lastAt = await OASAClient().lastArrival(l, stopID: leg.from.id, now: leaving) {
                                trip.last = .init(line: leg.line, leaveBy: lastAt.addingTimeInterval(-Double(elapsed - ahead) * 60))
                            }
                            if let m = best {
                                trip.legs[i].wait = m - elapsed
                                trip.legs[i].waitIsLive = true
                            } else if City.current.isAthens, let lines = try? await OASAClient().stopLines(stopID: leg.from.id, live: false),
                                      let l = lines.first(where: { $0.line == leg.line }),
                                      let s = await OASAClient().scheduledArrival(l, stopID: leg.from.id) {
                                // no live answer (offline, a weak signal): the timetable saved on the phone
                                let m = Int(s.0.arrive.timeIntervalSinceNow / 60)
                                if m >= elapsed { trip.legs[i].wait = m - elapsed }
                            }
                        } else if leg.mode != .walk, let rail = Rail.shared, rail.frequencyOnly {
                            // no timetable (Thessaloniki): about half the gap between trains, or till the first train
                            let after = Date().addingTimeInterval(Double(elapsed) * 60)
                            if ThessMetro.isOpen(at: after) {
                                trip.legs[i].wait = Int(((rail.headway(at: leg.from.id) ?? 6) / 2).rounded(.up))
                            } else {
                                let s = ThessMetro.service(at: after)
                                let first = after < s.first ? s.first : ThessMetro.service(at: s.last.addingTimeInterval(60)).first
                                trip.legs[i].wait = Int(first.timeIntervalSince(after) / 60) + 1
                            }
                        } else if leg.mode != .walk, let rail = Rail.shared, rail.isOutOfDate() {
                            // STASY's timetable has run out (the new season's isn't published): no exact
                            // times from the old one, as the station screen says; half the usual gap, not marked as a timetable time
                            let after = Date().addingTimeInterval(Double(elapsed) * 60)
                            if let every = rail.every(leg.from.id, line: leg.line, direction: leg.direction, at: after) {
                                trip.legs[i].wait = max(1, Int((Double(every) / 2).rounded(.up)))
                            }
                        } else if leg.mode != .walk, let rail = Rail.shared {
                            let after = Date().addingTimeInterval(Double(elapsed) * 60)  // elapsed counts from now
                            if let d = rail.next(at: leg.from.id, from: after, count: 1)
                                .first(where: { $0.line == leg.line && $0.direction == leg.direction }) {
                                trip.legs[i].wait = d.minutes  // counted from `after`
                                trip.legs[i].waitIsLive = true
                            }
                        }
                        elapsed += trip.legs[i].wait + trip.legs[i].minutes
                    }
                    return (n, trip)
                }
            }
            var got: [(Int, TripPlanner.Trip)] = []
            for await r in group { got.append(r) }
            out = got.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return out.sorted { $0.minutes < $1.minutes }
    }
}

/// Where a trip starts or ends.
enum TripEnd: Equatable {
    var isBus: Bool { if case .bus = self { return true }; return false }
    case here
    case place(TripPlanner.Place)
    /// The bus you're on (riding it, or noticed on it): planned from its stops ahead.
    case bus(line: String, id: String)

    var title: String {
        switch self {
        case .here: String(localized: "My Location")
        case .place(let p): p.name
        case .bus(let line, _): String(localized: "On the \(line)")
        }
    }
}

struct TripView: View {
    @Bindable var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var from: TripEnd = .here
    @State private var to: TripEnd?
    @State private var editing: Field?
    /// Typing in the From or To field itself (the type-in-field flag).
    @State private var searchText = ""
    @FocusState private var fieldFocus: Field?
    @State private var trips: [TripPlanner.Trip]?
    /// Showing the last results (from the pill) while the trip is planned again: faded until the new ones come.
    @State private var stale = false
    /// The waits came without a signal (the timetable's): worked out with each plan, so the note stays true.
    @State private var plannedOffline = false
    @State private var open: String?
    @State private var leaving = Date()
    /// When you set off: nil is now; a time you chose plans for then.
    @State private var departAt: Date?
    /// Planning from My Location, but the phone doesn't know where it is.
    @State private var noLocation = false
    /// The trip shown step by step on a map.
    @State private var mapTrip: TripPlanner.Trip?
    /// Which plan is the latest: an older one finishing later (a filter tapped twice quickly, the live
    /// waits slow to come) must not put its trips over the new ones.
    @State private var planGen = 0
    /// The kinds of ride allowed, kept for next time ("bus,metro,tram": all of them).
    @AppStorage("tripModes") private var modesRaw = "bus,metro,tram"
    @AppStorage("tripSort") private var sortRaw = TripSort.fastest.rawValue
    /// Only step-free trips (lifts at stations, stops with wheelchair access), kept for next time.
    @AppStorage("tripStepFree") private var stepFree = false
    @State private var stepFreeNone = false
    private var sort: TripSort { TripSort(rawValue: sortRaw) ?? .fastest }
    enum Field { case from, to }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ends.padding(.horizontal, Style.gap).padding(.top, Style.gap)
                let picking = editing != nil && Flags.on(.tripLayout)
                if !picking {
                    departure.padding(.horizontal, Style.gap).padding(.top, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    if Flags.on(.tripLayout) { Color.clear.frame(height: 8) }
                    else { filters.padding(.horizontal, Style.gap).padding(.vertical, 8) }
                } else { Color.clear.frame(height: 8) }
                Divider()
                if let editing {
                    if !model.savedTrips.isEmpty || !shownRecentTrips.isEmpty { savedRow.transition(.opacity.combined(with: .move(edge: .top))) }
                    PlaceSearch(model: model, allowHere: model.pickingPlace == nil, external: Flags.on(.tripLayout) ? $searchText : nil,
                                focusOnAppear: !Flags.on(.tripLayout)) { choice in
                        // setting Home or Work first ("Take Me Home" with none yet): keep it, then go there
                        if let k = model.pickingPlace, case .place(let p) = choice { model[place: k] = p; model.pickingPlace = nil; from = .here }
                        if editing == .from { from = choice } else { to = choice }
                        self.editing = nil; searchText = ""
                        Task { await plan() }
                    }
                } else {
                    results
                }
            }
            .animation(.snappy(duration: 0.25), value: editing)
            .navigationTitle("Plan a Trip")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }  // a symbol: the bar's text button didn't follow the largest text sizes
                if Flags.on(.tripLayout), editing == nil {
                    ToolbarItem(placement: .primaryAction) { optionsMenu }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let to, let b = point(to) {
                        let fromPlace: TripPlanner.Place? = { if case .place(let p) = from { return p }; return nil }()
                        let saved = model.savedTrips.first { $0.same(from: fromPlace, to: b) }
                        Button {
                            if let saved { model.savedTrips.removeAll { $0.id == saved.id } }
                            else { model.savedTrips.append(SavedTrip(from: fromPlace.map(SavedTrip.Place.init), to: SavedTrip.Place(b))) }
                        } label: {
                            Image(systemName: saved == nil ? "star" : "star.fill").foregroundStyle(saved == nil ? Color.primary : .yellow)
                                .contentTransition(.symbolEffect(.replace))
                                .symbolEffect(.bounce, value: saved != nil)
                        }
                        .accessibilityLabel(saved == nil ? Text("Save this trip") : Text("Remove from saved trips"))
                        .sensoryFeedback(.success, trigger: saved != nil) { _, on in on }
                    }
                }
            }
            .navigationDestination(item: $mapTrip) { t in
                TripMapView(model: model, trip: t, leaving: leaving) { leg in go(to: leg) }
            }
            .onChange(of: model.pendingTrip) { _, t in if let t { use(t); model.pendingTrip = nil } }
        }
        .onAppear {
            // on a bus: the trip starts from it (stay on, then change), not from where you are on the road
            let here: TripEnd = model.currentBus.map { .bus(line: $0.line, id: $0.bus) } ?? .here
            if from == .here { from = here }
            if model.reopenFollowed, let f = model.followed {
                // from the home pill while following: the trip's map, where you are on it
                model.reopenFollowed = false
                leaving = f.leaving
                if let end = f.trip.legs.last?.to { to = .place(end) }
                trips = [f.trip]
                mapTrip = f.trip
            } else if let t = model.pendingTrip { use(t); model.pendingTrip = nil }
            else if let t = model.tripTo {
                from = model.tripFrom ?? here; to = .place(t); model.tripTo = nil; model.tripFrom = nil
                // back from the home pill: the last results at once (they took the replan's few seconds to come back)
                if let last = model.lastTrips, last.to.lat == t.lat, last.to.lon == t.lon {
                    trips = last.trips; leaving = last.leaving; stale = true
                }
                Task { await plan() }
            }
            else if to == nil { editing = .to }
        }
        .onDisappear { model.pickingPlace = nil }
    }

    /// Your saved trips, one tap each.
    private var savedRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.savedTrips) { t in
                    Button { use(t) } label: {
                        Label(t.title, systemImage: "star.fill")
                            .font(.scaled(13, .semibold)).lineLimit(1)
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(.subtleFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Remove", role: .destructive) { model.savedTrips.removeAll { $0.id == t.id } } }
                ForEach(shownRecentTrips) { t in
                    Button { use(t) } label: {
                        Label(t.title, systemImage: "clock.arrow.circlepath")
                            .font(.scaled(13, .semibold)).lineLimit(1)
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(.subtleFill, in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Recent trip \(t.title)"))
                    .contextMenu {
                        Button("Save This Trip", systemImage: "star") { model.savedTrips.append(SavedTrip(from: t.from, to: t.to)) }
                        Button("Remove", role: .destructive) { model.recentTrips.removeAll { $0.id == t.id } }
                    }
                }
                }
            }
            .padding(.horizontal, Style.gap).padding(.vertical, 8)
        }
    }

    /// Recent trips that aren't saved ones.
    private var shownRecentTrips: [SavedTrip] {
        return model.recentTrips.filter { r in !model.savedTrips.contains { $0.same(from: r.from?.place, to: r.to.place) } }
    }

    private func use(_ t: SavedTrip) {
        from = t.from.map { .place($0.place) } ?? .here
        to = .place(t.to.place)
        editing = nil
        Task { await plan() }
    }

    private var ends: some View {
        HStack(spacing: 10) {
            VStack(spacing: 0) {
                Circle().stroke(.blue, lineWidth: 3).frame(width: 10, height: 10)
                Rectangle().fill(.tertiary).frame(width: 2, height: 26)
                Image(systemName: "mappin.circle.fill").foregroundStyle(.red).font(.scaled(14))
            }
            .accessibilityHidden(true)
            VStack(spacing: 8) {
                endButton(from.title, placeholder: "From", field: .from)
                endButton(to?.title, placeholder: model.pickingPlace?.question ?? "To", field: .to)
            }
            Button {
                guard let t = to else { return }
                (from, to) = (t, from)
                Task { await plan() }
            } label: {
                Image(systemName: "arrow.up.arrow.down").font(.scaled(15, .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Swap From and To")
        }
    }

    /// Leave now, or at a time you pick (today or a later day).
    private var departure: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock").foregroundStyle(.secondary).accessibilityHidden(true)
            Picker("Departure", selection: Binding(get: { departAt != nil }, set: { later in
                departAt = later ? (departAt ?? Date().addingTimeInterval(15 * 60)) : nil
                Task { await plan() }
            })) {
                Text("Leave now").tag(false)
                Text("Leave at").tag(true)
            }
            .pickerStyle(.menu).labelsHidden()
            .frame(minHeight: 44)
            Spacer(minLength: 0)
            if departAt != nil {
                DatePicker("Departure time", selection: Binding(get: { departAt ?? Date() }, set: { departAt = $0; Task { await plan() } }),
                           in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            }
        }
    }

    private var modes: Set<TripPlanner.Mode> {
        Set(modesRaw.split(separator: ",").compactMap { TripPlanner.Mode(rawValue: String($0)) })
    }
    private var allModes: Bool { modes.isSuperset(of: [.bus, .metro, .tram]) }

    /// Bus / Metro / Tram: tap to leave one out, long-press for only that one. One is always on.
    private var filters: some View {
        HStack(spacing: 8) {
            ForEach([(TripPlanner.Mode.bus, "Bus", "bus.fill"), (.metro, "Metro", "tram.fill.tunnel"), (.tram, "Tram", "tram.fill")]
                        .filter { City.current.isAthens || $0.0 != .tram }, id: \.0) { m, title, symbol in
                let on = modes.contains(m)
                Button {
                    var next = modes
                    if on { next.remove(m) } else { next.insert(m) }
                    if next.isEmpty { return }
                    setModes(next)
                } label: {
                    Label(LocalizedStringKey(title), systemImage: symbol)
                        .font(.scaled(12, .semibold))
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 11).frame(minHeight: 32)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(on ? Color.strongBlue : Color.subtleFill, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(on ? 0 : 0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .simultaneousGesture(LongPressGesture().onEnded { _ in setModes([m]) })
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint(Text("Long-press to use only this"))
            }
            // ♿︎ only step-free trips
            Button { stepFree.toggle(); Task { await plan() } } label: {
                Image(systemName: "figure.roll").font(.scaled(13, .semibold))
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .foregroundStyle(stepFree ? Color.white : Color.primary)
                    .background(stepFree ? Color.strongBlue : Color.subtleFill, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(stepFree ? 0 : 0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Step-free trips only"))
            .accessibilityAddTraits(stepFree ? .isSelected : [])
            Spacer(minLength: 0)
            Menu {
                Picker("Sort", selection: $sortRaw) {
                    ForEach(TripSort.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                }
            } label: {
                Image(systemName: sort == .fastest ? "arrow.up.arrow.down" : sort.symbol)
                    .font(.scaled(13, .semibold)).frame(width: 34, height: 32)
                    .background(sort == .fastest ? Color.subtleFill : Color.accentColor.opacity(0.18), in: Capsule())
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(Text("Sort trips"))
            if !allModes {
                Button("All") { setModes([.bus, .metro, .tram]) }
                    .font(.scaled(12, .semibold))
                    .transition(.opacity.combined(with: .scale))
            }
        }
        .animation(.spring(duration: 0.3), value: modesRaw)
        .animation(.spring(duration: 0.35), value: sortRaw)
        .sensoryFeedback(.selection, trigger: modesRaw)
    }

    /// Bus, metro, tram, step-free and sort in one menu (the options-menu flag): a dot on it when any is changed.
    private var optionsMenu: some View {
        Menu {
            Section("Ways to go") {
                ForEach([(TripPlanner.Mode.bus, "Bus", "bus.fill"), (.metro, "Metro", "tram.fill.tunnel"), (.tram, "Tram", "tram.fill")]
                    .filter { City.current.isAthens || $0.0 != .tram }, id: \.0) { m, title, symbol in
                    Toggle(isOn: Binding(get: { modes.contains(m) }, set: { on in
                        var next = modes; if on { next.insert(m) } else { next.remove(m) }
                        if !next.isEmpty { setModes(next) }
                    })) { Label(LocalizedStringKey(title), systemImage: symbol) }
                }
            }
            Toggle(isOn: Binding(get: { stepFree }, set: { stepFree = $0; Task { await plan() } })) {
                Label("Step-free trips only", systemImage: "figure.roll")
            }
            Picker("Sort", selection: $sortRaw) {
                ForEach(TripSort.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .overlay(alignment: .topTrailing) {
                    if !allModes || stepFree || sort != .fastest { Circle().fill(Color.accentColor).frame(width: 7, height: 7).offset(x: 3, y: -2) }
                }
        }
        .accessibilityLabel(Text("Options"))
    }

    private func setModes(_ m: Set<TripPlanner.Mode>) {
        modesRaw = [TripPlanner.Mode.bus, .metro, .tram].filter(m.contains).map(\.rawValue).joined(separator: ",")
        Task { await plan() }
    }

    @ViewBuilder private func endButton(_ title: String?, placeholder: LocalizedStringKey, field: Field) -> some View {
        if Flags.on(.tripLayout), editing == field {
            HStack {
                TextField(String(localized: "Stop, station, address or place"), text: $searchText)
                    .focused($fieldFocus, equals: field)
                    .submitLabel(.search).autocorrectionDisabled()
                Button { editing = nil; searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain).accessibilityLabel(Text("Cancel"))
            }
            .font(.scaled(15))
            .padding(.horizontal, 12).frame(minHeight: 40)
            .background(Color.strongFill, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
            .onAppear { if !Flags.on(.tripLayout) { fieldFocus = field } }
        } else {
            endButtonFace(title, placeholder: placeholder, field: field)
        }
    }

    private func endButtonFace(_ title: String?, placeholder: LocalizedStringKey, field: Field) -> some View {
        Button { editing = field } label: {
            HStack {
                if let title { Text(title).foregroundStyle(title == String(localized: "My Location") ? .blue : .primary) }
                else { Text(placeholder).foregroundStyle(.secondary) }
                Spacer()
            }
            .font(.scaled(15)).lineLimit(1)
            .padding(.horizontal, 12).frame(minHeight: 40)
            .background(editing == field ? Color.strongFill : Color.subtleFill, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        // "From, My Location" / "To, not set"
        .accessibilityLabel(field == .from ? Text("From") : Text("To"))
        .accessibilityValue(title.map { Text($0) } ?? Text("Not set"))
        .accessibilityAddTraits(editing == field ? .isSelected : [])
    }

    @ViewBuilder private var results: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if to == nil {
                    EmptyView()
                } else if noLocation {
                    note("BusMakro doesn't know where you are. Allow location in Settings, or choose where you're starting from.")
                } else if model.stopIndex == nil {
                    note("Getting the bus network ready…")
                } else if let trips {
                    if stepFreeNone {
                        note("No step-free trip found (as far as OpenStreetMap knows): these may have steps.")
                    }
                    if !model.strikeModes.isEmpty {
                        note(model.strikeModes.contains(.bus) ? "Strike today: these trips leave out the buses and trolleys."
                                                              : "Strike today: these trips leave out the metro and tram.")
                    }
                    if !trips.isEmpty, plannedOffline {
                        note("Offline: waits from the timetable, not live buses.")
                    }
                    if trips.isEmpty {
                        if !allModes {
                            note("No trip found with only these. Tap All to use every kind.")
                        } else {
                            note("No trip found with up to two changes. Try a place closer to a stop or station.")
                        }
                    }
                    ForEach(Array(sort.sorted(trips).enumerated()), id: \.element.id) { i, t in
                        TripCard(trip: t, leaving: leaving, expanded: open == t.id,
                                 alerts: model.alerts(for: t.rides.filter { $0.mode == .bus }.map(\.line)) + model.networkAlerts.filter(\.strike),
                                 onMap: { mapTrip = t }) {
                            withAnimation(.smooth(duration: 0.25)) { open = open == t.id ? nil : t.id }
                        } onOpen: { leg in go(to: leg) }
                        .appearing(i)
                        .opacity(stale ? 0.55 : 1)
                    }
                    if stale { ProgressView().controlSize(.small).padding(.top, 2) }
                    if !trips.isEmpty {
                        Text("Times are estimates. Waits come from live arrivals (bus) or the timetable (train) where there are some; tap a trip to see each one.")
                            .font(.scaled(10)).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.top, 4)
                    }
                } else {
                    ProgressView().padding(.top, 30)
                }
            }
            .padding(Style.gap)
        }
        .refreshable { await plan() }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.scaled(13)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 30)
    }

    private func point(_ end: TripEnd) -> TripPlanner.Place? {
        switch end {
        case .here: model.userLocation.map { TripPlanner.Place(name: String(localized: "My Location"), lat: $0.latitude, lon: $0.longitude) }
        case .place(let p): p
        case .bus: model.userLocation.map { TripPlanner.Place(name: end.title, lat: $0.latitude, lon: $0.longitude) }
        }
    }

    private func plan() async {
        guard let to else { stale = false; return }
        planGen += 1
        let gen = planGen
        // from My Location before the phone has a fix: wait a moment, then say so (it spun for ever)
        if case .here = from, model.userLocation == nil {
            trips = nil
            for _ in 0..<10 where model.userLocation == nil { try? await Task.sleep(for: .milliseconds(500)) }
            // (a newer plan went out while waiting, from somewhere else: it decides)
            guard gen == planGen else { return }
            if model.userLocation == nil { noLocation = true; stale = false; return }
        }
        noLocation = false
        guard var a = point(from) ?? (from.isBus ? TripPlanner.Place(name: from.title, lat: 0, lon: 0) : nil), let b = point(to) else { stale = false; return }
        if !stale { trips = nil }
        // on a bus: its stops ahead, from where it is now
        var onBus: TripPlanner.OnBus?
        if case .bus(let line, let id) = from {
            guard let found = await model.busForPlanner(line: line, bus: id) else { trips = []; stale = false; return }
            a = found.place; onBus = found.onBus
        }
        for _ in 0..<60 where model.planner == nil { try? await Task.sleep(for: .milliseconds(500)) }  // the index is still loading
        guard let planner = model.planner else { trips = []; stale = false; return }
        leaving = max(Date(), departAt ?? Date())
        var allowed: Set<TripPlanner.Mode>? = allModes ? nil : modes
        // strike mode: what the strike stops is left out (unless that leaves nothing)
        let left = (allowed ?? [.bus, .metro, .tram]).subtracting(model.strikeModes)
        if !model.strikeModes.isEmpty, !left.isEmpty { allowed = left }
        let wantStepFree = stepFree
        let start = a, bus = onBus
        var rough = await Task.detached { planner.plan(from: start, to: b, modes: allowed, limit: wantStepFree ? 20 : 12, onBus: bus) }.value  // more than shown: the live waits decide which make the cut
        stepFreeNone = false
        if wantStepFree {
            let ok = rough.filter(StepFree.ok)
            if ok.isEmpty { stepFreeNone = true; rough = Array(rough.prefix(12)) } else { rough = Array(ok.prefix(12)) }
        }
        guard gen == planGen else { return }
        model.rememberTrip(from: { if case .place(let p) = from { return p }; return nil }(), to: b)
        model.activeTrip = (from, b, Date())  // the home screen's pill back to it
        if !stale { trips = Array(rough.prefix(5)) }  // (the last results stay until the live ones are in)
        // the live waits for all of them, then the 5 fastest: a trip that looked slow on a typical wait
        // but has its bus right there was dropped before its live time was ever asked
        let refined = await model.refine(rough, leaving: leaving)
        guard gen == planGen else { return }
        // Flow: trips that are the same ride on other lines (1 or 5, from the same stop to the same stop)
        // are one card, "or the first of", not two
        var seen: Set<String> = [], merged: [TripPlanner.Trip] = []
        for t in refined {
            let key = t.legs.map { $0.mode == .walk ? "w" : "\($0.mode)|\($0.from.id)>\($0.to.id)" }.joined(separator: ",")
            if Flags.on(.smartTrips), !seen.insert(key).inserted { continue }
            merged.append(t)
        }
        trips = Array(merged.prefix(5)); stale = false
        model.lastTrips = (b, leaving, Array(merged.prefix(5)))
        plannedOffline = !model.online || NetHealth.weak
    }

    /// Open the stop or station where a ride starts, in the main panel.
    private func go(to leg: TripPlanner.Leg) {
        dismiss()
        if leg.mode == .bus {
            if let s = model.knownStop(leg.from.id) { model.open(s) }
        } else {
            model.openStation(leg.from.id)
        }
    }
}

/// Last ride home: a notification 10 minutes before you have to leave for the day's last bus.
enum LastRide {
    enum Result { case set, denied }

    /// Schedules it (asking for notifications first if they haven't been allowed yet: without that the
    /// button did nothing you could see).
    static func remind(_ last: TripPlanner.Trip.Last) async -> Result {
        let center = UNUserNotificationCenter.current()
        let s = await center.notificationSettings()
        if s.authorizationStatus == .notDetermined {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return .denied }
        } else if s.authorizationStatus == .denied { return .denied }
        let c = UNMutableNotificationContent()
        c.title = String(localized: "Leave in 10 min")
        c.body = String(localized: "for the last \(last.line) today (leave by \(last.leaveBy.formatted(date: .omitted, time: .shortened))).")
        c.sound = .default; c.interruptionLevel = .timeSensitive
        let at = max(5, last.leaveBy.timeIntervalSinceNow - 600)
        try? await center.add(UNNotificationRequest(identifier: "last-ride", content: c,
                                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: at, repeats: false)))
        return .set
    }
}

/// One way to go: total time and arrival, the legs as chips; tap for each leg in detail.
struct TripCard: View {
    let trip: TripPlanner.Trip
    let leaving: Date
    let expanded: Bool
    /// OASA's notices about this trip's lines, and strikes.
    var alerts: [ServiceAlert] = []
    /// Show the trip step by step on a map (nil: no button).
    var onMap: (() -> Void)? = nil
    let onTap: () -> Void
    let onOpen: (TripPlanner.Leg) -> Void
    @State private var reminder: LastRide.Result?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(trip.minutes) min").font(.scaled(20, .semibold, design: .rounded))
                        Text(String(localized: "arrive \(leaving.addingTimeInterval(Double(trip.minutes) * 60).formatted(date: .omitted, time: .shortened))"))
                            .font(.scaled(12)).foregroundStyle(.secondary)
                        Spacer()
                        if let first = trip.rides.first {
                            HStack(spacing: 4) {
                                if first.waitIsLive { PulseDot() }
                                Text(leaveText).font(.scaled(12, .semibold)).foregroundStyle(Color.laterText)
                            }
                        }
                    }
                    HStack(alignment: .center) {
                        chips
                        Spacer(minLength: 4)
                        if let f = TripFare.of(trip) {
                            Text(TripFare.text(f.euros)).font(.scaled(12, .semibold, design: .rounded)).foregroundStyle(.secondary)
                                .accessibilityLabel(Text("Fare \(TripFare.text(f.euros)), \(f.what)"))
                        }
                    }
                    extras
                    if let a = alerts.first {
                        Label {
                            Text(alerts.count == 1 ? a.title : String(localized: "\(alerts.count) service notices · tap to see"))
                                .lineLimit(2).multilineTextAlignment(.leading)
                        } icon: {
                            Image(systemName: a.strike ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        }
                        .font(.scaled(11, .semibold)).foregroundStyle(a.strike ? .red : .orange)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // "39 minutes, arrive 9:07 PM, M2 then M1, leave now" (the chips are drawn, not read)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Speak.join([Speak.minutes(trip.minutes),
                                            String(localized: "arrive \(Speak.time(leaving.addingTimeInterval(Double(trip.minutes) * 60)))"),
                                            spokenLegs, leaveText,
                                            alerts.isEmpty ? nil : String(localized: "service notice")]))
            .accessibilityHint(expanded ? Text("Hides the steps") : Text("Shows each step"))
            .accessibilityAddTraits(expanded ? .isSelected : [])
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(alerts) { AlertCard(alert: $0).padding(.bottom, 6) }
                    ForEach(Array(trip.legs.enumerated()), id: \.offset) { _, leg in legRow(leg) }
                    if let f = TripFare.of(trip) {
                        Label {
                            Text("\(TripFare.text(f.euros)) · \(f.what)")
                        } icon: { Image(systemName: "ticket") }
                        .font(.scaled(12, .semibold)).foregroundStyle(.secondary).padding(.vertical, 4)
                    }
                    if let last = trip.last, last.leaveBy.timeIntervalSinceNow > 11 * 60 {
                        Button {
                            Task {
                                reminder = await LastRide.remind(last)
                            }
                        } label: {
                            Label(reminder == .set ? String(localized: "Reminder set for \(last.leaveBy.addingTimeInterval(-600).formatted(date: .omitted, time: .shortened))")
                                  : reminder == .denied ? String(localized: "Notifications are off for BusMakro")
                                  : String(localized: "Remind me 10 min before"),
                                  systemImage: reminder == .set ? "bell.badge.fill" : reminder == .denied ? "bell.slash" : "bell")
                                .font(.scaled(13, .semibold)).contentTransition(.symbolEffect(.replace))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.accentColor).padding(.top, 6)
                    }
                    if let onMap {
                        Button(action: onMap) {
                            Label("Show on the Map", systemImage: "map").font(.scaled(13, .semibold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.accentColor).padding(.top, 6)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(12)
        .card()
    }

    /// The rides in order, for VoiceOver: "walk 11 minutes, then M1".
    private var spokenLegs: String {
        let legs = trip.legs.filter { $0.mode != .walk || $0.minutes >= 3 || trip.rides.isEmpty }
        let parts = legs.map { leg -> String in
            switch leg.mode {
            case .walk: return String(localized: "walk \(Speak.minutes(leg.minutes))")
            case .bus: return String(localized: "bus \(leg.line)")
            case .metro, .tram: return Rail.shared?.line(leg.line)?.shown ?? leg.line
            }
        }
        return parts.joined(separator: String(localized: ", then "))
    }

    /// When to set off: the first ride's wait, less nothing (you walk while the bus comes).
    private var leaveText: String {
        guard let i = trip.legs.firstIndex(where: { $0.mode != .walk }) else { return "" }
        if trip.legs[i].run != nil { return String(localized: "Run") }
        let wait = trip.legs[i].wait
        // smart departure: a long wait at the stop says when to set off (and arrive as the bus does)
        if Flags.on(.smartTrips), trip.legs[i].waitIsLive, wait >= 5 {
            return String(localized: "Leave at \(leaving.addingTimeInterval(Double(wait) * 60).formatted(date: .omitted, time: .shortened))")
        }
        return wait <= 1 ? String(localized: "Leave now") : String(localized: "Leave in \(wait) min")
    }

    /// The trip's first ride, said more about: the other lines that make it (Flow), run for it or catch
    /// it further on, how much waiting leaving later saves, the last bus home.
    @ViewBuilder private var extras: some View {
        if let i = trip.legs.firstIndex(where: { $0.mode != .walk }) {
            let r = trip.legs[i]
            VStack(alignment: .leading, spacing: 3) {
                if !r.also.isEmpty {
                    Label(String(localized: "Or the first of: \(r.also.map { "\($0.line) · \(String(localized: "\($0.minutes) min"))" }.joined(separator: ", "))"),
                          systemImage: "arrow.triangle.branch")
                        .foregroundStyle(.secondary)
                }
                if let run = r.run {
                    Label(String(localized: "Run for the \(r.line): it's at the stop in \(max(1, run)) min"), systemImage: "figure.run")
                        .foregroundStyle(Color.laterText)
                } else if let c = r.catchAt {
                    Label(String(localized: "Too late for the \(r.line) here: catch it at \(Names.place(c.stop.name, "")), a \(c.walk) min walk, there in \(c.bus) min"),
                          systemImage: "arrow.turn.up.right")
                        .foregroundStyle(Color.laterText)
                }
                if Flags.on(.smartTrips), r.waitIsLive, r.wait >= 5, r.run == nil {
                    Label(String(localized: "\(r.wait) min less waiting at the stop"), systemImage: "house")
                        .foregroundStyle(.secondary)
                }
                if let last = trip.last {
                    Label(String(localized: "Last \(last.line) today: leave by \(last.leaveBy.formatted(date: .omitted, time: .shortened))"), systemImage: "moon.stars")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.scaled(11, .medium))
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var chips: some View {
        let legs = trip.legs.filter { $0.mode != .walk || $0.minutes >= 3 || trip.rides.isEmpty }
        return HStack(spacing: 4) {
            ForEach(Array(legs.enumerated()), id: \.offset) { i, leg in
                if i > 0 { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary) }
                chip(leg)
            }
        }
    }

    @ViewBuilder private func chip(_ leg: TripPlanner.Leg) -> some View {
        switch leg.mode {
        case .walk:
            HStack(spacing: 2) {
                Image(systemName: "figure.walk").font(.scaled(12))
                Text("\(leg.minutes)").font(.scaled(11, .semibold)).monospacedDigit().lineLimit(1)
            }
            .fixedSize()  // squeezed by wide badges, "17" broke onto two lines
            .foregroundStyle(.secondary)
        case .bus:
            Text(leg.line).font(.scaled(12, .bold, design: .rounded)).foregroundStyle(.white)
                .padding(.horizontal, 6).frame(height: 22).background(.blue, in: RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous))
        case .metro, .tram:
            RailBadge(line: leg.line)
        }
    }

    private func legRow(_ leg: TripPlanner.Leg) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: leg.mode == .walk ? "figure.walk" : leg.mode == .bus ? "bus.fill" : leg.mode == .tram ? "tram.fill" : "tram.fill.tunnel")
                .frame(width: 22).foregroundStyle(leg.mode == .walk ? Color.secondary : .accentColor).padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if leg.mode == .walk {
                    Text(String(localized: "Walk \(leg.minutes) min to \(Names.place(leg.to.name, nil))")).font(.scaled(13))
                } else {
                    Text(String(localized: "\(leg.line) towards \(Names.place(leg.headsign, nil))")).font(.scaled(13, .semibold))
                        .accessibilityLabel(String(localized: "\(leg.mode == .bus ? String(localized: "Bus \(leg.line)") : Rail.shared?.line(leg.line)?.shown ?? leg.line) towards \(Names.place(leg.headsign, nil))"))
                    Text(String(localized: "From \(Names.place(leg.from.name, nil)) · \(Speak.stopCount(leg.stops)) · \(leg.minutes) min"))
                        .font(.scaled(11)).foregroundStyle(.secondary)
                        .accessibilityLabel(Speak.join([String(localized: "From \(Names.place(leg.from.name, nil))"), Speak.stopCount(leg.stops), Speak.minutes(leg.minutes)]))
                    Text(String(localized: "Get off at \(Names.place(leg.to.name, nil))")).font(.scaled(11)).foregroundStyle(.secondary)
                    // each change's wait: the real next bus or train when known, else a typical one
                    Text(leg.waitIsLive ? (leg.mode == .bus ? String(localized: "Next bus in \(leg.wait) min · live") : String(localized: "Next train in \(leg.wait) min · timetable"))
                                        : String(localized: "Wait about \(leg.wait) min"))
                        .font(.scaled(11, .semibold)).foregroundStyle(leg.waitIsLive ? Color.liveText : .secondary)
                    Button(leg.mode == .bus ? String(localized: "Open the stop") : String(localized: "Open the station")) { onOpen(leg) }
                        .font(.scaled(12, .semibold)).padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

/// Search for a trip's start or end: My Location, stations, stops, then addresses and places
/// (Apple Maps, around Athens).
struct PlaceSearch: View {
    @Bindable var model: Model
    var allowHere = true
    /// The From or To field types here (no field of its own).
    var external: Binding<String>? = nil
    var focusOnAppear = true
    let onPick: (TripEnd) -> Void
    @State private var ownText = ""
    private var text: String { external?.wrappedValue ?? ownText }
    @State private var completer = PlaceCompleter()
    @FocusState private var focused: Bool
    /// "I'm on a bus": the buses around you, to say which one.
    @State private var pickingBus = false
    @State private var nearBuses: [NearBus]?

    var body: some View {
        VStack(spacing: 0) {
            if external == nil {
                TextField("Stop, station, address or place", text: $ownText, axis: .vertical)
                    .lineLimit(1...3)
                    .submitLabel(.search)
                    .textFieldStyle(.plain).focused($focused)
                    .autocorrectionDisabled()  // place names aren't words: "Kifisia" became "Kiwis is"
                    .padding(.horizontal, 12).frame(minHeight: 40)
                    .background(.subtleFill, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
                    .padding(Style.gap)
            }
            List {
                if allowHere && text.isEmpty {
                    row("location.fill", String(localized: "My Location"), nil, tint: .blue) { onPick(.here) }
                    // on a bus: plan from it (stay on, then change)
                    if let b = model.currentBus {
                        row("bus.fill", String(localized: "On the \(b.line)"), String(localized: "From the bus you're on"), tint: .orange) { onPick(.bus(line: b.line, id: b.bus)) }
                    } else {
                        // not detected (yet): say which bus you're on, from the ones around you
                        row("bus.fill", String(localized: "I'm on a bus"), String(localized: "Plan from it: stay on, then change"), tint: .orange) {
                            withAnimation(.snappy) { pickingBus.toggle() }
                            // the buses open under this row: the keyboard had them hidden, so a tap seemed to do nothing
                            if pickingBus {
                                focused = false
                                #if os(iOS)
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)  // the From/To field's own keyboard too
                                #endif
                            }
                            if pickingBus, nearBuses == nil { Task { nearBuses = await model.nearestBuses() } }
                        }
                        if pickingBus {
                            if let buses = nearBuses {
                                if buses.isEmpty {
                                    Text(model.userLocation == nil ? "Turn on location to find the bus you're on." : "No buses near you right now.")
                                        .font(.scaled(12)).foregroundStyle(.secondary)
                                }
                                ForEach(buses.prefix(6)) { b in
                                    Button { onPick(.bus(line: b.line, id: b.bus)) } label: {
                                        HStack(spacing: 12) {
                                            LineBadge(line: b.line)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(b.to ?? String(localized: "Bus \(b.bus)")).foregroundStyle(.primary).lineLimit(2)
                                                Text(b.metres < 80 ? String(localized: "Here with you") : String(localized: "\(Int(b.metres.rounded())) m away"))
                                                    .font(.scaled(12)).foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.leading, 28)
                                    }
                                    .tint(.primary)
                                }
                            } else {
                                HStack { Spacer(); ProgressView(); Spacer() }
                            }
                        }
                    }
                }
                if text.isEmpty, model.pickingPlace == nil {
                    ForEach(SavedPlace.allCases) { k in
                        if let p = model[place: k] { row(k.icon, k.title, p.name, tint: .orange) { onPick(.place(p)) } }
                    }
                }
                if text.isEmpty {
                    ForEach(model.favourites + model.recents.filter { r in !model.favourites.contains { $0.id == r.id } }) { s in
                        row(model.isFavourite(s) ? "star.fill" : "clock", s.title, String(localized: "Stop \(s.id)"), tint: model.isFavourite(s) ? .yellow : .secondary) {
                            onPick(.place(.init(id: s.id, name: s.title, lat: s.latitude, lon: s.longitude)))
                        }
                    }
                }
                ForEach(stations, id: \.id) { r in
                    row("tram.fill", r.station.shown, r.station.lines.joined(separator: " · "), tint: .accentColor) {
                        onPick(.place(.init(id: r.id, name: r.station.shown, lat: r.station.lat, lon: r.station.lon)))
                    }
                }
                ForEach(stops, id: \.id) { r in
                    row("bus.fill", Names.place(r.entry.name, nil), String(localized: "Lines \(r.entry.lines.prefix(6).joined(separator: ", "))"), tint: .blue) {
                        onPick(.place(.init(id: r.id, name: r.entry.name, lat: r.entry.lat, lon: r.entry.lon)))
                    }
                }
                ForEach(completer.results, id: \.self) { c in
                    row("mappin.circle.fill", c.title, c.subtitle, tint: .red) {
                        Task { if let p = await PlaceCompleter.resolve(c) { onPick(.place(p)) } }
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.top, external == nil ? nil : 4, for: .scrollContent)  // no field above: no empty band
        }
        .onChange(of: text) { completer.query(text) }
        .onAppear { if focusOnAppear { focused = true } }
    }

    private var stations: [(id: String, station: Rail.Station)] {
        let q = Translit.normalize(text)
        guard q.count >= 2, let rail = Rail.shared else { return [] }
        var out: [(id: String, station: Rail.Station)] = []
        for (id, s) in rail.stations where Translit.normalize(s.name).contains(q) || Translit.normalize(s.nameEnglish).contains(q) {
            out.append((id, s))
        }
        return Array(out.prefix(4))
    }

    private var stops: [(id: String, entry: StopIndex.Entry)] {
        text.count >= 2 ? (model.stopIndex?.search(text, limit: 5) ?? []) : []
    }

    private func row(_ symbol: String, _ title: String, _ sub: String?, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.scaled(15))
                    if let sub, !sub.isEmpty { Text(sub).font(.scaled(11)).foregroundStyle(.subtle) }
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Apple Maps' address and place suggestions, kept to Athens.
@MainActor @Observable
final class PlaceCompleter: NSObject, MKLocalSearchCompleterDelegate {
    var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()
    static var athens: MKCoordinateRegion { MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: City.current.center.lat, longitude: City.current.center.lon),
                                           span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)) }  // the city shown's

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.athens
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func query(_ q: String) {
        if q.count < 3 { results = []; return }
        completer.queryFragment = q
    }

    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        let r = Array(c.results.prefix(6))
        Task { @MainActor in self.results = r }
    }

    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) {}

    static func resolve(_ c: MKLocalSearchCompletion) async -> TripPlanner.Place? {
        let req = MKLocalSearch.Request(completion: c)
        req.region = athens
        guard let item = try? await MKLocalSearch(request: req).start().mapItems.first else { return nil }
        let co = item.placemark.coordinate
        return TripPlanner.Place(name: item.name ?? c.title, lat: co.latitude, lon: co.longitude)
    }
}
