import BusMakroKit
import SwiftUI

/// A stop: name and street on the left, distance and walk on the right.
struct StopCard: View {
    let stop: Stop
    let metres: Double?
    var closest = false
    var subtitle: String? = nil
    var favourite = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // at the Accessibility text sizes the distance goes under the name (side by side, both were cut off)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if favourite {
                        Image(systemName: "star.fill").font(.scaled(11)).foregroundStyle(.yellow)
                            .accessibilityLabel("Favourite")
                    }
                    Text(stop.title).font(.scaled(13, .semibold)).lineLimit(3)
                }
                Text(subtitle ?? ((stop.street.isEmpty ? "" : Names.place(stop.street, nil) + " · ") + String(localized: "Stop \(stop.id)")))  // the street in the app's language, like the name
                    .font(.scaled(12)).foregroundStyle(.subtle).lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if let m = metres {
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                    Text(Geo.format(metres: m)).font(Style.rounded(20))
                        .foregroundStyle(.primary)  // orange is for "scheduled, not live", not for distance
                    if m <= 2500 {  // "~192 min walk" helped no one: farther stops show just the distance
                        Text("~\(max(1, Int((m * 1.3 / TripPlanner.walkPerMinute).rounded()))) min walk")  // the planner's pace and street factor
                            .font(.scaled(11)).foregroundStyle(.subtle)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .card()
        // one sentence: "Syntagma, Stop 10361, 70 metres, about 1 minute's walk, favourite"
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Speak.join([stop.title,
                                        subtitle ?? Speak.join([stop.street, String(localized: "Stop \(stop.id)")]),
                                        metres.map { Speak.distance($0) },
                                        metres.flatMap { $0 <= 2500 ? String(localized: "about \(Speak.minutes(max(1, Int(($0 / 80).rounded())))) walk") : nil },
                                        favourite ? String(localized: "Favourite") : nil]))
    }
}

