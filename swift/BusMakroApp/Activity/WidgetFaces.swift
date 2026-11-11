import SwiftUI
import WidgetKit

/// The Home Screen widgets' faces, on a clear background (the system's, light or dark).
/// Plain data in, so the app's Debug menu can show them too.
enum WidgetFace {
    static let accent = Color(red: 0.09, green: 0.47, blue: 1.0)
    static let soon = Color.green
    static let soft = Color.secondary
    static let blue = accent

    /// One bus line at a stop: its next arrival, and the one after.
    struct Row: Hashable {
        let line: String
        let destination: String
        let minutes: Int
        let then: Int?
    }

    struct Stop: Hashable {
        let id: String
        let title: String
        let rows: [Row]
    }
}

/// "4" big with "min" small, or "Now"; green when it's close.
struct WidgetMinutes: View {
    let minutes: Int
    var size: CGFloat = 22
    var body: some View {
        Group {
            if minutes == 0 {
                Text("Now").font(.system(size: size * 0.8, weight: .bold, design: .rounded))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(minutes)").font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("min").font(.system(size: max(10, size * 0.45), weight: .semibold, design: .rounded)).opacity(0.75)
                }
            }
        }
        .foregroundStyle(minutes <= 2 ? WidgetFace.soon : Color.primary)
        .lineLimit(1).fixedSize()  // never squeezed by the name beside it
    }
}

/// The line number, white on the app's blue.
struct WidgetLineBadge: View {
    let line: String
    var compact = false
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 5 : 7, style: .continuous)
        let text = Text(line)
            .font(.system(size: compact ? 12 : 14, weight: .heavy, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: compact ? 38 : 46, height: compact ? 20 : 24)
        if mode == .fullColor {
            text.foregroundStyle(.white).background(WidgetFace.blue, in: shape)
        } else {
            // clear and tinted Home Screens paint text and fill one colour: a filled badge reads as a
            // blank box there, so it's an outline with the number inside
            text.foregroundStyle(Color.primary).overlay(shape.strokeBorder(Color.primary, lineWidth: 1.5))
        }
    }
}

/// The stop's name with the app's bus mark, and a "live" dot.
struct WidgetStopHeader: View {
    let title: String
    var lines = 1
    var live = true
    @Environment(\.widgetRenderingMode) private var mode

    @ViewBuilder private var busMark: some View {
        let icon = Image(systemName: "bus.fill").font(.system(size: 11, weight: .bold)).frame(width: 22, height: 22)
        if mode == .fullColor {
            icon.foregroundStyle(.white).background(WidgetFace.blue, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            icon.font(.system(size: 15, weight: .bold)).foregroundStyle(Color.primary)  // no filled square to blank out
        }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            busMark
            Text(title)
                .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.primary)
                .lineLimit(lines).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
            if live {
                Circle().fill(WidgetFace.soon).frame(width: 7, height: 7).padding(.top, 8)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A full row: badge, where it goes (and the next one after), the minutes.
struct WidgetBusRow: View {
    let row: WidgetFace.Row
    var tight = false  // one line (no "then"): many stops in a large widget
    var body: some View {
        HStack(spacing: 9) {
            WidgetLineBadge(line: row.line)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.destination).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.primary).lineLimit(1)
                if let t = row.then, !tight {
                    Text("then \(t) min").font(.system(size: 11, weight: .medium)).foregroundStyle(WidgetFace.soft).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            WidgetMinutes(minutes: row.minutes, size: tight ? 18 : 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenRow(row))
    }
}

/// A short row: badge and minutes only (two stops side by side).
struct WidgetCompactRow: View {
    let row: WidgetFace.Row
    var body: some View {
        HStack(spacing: 6) {
            WidgetLineBadge(line: row.line, compact: true)
            Spacer(minLength: 0)
            WidgetMinutes(minutes: row.minutes, size: 18)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenRow(row))
    }
}

func spokenRow(_ r: WidgetFace.Row) -> Text {
    r.minutes == 0 ? Text("Line \(r.line), now") : r.minutes == 1 ? Text("Line \(r.line), in 1 minute") : Text("Line \(r.line), in \(r.minutes) minutes")
}

/// "Updated 18:42", small, at the foot.
struct WidgetUpdated: View {
    let at: Date
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .bold))
            Text("Updated \(at.formatted(date: .omitted, time: .shortened))")
        }
        .font(.system(size: 10, weight: .semibold)).foregroundStyle(WidgetFace.soft)
    }
}

