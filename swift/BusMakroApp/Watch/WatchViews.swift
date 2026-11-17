import BusMakroKit
import SwiftUI

/// The Watch app's first screen: Favourites or Nearby (a switch at the top, remembered), each stop a card
/// with its next bus. Tap one for its buses.
struct WatchRootView: View {
    @Bindable var model: WatchModel
    /// "favourites" or "nearby"; empty until chosen (favourites first when there are any).
    @AppStorage("watchTab") private var tab = ""

    private var showFavourites: Bool { tab.isEmpty ? !model.favourites.isEmpty : tab == "favourites" }

    var body: some View {
        NavigationStack {
            List {
                TabSwitch(favourites: Binding(get: { showFavourites }, set: { tab = $0 ? "favourites" : "nearby" }))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                if showFavourites {
                    if model.favourites.isEmpty {
                        Text("Star stops in BusMakro on your iPhone and they show here.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(model.favourites) { s in
                        NavigationLink(value: s) { row(s, favourite: true) }
                    }
                } else {
                    if let p = model.problem, model.nearby.isEmpty {
                        Text(p).font(.footnote).foregroundStyle(.secondary)
                    } else if model.nearby.isEmpty {
                        HStack { ProgressView().frame(width: 20); Text("Finding stops…").foregroundStyle(.secondary) }
                    }
                    ForEach(model.nearby) { s in
                        NavigationLink(value: s) { row(s, favourite: model.favourites.contains { $0.id == s.id }) }
                    }
                }
            }
            .navigationTitle("BusMakro")
            .navigationDestination(for: Stop.self) { WatchStopView(model: model, stop: $0) }
            .refreshable { model.refreshNearby() }
        }
        .onAppear { model.start() }
    }

    private func row(_ s: Stop, favourite: Bool) -> StopRow {
        StopRow(title: model.title(s), metres: model.distance(to: s), favourite: favourite,
                street: WatchNames.place(s.street, nil), next: model.linesAt[s.id]?.first)
    }
}

/// Favourites | Nearby, two capsules side by side (watchOS has no segmented control).
struct TabSwitch: View {
    @Binding var favourites: Bool

    var body: some View {
        HStack(spacing: 6) {
            option("Favourites", "star.fill", on: favourites) { favourites = true }
            option("Nearby", "location.fill", on: !favourites) { favourites = false }
        }
    }

    private func option(_ title: LocalizedStringKey, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(.system(.caption, design: .rounded).bold())
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 36)
                .foregroundStyle(on ? Color.black : Color.primary)
                .background(on ? Color.white : Color.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A stop on the first screen, as a card: name (or nickname), distance and street, then its next bus
/// big: the line's badge and the minutes, with the bus after it in small print.
struct StopRow: View {
    let title: String
    let metres: Double?
    let favourite: Bool
    /// The street, which tells apart stops with the same name (five "SYNTAGMA"s round the square).
    var street = ""
    /// The line coming soonest (nil while loading).
    var next: StopLine? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if favourite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow).accessibilityHidden(true) }
                Text(title).font(.system(.headline, design: .rounded)).lineLimit(2)
                Spacer(minLength: 2)
                if let m = metres { Text(WatchFormat.distance(m)).font(.caption2).foregroundStyle(.secondary) }
            }
            if !street.isEmpty { Text(street).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            if let n = next, let m = n.arrivalsMinutes.first {
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    LineBadge(line: n.line)
                    Text(WatchFormat.minutes(m))
                        .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(WatchFormat.tint(m))
                        .contentTransition(.numericText(countsDown: true))
                    if n.arrivalsMinutes.count > 1 {
                        Text("then \(n.arrivalsMinutes[1])′").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            } else if next != nil {
                Text("No bus on its way").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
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

    var body: some View {
        Group {
            if let lines {
                let coming = lines.filter { !$0.arrivalsMinutes.isEmpty }
                let idle = lines.filter { $0.arrivalsMinutes.isEmpty }
                if lines.isEmpty {
                    Text("No lines stop here.").foregroundStyle(.secondary)
                } else {
                    TabView {
                        ForEach(coming) { LinePage(line: $0) }
                        if !idle.isEmpty { IdlePage(lines: idle) }
                    }
                    .tabViewStyle(.verticalPage)
                }
            } else if failed {
                Text("Couldn't reach OASA.").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(model.title(stop))
        .onAppear { if lines == nil { lines = model.linesAt[stop.id] } }  // what the list already fetched, at once
        .task {
            while !Task.isCancelled {
                do {
                    let fresh = try await model.lines(at: stop)
                    withAnimation(.snappy) { lines = fresh }
                    failed = false
                } catch { failed = lines == nil }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }
}

/// One line's page: the badge and where it goes, a huge countdown, and the buses after it. The page's
/// background is tinted green, orange when the bus is about to come.
struct LinePage: View {
    let line: StopLine

    var body: some View {
        let m = line.arrivalsMinutes.first ?? 0
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                LineBadge(line: line.line, large: true)
                Text(WatchNames.place(line.name, line.nameEnglish))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text(WatchFormat.minutes(m))
                .font(.system(size: 76, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5).lineLimit(1)
                .foregroundStyle(WatchFormat.tint(m))
                .contentTransition(.numericText(countsDown: true))
            Spacer(minLength: 0)
            if line.arrivalsMinutes.count > 1 {
                Text(String(localized: "then \(line.arrivalsMinutes.dropFirst().prefix(2).map { "\($0)′" }.joined(separator: " · "))"))
                    .font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(WatchFormat.tint(m).gradient.opacity(0.35), for: .tabView)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Line \(line.line), \(WatchNames.place(line.name, line.nameEnglish))"))
        .accessibilityValue(WatchFormat.spoken(line))
    }
}

/// The last page: the lines that stop here with no bus on its way now.
struct IdlePage: View {
    let lines: [StopLine]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("No bus on its way").font(.system(.footnote, design: .rounded).bold()).foregroundStyle(.secondary)
                ForEach(lines) { l in
                    HStack(spacing: 6) {
                        LineBadge(line: l.line)
                        Text(WatchNames.place(l.name, l.nameEnglish)).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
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
            .font(.system(large ? .body : .footnote, design: .rounded).bold())
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 8 : 6).padding(.vertical, 2)
            .background(Color(red: 0.0, green: 0.36, blue: 0.85), in: RoundedRectangle(cornerRadius: large ? 8 : 6))
    }
}

enum WatchFormat {
    /// "7′", or "Now" at a minute or less.
    static func minutes(_ m: Int) -> String { m <= 1 ? String(localized: "Now") : "\(m)′" }

    /// Green for a bus on its way, orange when it's about to come (go now).
    static func tint(_ m: Int) -> Color { m <= 2 ? .orange : .green }

    static func spoken(_ line: StopLine) -> String {
        guard let m = line.arrivalsMinutes.first else { return String(localized: "No bus on its way") }
        return m <= 1 ? String(localized: "arriving now") : String(localized: "in \(m) minutes")
    }

    static func distance(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded()) * 10) m" : String(format: "%.1f km", m / 1000)
    }
}
