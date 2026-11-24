import BusMakroKit
import SwiftUI
import WidgetKit

// The complications' data and faces, shared by the widget extension and (for a Debug preview) the app.

struct NextBusEntry: TimelineEntry {
    let date: Date
    /// The stop's name or nickname; nil when the app hasn't chosen one yet (open it once).
    var stop: String?
    /// The line coming soonest, with when its next buses arrive.
    var line: String?
    var arrivals: [Date] = []
    /// How much the Smart Stack should want it now: a bus soon at a stop you're at, most.
    var relevance: TimelineEntryRelevance? = nil

    /// Whole minutes to the next bus at this entry's time (0 = now), or nil with no bus on its way.
    var minutes: Int? { arrivals.first.map { max(0, Int(($0.timeIntervalSince(date) / 60).rounded(.down))) } }
    /// The bus after it, in minutes.
    var then: Int? { arrivals.dropFirst().first.map { max(0, Int(($0.timeIntervalSince(date) / 60).rounded(.down))) } }

    static let sample = NextBusEntry(date: .now, stop: "Syntagma", line: "040",
                                     arrivals: [.now.addingTimeInterval(7.0 * 60), .now.addingTimeInterval(19.0 * 60)])
}

struct NextBusProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextBusEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (NextBusEntry) -> Void) {
        if context.isPreview { completion(.sample); return }
        Task { completion(await Self.load().first ?? .sample) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextBusEntry>) -> Void) {
        Task {
            let entries = await Self.load()
            // asked again in 15 minutes (about what watchOS allows); sooner when the bus will have come
            let soon = entries.first?.arrivals.first.map { $0.addingTimeInterval(60) } ?? .distantFuture
            completion(Timeline(entries: entries, policy: .after(min(soon, .now.addingTimeInterval(15 * 60)))))
        }
    }

    /// One answer from OASA, as a countdown: an entry each minute for the next 15.
    static func load() async -> [NextBusEntry] {
        let now = Date()
        // the bus you're tracking on the iPhone first: its countdown, as on the Watch's home
        if let t = TrackedBus.current, let a = t.arrive {
            return (0..<15).map { i in
                NextBusEntry(date: now.addingTimeInterval(Double(i) * 60), stop: t.stop, line: t.line, arrivals: [a],
                             // the Smart Stack puts it on top until the bus has come
                             relevance: TimelineEntryRelevance(score: 100, duration: max(60, a.timeIntervalSinceNow + 120)))
            }
        }
        guard let stop = ComplicationStop.current else { return [NextBusEntry(date: now)] }
        let city = stop.city.flatMap(City.init(rawValue:)) ?? .athens
        guard let lines = try? await city.stopLines(stop.id),
              let next = lines.filter({ !$0.arrivalsMinutes.isEmpty }).min(by: { $0.arrivalsMinutes[0] < $1.arrivalsMinutes[0] })
        else { return [NextBusEntry(date: now, stop: stop.title)] }
        let arrivals = next.arrivalsMinutes.map { now.addingTimeInterval(Double($0) * 60) }
        return (0..<15).map { i in
            let t = now.addingTimeInterval(Double(i) * 60)
            let left = arrivals.filter { $0 > t.addingTimeInterval(-30) }
            let m = left.first.map { $0.timeIntervalSince(t) / 60 } ?? 99
            // a bus within 20 minutes counts; much more at a stop you're standing near
            let score: Float = m > 20 ? 0 : Float(20 - m) / 20 * ((stop.near ?? false) ? 100 : 30)
            return NextBusEntry(date: t, stop: stop.title, line: next.line, arrivals: left,
                                relevance: TimelineEntryRelevance(score: score, duration: 60))
        }
    }
}

struct NextBusView: View {
    let entry: NextBusEntry
    /// Set only by the app's Debug preview; on a watch face the system's family is used.
    var forced: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var systemFamily

    var body: some View {
        switch forced ?? systemFamily {
        case .accessoryCircular: circular
        case .accessoryCorner: corner
        case .accessoryRectangular: rectangular
        default: inline
        }
    }

    private var minutesText: String {
        guard let m = entry.minutes else { return "—" }
        return m <= 1 ? String(localized: "Now") : "\(m)′"
    }

    /// The line on top, the minutes big.
    private var circular: some View {
        VStack(spacing: -2) {
            Text(entry.line ?? "")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .widgetAccentable()
            Text(minutesText)
                .font(.system(size: 22, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var corner: some View {
        Text(minutesText)
            .font(.system(size: 20, weight: .heavy, design: .rounded).monospacedDigit())
            .widgetLabel { Text([entry.line, entry.stop].compactMap { $0 }.joined(separator: " · ")) }
            .accessibilityLabel(spoken)
    }

    /// The stop, then the line's badge, the minutes big, and the bus after it.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.stop ?? String(localized: "Open BusMakro once"))
                .font(.system(.headline, design: .rounded)).lineLimit(1)
                .widgetAccentable()
            if let line = entry.line {
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    Text(line)
                        .font(.system(.footnote, design: .rounded).bold())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                    Text(minutesText).font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                    if let t = entry.then { Text("then \(t)′").font(.caption2).foregroundStyle(.secondary) }
                }
            } else if entry.stop != nil {
                Text("No bus on its way").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var inline: some View {
        if let line = entry.line { Text("\(line) in \(minutesText) · \(entry.stop ?? "")") }
        else { Text(entry.stop ?? "BusMakro") }
    }

    private var spoken: Text {
        guard let line = entry.line, let m = entry.minutes else { return Text(entry.stop ?? "BusMakro") }
        return Text("Line \(line), \(m <= 1 ? String(localized: "arriving now") : String(localized: "in \(m) minutes")), \(entry.stop ?? "")")
    }
}
