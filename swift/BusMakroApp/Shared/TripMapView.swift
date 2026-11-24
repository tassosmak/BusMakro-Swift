import BusMakroKit
import MapKit
import SwiftUI

/// A trip drawn on the map, step by step: where to walk (along the streets), where to get on,
/// the bus or train's route, where to get off. Tap a step to zoom to it; a boarding stop shows
/// a street-level Look Around, so you can see which side of the road it's on.
///
/// The route draws itself in, leg after leg; the walking parts march towards where you're going;
/// the stop you're looking at pulses. Reduce Motion: drawn at once, nothing moves.
struct TripMapView: View {
    @Bindable var model: Model
    let trip: TripPlanner.Trip
    let leaving: Date
    let onOpen: (TripPlanner.Leg) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera: MapCameraPosition = .automatic
    @State private var step: Int?
    /// Walking routes from Apple Maps, by leg index (a straight line until they come).
    @State private var walks: [Int: MKRoute] = [:]
    @State private var lookAround: [Int: MKLookAroundScene] = [:]
    /// How much of the trip is drawn: 0 → legs.count (leg i is drawn by `drawn - i`).
    @State private var drawn: Double = 0
    /// The walking dashes' phase, for the marching.
    @State private var phase: CGFloat = 0
    @State private var stepsShown = false
    /// Satellite photos (with the street names on top) instead of the map; kept for next time.
    @AppStorage("tripMapSatellite") private var satellite = false

