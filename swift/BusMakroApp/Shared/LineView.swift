import BusMakroKit
import SwiftUI
import TipKit

/// The line view's panel content: Arrivals (buses heading to your stop) and Route (the stops in
/// order, with the buses between them), like the Mac app's line tabs.
struct LineContent: View {
    @Bindable var model: Model
    /// A circular line's half on the Route tab, once picked (nil: the one with your stop).
    @State private var loopHalf: Int?
    @Namespace private var lineChip
    /// "Wake me" on the bus you're on: its stops ahead, in a sheet.
    @State private var rideSheet: String?
    /// "Wake me at my stop" chosen: the next stop tapped on the Route tab is where you get off.

    var body: some View {
        HStack(spacing: 8) {
            // Arrivals / Route / Timetable: quiet text tabs with a sliding chip, as the home tabs
            HStack(spacing: 2) {
                ForEach([(Model.LineTab.arrivals, "Arrivals"), (.route, "Route"), (.timetable, "Timetable")], id: \.0) { tab, title in
                    let on = model.lineScreen.tab == tab
                    Button { withAnimation(.snappy(duration: 0.22)) { model.lineScreen.tab = tab } } label: {
                        Text(LocalizedStringKey(title)).font(.scaled(14, on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(on ? Color.primary : Color.quietText)
                            .padding(.horizontal, 12).frame(minHeight: 32)
                            .background {
                                if on {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                                        .matchedGeometryEffect(id: "lineChip", in: lineChip)
                                }
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: model.lineScreen.tab)
            Spacer(minLength: 4)
            if model.lineScreen.tab == .timetable, !model.lineScreen.timetableDays.isEmpty, !Flags.on(.weekdayTabs) {
                // the day: every day of the week its own choice (each gets the timetable OASA files it under)
                let today = Model.weekdayToday, chosen = model.lineScreen.timetableWeekday
                Menu {
                    ForEach(1...7, id: \.self) { d in
                        Button { Task { await model.loadTimetable(weekday: d) } } label: {
                            let name = TimetableList.dayNames[d - 1] + (d == today ? " · " + String(localized: "Today") : "")
                            if d == chosen { Label(name, systemImage: "checkmark") } else { Text(name) }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(chosen == today ? String(localized: "Today") : TimetableList.dayNames[chosen - 1]).font(.scaled(12, .semibold))
                        Image(systemName: "chevron.down").font(.scaled(9, .bold))
                    }
                    .padding(.horizontal, 10).frame(minHeight: 30)
                    .background(.subtleFill, in: Capsule())
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .menuOrder(.fixed)  // Monday at the top, however the menu opens
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Day: \(TimetableList.dayNames[chosen - 1])"))
                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: model.lineScreen.tab)
        if model.lineScreen.missing {
            VStack(spacing: 6) {
                Image(systemName: "moon.zzz").font(.scaled(26)).foregroundStyle(.subtle)
                Text("This line isn't running right now").font(.scaled(15, .semibold))
                Text("Some lines run only part of the year (like Χ80 outside summer) or were withdrawn. Its timetable may still be in the Timetable tab when it runs again.")
                    .font(.scaled(12)).foregroundStyle(.subtle).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.top, 24).padding(.horizontal, 12)
        } else if model.lineScreen.detail == nil {
            loading("Loading the line…")
        } else {
            switch model.lineScreen.tab {
            case .arrivals:
                arrivals
                    .sheet(item: Binding(get: { rideSheet.map(RideBus.init) }, set: { rideSheet = $0?.id })) { r in
                        RideSheet(line: currentLine, stops: rideStops(r.id)) { sid in
                            rideSheet = nil
                            if let sid { model.ride(r.id, to: sid); model.onBoard = nil }
                        }
                        .presentationDetents([.medium, .large])
                    }
                    // from the home or a stop's "On the 2?": its sheet once the bus is here
                    .onChange(of: model.lineScreen.vehicles.map(\.id), initial: true) { _, ids in
                        if let b = model.askRide, ids.contains(b), model.lineScreen.detail != nil { model.askRide = nil; rideSheet = b }
                    }
            case .route: route
            case .timetable: TimetableList(model: model)
            }
        }
    }

    private var stopName: String? {
        model.lineScreen.stop.flatMap { id in model.lineScreen.detail?.stops[id].map { Names.place($0.name, "") } }
    }

    private func loading(_ text: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.regular)
            Text(text).font(.scaled(12)).foregroundStyle(.subtle)
        }
        .frame(maxWidth: .infinity).padding(.top, 20)
        .accessibilityElement(children: .combine)
    }

    private var arrivals: some View {
        VStack(alignment: .leading, spacing: 8) {
            // which stop: picked for you when the line opened without one
            routeChangeNote
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(model.alerts(for: [currentLine])) { AlertCard(alert: $0, onHide: { model.hide($0) }) }
                    // on a bus of this line (noticed from your location), or following one on the map: wake me at my stop
                    if model.riding == nil, let bus = rideCandidate {
                        OnBoardCard(line: currentLine, detected: model.onBoard?.bus == bus,
                                    wake: { rideSheet = bus },
                                    dismiss: model.onBoard?.bus == bus ? { model.dismissOnBoard() } : nil)
                    }
                Text(stopName.map { String(localized: "Buses to \($0)") } ?? String(localized: "Approaching buses"))
                    .font(.scaled(11, .semibold)).foregroundStyle(.subtle).lineLimit(2).heading()
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
                    let rows = model.approaching
                    if rows.isEmpty && model.lineScreen.loading {
                        loading("Finding the buses…")
                    } else if rows.isEmpty {
                        Text(model.lineScreen.stop == nil ? String(localized: "Pick a stop on the Route tab.") : String(localized: "No buses on the way."))
                            .font(.scaled(12)).foregroundStyle(.subtle).padding(.top, 20)
                    }
                    if !rows.isEmpty { TipView(BusButtonsTip(), arrowEdge: .bottom).modifier(TipGlass()) }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, a in
                        ArrivalCard(item: a, watching: model.watches[a.vehicle.id].flatMap { $0.kind != .alert || $0.notified || $0.minutes != nil ? nil : $0.stops },  // normal again once notified
                                    onWatch: { BusButtonsTip().invalidate(reason: .actionPerformed); model.watch(a.vehicle.id, stops: $0) },
                                    watchingMinutes: model.watches[a.vehicle.id].flatMap { $0.kind != .alert || $0.notified ? nil : $0.minutes },
                                    onWatchMinutes: { BusButtonsTip().invalidate(reason: .actionPerformed); model.watch(a.vehicle.id, minutes: $0) },
                                    dropoff: model.watches[a.vehicle.id].flatMap { $0.kind == .alert ? $0.dropName : nil },
                                    onDropoff: { sid in model.setDropoff(a.vehicle.id, stop: sid, name: sid.map { s in stopsAhead(a.vehicle).first { $0.id == s }?.name ?? s }) },
                                    following: model.pinned == a.vehicle.id,
                                    onFollow: { BusButtonsTip().invalidate(reason: .actionPerformed); model.pinned = model.pinned == a.vehicle.id ? nil : a.vehicle.id },
                                    wakeStops: stopsAhead(a.vehicle),
                                    waking: model.watches[a.vehicle.id].flatMap { $0.kind == .ride ? $0.stopName : nil },
                                    onWake: { sid in
                                        BusButtonsTip().invalidate(reason: .actionPerformed)
                                        if let sid { model.ride(a.vehicle.id, to: sid) } else { model.watch(a.vehicle.id, stops: nil) }
                                    })
                            .appearing(i)
                    }
                    if model.lineScreen.stop != nil { ReportProblemLink(model: model) }
                }
            }
        }
    }

    private var route: some View {
        VStack(spacing: 8) {
            if let d = model.lineScreen.detail, d.variants.count > 1 {
                // lines with several routes: pick which one (the Mac app's variant menu)
                let keys = d.variants.keys.sorted { ($0.hasPrefix("!") ? 1 : 0, $0) < ($1.hasPrefix("!") ? 1 : 0, $1) }  // OASA's extra routes last
                let name: (String) -> String = { k in
                    let temp = model.lineScreen.routeChange?.temporaryRoutes.contains(k) ?? false
                    return String(localized: "To \(Names.place(d.variants[k]?.headsign ?? k, ""))") + (temp ? " · " + String(localized: "Temporary") : "")
                }
                PillMenu(title: name(model.variantID ?? keys[0]), options: keys.map { ($0, name($0)) }, chosen: model.variantID) {
                    model.lineScreen.chosenVariant = $0
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let l = model.loopInfo {
                // a circular line: out to where it turns back, or back from there (the two halves use different streets)
                Picker("Way", selection: Binding(get: { half(l) }, set: { loopHalf = $0 })) {
                    Text(String(localized: "To \(l.turnName)")).tag(0)
                    Text(String(localized: "To \(l.start)")).tag(1)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            routeChangeNote
            wakeBar
            routeList
        }
    }

    /// The line runs a diversion today: say so, with how many of its usual stops it misses.
    @ViewBuilder private var routeChangeNote: some View {
        if let c = model.lineScreen.routeChange {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Temporary route").font(.scaled(13, .semibold))
                    Text(c.notServed.isEmpty ? String(localized: "\(c.temporary.count) temporary stops")
                         : String(localized: "\(c.notServed.count) usual stops not served"))
                        .font(.scaled(11)).foregroundStyle(.subtle)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: Style.cardRadius))
            .accessibilityElement(children: .combine)
        }
    }

    /// Riding mode: on the bus you're following, with "wake me" set: the stops left to yours, big, the
    /// next one on the way and the minutes; a buzz comes one stop before and at it.
    @ViewBuilder private var wakeBar: some View {
        if let r = model.riding {
            let left = r.watch.lastAway
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "figure.seated.side").foregroundStyle(.orange).accessibilityHidden(true)
                    Text("Get off at \(Names.place(r.watch.stopName, ""))").font(.scaled(13, .semibold))
                    Spacer(minLength: 4)
                    Button("Cancel") { model.watch(r.bus, stops: nil) }.font(.scaled(13, .semibold))
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(left.map { $0 == 0 ? String(localized: "This stop") : $0 == 1 ? String(localized: "Next stop") : String(localized: "\($0) stops") }
                         ?? String(localized: "Finding the bus…"))
                        .font(Style.rounded(28, .heavy))
                        .foregroundStyle((left ?? 9) <= 1 ? Color.orange : .primary)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: left)
                    Spacer(minLength: 4)
                    if let s = r.watch.secondsLeft, (left ?? 0) > 0 {
                        Text("~\(max(1, Int((s / 60).rounded()))) min").font(Style.rounded(18, .semibold)).foregroundStyle(.subtle)
                    }
                }
                if let n = r.watch.nextStopName {
                    Text("Next: \(n)").font(.scaled(12)).foregroundStyle(.subtle)
                }
            }
            .padding(12)
            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: Style.cardRadius))
            .accessibilityElement(children: .combine)
        }
    }

    /// Which half of a circular line the Route tab shows: the one with your stop, until you pick.
    private func half(_ l: LoopInfo) -> Int {
        if let h = loopHalf { return h }
        guard let d = model.lineScreen.detail, let vid = model.variantID, let v = d.variants[vid],
              let s = model.lineScreen.stop, let i = v.stops.firstIndex(of: s) else { return 0 }
        return i > l.turn ? 1 : 0
    }

    private var routeList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let d = model.lineScreen.detail, let vid = model.variantID, let v = d.variants[vid] {
                        let shown = model.loopInfo.map { l in half(l) == 0 ? Array(0...l.turn) : Array(l.turn..<v.stops.count) } ?? Array(v.stops.indices)
                        ForEach(shown, id: \.self) { i in
                            let sid = v.stops[i]
                            let buses = model.lineScreen.vehicles.filter { $0.variant == vid && $0.nextStopID == sid }
                            ForEach(buses) { b in RouteBusRow(id: b.id) }
                            RouteStopRow(name: Names.place(d.stops[sid]?.name ?? sid, ""), id: sid, selected: sid == model.lineScreen.stop,
                                         first: i == shown.first, last: i == shown.last, wake: model.riding?.watch.stop == sid,
                                         temporary: model.lineScreen.routeChange?.temporary.contains(sid) ?? false)
                                .id(sid)
                                .onTapGesture {
                                    model.lineScreen.stop = sid; Task { await model.refreshLine(currentLine) }
                                }
                                .contextMenu {
                                    if let bus = model.pinned { Button("Wake Me Here", systemImage: "alarm") { model.ride(bus, to: sid) } }
                                }
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    if let c = model.lineScreen.routeChange, !c.notServed.isEmpty {
                        // the usual stops it skips today, greyed: so you don't wait at one
                        Text("Not served now").font(.scaled(11, .semibold)).foregroundStyle(.subtle)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 4).heading()
                        ForEach(c.notServed, id: \.id) { s in
                            HStack(spacing: 14) {
                                Image(systemName: "xmark.circle").font(.scaled(12)).frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Names.place(s.name, "")).font(.scaled(13)).strikethrough().lineLimit(1)
                                    Text("Stop \(s.id)").font(.scaled(11))
                                }
                                Spacer()
                            }
                            .foregroundStyle(.secondary.opacity(0.7))
                            .padding(.horizontal, 6).frame(minHeight: 40)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(Speak.join([Names.place(s.name, ""), String(localized: "Stop \(s.id)"), String(localized: "not served now")]))
                        }
                    }
                }
            }
            .onAppear { if let s = model.lineScreen.stop { proxy.scrollTo(s, anchor: .center) } }
        }
    }
    /// The stops this bus still has to go after yours: where you could get off it.
    private func stopsAhead(_ v: Vehicle) -> [(id: String, name: String)] {
        guard let d = model.lineScreen.detail, let mine = model.lineScreen.stop else { return [] }
        // its own route through your stop; a bus still on its way out turns round at the end and comes
        // back on the other one (its own route doesn't pass your stop, and the list came up empty)
        let own = v.variant.flatMap { d.variants[$0]?.stops }
        guard let stops = own?.contains(mine) == true ? own : d.variants.values.map(\.stops).first(where: { $0.contains(mine) }),
              let i = stops.firstIndex(of: mine) else { return [] }
        return stops[(i + 1)...].map { ($0, Names.place(d.stops[$0]?.name ?? $0, "")) }
    }

    private var rideCandidate: String? {
        let here = Set(model.lineScreen.vehicles.map(\.id))
        if let o = model.onBoard, o.line == currentLine, here.contains(o.bus) { return o.bus }
        if let p = model.pinned, here.contains(p), model.watches[p] == nil || model.watches[p]?.kind == .follow { return p }
        return nil
    }

    private func rideStops(_ bus: String) -> [(id: String, name: String)] {
        guard let d = model.lineScreen.detail, let v = model.lineScreen.vehicles.first(where: { $0.id == bus }) else { return [] }
        return model.stopsAhead(ofBus: v, detail: d)
    }

    private var currentLine: String {
        if case .line(let id, _) = model.screen { return id }
        return ""
    }
}

