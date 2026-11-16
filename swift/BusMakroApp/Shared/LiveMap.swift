import BusMakroKit
import MapKit
#if os(iOS)
import UIKit
#endif

/// The map on the right of a bus Live Activity: a dark still of the road from the bus to your stop
/// (a Live Activity can't show a live map). Drawn by the app with MKMapSnapshotter, saved in the
/// App Group where the widget extension reads it, and drawn again as the bus moves on.
@MainActor
enum LiveMap {
    static let group = "group.com.tassosmak.busmakro"
    private static var drawn: [String: (at: Date, bus: CLLocationCoordinate2D, file: String)] = [:]

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("LiveMaps", isDirectory: true)
    }

    /// The file drawn last for a bus ("<bus>-<time>.jpg"), for the activity's state.
    static func file(_ bus: String) -> String? { drawn[bus]?.file }

    /// Draws the road from the bus to the stop when there's none yet, or the bus has moved on enough
    /// (120 m, or 40 s), then tells the activity. A ride's map is the same: from your bus to your stop.
    static func update(bus: String, route: [[Double]], stop: CLLocationCoordinate2D, at busAt: CLLocationCoordinate2D) {
        #if os(iOS)
        if let d = drawn[bus], Date().timeIntervalSince(d.at) < 40,
           Geo.distance(d.bus.latitude, d.bus.longitude, busAt.latitude, busAt.longitude) < 120 { return }
        drawn[bus] = (Date(), busAt, drawn[bus]?.file ?? "")  // no second draw while this one runs
        Task {
            guard let file = await render(bus: bus, route: route, stop: stop, at: busAt) else { return }
            // the alert ended while it was drawn: no activity to show it, so no file left behind
            guard drawn[bus] != nil else { clear(bus); return }
            drawn[bus] = (Date(), busAt, file)
            LiveBus.setMap(bus, file: file)
        }
        #endif
    }

    /// Forget a bus's maps (its activity ended).
    static func clear(_ bus: String) {
        drawn[bus] = nil
        guard let folder, let all = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for f in all where f.hasPrefix(bus + "-") { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) }
    }

    #if os(iOS)
    private static func render(bus: String, route: [[Double]], stop: CLLocationCoordinate2D, at busAt: CLLocationCoordinate2D) async -> String? {
        guard let folder else { return nil }
        let pts = route.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) } + [stop, busAt]
        let lats = pts.map(\.latitude), lons = pts.map(\.longitude)
        let span = MKCoordinateSpan(latitudeDelta: max(0.004, (lats.max()! - lats.min()!) * 1.5),
                                    longitudeDelta: max(0.0055, (lons.max()! - lons.min()!) * 1.5))
        // centred a little right of the middle: the left of the image fades into the black
        let centre = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2,
                                            longitude: (lons.max()! + lons.min()!) / 2 - span.longitudeDelta * 0.12)
        let o = MKMapSnapshotter.Options()
        o.region = MKCoordinateRegion(center: centre, span: span)
        o.size = CGSize(width: 240, height: 150)
        o.scale = 3
        o.mapType = .mutedStandard
        o.pointOfInterestFilter = .excludingAll
        o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        guard let shot = try? await MKMapSnapshotter(options: o).start() else { return nil }
        let image = UIGraphicsImageRenderer(size: o.size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 3; return f }()).image { ctx in
            shot.image.draw(at: .zero)
            let c = ctx.cgContext
            let line = UIBezierPath()
            for (i, p) in route.enumerated() {
                let pt = shot.point(for: CLLocationCoordinate2D(latitude: p[0], longitude: p[1]))
                if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
            }
            line.lineWidth = 5; line.lineCapStyle = .round; line.lineJoinStyle = .round
            UIColor(red: 0.12, green: 0.33, blue: 0.86, alpha: 1).setStroke()  // dark blue
            line.stroke()
            func dot(_ at: CLLocationCoordinate2D, _ fill: UIColor, _ r: CGFloat) {
                let p = shot.point(for: at)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                c.setFillColor(UIColor.white.cgColor); c.fillEllipse(in: rect.insetBy(dx: -2.5, dy: -2.5))
                c.setFillColor(fill.cgColor); c.fillEllipse(in: rect)
            }
            dot(busAt, UIColor(red: 0.10, green: 0.53, blue: 0.33, alpha: 1), 6)  // the bus
            dot(stop, .systemOrange, 6)                                                // your stop
        }
        guard let data = image.jpegData(compressionQuality: 0.8) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(bus)-\(Int(Date().timeIntervalSince1970)).jpg"
        guard (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        // the older ones of this bus go (the activity now shows the new one)
        if let all = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            for f in all where f.hasPrefix(bus + "-") && f != name { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) }
        }
        return name
    }
    #endif
}