    var body: some View {
        VStack(spacing: 0) {
            map
            steps
        }
        .navigationTitle(String(localized: "\(trip.minutes) min"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if Flags.on(.shareTrip) {
                ToolbarItem(placement: .primaryAction) {
                    let m = model.shareTripMessage(trip, leaving: leaving)
                    ShareLink(item: m.url, message: Text(m.text)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(Text("Share this trip"))
                }
            }
        }
        .task { await loadWalks() }
        .task { await animate() }
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: map

    private var map: some View {
        Map(position: $camera) {
            ForEach(Array(trip.legs.enumerated()), id: \.offset) { i, leg in
                let part = min(1, max(0, drawn - Double(i)))
                if part > 0 {
                    let line = Self.prefix(coords(i), part)
                    if leg.mode == .walk {
                        // a white casing under the dots so they read on any map
                        MapPolyline(coordinates: line).stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: line)
                            .stroke(TripColors.walk, style: StrokeStyle(lineWidth: step == i ? 6 : 5, lineCap: .round, lineJoin: .round, dash: [0.5, 9], dashPhase: -phase))
                    } else {
                        MapPolyline(coordinates: line).stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: step == i ? 11 : 9, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: line)
                            .stroke(TripColors.tint(leg), style: StrokeStyle(lineWidth: step == i ? 7 : 5, lineCap: .round, lineJoin: .round))
                        if part >= 1 {
                            ForEach(Array(path(leg).dropFirst().dropLast().enumerated()), id: \.offset) { _, p in
                                Annotation("", coordinate: p.coord) {
                                    Circle().fill(.white).stroke(TripColors.tint(leg), lineWidth: 2).frame(width: 7, height: 7)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                        }
                    }
                }
                if leg.mode != .walk {
                    let on = drawn > Double(i), off = drawn >= Double(i + 1)
                    Annotation(on ? String(localized: "Get on \(leg.line)") : "", coordinate: leg.from.coord, anchor: .bottom) {
                        TripPin(symbol: TripColors.symbol(leg), tint: TripColors.tint(leg), shown: on, focused: step == i)
                    }
                    Annotation(off ? String(localized: "Get off") : "", coordinate: leg.to.coord, anchor: .bottom) {
                        TripPin(symbol: "arrow.down.to.line", tint: TripColors.tint(leg), shown: off, focused: false, small: true)
                    }
                }
            }
            if let a = trip.legs.first?.from {
                Annotation(String(localized: "Start"), coordinate: a.coord) { StartDot() }
            }
            if let b = trip.legs.last?.to {
                let done = drawn >= Double(trip.legs.count)
                Annotation(done ? Names.place(b.name, nil) : "", coordinate: b.coord, anchor: .bottom) {
                    TripPin(symbol: "flag.checkered", tint: .red, shown: done, focused: false)
                }
            }
            UserAnnotation()
        }
        // Apple's own transit points show the metro entrances and stations around the stops
        .mapStyle(satellite ? .hybrid(elevation: .realistic, pointsOfInterest: .including([.publicTransport]))
                            : .standard(pointsOfInterest: .including([.publicTransport]), showsTraffic: false))
        .mapControls { MapUserLocationButton(); MapCompass() }
        .overlay(alignment: .bottomLeading) { legend.padding(10) }
        .overlay(alignment: .bottomTrailing) { satelliteButton.padding(10).padding(.bottom, 18) }
        // a new map when the style changes: the redraws every frame (the walking dots) kept the old style
        // on screen; the camera is bound, so the view stays where it was
        .id(satellite)
        .frame(maxHeight: .infinity)
    }

    /// Map ⇄ satellite.
    private var satelliteButton: some View {
        Button {
            satellite.toggle()  // (a map style can't animate: inside an animation the change was dropped)
        } label: {
            Image(systemName: satellite ? "map.fill" : "globe.europe.africa.fill")
                .font(.system(size: 17, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .glass(Circle(), interactive: false)
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(satellite ? Text("Show the map") : Text("Show satellite view"))
        .sensoryFeedback(.selection, trigger: satellite)
    }

    /// Which colour is which, for the kinds this trip uses.
    private var legend: some View {
        let kinds = trip.legs.reduce(into: [String]()) { out, leg in
            let k = TripColors.kind(leg); if !out.contains(k) { out.append(k) }
        }
        return HStack(spacing: 10) {
            ForEach(kinds, id: \.self) { k in
                HStack(spacing: 4) {
                    Capsule().fill(TripColors.legendColor(k, trip)).frame(width: 14, height: 5)
                    Text(LocalizedStringKey(k)).font(.scaled(10, .semibold))
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .glass(Capsule(), interactive: false)
        .opacity(stepsShown ? 1 : 0)
        .padding(.bottom, 18)  // clear of the Maps logo
    }

    // MARK: steps

    private var steps: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if Flags.on(.followTrip) { followButton.padding(.horizontal, 12).opacity(stepsShown ? 1 : 0) }
                    ForEach(Array(trip.legs.enumerated()), id: \.offset) { i, leg in
                        Button { focus(i); withAnimation(.smooth) { proxy.scrollTo(i, anchor: .top) } } label: { stepRow(i, leg) }
                            .buttonStyle(PressScale())
                            .id(i)
                            .opacity(stepsShown ? 1 : 0)
                            .offset(y: stepsShown ? 0 : 16)
                            .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25).delay(Double(i) * 0.06), value: stepsShown)
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "flag.checkered").frame(width: 26).foregroundStyle(.red)
                            .symbolEffect(.bounce, value: drawn >= Double(trip.legs.count))
                        Text(String(localized: "Arrive \(leaving.addingTimeInterval(Double(trip.minutes) * 60).formatted(date: .omitted, time: .shortened)) at \(Names.place(trip.legs.last?.to.name ?? "", nil))"))
                            .font(.scaled(13, .semibold))
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                    .opacity(stepsShown ? 1 : 0)
                    .animation(reduceMotion ? nil : .smooth.delay(Double(trip.legs.count) * 0.06), value: stepsShown)
                }
                .padding(.top, 12)
            }
        }
        .frame(height: 320)
        .background(.bar)
    }

    /// Whether this trip is the one being followed.
    private var following: Bool { model.followed?.trip.id == trip.id }

    private var followButton: some View {
        Button {
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
                if following { model.stopFollowing() } else { model.startFollowing(trip, leaving: leaving) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: following ? "stop.fill" : "location.north.line.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: following && !reduceMotion)
                Text(following ? "Stop Following" : "Follow This Trip").font(.scaled(15, .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(.white)
            .background(following ? Color.red.opacity(0.85) : Color.accentColor, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
        }
        .buttonStyle(PressScale())
        .sensoryFeedback(.success, trigger: following)
        .accessibilityHint(following ? Text("Ends the Live Activity") : Text("Shows each step on the Lock Screen and buzzes before each stop to get off at"))
    }

    private func stepRow(_ i: Int, _ leg: TripPlanner.Leg) -> some View {
        let tint = leg.mode == .walk ? TripColors.walk : TripColors.tint(leg)
        let current = following && model.followed?.step == i
        let focused = step == i || current
        return HStack(alignment: .top, spacing: 10) {
            // the leg's colour as a bar down the side, the same as on the map
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4)
            Image(systemName: TripColors.symbol(leg)).frame(width: 22).foregroundStyle(tint).padding(.top, 2)
                .symbolEffect(.bounce, value: focused)
            VStack(alignment: .leading, spacing: 3) {
                if leg.mode == .walk {
                    let metres = walks[i].map { Int($0.distance) }
                    Text(String(localized: "Walk to \(Names.place(leg.to.name, nil))")).font(.scaled(13, .semibold))
                    Text(metres.map { String(localized: "\(walks[i].map { max(1, Int(($0.expectedTravelTime / 60).rounded())) } ?? leg.minutes) min · \($0) m") }
                         ?? String(localized: "about \(leg.minutes) min"))
                        .font(.scaled(11)).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                    if focused, let r = walks[i], !r.steps.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(r.steps.filter { !$0.instructions.isEmpty }.enumerated()), id: \.offset) { _, s in
                                Text("• \(s.instructions)").font(.scaled(11)).foregroundStyle(.secondary)
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                } else {
                    HStack(spacing: 6) {
                        if leg.mode == .bus {
                            Text(leg.line).font(.scaled(12, .bold, design: .rounded)).foregroundStyle(.white)
                                .padding(.horizontal, 6).frame(height: 22).background(tint, in: RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous))
                        } else {
                            RailBadge(line: leg.line)
                        }
                        Text(String(localized: "towards \(Names.place(leg.headsign, nil))")).font(.scaled(13, .semibold)).lineLimit(2)
                    }
                    Text(String(localized: "Get on at \(Names.place(leg.from.name, nil))")).font(.scaled(12))
                    Text(String(localized: "\(Speak.stopCount(leg.stops)) · \(leg.minutes) min · get off at \(Names.place(leg.to.name, nil))"))
                        .font(.scaled(11)).foregroundStyle(.secondary)
                    if focused {
                        VStack(alignment: .leading, spacing: 6) {
                            if let scene = lookAround[i] {
                                LookAroundPreview(initialScene: scene, allowsNavigation: true, badgePosition: .bottomTrailing)
                                    .frame(height: 150).clipShape(RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
                                    .overlay(alignment: .topLeading) {
                                        Text(leg.mode == .bus ? "The stop" : "The station").font(.scaled(10, .semibold))
                                            .padding(.horizontal, 6).padding(.vertical, 3).glass(Capsule(), interactive: false).padding(6)
                                    }
                                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                            }
                            Button(leg.mode == .bus ? String(localized: "Open the stop") : String(localized: "Open the station")) { onOpen(leg) }
                                .font(.scaled(12, .semibold))
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            Spacer(minLength: 0)
            if current {
                Text("NOW").font(.scaled(10, .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3).background(tint, in: Capsule())
            }
            Image(systemName: "chevron.down").font(.scaled(11, .semibold)).foregroundStyle(.tertiary).padding(.top, 3)
                .rotationEffect(.degrees(focused ? 180 : 0))
        }
        .padding(10)
        .background(focused ? tint.opacity(0.16) : Color.subtleFill, in: RoundedRectangle(cornerRadius: Style.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Style.cardRadius).stroke(tint.opacity(focused ? 0.5 : 0), lineWidth: 1.5))
        .contentShape(Rectangle())
        .padding(.horizontal, 12)
    }

    // MARK: animation

    private func animate() async {
        let n = Double(trip.legs.count)
        withAnimation(reduceMotion ? nil : .spring(duration: 0.5)) { stepsShown = true }
        if reduceMotion { drawn = n; return }
        try? await Task.sleep(for: .milliseconds(350))  // let the map settle on the whole trip first
        // draw in: ~0.45 s a leg, a short walk faster
        let start = Date.now
        let total = 0.45 * n
        while drawn < n, !Task.isCancelled {
            let t = Date.now.timeIntervalSince(start) / total
            drawn = min(n, Self.ease(t) * n)
            try? await Task.sleep(for: .milliseconds(16))
        }
        // then the walking dots march on, for as long as the screen is open: 12 times a second is
        // smooth enough, and each step redraws the whole map (30 a second was hard on the battery)
        // (not in Low Power Mode: the phone halves the frame rate, and it's only decoration)
        guard trip.legs.contains(where: { $0.mode == .walk }), !LowPower.shared.on else { return }
        while !Task.isCancelled {
            phase += 1.5
            try? await Task.sleep(for: .milliseconds(85))
        }
    }

    static func ease(_ t: Double) -> Double { let t = min(1, max(0, t)); return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 }

    /// The first `part` (0…1) of a line, measured along it.
    static func prefix(_ pts: [CLLocationCoordinate2D], _ part: Double) -> [CLLocationCoordinate2D] {
        guard pts.count > 1, part < 1 else { return pts }
        var lengths: [Double] = [0]
        for (a, b) in zip(pts, pts.dropFirst()) { lengths.append(lengths.last! + hypot(a.latitude - b.latitude, a.longitude - b.longitude)) }
        let target = lengths.last! * part
        var out = [pts[0]]
        for k in 1..<pts.count {
            if lengths[k] <= target { out.append(pts[k]); continue }
            let seg = lengths[k] - lengths[k - 1], f = seg > 0 ? (target - lengths[k - 1]) / seg : 0
            out.append(CLLocationCoordinate2D(latitude: pts[k - 1].latitude + (pts[k].latitude - pts[k - 1].latitude) * f,
                                              longitude: pts[k - 1].longitude + (pts[k].longitude - pts[k - 1].longitude) * f))
            break
        }
        return out.count > 1 ? out : [pts[0], pts[0]]
    }

    // MARK: helpers

    private func path(_ leg: TripPlanner.Leg) -> [TripPlanner.Place] { leg.path.isEmpty ? [leg.from, leg.to] : leg.path }

    /// A leg's line on the map: the street route for a walk, the stops for a ride.
    private func coords(_ i: Int) -> [CLLocationCoordinate2D] {
        let leg = trip.legs[i]
        if leg.mode == .walk {
            guard let r = walks[i] else { return [leg.from.coord, leg.to.coord] }
            var c = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: r.polyline.pointCount)
            r.polyline.getCoordinates(&c, range: NSRange(location: 0, length: c.count))
            return c
        }
        return path(leg).map(\.coord)
    }

    private func focus(_ i: Int) {
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) { step = step == i ? nil : i }
        guard let s = step else { withAnimation(.smooth(duration: 0.8)) { camera = .automatic }; return }
        let leg = trip.legs[s]
        let pts = coords(s)
        guard !pts.isEmpty else { return }
        let lats = pts.map(\.latitude), lons = pts.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.003, (lats.max()! - lats.min()!) * 1.6),
                                    longitudeDelta: max(0.003, (lons.max()! - lons.min()!) * 1.6))
        withAnimation(.smooth(duration: 0.8)) { camera = .region(MKCoordinateRegion(center: center, span: span)) }
        if leg.mode != .walk, lookAround[s] == nil {
            Task {
                if let scene = try? await MKLookAroundSceneRequest(coordinate: leg.from.coord).scene {
                    withAnimation(.smooth) { lookAround[s] = scene }
                }
            }
        }
    }

    private func loadWalks() async {
        for (i, leg) in trip.legs.enumerated() where leg.mode == .walk {
            let req = MKDirections.Request()
            req.source = MKMapItem(placemark: MKPlacemark(coordinate: leg.from.coord))
            req.destination = MKMapItem(placemark: MKPlacemark(coordinate: leg.to.coord))
            req.transportType = .walking
            if let r = try? await MKDirections(request: req).calculate().routes.first {
                withAnimation(.smooth) { walks[i] = r }
            }
        }
    }
}

/// The trip map's colours: one per kind of travel, so a glance tells walk from bus from train.
enum TripColors {
    static let walk = Color(red: 0.16, green: 0.78, blue: 0.86)      // cyan dots
    static let bus = Color(red: 0.12, green: 0.42, blue: 0.95)       // blue
    static let trolley = Color(red: 0.98, green: 0.70, blue: 0.10)   // yellow, like Athens' trolleys
    static let tram = Color(red: 0.30, green: 0.75, blue: 0.35)

    static func isTrolley(_ line: String) -> Bool { Int(line).map { $0 <= 25 && !line.hasPrefix("0") } ?? false }

    static func tint(_ leg: TripPlanner.Leg) -> Color {
        switch leg.mode {
        case .walk: walk
        case .bus: isTrolley(leg.line) ? trolley : bus
        case .metro, .tram: Rail.shared?.line(leg.line).map { Color(hex: $0.color) } ?? (leg.mode == .tram ? tram : .purple)
        }
    }

    static func symbol(_ leg: TripPlanner.Leg) -> String {
        switch leg.mode {
        case .walk: "figure.walk"
        case .bus: isTrolley(leg.line) ? "bolt.fill" : "bus.fill"
        case .tram: "tram.fill"
        case .metro: "tram.fill.tunnel"
        }
    }

    /// The legend's name for a leg's kind.
    static func kind(_ leg: TripPlanner.Leg) -> String {
        switch leg.mode {
        case .walk: "Walk"
        case .bus: isTrolley(leg.line) ? "Trolley" : "Bus"
        case .metro: "Metro"
        case .tram: "Tram"
        }
    }

    static func legendColor(_ kind: String, _ trip: TripPlanner.Trip) -> Color {
        trip.legs.first { Self.kind($0) == kind }.map(tint) ?? walk
    }
}

/// A pin that pops in when its part of the route is drawn, and pulses while its step is open.
private struct TripPin: View {
    let symbol: String
    let tint: Color
    let shown: Bool
    let focused: Bool
    var small = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let size: CGFloat = small ? 24 : 30
        ZStack {
            if focused && !reduceMotion {
                Circle().stroke(tint, lineWidth: 3).frame(width: size, height: size)
                    .scaleEffect(pulse ? 2.2 : 1).opacity(pulse ? 0 : 0.8)
                    .onAppear { pulse = false; withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true } }
                    .onDisappear { pulse = false }
            }
            Image(systemName: symbol).font(.system(size: small ? 11 : 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: size, height: size).background(tint, in: Circle())
                .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        }
        .scaleEffect(shown ? (focused ? 1.2 : 1) : 0.01, anchor: .bottom)
        .opacity(shown ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.45), value: shown)
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.3), value: focused)
    }
}

/// Where you set off: a blue dot with a soft ring breathing round it.
private struct StartDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    var body: some View {
        ZStack {
            Circle().fill(.blue.opacity(0.25)).frame(width: 34, height: 34).scaleEffect(breathe ? 1 : 0.5)
            Circle().fill(.blue).stroke(.white, lineWidth: 3).frame(width: 16, height: 16).shadow(radius: 2)
        }
        .onAppear {
            guard !reduceMotion else { breathe = true; return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever()) { breathe = true }
        }
    }
}

/// Buttons that dip a little under the finger.
private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension TripPlanner.Place {
    var coord: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}
