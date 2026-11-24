import BusMakroKit
import MapKit
import SwiftUI
import WatchConnectivity
import WidgetKit

/// A bus you're tracking on the iPhone, as it last sent it: waiting for it (an alert), or on it (a ride).
struct PhoneTracked: Hashable, Identifiable {
    var id: String { bus }
    let bus: String, line: String, stop: String, stopName: String
    let riding: Bool
    var away: Int?
    var arrive: Date?
    var next: String?
    /// Where you get off, chosen while waiting: "I'm on it" turns the alert into the ride there.
    var drop: String?
    /// A ride's stops in all (from when it was first seen), for the progress bar.
    var total: Int?
    /// The next bus after one you missed.
    var afterMissed = false
    var busAt: CLLocationCoordinate2D?
    var stopAt: CLLocationCoordinate2D?
    /// The road from the bus to your stop.
    var road: [CLLocationCoordinate2D] = []

    func hash(into h: inout Hasher) { h.combine(bus) }
    static func == (a: Self, b: Self) -> Bool {
        a.bus == b.bus && a.riding == b.riding && a.away == b.away && a.arrive == b.arrive && a.next == b.next && a.drop == b.drop
            && a.total == b.total && a.afterMissed == b.afterMissed && a.busAt?.latitude == b.busAt?.latitude && a.busAt?.longitude == b.busAt?.longitude && a.road.count == b.road.count
    }

    init?(_ d: [String: Any]) {
        guard let bus = d["bus"] as? String, let line = d["line"] as? String, let stop = d["stop"] as? String else { return nil }
        self.bus = bus; self.line = line; self.stop = stop
        stopName = WatchNames.place(d["stopName"] as? String ?? stop, nil)
        riding = d["ride"] as? Bool ?? false
        away = d["away"] as? Int
        arrive = (d["arrive"] as? Double).map(Date.init(timeIntervalSince1970:))
        next = d["next"] as? String
        drop = d["drop"] as? String
        total = d["total"] as? Int
        afterMissed = d["afterMissed"] as? Bool ?? false
        if let la = d["busLat"] as? Double, let lo = d["busLon"] as? Double { busAt = .init(latitude: la, longitude: lo) }
        if let la = d["stopLat"] as? Double, let lo = d["stopLon"] as? Double { stopAt = .init(latitude: la, longitude: lo) }
        let r = d["road"] as? [Double] ?? []
        road = stride(from: 0, to: r.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: r[$0], longitude: r[$0 + 1]) }
        // the road ends at the stop itself (the shape's nearest point can fall short of it)
        if let s = stopAt, !road.isEmpty { road.append(s) }
    }

    func minutes(at now: Date = .now) -> Int? { arrive.map { max(0, Int(($0.timeIntervalSince(now) / 60).rounded(.down))) } }
}

extension WatchModel {
    /// The bus the home shows first: the one you're on, else the one you're waiting for soonest.
    var now: PhoneTracked? {
        tracked.first { $0.riding } ?? tracked.min { ($0.arrive ?? .distantFuture) < ($1.arrive ?? .distantFuture) }
    }

    /// Cancel it on the iPhone (and here at once).
    func cancel(_ t: PhoneTracked) {
        tracked.removeAll { $0.bus == t.bus }
        tellPhone(["op": "alert", "on": false, "bus": t.bus, "line": t.line, "stop": t.stop])
        saveTrackedForComplication()
    }

    /// "I'm on it": the alert becomes the ride to where you get off (chosen on the iPhone).
    func board(_ t: PhoneTracked) {
        tellPhone(["op": "board", "bus": t.bus])
    }

    /// The complications show the tracked bus while there is one (then your stop again).
    func saveTrackedForComplication() {
        let t = now
        let value = t.map { TrackedBus(line: $0.line, stop: $0.riding ? ($0.drop ?? $0.stopName) : $0.stopName,
                                       arrive: $0.arrive, riding: $0.riding, away: $0.away) }
        if TrackedBus.save(value) { WidgetCenter.shared.reloadAllTimelines() }
    }
}

