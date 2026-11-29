import BusMakroKit
import CoreLocation
import Foundation
import SwiftUI

struct OnBoard: Equatable { let line: String; let bus: String }
struct NearBus: Identifiable { var id: String { bus }; let line: String; let bus: String; let metres: Double; let to: String? }
struct RideHit { var count: Int; var at: Date; var place: CLLocationCoordinate2D }

/// Noticing you're on a bus: you keep moving with one (within ~60 m of where it's drawn, for two
/// readings at least 15 s and 80 m apart). Then "On the 2? Wake me at my stop" shows, so you needn't
/// find your bus in a stop's list it has already left.
extension Model {
    func detectRide(_ l: CLLocation) {
        guard riding == nil, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 80 else { return }
        // a walk isn't a ride (unknown speed counts: the simulator and some fixes have none)
        if l.speed >= 0 && l.speed < 2.5 { return }
        let now = Date()
        guard now.timeIntervalSince(rideCheckAt) >= 15 else { return }
        rideCheckAt = now
        let me = l.coordinate
        // the buses there are already: the open line's, the open stop's
        var cands: [(line: String, v: Vehicle)] = []
        if case .line(let id, _) = screen { cands += lineScreen.vehicles.map { (id, $0) } }
        if case .stop = screen { cands += stopScreen.buses.map { ($0.line, $0.vehicle) } }
        if !cands.isEmpty { match(cands, me: me, now: now); return }
        // home: the lines of the stops around you, asked for their buses
        Task { self.match(await self.busesAround(me, lines: 8), me: me, now: now) }
    }

    /// The buses of the lines at the stops around you (at most `lines` lines).
    func busesAround(_ me: CLLocationCoordinate2D, lines n: Int) async -> [(line: String, v: Vehicle)] {
        guard let ix = stopIndex else { return [] }
        let near = stops.prefix(6).filter { Geo.distance(me.latitude, me.longitude, $0.latitude, $0.longitude) < 500 }
        let lines = Array(Set(near.flatMap { ix.stops[$0.id]?.lines ?? [] })).prefix(n)
        var found: [(line: String, v: Vehicle)] = []
        await withTaskGroup(of: [(String, Vehicle)].self) { g in
            for line in lines {
                g.addTask { ((try? await TransitClient().live(line: line).vehicles) ?? []).map { (line, $0) } }
            }
            for await r in g { found += r.map { (line: $0.0, v: $0.1) } }
        }
        return found
    }

    /// "On a bus?": the buses nearest you now, nearest first (where each is drawn now, not its old fix).
    func nearestBuses() async -> [NearBus] {
        guard let me = userLocation else { return [] }
        let now = Date()
        return await busesAround(me, lines: 14).map { c in
            let p = Movement.position(c.v, route: Movement.route(for: c.v), hold: 0, now: now)
            return NearBus(line: c.line, bus: c.v.id, metres: Geo.distance(me.latitude, me.longitude, p.0, p.1),
                           to: c.v.tripLabel.map { Self.tripRoute(Names.place($0, "")) })
        }
        .filter { $0.metres < 1500 }
        .sorted { $0.metres < $1.metres }
        .prefix(10).map { $0 }
    }

    /// "13:15 Ippokratous → Votanikos" (the feed's trip: the time it set off, then its route) as just
    /// the route: beside a bus near you the time read as when it comes.
    static func tripRoute(_ label: String) -> String {
        let parts = label.split(separator: " ", maxSplits: 1).map(String.init)
        return parts.count == 2 && parts[0].contains(":") && parts[0].count <= 5 ? parts[1] : label
    }

    private func match(_ cands: [(line: String, v: Vehicle)], me: CLLocationCoordinate2D, now: Date) {
        var best: (line: String, id: String, d: Double)?
        for c in cands {
            let p = drawn[c.v.id].map { ($0.latitude, $0.longitude) }
                ?? Movement.position(c.v, route: Movement.route(for: c.v), hold: 0, now: now)
            let d = Geo.distance(me.latitude, me.longitude, p.0, p.1)
            if d < 60 && d < (best?.d ?? .infinity) { best = (c.line, c.v.id, d) }
        }
        guard let b = best else { rideHits = [:]; return }
        let key = "\(b.line)|\(b.id)"
        if var h = rideHits[key] {
            if Geo.distance(h.place.latitude, h.place.longitude, me.latitude, me.longitude) >= 80 {
                h.count += 1; h.at = now; h.place = me
            }
            rideHits = [key: h]
        } else {
            rideHits = [key: RideHit(count: 1, at: now, place: me)]
        }
        if (rideHits[key]?.count ?? 0) >= 2, !rideDismissed.contains(key), onBoard?.bus != b.id {
            withAnimation(.snappy) { onBoard = OnBoard(line: b.line, bus: b.id) }
        }
    }

    /// "Wake me at my stop" on this bus: on its line's screen, the stops ahead of it to choose from.
    func offerRide(line: String, bus: String) {
        if case .line(let id, _) = screen, id == line { askRide = bus; return }
        pendingPin = bus; askRide = bus
        openLine(line, at: nil)
    }

    /// The bus you're tracking: an alert still waiting to go off, or a ride (not a plain follow).
    var tracked: (line: String, bus: String)? {
        if let r = riding { return (r.watch.line, r.bus) }
        return watches.first { $0.value.kind == .alert && !$0.value.notified }.map { ($0.value.line, $0.key) }
    }

    /// Open the tracked bus: its line, at the stop it's tracked to, following it on the map.
    func openTracked() {
        guard let t = tracked, let w = watches[t.bus] else { return }
        let stop = stopIndex?.stops[w.stop].map { Stop(id: w.stop, name: $0.name, nameEnglish: "", street: "", latitude: $0.lat, longitude: $0.lon) }
        pendingPin = t.bus
        openLine(t.line, at: stop)
    }

