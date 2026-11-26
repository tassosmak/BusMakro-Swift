import BusMakroKit
import SwiftUI

/// The Watch app's first screen, as on the iPhone: Nearby Stops | Favourites (remembered), each stop a
/// card. Tap one for its buses.
struct WatchRootView: View {
    @Bindable var model: WatchModel
    @AppStorage("tripCompass") private var followCompass = true
    @AppStorage("doubleTapNext") private var doubleTapNext = true
    @AppStorage("trip3D") private var thirdPerson = true

    var body: some View {
        NavigationStack {
            List {
                if model.homeStops.isEmpty {
                    Text(model.problem ?? String(localized: "Star stops in BusMakro on your iPhone and they show here."))
                        .font(.footnote).foregroundStyle(WatchFormat.subtle)
                }
                ForEach(model.homeStops) { s in
                    NavigationLink(value: s) {
                        row(s, favourite: model.favourites.contains { $0.id == s.id }, closest: false)
                    }
                }
                // directions on a followed trip: how the map moves
                // the pinch twice: browse (next stop, next line) or act (open, set the reminder)
                Section {
                    Toggle("Double tap: next", isOn: $doubleTapNext)
                } header: { Text("Double Tap") } footer: {
                    Text(doubleTapNext ? "Pinch twice for the next stop, and the next line at a stop." : "Pinch twice to open a stop, and to set a reminder on a line.")
                }
                Section("Directions") {
                    Toggle("Turn with the compass", isOn: $followCompass)
                    Toggle("3D view behind you", isOn: $thirdPerson)
                }
                #if DEBUG
                // Debug and TestFlight-from-Xcode builds only: the Watch's flags and its link to the iPhone
                NavigationLink { WatchDebugView(model: model) } label: { Label("Debug", systemImage: "ladybug.fill") }
                #endif
            }
            .navigationTitle("Your Stops")
            .navigationDestination(for: Stop.self) { WatchStopView(model: model, stop: $0) }
        }
        .onAppear { model.start() }
    }

    private func row(_ s: Stop, favourite: Bool, closest: Bool) -> StopRow {
        // the bus the map's card shows: your favourite line's when one is coming, else the soonest
        let next = model.ordered((model.linesAt[s.id] ?? []).filter { !$0.arrivalsMinutes.isEmpty }).first
        return StopRow(title: model.title(s), metres: model.distance(to: s), favourite: favourite, closest: closest,
                       next: next, minutes: next?.arrivalsMinutes.first.map { model.minutesNow($0, at: s.id) },
                       saved: model.offline.contains(s.id))
    }
}