/// A line at a stop: badge, name, and the next official arrival in green.
struct LineCard: View {
    let line: StopLine
    /// OASA has a notice about this line (a detour, closed stops): a ⚠︎ by its name.
    var alerted = false
    /// One of your favourite lines (listed first at the stop): a star by its name.
    var favourite = false
    /// Its next bus isn't on the live map: it may not come.
    var unseen = false
    /// The times are saved ones (no signal): when they were seen, shown on the card itself.
    var seenAt: Date? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    private var parts: (main: String, note: String?) { Names.routeParts(Names.place(line.name, line.nameEnglish)) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            LineBadge(line: line.line)
                .overlay(alignment: .topTrailing) {
                    if !line.arrivalsMinutes.isEmpty { PulseDot(fast: due).offset(x: 4, y: -4).accessibilityHidden(true) }  // official live time (said in the label; the dot is decoration)
                }
            VStack(alignment: .leading, spacing: 3) {
                // ★ and ⚠︎ beside the name, not inside its text (a symbol in the text confused the audit's
                // clipping check); ⚠︎ in the darker badge orange, readable on the white card
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if favourite { Image(systemName: "star.fill").foregroundStyle(.yellow).accessibilityHidden(true) }
                    if alerted { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.badgeOrange).accessibilityHidden(true) }
                    Text(parts.main)
                        .fixedSize(horizontal: false, vertical: true)  // long route names wrap, never cut off
                }
                .font(.scaled(13, .semibold))
                // OASA's note ("Express", "Temporary detour due to roadworks") quieter, under the name
                if let note = parts.note {
                    Text(note).font(.scaled(11, .medium)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text(next).font(.scaled(11)).foregroundStyle(.subtle)  // never cut off: "Scheduled · leaves the terminus 05:00 · in about 254 min" was cut
                    .fixedSize(horizontal: false, vertical: true)
                if unseen && !line.arrivalsMinutes.isEmpty {
                    Label("Not on the live map: may not come", systemImage: "eye.slash")
                        .font(.scaled(11, .semibold)).foregroundStyle(Color.laterText)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Text(eta)
                .font(Style.minutes(18, .bold))
                .foregroundStyle(!line.arrivalsMinutes.isEmpty ? Color.liveText : line.scheduled != nil ? Color.laterText : Color.quietText)
                .contentTransition(.numericText(countsDown: true))  // rolls to the new value, like the Mac app
                .animation(.snappy, value: eta)  // (the transition needs an animation: updates came without one, so it jumped)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .card()
        .background(due ? Color.green.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: Style.cardRadius))
        // "Line 040, Peiraias - Syntagma, in 3 minutes, live, then 9 minutes, 22 minutes"
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Speak.join([String(localized: "Line \(line.line)"), favourite ? String(localized: "Favourite") : nil,
                                        Names.place(line.name, line.nameEnglish), alerted ? String(localized: "service notice") : nil]))
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        if let m = line.arrivalsMinutes.first {
            let shown = History.shared.learnedMinutes(line: line.line, minutes: m) ?? m
            let rest = line.arrivalsMinutes.dropFirst().prefix(2).map { Speak.minutes($0) }
            var parts = [m <= 1 ? String(localized: "arriving now") : String(localized: "in \(Speak.minutes(shown))"), String(localized: "live")]
            if !rest.isEmpty { parts.append(String(localized: "then \(rest.joined(separator: ", "))")) }
            if line.lastToday && Flags.on(.lastBus) { parts.append(String(localized: "Last bus today")) }
            if let g = History.shared.ghostRate(line: line.line), g >= 0.25 { parts.append(String(localized: "\(Int(g * 100))% of buses don't arrive")) }
            if unseen { parts.append(String(localized: "Not on the live map: may not come")) }
            return Speak.join(parts)
        }
        if let s = line.scheduled {
            let said = String(localized: "scheduled, arrives at \(Speak.time(s.arrive)), leaves the terminus at \(Speak.time(s.depart))")
            return s.last && Flags.on(.lastBus) ? Speak.join([said, String(localized: "Last bus today")]) : said
        }
        return line.timetableUnknown ? Self.unknownBus : Self.noBus
    }

    /// No bus on its way and no timetable time: in Athens and Thessaloniki the timetable is checked, so
    /// none left today; citybus.gr cities only know the live buses, so just "none on its way".
    private static var noBus: String {
        City.current.isCityBus ? String(localized: "No bus on its way now") : String(localized: "No more buses today")
    }

    /// No bus on the road and the timetable couldn't be read (no signal): don't say there are none.
    private static var unknownBus: String { String(localized: "No bus on the road · timetable unavailable offline") }

    /// Arriving now: the card glows green and its dot pulses faster.
    private var due: Bool { (line.arrivalsMinutes.first ?? 99) <= 1 }