    /// The bus you're on now: the one you ride with a wake-me set, else the one you were noticed on.
    var currentBus: (line: String, bus: String)? {
        riding.map { ($0.watch.line, $0.bus) } ?? onBoard.map { ($0.line, $0.bus) }
    }

    /// The trip planner from the bus you're on: where it is, and its stops still ahead.
    func busForPlanner(line: String, bus: String) async -> (place: TripPlanner.Place, onBus: TripPlanner.OnBus)? {
        guard let d = try? await TransitClient().detail(line: line),
              let v = try? await TransitClient().live(line: line).vehicles.first(where: { $0.id == bus }) else { return nil }
        let ahead = stopsAhead(ofBus: v, detail: d).map(\.id)
        guard !ahead.isEmpty else { return nil }
        return (TripPlanner.Place(name: String(localized: "On the \(line)"), lat: v.latitude, lon: v.longitude), .init(line: line, ahead: ahead))
    }

    func dismissOnBoard() {
        if let o = onBoard { rideDismissed.insert("\(o.line)|\(o.bus)") }
        withAnimation(.snappy) { onBoard = nil }
    }

    /// The stops ahead of a bus on its own route, from where it is now (the stop it's nearest, or the next).
    func stopsAhead(ofBus v: Vehicle, detail d: LineDetail) -> [(id: String, name: String)] {
        let variants = v.variant.flatMap { d.variants[$0] }.map { [$0] } ?? Array(d.variants.values)
        let p = drawn[v.id].map { ($0.latitude, $0.longitude) } ?? (v.latitude, v.longitude)
        var best: (stops: [String], i: Int, dist: Double)?
        for va in variants {
            for (i, sid) in va.stops.enumerated() {
                guard let s = d.stops[sid] else { continue }
                let dist = Geo.distance(p.0, p.1, s.lat, s.lon)
                if dist < (best?.dist ?? .infinity) { best = (va.stops, i, dist) }
            }
        }
        guard var b = best else { return [] }
        // past the nearest stop already (nearer the next than that stop is): start from the next
        if b.i + 1 < b.stops.count, let a = d.stops[b.stops[b.i]], let n = d.stops[b.stops[b.i + 1]],
           Geo.distance(p.0, p.1, n.lat, n.lon) < Geo.distance(a.lat, a.lon, n.lat, n.lon) { b.i += 1 }
        else if b.dist < 40 { b.i += 1 }  // at it: the stop you're at isn't one to get off at
        guard b.i < b.stops.count else { return [] }
        return b.stops[b.i...].map { ($0, Names.place(d.stops[$0]?.name ?? $0, "")) }
    }
}

/// "On the 2? Wake me at my stop": the bus you seem to be on, or the one you follow on the map.
struct OnBoardCard: View {
    let line: String
    let detected: Bool
    let wake: () -> Void
    let dismiss: (() -> Void)?
    var title: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bus.fill").font(.scaled(16, .bold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Color.orange, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? (detected ? String(localized: "On the \(line)?") : String(localized: "On this bus?")))
                    .font(.scaled(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                Text("Get a buzz before your stop.").font(.scaled(12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Wake Me", action: wake)
                .buttonStyle(.borderedProminent).tint(.orange).buttonBorderShape(.capsule)
                .font(.scaled(14, .semibold))
            if let dismiss {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.scaled(12, .bold)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel(Text("Not on it"))
            }
        }
        .padding(.leading, 12).padding(.vertical, 8).padding(.trailing, dismiss == nil ? 12 : 0)
        .card()
    }
}

/// The stops ahead of the bus you're on: choose where you get off.
struct RideSheet: View {
    let line: String
    let stops: [(id: String, name: String)]
    let choose: (String?) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(stops.enumerated()), id: \.element.id) { i, st in
                        Button { choose(st.id) } label: {
                            HStack {
                                Text(st.name).foregroundStyle(.primary)
                                Spacer()
                                Text(i == 0 ? String(localized: "next") : String(localized: "\(i + 1) stops"))
                                    .font(.scaled(13)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text("Where do you get off?")
                } footer: {
                    Text("You'll get a buzz one stop before and another at the stop, even with the phone locked.")
                }
            }
            .navigationTitle(String(localized: "On the \(line)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { choose(nil) } } }
        }
    }
}

/// "On a bus?" from the home screen: the buses nearest you, to pick the one you're on.
struct PickBusSheet: View {
    let model: Model
    let close: () -> Void
    @State private var buses: [NearBus]?

    var body: some View {
        NavigationStack {
            List {
                if let buses, buses.isEmpty {
                    Text(model.userLocation == nil ? "Turn on location to find the bus you're on." : "No buses near you right now.")
                        .foregroundStyle(.secondary)
                } else if let buses {
                    Section {
                        ForEach(buses) { b in
                            Button { close(); model.offerRide(line: b.line, bus: b.bus) } label: {
                                HStack(spacing: 12) {
                                    LineBadge(line: b.line)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(b.to ?? String(localized: "Bus \(b.bus)")).foregroundStyle(.primary).lineLimit(2)
                                        Text(b.metres < 80 ? String(localized: "Here with you") : String(localized: "\(Int(b.metres.rounded())) m away"))
                                            .font(.scaled(12)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .tint(.primary)
                        }
                    } header: { Text("Which one are you on?") }
                    footer: { Text("Nearest first. You'll get a buzz one stop before yours and at it.") }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
                }
            }
            .navigationTitle("On a Bus?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { close() } } }
            .task { buses = await model.nearestBuses() }
        }
    }
}
