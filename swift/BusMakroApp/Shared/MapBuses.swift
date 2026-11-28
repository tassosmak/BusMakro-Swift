import BusMakroKit
import CoreLocation
import Foundation
import SwiftUI

/// The buses on the map: each one driven along its road between fixes, once a second.
extension Model {
    /// A fresh fix: new road to drive, and hold the marker if the bus fell a little behind it.
    func renewRoutes() {
        var r: [String: Movement.Route] = [:], h: [String: Double] = [:]
        for v in lineScreen.vehicles {
            let route = Movement.route(for: v)
            r[v.id] = route
            if let d = drawn[v.id] { h[v.id] = correction(drawn: d, v, route) }
        }
        for b in stopScreen.buses {
            let route = Movement.route(for: b.vehicle)
            r[b.vehicle.id] = route
            if let d = drawn[b.vehicle.id] { h[b.vehicle.id] = correction(drawn: d, b.vehicle, route) }
        }
        routes = r; holds = h; renewedAt = Date()
        drawn = drawn.filter { id, _ in lineScreen.vehicles.contains { $0.id == id } || stopScreen.buses.contains { $0.vehicle.id == id } }
        if moveTask == nil, !(lineScreen.vehicles.isEmpty && stopScreen.buses.isEmpty) {
            moveTask = Task { [weak self] in
                // only while buses are drawn: it woke the app every second all day for nothing to move
                // (started again by the next renewRoutes that has buses)
                while !Task.isCancelled, let self, !(self.lineScreen.vehicles.isEmpty && self.stopScreen.buses.isEmpty) {
                    self.tickBuses()
                    try? await Task.sleep(for: .seconds(1))
                }
                self?.tickBuses()  // clears the last drawn positions
                self?.moveTask = nil
            }
        }
    }

    /// A marker meeting a new fix: held where it is (the usual way), or eased over (feed gliding).
    func correction(drawn d: CLLocationCoordinate2D, _ v: Vehicle, _ route: Movement.Route?) -> Double {
        Movement.feedGliding ? Movement.offset(drawn: (d.latitude, d.longitude), for: v, on: route)
            : Movement.hold(drawn: (d.latitude, d.longitude), on: route)
    }

    var pinnedPosition: CLLocationCoordinate2D? { pinned.flatMap { drawn[$0] } }

    func tickBuses() {
        // nothing moving: don't touch state, or the whole map redraws every second for nothing
        if lineScreen.vehicles.isEmpty && stopScreen.buses.isEmpty { if !drawn.isEmpty { drawn = [:] }; return }
        let now = Date()
        var next: [String: CLLocationCoordinate2D] = [:]
        for v in lineScreen.vehicles + stopScreen.buses.map(\.vehicle) {
            // a bus kept from before the feed dropped: where it was last drawn, not driven on with no news of it
            if stopScreen.staleBuses.contains(v.id), let d = drawn[v.id] { next[v.id] = d; continue }
            var p = Movement.feedGliding
                ? Movement.eased(v, route: routes[v.id], offset: holds[v.id] ?? 0, since: renewedAt, now: now)
                : Movement.position(v, route: routes[v.id], hold: holds[v.id] ?? 0, now: now)
            // following the bus you're on: you are the best fix there is (driven on from an old fix,
            // it ran ahead of you through stops and lights)
            if v.id == pinned, let u = userLocation, let r = routes[v.id] {
                let me = Movement.along(r, (u.latitude, u.longitude)), bus = Movement.along(r, p)
                if me.off < 35 && abs(me.d - bus.d) < 400 { p = Movement.point(r, at: me.d) }
            }
            next[v.id] = CLLocationCoordinate2D(latitude: p.0, longitude: p.1)
        }
        if next.count != drawn.count || next.contains(where: { k, v in drawn[k].map { $0.latitude != v.latitude || $0.longitude != v.longitude } ?? true }) { if LowPower.shared.on { drawn = next } else { withAnimation(.linear(duration: 1)) { drawn = next } } }  // glide between the once-a-second positions
        if pinned != nil { tick += 1 }  // only the map following a pinned bus needs it
    }

}