    private static let clock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = OASAClient.athens; return f
    }()

    /// Live minutes, or (no bus on the road yet) the clock time the timetable says it gets here.
    private var eta: String {
        if let m = line.arrivalsMinutes.first {
            let shown = History.shared.learnedMinutes(line: line.line, minutes: m) ?? m
            return shown <= 0 ? String(localized: "Now") : String(localized: "\(shown) min")
        }
        if let s = line.scheduled { return Self.clock.string(from: s.arrive) }
        return "—"
    }

    private var next: String {
        if line.arrivalsMinutes.isEmpty, let s = line.scheduled {
            let mins = max(0, Int(s.arrive.timeIntervalSinceNow / 60))
            let text = String(localized: "Scheduled · leaves the terminus \(Self.clock.string(from: s.depart)) · in about \(mins) min")
            return s.last && Flags.on(.lastBus) ? String(localized: "Last bus today") + " · " + text : text
        }
        if line.arrivalsMinutes.isEmpty { return line.timetableUnknown ? Self.unknownBus : Self.noBus }
        let rest = line.arrivalsMinutes.dropFirst().prefix(2).map { String(localized: "\($0) min") }
        // the next times first: the hints after them got cut off (and the ghost emoji drew as "?")
        var hints: [String] = [line.lastToday && Flags.on(.lastBus) ? String(localized: "Last bus today")
                               : rest.isEmpty ? (seenAt == nil ? String(localized: "Live") : "") : String(localized: "then \(rest.joined(separator: ", "))")].filter { !$0.isEmpty }  // saved times aren't "Live"
        if let m = line.arrivalsMinutes.first, History.shared.learnedMinutes(line: line.line, minutes: m) != nil {
            hints.append(String(localized: "learned · OASA says \(m) min"))
        }
        if let seenAt { hints.insert(String(localized: "seen \(max(1, Int(Date().timeIntervalSince(seenAt) / 60))) min ago"), at: 0) }
        if let b = History.bunching(line.arrivalsMinutes) { hints.append(b) }
        if let g = History.shared.ghostRate(line: line.line), g >= 0.25 {
            hints.append(String(localized: "\(Int(g * 100))% of buses don't arrive"))
        }
        return hints.joined(separator: " · ")
    }
}

