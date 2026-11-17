import BusMakroKit
import SwiftUI

/// The Watch app's first screen: your favourite stops, then the stops near you. Tap one for its buses.
struct WatchRootView: View {
    @Bindable var model: WatchModel

    var body: some View {
        NavigationStack {
            List {
                if !model.favourites.isEmpty {
                    Section("Favourites") {
                        ForEach(model.favourites) { s in
                            NavigationLink(value: s) { StopRow(title: model.title(s), metres: model.distance(to: s), favourite: true, street: WatchNames.place(s.street, nil), next: model.linesAt[s.id]?.first) }
                        }
                    }
                }
                Section("Nearby") {
                    if let p = model.problem, model.nearby.isEmpty {
                        Text(p).font(.footnote).foregroundStyle(.secondary)
                    } else if model.nearby.isEmpty {
                        HStack { ProgressView().frame(width: 20); Text("Finding stops…").foregroundStyle(.secondary) }
                    }
                    ForEach(model.nearby) { s in
                        NavigationLink(value: s) { StopRow(title: model.title(s), metres: model.distance(to: s), favourite: false, street: WatchNames.place(s.street, nil), next: model.linesAt[s.id]?.first) }
                    }
                }
            }
            .navigationTitle("BusMakro")
            .navigationDestination(for: Stop.self) { WatchStopView(model: model, stop: $0) }
            .refreshable { model.refreshNearby() }
        }
        .onAppear { model.start() }
    }
}

/// A stop in the list: its name (or your nickname), how far it is, and its next bus.
struct StopRow: View {
    let title: String
    let metres: Double?
    let favourite: Bool
    /// The street, which tells apart stops with the same name (five "SYNTAGMA"s round the square).
    var street = ""
    /// The line coming soonest (nil while loading).
    var next: StopLine? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if favourite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow).accessibilityHidden(true) }
                Text(title).font(.headline).lineLimit(2)
            }
            if !street.isEmpty { Text(street).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            HStack(spacing: 6) {
                if let m = metres { Text(WatchFormat.distance(m)).foregroundStyle(.secondary) }
                if let n = next, let m = n.arrivalsMinutes.first {
                    Text("\(n.line) · \(m <= 0 ? String(localized: "Now") : "\(m)′")").foregroundStyle(.green)
                }
            }
            .font(.caption2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A stop's lines with the minutes to the next bus, big and green when it's OASA's live prediction.
/// Refreshes every 20 s while it's on screen.
struct WatchStopView: View {
    let model: WatchModel
    let stop: Stop
    @State private var lines: [StopLine]?
    @State private var failed = false

    var body: some View {
        List {
            if let lines {
                if lines.isEmpty { Text("No lines stop here.").foregroundStyle(.secondary) }
                ForEach(lines) { LineRow(line: $0) }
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
                do { lines = try await model.lines(at: stop); failed = false } catch { failed = lines == nil }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }
}

/// One line at a stop: its number on a blue badge, where it goes, and the next minutes.
struct LineRow: View {
    let line: StopLine

    var body: some View {
        HStack(spacing: 8) {
            Text(line.line)
                .font(.system(.footnote, design: .rounded).bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(red: 0.0, green: 0.36, blue: 0.85), in: RoundedRectangle(cornerRadius: 6))
            Text(WatchNames.place(line.name, line.nameEnglish))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            Spacer(minLength: 4)
            Text(minutes)
                .font(.system(.title3, design: .rounded).bold().monospacedDigit())
                .foregroundStyle(line.arrivalsMinutes.isEmpty ? Color.secondary : Color.green)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Line \(line.line), \(WatchNames.place(line.name, line.nameEnglish))"))
        .accessibilityValue(spoken)
    }

    private var minutes: String {
        guard let m = line.arrivalsMinutes.first else { return "—" }
        return m <= 0 ? String(localized: "Now") : "\(m)′"
    }

    private var spoken: String {
        guard let m = line.arrivalsMinutes.first else { return String(localized: "No bus on its way") }
        return m <= 1 ? String(localized: "arriving now") : String(localized: "in \(m) minutes")
    }
}

enum WatchFormat {
    static func distance(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded()) * 10) m" : String(format: "%.1f km", m / 1000)
    }
}