/// The favourites / one-stop widget, for each Home Screen size.
struct WidgetStopsFace: View {
    let stops: [WidgetFace.Stop]
    let family: WidgetFamily
    let fetched: Date

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: stops.count > 1 ? AnyView(mediumTwo) : AnyView(single(rows: 3))
        default: stops.count > 1 ? AnyView(largeMany) : AnyView(single(rows: 7))
        }
    }

    private func noBuses() -> some View {
        HStack(spacing: 6) {
            Image(systemName: "moon.zzz.fill")
            Text("No live buses")
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(WidgetFace.soft)
    }

    /// The first stop: the soonest bus big, the next two under it.
    private var small: some View {
        let s = stops.first
        return VStack(alignment: .leading, spacing: 0) {
            WidgetStopHeader(title: s?.title ?? "", lines: 2)
            Spacer(minLength: 4)
            if let first = s?.rows.first {
                HStack(spacing: 6) {
                    WidgetLineBadge(line: first.line, compact: true)
                    Text(first.destination).font(.system(size: 11, weight: .semibold)).foregroundStyle(WidgetFace.soft).lineLimit(1)
                }
                WidgetMinutes(minutes: first.minutes, size: 40).padding(.top, 2)
                    .accessibilityLabel(spokenRow(first))
                Spacer(minLength: 4)
                HStack(spacing: 10) {
                    ForEach(Array((s?.rows ?? []).dropFirst().prefix(2)), id: \.self) { r in
                        HStack(spacing: 4) {
                            Text(r.line).font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(Color.primary)
                            Text(r.minutes == 0 ? String(localized: "Now") : "\(r.minutes)'")
                                .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(r.minutes <= 2 ? WidgetFace.soon : WidgetFace.soft)
                        }
                        .lineLimit(1)
                        .accessibilityElement(children: .ignore).accessibilityLabel(spokenRow(r))
                    }
                }
            } else {
                noBuses()
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// One stop: its next buses, a row each.
    private func single(rows n: Int) -> some View {
        let s = stops.first
        return VStack(alignment: .leading, spacing: 0) {
            WidgetStopHeader(title: s?.title ?? "")
                .padding(.bottom, family == .systemLarge ? 14 : 8)
            if let rows = s?.rows, !rows.isEmpty {
                VStack(spacing: family == .systemLarge ? 12 : 7) {
                    ForEach(Array(rows.prefix(n)), id: \.self) { WidgetBusRow(row: $0) }
                }
            } else {
                noBuses()
            }
            Spacer(minLength: 6)
            HStack { Spacer(); WidgetUpdated(at: fetched) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Two stops side by side, three buses each.
    private var mediumTwo: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(stops.prefix(2)), id: \.self) { s in
                Link(destination: URL(string: "busmakro://stop/\(s.id)")!) {
                    VStack(alignment: .leading, spacing: 7) {
                        WidgetStopHeader(title: s.title, lines: 1, live: false)
                        if s.rows.isEmpty { noBuses() }
                        ForEach(Array(s.rows.prefix(3)), id: \.self) { WidgetCompactRow(row: $0) }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .overlay(alignment: .center) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1).padding(.vertical, 4)
        }
    }

    /// Up to four stops, two buses each.
    private var largeMany: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stops.prefix(4).enumerated()), id: \.element) { i, s in
                if i > 0 { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1).padding(.vertical, stops.count > 2 ? 6 : 10) }
                Link(destination: URL(string: "busmakro://stop/\(s.id)")!) {
                    VStack(alignment: .leading, spacing: stops.count > 2 ? 5 : 8) {
                        WidgetStopHeader(title: s.title, live: i == 0)
                        if s.rows.isEmpty { noBuses() }
                        ForEach(Array(s.rows.prefix(stops.count > 2 ? 2 : 3)), id: \.self) { WidgetBusRow(row: $0, tight: stops.count > 2) }
                    }
                }
            }
            Spacer(minLength: 0)
            if stops.count <= 2 { HStack { Spacer(); WidgetUpdated(at: fetched) } }  // no room with more
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// No favourites yet.
struct WidgetEmptyFace: View {
    let family: WidgetFamily
    var body: some View {
        VStack(alignment: family == .systemSmall ? .leading : .center, spacing: 8) {
            Image(systemName: "star.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.yellow)
            Text("Star a stop in BusMakro to see its next buses here.")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.primary)
                .multilineTextAlignment(family == .systemSmall ? .leading : .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