/// A line in search results: badge and name.
struct LineRow: View {
    let line: LineSummary
    /// Your nickname for the line, shown over its route name.
    var nickname: String? = nil
    var alerted = false
    var body: some View {
        HStack(spacing: 12) {
            LineBadge(line: line.id)
                .overlay(alignment: .topTrailing) {
                    if alerted {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.orange)
                            .background(Circle().fill(.background).padding(-2)).offset(x: 5, y: -5)
                            .accessibilityLabel("Service notice")
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                if let nickname {
                    Text(nickname).font(.scaled(15, .semibold)).lineLimit(1)
                    Text(line.shown).font(.scaled(11)).foregroundStyle(.subtle).lineLimit(1)
                } else {
                    Text(line.shown).font(.scaled(13, .semibold)).lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .card()
    }
}

/// An OASA notice: orange ⚠︎ card (red ⛔︎ for strikes); tapping opens it on oasa.gr.
struct AlertCard: View {
    let alert: ServiceAlert
    /// Set: the card can be swiped (or long-pressed) away.
    var onHide: ((ServiceAlert) -> Void)? = nil
    /// Set: the lines it names are buttons that open that line in the app.
    var onLine: ((String) -> Void)? = nil
    @Environment(\.openURL) private var openURL
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM"; return f }()

    var body: some View {
        if let onHide {
            SwipeToHide(onTap: open, onHide: { withAnimation { onHide(alert) } }) { face }
                .clipShape(RoundedRectangle(cornerRadius: Style.cardRadius))
                .contextMenu {
                    if let onLine {
                        ForEach(alert.lines.sorted().prefix(6), id: \.self) { l in
                            Button { onLine(l) } label: { Label(String(localized: "Open Line \(l)"), systemImage: "bus") }
                        }
                    }
                    Button(role: .destructive) { onHide(alert) } label: { Label("Hide This Notice", systemImage: "eye.slash") }
                }
                .accessibilityAction(named: Text("Hide this notice")) { onHide(alert) }
        } else {
            card
        }
    }

    private func open() { if let u = URL(string: alert.link), u.scheme == "https" { openURL(u) } }

    /// The card itself: icon, title, date.
    private var face: some View {
        let tint: Color = alert.strike ? .red : .orange
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: alert.strike ? "xmark.octagon.fill" : alert.source == "stasy" ? "tram.fill.tunnel" : "exclamationmark.triangle.fill")
                .font(.scaled(18)).foregroundStyle(tint).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(alert.title).font(.scaled(12, .semibold)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)  // the whole title (two lines cut OASA's long ones)
                Text(meta).font(.scaled(11)).foregroundStyle(.subtle)
                if let onLine, !alert.lines.isEmpty {
                    // the lines it's about: one tap opens the line in the app
                    HStack(spacing: 6) {
                        ForEach(alert.lines.sorted().prefix(6), id: \.self) { l in
                            Button { onLine(l) } label: {
                                Text(l).font(.scaled(11, .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color(red: 0.09, green: 0.47, blue: 1.0), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Open Line \(l)"))
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(alert.strike ? 0.16 : 0.14), in: RoundedRectangle(cornerRadius: Style.cardRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Speak.join([alert.strike ? String(localized: "Strike") : String(localized: "Service notice"), alert.title,
                                        alert.lines.isEmpty ? String(localized: "whole network") : String(localized: "lines \(alert.lines.sorted().prefix(6).joined(separator: ", "))")]))
        .accessibilityHint(Text(City.current.isAthens ? "Opens the notice on oasa.gr" : "Opens the notice on oseth.com.gr"))
        .accessibilityAddTraits(.isLink)
    }

    private var card: some View {
        Button(action: open) { face }.buttonStyle(.plain)
    }

    private var meta: String {
        let date = Self.day.string(from: alert.date)
        if alert.source == "stasy" {  // the metro and tram's: dated the day it's about
            return alert.strike ? String(localized: "STRIKE · Metro · Tram · \(date) · tap to read") : String(localized: "Metro · Tram · \(date) · tap to read")
        }
        if alert.strike { return String(localized: "STRIKE · posted \(date) · tap to read") }
        if alert.lines.isEmpty { return String(localized: "\(date) · whole network · tap to read") }
        let ls = alert.lines.sorted()
        let list = ls.prefix(6).joined(separator: ", ")
        return ls.count == 1 ? String(localized: "\(date) · Line \(list) · tap to read") : String(localized: "\(date) · Lines \(list) · tap to read")
    }
}

/// A small green dot with a ring breathing out of it: "this is live" (the Mac app's pulse_dot).
/// Live: a few breaths then still; due now: keeps going, faster.
struct PulseDot: View {
    var fast = false
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(Style.board ? Color.boardAmber : .green).frame(width: 8, height: 8)
                .scaleEffect(on ? 2.6 : 1).opacity(on ? 0 : 0.55)
            Circle().fill(Style.board ? Color.boardAmber : .green).frame(width: 8, height: 8)
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
        }
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion, !LowPower.shared.on else { return }  // Reduce Motion, Low Power: a still dot
            withAnimation(.easeOut(duration: fast ? 1.1 : 2).repeatCount(fast ? 10_000 : 3, autoreverses: false)) { on = true }
        }
    }
}

/// Favourite stop subtitle: its next live arrivals ("046 4 min · 040 9 min").
func favouriteSubtitle(_ lines: [StopLine]?) -> String? {
    guard let lines else { return nil }
    let live = lines.filter { !$0.arrivalsMinutes.isEmpty }.sorted { $0.arrivalsMinutes[0] < $1.arrivalsMinutes[0] }.prefix(3)
    if live.isEmpty { return String(localized: "No live buses") }
    return live.map { "\($0.line) " + ($0.arrivalsMinutes[0] <= 0 ? String(localized: "now") : String(localized: "\($0.arrivalsMinutes[0]) min")) }.joined(separator: " · ")  // not "810 0 min"
}

/// "Report a problem": a small link at the end of a stop's or line's list. It opens an email with the
/// line, stop, time and app version already written in.
struct ReportProblemLink: View {
    let model: Model
    @Environment(\.openURL) private var openURL

    var body: some View {
        if Flags.on(.reportProblem) { link }
    }

    private var link: some View {
        Button { openURL(model.reportURL()) } label: {
            Label("Report a Problem", systemImage: "exclamationmark.bubble")
                .font(.scaled(12)).foregroundStyle(.subtle)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .accessibilityHint(Text("Writes an email to the developer about this screen"))
    }
}