/// 🔔 Notify me: how many stops before your stop to be told, as big choices; then, since you're waiting
/// to board it, where you get off, so it's tracked there once you're on (or not now).
struct NotifySheet: View {
    enum Unit: Hashable { case stops, minutes }
    let watching: Int?
    let watchingMinutes: Int?
    let dropoff: String?
    let waking: String?
    let stops: [(id: String, name: String)]
    let stopsAway: Int
    let minutesAway: Int
    let onWatch: (Int?) -> Void
    let onWatchMinutes: (Int) -> Void
    let onDropoff: (String?) -> Void
    let onWake: (String?) -> Void
    let close: () -> Void
    @State private var step = 0
    @State private var onBoard: Bool
    @State private var unit: Unit
    @State private var stopsN: Int
    @State private var minutesN: Int

    /// The most stops before that still means a wait: one less than it is away now (at 2 away, only 1).
    var maxStops: Int { max(1, stopsAway - 1) }
    var maxMinutes: Int { min(30, max(1, minutesAway - 1)) }
    var stopsOK: Bool { stopsAway >= 2 }
    var minutesOK: Bool { minutesAway >= 2 }

    init(watching: Int?, watchingMinutes: Int?, dropoff: String?, waking: String?, stops: [(id: String, name: String)],
         stopsAway: Int, minutesAway: Int,
         onWatch: @escaping (Int?) -> Void, onWatchMinutes: @escaping (Int) -> Void,
         onDropoff: @escaping (String?) -> Void, onWake: @escaping (String?) -> Void, close: @escaping () -> Void) {
        self.watching = watching; self.watchingMinutes = watchingMinutes; self.dropoff = dropoff; self.waking = waking
        self.stops = stops; self.stopsAway = stopsAway; self.minutesAway = minutesAway
        self.onWatch = onWatch; self.onWatchMinutes = onWatchMinutes; self.onDropoff = onDropoff; self.onWake = onWake; self.close = close
        _onBoard = State(initialValue: waking != nil)
        _unit = State(initialValue: watchingMinutes != nil || stopsAway < 2 ? .minutes : .stops)
        _stopsN = State(initialValue: min(max(1, stopsAway - 1), watching ?? 1))
        _minutesN = State(initialValue: min(min(30, max(1, minutesAway - 1)), watchingMinutes ?? 5))
    }