/// The home's card while the iPhone tracks a bus: the line, the big minutes, and where it is or how many
/// stops are left. Tap for what you can do from the wrist.
struct NowCard: View {
    let t: PhoneTracked
    var walk: Int? = nil
    let open: () -> Void
    /// "I'm on it" (waiting, with where you get off chosen): double tap does it.
    var board: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            Button(action: open) {
                TimelineView(.periodic(from: .now, by: 20)) { ctx in content(ctx.date) }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                    .glass(in: WatchMapHome.cardShape)
                    .overlay(WatchMapHome.cardShape.strokeBorder(.yellow.opacity(0.6), lineWidth: 1))
                    .contentShape(WatchMapHome.cardShape)
            }
            .buttonStyle(.plain)
            .modifier(DoubleTapIf(on: board == nil))  // riding: double tap opens it
            .accessibilityHint(Text("Shows what you can do"))
            // waiting for a bus you'll ride: one tap, or a double tap, and it follows you on board
            if let board, !t.riding {
                Button(action: board) {
                    Label("I'm On It", systemImage: "bus.fill").font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent).tint(.yellow).foregroundStyle(.black)
                .modifier(DoubleTapIf(on: WatchFlag.on(.doubleTap)))
            }
        }
    }

    @ViewBuilder private func content(_ now: Date) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    LineBadge(line: t.line)
                    Text(status).font(.caption2.weight(.semibold)).foregroundStyle(.yellow).lineLimit(1)
                }
                Text(place).font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(1).minimumScaleFactor(0.8)
                if t.riding {
                    // how far along the ride, and the stop coming up
                    if WatchFlag.on(.rideProgress), let total = t.total, let away = t.away, total > 0 {
                        ProgressView(value: Double(max(0, total - away)), total: Double(total))
                            .tint(.yellow).frame(height: 4)
                    }
                    if let n = t.next { Text("Next: \(n)").font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(1) }
                    else if let c = count { Text(c).font(.caption2.monospacedDigit()).foregroundStyle(WatchFormat.subtle).lineLimit(1) }
                } else if let w = walk {
                    // the walk against the bus: go now when it takes as long as the bus has left
                    let late = (t.minutes(at: now) ?? 99) <= w + 1
                    Label(late ? String(localized: "Walk \(w) min · go now") : String(localized: "Walk \(w) min"), systemImage: "figure.walk")
                        .font(.caption2.weight(late ? .semibold : .regular)).foregroundStyle(late ? Color.yellow : WatchFormat.subtle).lineLimit(1)
                } else if let c = count { Text(c).font(.caption2.monospacedDigit()).foregroundStyle(WatchFormat.subtle).lineLimit(1) }
            }
            .layoutPriority(1)
            Spacer(minLength: 2)
            if let m = t.minutes(at: now) {
                Text(WatchFormat.minutes(m))
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .lineLimit(1).fixedSize().foregroundStyle(.green)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
    }

    private var status: String {
        t.riding ? String(localized: "On it") : t.afterMissed ? String(localized: "Next one") : String(localized: "Waiting")
    }
    private var place: String { t.riding ? String(localized: "to \(t.drop ?? t.stopName)") : t.stopName }
    private var count: String? {
        if t.riding { return t.away.map { $0 <= 1 ? String(localized: "next stop") : String(localized: "\($0) stops") } }
        return t.away.map { $0 == 0 ? String(localized: "at the stop") : $0 == 1 ? String(localized: "1 stop away") : String(localized: "\($0) stops away") }
    }
}

private struct DoubleTapIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.doubleTapAction() } else { content } }
}

/// The tracked bus, from the wrist: where it is, and the few things to do (set up on the iPhone).
struct NowPage: View {
    let model: WatchModel
    let t: PhoneTracked
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack { LineBadge(line: t.line); Spacer() }
                TimelineView(.periodic(from: .now, by: 20)) { ctx in
                    if let m = t.minutes(at: ctx.date) {
                        Text(WatchFormat.minutes(m)).font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }
                if t.riding {
                    Text("Get off at \(t.drop ?? t.stopName)").font(.system(.headline, design: .rounded))
                    Text("A tap on your wrist one stop before, and at it.").font(.caption2).foregroundStyle(WatchFormat.subtle)
                } else {
                    Text(t.stopName).font(.system(.headline, design: .rounded))
                }
                if let n = t.next { Label(n, systemImage: "arrow.right").font(.footnote).foregroundStyle(WatchFormat.subtle) }
                if !t.riding, t.drop != nil {
                    Button { model.board(t); dismiss() } label: { Label("I'm On It", systemImage: "bus.fill") }
                        .tint(.yellow)
                }
                Button(role: .destructive) { model.cancel(t); dismiss() } label: {
                    Label(t.riding ? "Don't Wake Me" : "Don't Notify Me", systemImage: "bell.slash")
                }
                Text("Change it in BusMakro on your iPhone.").font(.caption2).foregroundStyle(WatchFormat.subtle)
            }
        }
        .navigationTitle(t.riding ? String(localized: "On the \(t.line)") : String(localized: "The \(t.line)"))
    }
}

/// A tracked bus on the Watch's map: the line in a yellow disc.
struct TrackedBusPin: View {
    let line: String
    var body: some View {
        Text(line).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.black)
            .minimumScaleFactor(0.6).lineLimit(1)
            .frame(width: 26, height: 26).background(.yellow, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
    }
}