/// A stop in the list, as the map's card: the name (★ after it for a favourite) with the distance and
/// walk under it; the bus coming first, its line and minutes (green, orange when saved), on the right.
struct StopRow: View {
    let title: String
    let metres: Double?
    let favourite: Bool
    var closest = false
    /// The line coming first (nil while loading) and its minutes now.
    var next: StopLine? = nil
    var minutes: Int? = nil
    var saved = false

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(title).font(.system(.headline, design: .rounded)).lineLimit(2).minimumScaleFactor(0.8)
                    if favourite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel(Text("Favourite")) }
                }
                if let m = metres {
                    Text(m <= 2500 ? "\(WatchFormat.distance(m)) · ~\(max(1, Int((m / 80).rounded()))) min" : WatchFormat.distance(m))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(WatchFormat.subtle)  // distance isn't a warning: no orange
                }
                if let n = next { LineBadge(line: n.line) }
            }
            .layoutPriority(1)
            Spacer(minLength: 2)
            if let m = minutes {
                Text(WatchFormat.minutes(m))
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .lineLimit(1).fixedSize()
                    .foregroundStyle(saved ? Color.orange : .green)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// A stop's lines, one full page each: turn the Digital Crown to go from line to line. The lines with
/// a bus on the way come first, soonest first; the ones without share the last page.
/// Refreshes every 20 s while it's on screen.
struct WatchStopView: View {
    let model: WatchModel
    let stop: Stop
    @State private var lines: [StopLine]?
    @State private var failed = false
    /// The line on screen (its page), and what double tap does: the next line, or the reminder.
    @State private var page = 0
    @AppStorage("doubleTapNext") private var doubleTapNext = true

    var body: some View {
        Group {
            if let lines {
                let coming = model.ordered(lines.filter { !$0.arrivalsMinutes.isEmpty })  // favourite lines first
                let idle = lines.filter { $0.arrivalsMinutes.isEmpty }
                if lines.isEmpty {
                    Text("No lines stop here.").foregroundStyle(WatchFormat.subtle)
                } else {
                    let pages = coming.count + (idle.isEmpty ? 0 : 1)
                    TabView(selection: $page) {
                        ForEach(Array(coming.enumerated()), id: \.element.id) { i, l in
                            LinePage(line: l, favourite: model.favouriteLines.contains(l.line), minutes: { model.minutesNow($0, at: stop.id) }, saved: model.offline.contains(stop.id),
                                     alertOn: model.hasAlert(l.line, at: stop),
                                     toggleAlert: { Task { await model.toggleAlert(l, at: stop) } },
                                     doubleTapBell: !doubleTapNext)
                            .tag(i)
                        }
                        if !idle.isEmpty { IdlePage(lines: idle).tag(coming.count) }
                    }
                    .tabViewStyle(.verticalPage)
                    // double tap: the next line (round to the first after the last)
                    .overlay {
                        if doubleTapNext && pages > 1 {
                            Button { withAnimation(.snappy(duration: 0.2, extraBounce: 0)) { page = (page + 1) % pages } } label: { Color.clear.frame(width: 1, height: 1) }
                                .buttonStyle(.plain).accessibilityHidden(true)
                                .doubleTapAction()
                        }
                    }
                }
            } else if failed {
                Text("Couldn't reach OASA.").foregroundStyle(WatchFormat.subtle)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(model.title(stop))
        // Handoff: the same stop on the iPhone (its BusMakro icon in the App Switcher)
        .userActivity("com.tassosmak.busmakro.stop") { a in
            a.title = model.title(stop)
            a.userInfo = ["stop": stop.id]
            a.isEligibleForHandoff = true
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { StopInfo(model: model, stop: stop) } label: { Image(systemName: "info") }
                    .accessibilityLabel(Text("Stop details"))
            }
        }
        .onAppear { if lines == nil { lines = model.linesAt[stop.id] } }  // what the list already fetched, at once
        .onChange(of: model.linesAt[stop.id]) { _, l in if let l { withAnimation(.snappy) { lines = l }; failed = false } }
        .task {
            // the stop's arrivals every 15 s, into the model (the map's card shows the same)
            while !Task.isCancelled {
                await model.refresh(stop)
                if model.linesAt[stop.id] == nil { failed = true }
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }
}

/// A stop's details (behind the ⓘ): its street and stop number, which the map's card leaves out.
struct StopInfo: View {
    let model: WatchModel
    let stop: Stop

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.title(stop)).font(.headline)
                let street = WatchNames.place(stop.street, nil)
                if !street.isEmpty {
                    Label(street, systemImage: "signpost.right").font(.footnote)
                }
                Label(String(localized: "Stop \(stop.id)"), systemImage: "number").font(.footnote)
                if let m = model.distance(to: stop) {
                    Label("\(WatchFormat.distance(m)) · ~\(max(1, Int((m / 80).rounded()))) min", systemImage: "figure.walk")
                        .font(.footnote)
                }
                // favourites, here and on the iPhone
                Button { model.toggleFavourite(stop) } label: {
                    Label(model.isFavourite(stop) ? "Favourite" : "Add to Favourites",
                          systemImage: model.isFavourite(stop) ? "star.fill" : "star")
                        .foregroundStyle(model.isFavourite(stop) ? Color.yellow : .primary)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                }
                .padding(.top, 4)
                let lines = model.linesAt[stop.id] ?? []
                if !lines.isEmpty {
                    Text("Favourite lines").font(.footnote).foregroundStyle(WatchFormat.subtle).padding(.top, 4)
                    ForEach(lines) { l in
                        Button { model.toggleFavouriteLine(l.line) } label: {
                            HStack {
                                LineBadge(line: l.line)
                                Spacer()
                                Image(systemName: model.favouriteLines.contains(l.line) ? "star.fill" : "star")
                                    .foregroundStyle(model.favouriteLines.contains(l.line) ? Color.yellow : WatchFormat.subtle)
                            }
                            .frame(minHeight: 36)
                        }
                        .accessibilityLabel(Text("Line \(l.line)"))
                        .accessibilityValue(model.favouriteLines.contains(l.line) ? Text("Favourite") : Text(""))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One line's page: the badge and where it goes, a huge countdown, and the buses after it. The page's
/// background is tinted green, orange when the bus is about to come.
struct LinePage: View {
    let line: StopLine
    /// One of your favourite lines: a ★ by its badge.
    var favourite = false
    /// Minutes left now (counted down from the last fetch).
    var minutes: (Int) -> Int = { $0 }
    /// No connection: the last times seen, counted down (orange, as the iPhone's not-live times).
    var saved = false
    /// The bell: a tap on your wrist 2 minutes before this bus.
    var alertOn = false
    var toggleAlert: (() -> Void)? = nil
    /// Double tap sets the reminder (when it isn't set to go to the next line).
    var doubleTapBell = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in page }
    }

    private var page: some View {
        let m = minutes(line.arrivalsMinutes.first ?? 0)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                LineBadge(line: line.line, large: true)
                if favourite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow).accessibilityHidden(true) }
                Text(WatchNames.place(line.name, line.nameEnglish))
                    .font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(2)
                Spacer(minLength: 0)
                if let toggleAlert {
                    Button(action: toggleAlert) {
                        Image(systemName: alertOn ? "bell.fill" : "bell")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(alertOn ? Color.yellow : .white)  // yellow: a bus you're following
                            .frame(width: 32, height: 32)
                            .glass(in: Circle())
                            .padding(6).contentShape(Rectangle())  // 44 pt to hit
                    }
                    .buttonStyle(.plain)
                    .modifier(DoubleTapIf(on: doubleTapBell))  // double tap sets the alert
                    .accessibilityLabel(alertOn ? Text("Cancel the alert") : Text("Tap me 2 minutes before this bus"))
                }
            }
            Spacer(minLength: 0)
            Text(WatchFormat.minutes(m))
                .font(.system(size: 76, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5).lineLimit(1)
                .foregroundStyle(saved ? Color.orange : WatchFormat.tint(m))
                .contentTransition(.numericText(countsDown: true))
            Spacer(minLength: 0)
            if saved {
                Label("No connection", systemImage: "wifi.slash")
                    .font(.system(.footnote, design: .rounded)).foregroundStyle(WatchFormat.subtle)
            } else if line.arrivalsMinutes.count > 1 {
                Text(String(localized: "then \(line.arrivalsMinutes.dropFirst().prefix(2).map { "\(minutes($0))′" }.joined(separator: " · "))"))
                    .font(.system(.footnote, design: .rounded)).foregroundStyle(WatchFormat.subtle)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground((m <= 1 ? Color.green.opacity(0.35) : Color.white.opacity(0.10)).gradient, for: .tabView)  // neutral like the iPhone's cards; green when due, its due highlight
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Line \(line.line), \(WatchNames.place(line.name, line.nameEnglish))"))
        .accessibilityValue(saved ? Text(WatchFormat.spoken(line)) + Text(", ") + Text("No connection") : Text(WatchFormat.spoken(line)))
        .accessibilityAction(named: alertOn ? Text("Cancel the alert") : Text("Tap me 2 minutes before")) { toggleAlert?() }
    }
}

/// The last page: the lines that stop here with no bus on its way now.
struct IdlePage: View {
    let lines: [StopLine]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("No bus on its way").font(.system(.footnote, design: .rounded).weight(.semibold)).foregroundStyle(WatchFormat.subtle)
                ForEach(lines) { l in
                    HStack(spacing: 6) {
                        LineBadge(line: l.line)
                        Text(WatchNames.place(l.name, l.nameEnglish)).font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerBackground(Color.gray.gradient.opacity(0.25), for: .tabView)
    }
}

/// A line number on the app's blue badge (white on blue at 5.3:1).
struct LineBadge: View {
    let line: String
    var large = false

    var body: some View {
        Text(line)
            .font(.system(large ? .body : .footnote, design: .rounded).weight(.semibold))
            .lineLimit(1).fixedSize()  // never broken over two lines ("X9 / 5")
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 8 : 6).padding(.vertical, 2)
            .background(Color(red: 0.0, green: 0.36, blue: 0.85), in: RoundedRectangle(cornerRadius: large ? 8 : 6))
    }
}

enum WatchFormat {
    /// "7′", or "Due" at a minute or less.
    static func minutes(_ m: Int) -> String { m <= 1 ? String(localized: "Due") : "\(m)′" }

    /// Live times are green, as on the iPhone (orange there means a timetable time; the Watch shows only live ones).
    static func tint(_ m: Int) -> Color { .green }

    /// Second lines, as the iPhone's Color.subtle: the primary colour at 78 %.
    static let subtle = Color.primary.opacity(0.78)

    static func spoken(_ line: StopLine) -> String {
        guard let m = line.arrivalsMinutes.first else { return String(localized: "No bus on its way") }
        return m <= 1 ? String(localized: "arriving now") : String(localized: "in \(m) minutes")
    }

    static func distance(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded()) * 10) m" : String(format: "%.1f km", m / 1000)
    }
}