    var body: some View {
        NavigationStack {
            Group { if step == 0 { first } else { whereOff(riding: false) } }
                .animation(.snappy, value: step)
                .navigationTitle(step == 0 ? "Notify Me" : "Track It After You Board?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { close() } } }
        }
    }

    private var first: some View {
        VStack(spacing: 0) {
            Picker("", selection: $onBoard.animation(.snappy)) {
                Text("Waiting for It").tag(false)
                Text("I'm On It").tag(true)
            }
            .pickerStyle(.segmented).padding(.horizontal, 20).padding(.top, 8)
            if onBoard { whereOff(riding: true) } else { howFar }
        }
    }

    /// Waiting for it: a − / + count of stops or minutes before it gets to your stop.
    private var howFar: some View {
        ScrollView {
            VStack(spacing: 18) {
                Picker("", selection: $unit.animation(.snappy)) {
                    Text("Stops").tag(Unit.stops).disabled(!stopsOK)
                    Text("Minutes").tag(Unit.minutes).disabled(!minutesOK)
                }
                .pickerStyle(.segmented)
                Text("Tell me when this bus is…").font(.scaled(15, .semibold)).foregroundStyle(.subtle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if (unit == .stops && stopsOK) || (unit == .minutes && minutesOK) {
                    counter
                } else {
                    Text(unit == .stops ? "It's already 1 stop away." : "It's already about a minute away.")
                        .font(.scaled(15)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
                }
                Button {
                    if unit == .stops { onWatch(stopsN) } else { onWatchMinutes(minutesN) }
                    if stops.isEmpty { close() } else { withAnimation(.snappy) { step = 1 } }
                } label: {
                    Text(watching != nil || watchingMinutes != nil ? "Update Alert" : "Notify Me")
                        .font(.scaled(17, .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent).tint(.orange).buttonBorderShape(.capsule)
                .disabled(unit == .stops ? !stopsOK : !minutesOK)
                Text("A notification, with a Live Activity counting it down, even with the phone locked.")
                    .font(.scaled(12)).foregroundStyle(.subtle).frame(maxWidth: .infinity, alignment: .leading)
                if watching != nil || watchingMinutes != nil {
                    Button(role: .destructive) { onWatch(nil); close() } label: {
                        Label("Don't Notify Me", systemImage: "bell.slash").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(.red)
                }
            }
            .padding(20)
        }
    }

    private var counter: some View {
        let n = unit == .stops ? stopsN : minutesN, hi = unit == .stops ? maxStops : maxMinutes
        let set: (Int) -> Void = { v in if unit == .stops { stopsN = v } else { minutesN = v } }
        let label = unit == .stops ? (n == 1 ? String(localized: "stop away") : String(localized: "stops away"))
                                   : (n == 1 ? String(localized: "minute away") : String(localized: "minutes away"))
        return HStack {
            stepButton("minus", enabled: n > 1) { set(n - 1) }
            Spacer()
            VStack(spacing: 0) {
                Text("\(n)").font(Style.rounded(56, .heavy)).monospacedDigit().contentTransition(.numericText(value: Double(n)))
                Text(label).font(.scaled(14, .semibold)).foregroundStyle(.secondary)
            }
            Spacer()
            stepButton("plus", enabled: n < hi) { set(n + 1) }
        }
        .padding(.horizontal, 8).padding(.vertical, 14)
        .background(Color.subtleFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sensoryFeedback(.selection, trigger: n)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tell me when this bus is"))
        .accessibilityValue(Text("\(n) \(label)"))
        .accessibilityAdjustableAction { d in
            switch d { case .increment: if n < hi { set(n + 1) }; case .decrement: if n > 1 { set(n - 1) }; default: break }
        }
    }

    private func stepButton(_ icon: String, enabled: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { act() } } label: {
            Image(systemName: icon).font(.system(size: 22, weight: .bold))
                .frame(width: 56, height: 56)
                .background(Color.orange.opacity(enabled ? 1 : 0.3), in: Circle())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain).disabled(!enabled)
    }

    /// Where you get off: after boarding (it's tracked there once you're on), or now, already on it.
    private func whereOff(riding: Bool) -> some View {
        List {
            if riding, let waking {
                Section {
                    Label("Waking you before \(waking)", systemImage: "alarm.fill").foregroundStyle(Color.laterText)
                    Button("Don't Wake Me", role: .destructive) { onWake(nil); close() }
                }
            }
            Section {
                ForEach(Array(stops.enumerated()), id: \.element.id) { i, st in
                    Button { if riding { onWake(st.id) } else { onDropoff(st.id) }; close() } label: {
                        HStack {
                            Text(st.name).foregroundStyle(.primary)
                            Spacer()
                            if (riding ? waking : dropoff) == st.name { Image(systemName: "checkmark").foregroundStyle(Color.orange) }
                            Text(i == 0 ? String(localized: "1 stop") : String(localized: "\(i + 1) stops"))
                                .font(.scaled(13)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Where do you get off?")
            } footer: {
                Text(riding ? "You'll get a buzz one stop before and another at the stop, even with the phone locked."
                            : "Once you're on, BusMakro follows it there: a buzz one stop before and at your stop.")
            }
            if !riding { Section { Button("Not Now") { onDropoff(nil); close() } } }
        }
    }
}

/// "Wake me at my stop": choose where you get off, from the stops this bus has ahead.
struct WakeSheet: View {
    let stops: [(id: String, name: String)]
    let waking: String?
    let choose: (String?) -> Void

    var body: some View {
        NavigationStack {
            List {
                if let waking {
                    Section {
                        Label("Waking you before \(waking)", systemImage: "alarm.fill").foregroundStyle(Color.laterText)
                        Button("Don't Wake Me", role: .destructive) { choose(nil) }
                    }
                }
                Section {
                    ForEach(Array(stops.enumerated()), id: \.element.id) { i, st in
                        Button { choose(st.id) } label: {
                            HStack {
                                Text(st.name).foregroundStyle(.primary)
                                Spacer()
                                Text(i == 0 ? String(localized: "1 stop") : String(localized: "\(i + 1) stops"))
                                    .font(.scaled(13)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .tint(.primary)
                        .accessibilityHint(Text("You'll be woken one stop before, and at the stop"))
                    }
                } header: {
                    Text("Where do you get off?")
                } footer: {
                    Text("You'll get a buzz one stop before and another at the stop, even with the phone locked.")
                }
            }
            .navigationTitle("Wake Me at My Stop")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// An approaching bus: time (rolling), stops away, and the alert and follow buttons; long-press
/// for the bus number, delay and trip.
struct ArrivalCard: View {
    let item: Approaching
    var watching: Int? = nil
    var onWatch: (Int?) -> Void = { _ in }
    var watchingMinutes: Int? = nil
    var onWatchMinutes: (Int) -> Void = { _ in }
    /// Where you get off, for an alert on this bus (it's tracked there once you're on), and the choice.
    var dropoff: String? = nil
    var onDropoff: (String?) -> Void = { _ in }
    var following = false
    var onFollow: () -> Void = {}
    /// "Wake me at my stop": the stops ahead to choose from, the one chosen (its name), and the choice.
    var wakeStops: [(id: String, name: String)] = []
    var waking: String? = nil
    var onWake: (String?) -> Void = { _ in }
    @State private var showDetails = false
    @State private var showNotify = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(time).font(Style.minutes(20)).contentTransition(.numericText(countsDown: true)).animation(.snappy, value: time)
                    if item.official { PulseDot(fast: item.seconds < 90) }
                }
                Text((item.stopsAway == 0 ? String(localized: "next stop") : item.stopsAway == 1 ? String(localized: "1 stop away") : String(localized: "\(item.stopsAway) stops away"))
                     + (item.waiting ? " · " + String(localized: "waiting to set off") : ""))
                    .font(.scaled(11)).foregroundStyle(.subtle)
            }
            // the time and stops as one sentence; long press (bus number, delay, trip) as an action
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenTime)
            .accessibilityValue(Speak.join([Speak.stops(item.stopsAway), item.waiting ? String(localized: "waiting to set off") : nil,
                                            following ? String(localized: "following on the map") : nil]))
            .accessibilityAction(named: Text("Bus details")) { showDetails = true }
            Spacer(minLength: 0)
            // 🔔: notify me when this bus is N stops or minutes from my stop, or, on it, wake me at my stop (one sheet)
            let on = watching != nil || watchingMinutes != nil
            Button { showNotify = true } label: {
                circle(waking != nil ? "alarm.fill" : on ? "bell.fill" : "bell", on: on || waking != nil)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Notify Me"))
            .accessibilityValue(waking.map { String(localized: "Waking you at \($0)") }
                                ?? watching.map { Speak.join([String(localized: "On"), Speak.stops($0)]) }
                                ?? watchingMinutes.map { String(localized: "On, \($0) min before") } ?? String(localized: "Off"))
            // ⌖: follow this bus on the map
            Button(action: onFollow) { circle(following ? "location.fill" : "scope", on: following) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Follow on Map"))
                .accessibilityAddTraits(following ? .isSelected : [])
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 72)
        .card()
        .background(item.seconds < 90 ? Color.green.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: Style.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Style.cardRadius).stroke(following ? Color.orange : .clear, lineWidth: 1.5))
        // long press: just the explained details, in a wide popover (the buttons stay on the card;
        // a context menu with no items never opens)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in showDetails = true })
        .sensoryFeedback(.impact(weight: .medium), trigger: showDetails) { _, on in on }
        .popover(isPresented: $showDetails, arrowEdge: .bottom) {
            details.presentationCompactAdaptation(.popover)
        }
        // a sheet, not a menu: a menu was rebuilt by every countdown tick and jumped back to the top
        .sheet(isPresented: $showNotify) {
            NotifySheet(watching: watching, watchingMinutes: watchingMinutes, dropoff: dropoff, waking: waking, stops: wakeStops,
                        stopsAway: item.stopsAway, minutesAway: Int(item.seconds / 60),
                        onWatch: onWatch, onWatchMinutes: onWatchMinutes, onDropoff: onDropoff, onWake: onWake,
                        close: { showNotify = false })
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(28)
        }
    }

    /// Long press: the bus number, how late or early it runs, and its trip, each with what it means.
    private var details: some View {
        let trip = item.vehicle.tripLabel.map { Names.place($0, "") }
        // "13:55 SCHISTO → SCHISTO": the time it set off, then the route
        let parts = trip?.split(separator: " ", maxSplits: 1).map(String.init) ?? []
        let started = parts.count == 2 && parts[0].contains(":") ? parts[0] : nil
        let route = started != nil ? parts[1] : trip
        return VStack(alignment: .leading, spacing: 14) {
            detail("bus.fill", "Bus number", item.vehicle.id, "The number painted on the bus, to spot it.")
            if let d = item.vehicle.delaySeconds {
                detail("clock", "Schedule", abs(d) < 60 ? String(localized: "On time")
                       : d > 0 ? String(localized: "\(d / 60) min late") : String(localized: "\(-d / 60) min early"),
                       "Compared with the timetable, by OASA.")
            }
            if let route {
                detail("arrow.triangle.turn.up.right.diamond", "Trip", route,
                       started.map { String(localized: "Set off at \($0).") } ?? String(localized: "Where this bus is going."))
            }
        }
        .padding(20)
        .frame(width: 340, alignment: .leading)
    }

    private func detail(_ symbol: String, _ title: LocalizedStringKey, _ value: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.scaled(15)).foregroundStyle(.subtle).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.scaled(11, .semibold)).foregroundStyle(.subtle)
                Text(value).font(.scaled(17, .semibold))
                Text(note).font(.scaled(12)).foregroundStyle(.subtle)
            }
        }
    }

    /// A round, finger-sized button face (44 pt), tinted orange while on.
    private func circle(_ symbol: String, on: Bool) -> some View {
        face(on: on) { Image(systemName: symbol).font(.scaled(16, .medium)) }
    }

    private func face<V: View>(on: Bool, @ViewBuilder _ icon: () -> V) -> some View {
        icon()
            .foregroundStyle(on ? Color.orange : Color.primary.opacity(0.7))
            .frame(width: 40, height: 40)
            .background(on ? Color.orange.opacity(0.16) : Color.subtleFill, in: Circle())
            .contentShape(Circle())
            .frame(width: 44, height: 44)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // the symbol stays inside its circle
    }

    private var spokenTime: String {
        let live = item.official ? String(localized: "live") : String(localized: "estimated")
        if item.seconds < 20 { return Speak.join([String(localized: "Due now"), live]) }
        return Speak.join([String(localized: "in \(Speak.minutes(Int(item.seconds) / 60))"), live])
    }

    private var time: String {
        item.seconds < 20 ? String(localized: "Due") : String(localized: "\(Int(item.seconds) / 60) min") + (item.official ? "" : " ~")
    }

    private var delay: (String, Color) {
        guard let d = item.vehicle.delaySeconds else { return ("", .secondary) }
        if abs(d) < 60 { return (String(localized: "On time"), .liveText) }
        return ((d > 0 ? "+" : "") + String(localized: "\(d / 60) min"), d > 0 ? .laterText : .blue)
    }
}

/// A stop on the Route tab: a dot on the line's spine, orange and larger when selected.
struct RouteStopRow: View {
    let name: String, id: String
    let selected: Bool, first: Bool, last: Bool
    /// Where "wake me at my stop" is set.
    var wake = false
    /// On today's diversion only, not the usual route.
    var temporary = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Rectangle().fill(.tertiary).frame(width: 2)
                    .padding(.top, first ? 23 : 0).padding(.bottom, last ? 23 : 0)
                Circle().fill(selected ? Color.orange : Color(red: 0.09, green: 0.47, blue: 1.0))
                    .frame(width: selected ? 16 : 10, height: selected ? 16 : 10)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.scaled(13, selected ? .semibold : .regular)).lineLimit(1)
                HStack(spacing: 6) {
                    Text("Stop \(id)").font(.scaled(11)).foregroundStyle(.subtle)
                    if temporary {
                        Text("Temporary").font(.scaled(11, .semibold)).foregroundStyle(Color.laterText)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(Color.orange.opacity(0.15), in: Capsule())
                    }
                }
            }
            Spacer()
            if wake { Image(systemName: "alarm.fill").foregroundStyle(.orange).accessibilityHidden(true) }
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 46)
        .background(selected ? Color.orange.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Speak.join([name, String(localized: "Stop \(id)"), first ? String(localized: "first stop") : last ? String(localized: "last stop") : nil,
                                        wake ? String(localized: "you'll be woken here") : nil]))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected ? Text("") : Text("Shows the buses heading to this stop"))
    }
}

/// A bus between two stops on the Route tab.
struct RouteBusRow: View {
    let id: String
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Rectangle().fill(.tertiary).frame(width: 2)
                Image(systemName: "bus.fill").font(.scaled(10)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(.green, in: Circle())
            }
            .frame(width: 22)
            Text("Bus \(id)").font(.scaled(12, .semibold)).foregroundStyle(Color.liveText)
            Spacer()
        }
        .padding(.horizontal, 6)
        .frame(height: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Bus \(id), on its way to the next stop"))
    }
}

/// Today's departures from each end of the line, five to a row: gone ones dimmed, the next one in a
/// green pill, scrolled to now (the Mac app's Timetable tab).
struct TimetableList: View {
    @Bindable var model: Model
    /// Today's departures already gone, shown (they're folded away so the list starts at the next bus).
    @State private var showEarlier = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = OASAClient.athens; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.lineScreen.timetableDays.count > 1, Flags.on(.weekdayTabs) {
                Group {
                    // the days of the week, Monday first; each shows the timetable that applies to it
                    Picker("Day", selection: Binding(get: { model.lineScreen.timetableWeekday },
                                                  set: { w in Task { await model.loadTimetable(weekday: w) } })) {
                        ForEach(1...7, id: \.self) { Text(Self.dayLetters[$0 - 1]).accessibilityLabel(Self.dayNames[$0 - 1]).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    if let d = model.lineScreen.timetableDays.first(where: { $0.code == model.lineScreen.timetableDay }) {
                        Text(dayName(d)).font(.scaled(11)).foregroundStyle(.subtle)
                    }
                }
            }
            if let all = model.lineScreen.timetable?.variants {
                // one route at a time, picked from a pill (every route listed, even with no departures that day)
                let chosen = all.first { $0.code == model.lineScreen.timetableRoute } ?? all.first
                let tt = chosen.map { [$0] } ?? []
                if all.count > 1, let c = chosen {
                    PillMenu(title: Names.place(c.name, c.nameEnglish), options: all.map { v in
                        (v.code, Names.place(v.name, v.nameEnglish) + (v.go.isEmpty && v.come.isEmpty ? " · " + String(localized: "none this day") : ""))
                    }, chosen: c.code) { model.lineScreen.timetableRoute = $0 }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            if tt.isEmpty || tt.allSatisfy({ $0.go.isEmpty && $0.come.isEmpty }) {
                                Text(all.count > 1 ? "No departures on this route this day" : "No timetable for today")
                                    .font(.scaled(12)).foregroundStyle(.subtle).padding(.top, 20)
                            }
                            ForEach(Array(tt.enumerated()), id: \.offset) { vi, v in
                                let ends = v.name.components(separatedBy: " - ")

                                if vi == 0, v.come.isEmpty, let l = model.loopInfo {
                                    // a circular line: OASA publishes only the start's times; from where it turns
                                    // back, each bus is there about this long after leaving
                                    section(v.go, from: l.start, key: "\(vi)g")
                                    section(v.go.map { $0.addingTimeInterval(Double(l.minutes) * 60) }, from: l.turnName, key: "\(vi)c", estimated: true)
                                } else if !v.go.isEmpty && !v.come.isEmpty && !typeSize.isAccessibilitySize {
                                    // a line with two ends: both directions side by side, each its own column
                                    // (one under the other, the second was a long scroll away)
                                    HStack(alignment: .top, spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) { section(v.go, from: ends.first ?? v.name, key: "\(vi)g", columns: 2) }
                                            .frame(maxWidth: .infinity, alignment: .top)
                                        Rectangle().fill(.primary.opacity(0.08)).frame(width: 0.5).padding(.top, 8)
                                        VStack(alignment: .leading, spacing: 4) { section(v.come, from: ends.last ?? v.name, key: "\(vi)c", columns: 2) }
                                            .frame(maxWidth: .infinity, alignment: .top)
                                    }
                                } else {
                                    section(v.go, from: ends.first ?? v.name, key: "\(vi)g")
                                    section(v.come, from: ends.last ?? v.name, key: "\(vi)c")
                                }
                            }
                        }
                    }
                    // to the next departure once the times are in (on appear they weren't yet, so the list
                    // stayed at midnight), and again on another route or day
                    .task(id: "\(chosen?.code ?? "")|\(model.lineScreen.timetableWeekday)|\(tt.first.map { $0.go.count + $0.come.count } ?? -1)") {
                        try? await Task.sleep(for: .milliseconds(80))
                        withAnimation(.snappy) { proxy.scrollTo("next", anchor: .center) }
                    }
                }
            } else {
                Text("Loading the timetable…").font(.scaled(12)).foregroundStyle(.subtle).padding(.top, 20)
                    .frame(maxWidth: .infinity)
            }
        }
        .task { await model.loadTimetable() }
    }

    private var today: Bool { model.timetableIsToday }

    /// The week in runs of days that share a timetable, Monday first. A run's tab stands for today when
    /// today is in it (so it shows today's departures), else for its first day.
    static func dayGroups(_ model: Model) -> [(days: [Int], tag: Int, short: String, spoken: String)] {
        var runs: [[Int]] = []
        var last: String?
        for w in 1...7 {
            let code = OASAClient.day(for: w, in: model.lineScreen.timetableDays)?.code ?? "\(w)"
            if code == last, !runs.isEmpty { runs[runs.count - 1].append(w) } else { runs.append([w]) }
            last = code
        }
        let today = Model.weekdayToday
        return runs.map { r in
            let short = r.count == 1 ? Self.dayLetters[r[0] - 1] : "\(Self.dayLetters[r[0] - 1])–\(Self.dayLetters[r.last! - 1])"
            let spoken = r.count == 1 ? Self.dayNames[r[0] - 1] : String(localized: "\(Self.dayNames[r[0] - 1]) to \(Self.dayNames[r.last! - 1])")
            return (r, r.contains(today) ? today : r[0], short, spoken)
        }
    }

    /// Mon … Sun, short, in the app's language.
    static var dayLetters: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: Names.greek ? "el" : "en")
        let s = cal.shortWeekdaySymbols  // Sunday first
        return Array(s[1...]) + [s[0]]
    }

    /// Monday … Sunday, in full, for VoiceOver.
    static var dayNames: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: Names.greek ? "el" : "en")
        let s = cal.weekdaySymbols
        return Array(s[1...]) + [s[0]]
    }

    /// Which timetable the chosen day uses: "Timetable: Monday to Friday", "…: Friday", …
    private func dayName(_ d: OASAClient.ScheduleDay) -> String {
        let w = d.weekdays.sorted()
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: Names.greek ? "el" : "en")
        let names = cal.weekdaySymbols.map { $0.capitalized }
        func name(_ i: Int) -> String { names[i % 7] }  // 1 Monday … 7 Sunday → weekdaySymbols (Sunday first)
        let text: String
        if w.count == 1 { text = name(w[0]) }
        else if w == Array(w[0]...w[w.count - 1]) { text = String(localized: "\(name(w[0])) to \(name(w.last!))") }
        else { text = w.map(name).joined(separator: ", ") }
        return String(localized: "Timetable: \(text)")
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.scaled(11, .semibold)).foregroundStyle(.subtle).padding(.top, 8)
            .accessibilityLabel(text.replacingOccurrences(of: "·", with: ","))
            .heading()
    }

    @ViewBuilder private func section(_ times: [Date], from place: String, key: String, estimated: Bool = false, columns: Int? = nil) -> some View {
        if !times.isEmpty {
            // another day's timetable: all times plain, no "next"
            let now = today ? Date() : .distantPast
            let missed = estimated ? [] : model.missed(times)
            let next = today ? times.first { $0 >= now && !missed.contains($0) } : nil
            header(String(localized: "From \(Names.place(place, ""))"))
            if !missed.isEmpty {
                Text("Struck out: no bus ran it today (from the live feed).")
                    .font(.scaled(10)).foregroundStyle(.subtle)
            }
            if estimated {
                Text("About: OASA lists only the start's times; these add the usual ride time to here.")
                    .font(.scaled(10)).foregroundStyle(.subtle)
            }
            // fewer per row as text grows (four didn't fit at large sizes: times were clipped)
            let per = columns.map { typeSize >= .xxLarge ? 1 : $0 } ?? (typeSize.isAccessibilitySize ? 2 : typeSize >= .xxLarge ? 3 : 4)
            // today: the departures already gone folded behind one button, so the list starts at the next
            // bus (in the evening it opened on 00:00 and the half-height panel doesn't scroll)
            let gone = today && !showEarlier ? times.filter { $0 < now && !missed.contains($0) }.count : 0
            let foldGone = gone >= per * 2
            let shown = foldGone ? Array(times[gone...]) : times
            if foldGone {
                Button { withAnimation(.snappy) { showEarlier = true } } label: {
                    Label(String(localized: "Earlier today (\(gone))"), systemImage: "chevron.up")
                        .font(.scaled(12, .semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Show \(gone) earlier departures today"))
            }
            let rows = stride(from: 0, to: shown.count, by: per).map { Array(shown[$0..<min($0 + per, shown.count)]) }
            // one identity per row, from what it holds (unique across both sections, and "next" for the
            // scroll to the next bus). It had a position-based one and another from .id(): opening the
            // earlier times (or the next bus moving on) left a stale row on screen, 16:20-17:00 twice and
            // 14:55-15:35 hidden under it
            let ids = rows.map { row in key == "0g" && row.contains { $0 == next } ? "next" : "\(key)-" + row.map { String(Int($0.timeIntervalSince1970)) }.joined(separator: ",") }
            ForEach(Array(zip(ids, rows)), id: \.0) { _, row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { t in
                        let isNext = t == next, didntRun = missed.contains(t)
                        Text(Self.fmt.string(from: t))
                            .font(Style.rounded(15, isNext ? .bold : .regular))
                            .strikethrough(didntRun, color: .red)
                            .foregroundStyle(isNext ? Color.liveText : t < now ? Color.subtle.opacity(0.75) : Color.primary)  // gone, but still readable (0.35 was too faint)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(minHeight: 24).padding(.vertical, 2)
                            .background(isNext ? Color.green.opacity(0.22) : .clear, in: Capsule())
                            .padding(.horizontal, 4)
                            .accessibilityLabel(Speak.time(t))
                            .accessibilityValue(isNext ? String(localized: "next departure") : didntRun ? String(localized: "cancelled, no bus ran it") : t < now ? String(localized: "departed") : "")
                    }
                    ForEach(0..<(per - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                }
                .frame(minHeight: 30)
            }
        }
    }
}

/// A circular line (824-826) on screen: where it starts, where it turns back, and about how long it takes there.
struct LoopInfo {
    let turn: Int, start: String, turnName: String, minutes: Int
}

extension Model {
    var loopInfo: LoopInfo? {
        guard Flags.on(.circularLines) else { return nil }
        // the variant on screen, or (no stop chosen yet, as in the Timetable tab) the line's main one
        guard let d = lineScreen.detail, let vid = variantID ?? d.variants.max(by: { $0.value.stops.count < $1.value.stops.count })?.key,
              let v = d.variants[vid], let t = d.turn(of: v) else { return nil }
        return LoopInfo(turn: t, start: Names.place(d.stops[v.stops[0]]?.name ?? "", ""),
                        turnName: Names.place(d.stops[v.stops[t]]?.name ?? "", ""), minutes: d.minutes(of: v, to: t))
    }
}

private struct RideBus: Identifiable { let id: String }


/// A pill with a menu (the timetable's day, a line's route): the choice in short, the others in the menu.
struct PillMenu: View {
    let title: String
    let options: [(id: String, name: String)]
    let chosen: String?
    let pick: (String) -> Void
    var body: some View {
        Menu {
            ForEach(options, id: \.id) { o in
                Button { pick(o.id) } label: {
                    if o.id == chosen { Label(o.name, systemImage: "checkmark") } else { Text(o.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title).font(.scaled(12, .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.scaled(9, .bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12).frame(minHeight: 30)
            .background(.subtleFill, in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .padding(.vertical, -8)  // the 44 pt target overlaps the gaps above and below, not adds to them
    }
}
