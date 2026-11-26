import BusMakroKit
import MapKit
import SwiftUI
import WatchKit

/// Prototype of a map-first home, after Find My on the Watch: the map fills the screen with the stops as
/// pins; turning the Digital Crown goes from stop to stop (the map glides to each); a card at the bottom
/// shows the stop and its next bus, and opens its line pages; the round button top left switches between
/// Nearby and Favourites; the one top right opens the list.
struct WatchMapHome: View {
    @Bindable var model: WatchModel
    /// The Crown zooms (a tracked bus, or a trip) instead of going from stop to stop.
    private var zooming: Bool { model.now != nil || (model.trip != nil && WatchFlag.on(.tripSteps)) }

    private var tripKey: String {
        guard let t = model.trip, let u = model.location else { return "" }
        return "\(t.step)|\(t.kind)|\(Int(u.latitude * 2000))|\(Int(u.longitude * 2000))"
    }

    private func findTripWalk() async {
        guard let t = model.trip, t.kind == "walk", let to = t.to, let u = model.location else { tripWalk = nil; return }
        let r = MKDirections.Request()
        r.source = MKMapItem(placemark: MKPlacemark(coordinate: u))
        r.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        r.transportType = .walking
        guard let route = try? await MKDirections(request: r).calculate().routes.first else { tripWalk = [u, to]; turns = []; return }
        var pts = [CLLocationCoordinate2D](repeating: .init(), count: route.polyline.pointCount)
        route.polyline.getCoordinates(&pts, range: NSRange(location: 0, length: pts.count))
        tripWalk = pts
        // each turn: its instruction ("Turn left onto Ermou") and where it starts
        turns = route.steps.compactMap { st in
            guard !st.instructions.isEmpty, st.polyline.pointCount > 0 else { return nil }
            var c = CLLocationCoordinate2D()
            st.polyline.getCoordinates(&c, range: NSRange(location: 0, length: 1))
            return (st.instructions, c)
        }
        turnIndex = turns.count > 1 ? 1 : 0  // the first is "start"
    }

    /// The turn coming up, with the metres to it ("In 80 m: turn left onto Ermou").
    private var nextTurn: String? {
        guard model.trip?.kind == "walk", turns.indices.contains(turnIndex), let u = model.location else { return nil }
        let t = turns[turnIndex]
        let m = Geo.distance(u.latitude, u.longitude, t.at.latitude, t.at.longitude)
        return m < 15 ? t.text : String(localized: "In \(WatchFormat.distance(m)): \(t.text)")
    }

    /// Past a turn (within 15 m of it): on to the next, with a tap.
    private func advanceTurn() {
        guard model.trip?.kind == "walk", let u = model.location, turns.indices.contains(turnIndex) else { return }
        let t = turns[turnIndex]
        if Geo.distance(u.latitude, u.longitude, t.at.latitude, t.at.longitude) < 15, turnIndex + 1 < turns.count {
            turnIndex += 1
            WristTap.play("change")
        }
    }

    /// Following you (compass or 3D on): the camera behind you, turned the way you face, the Crown zooming.
    private var following: Bool { model.trip != nil && WatchFlag.on(.tripSteps) && (followCompass || thirdPerson) }

    private func followCamera(animated: Bool = true) {
        guard following, let u = model.location else { return }
        let zoom = pow(0.3, min(max(crown, 0), 6) / 6)  // Crown: 1 (wide) to about 0.3 (close)
        let cam = MapCamera(centerCoordinate: u, distance: 900 * zoom,
                            heading: followCompass ? (model.heading ?? 0) : 0, pitch: thirdPerson ? 55 : 0)
        if animated { withAnimation(.easeOut(duration: 0.25)) { camera = .camera(cam) } } else { camera = .camera(cam) }
    }

    /// You, the stop and the way between, above the step's card.
    private func focusTrip() {
        if following { followCamera(); return }
        guard let t = model.trip else { return }
        var pts: [CLLocationCoordinate2D] = (t.kind == "walk" ? (tripWalk ?? []) : t.path) + [t.to, model.location].compactMap { $0 }
        if pts.isEmpty { return }
        if t.kind != "walk", let u = model.location { pts.append(u) }
        let lats = pts.map(\.latitude), lons = pts.map(\.longitude)
        let pad = 0.0025
        let latDelta = max(0.005, (lats.max()! - lats.min()!) + pad * 2) / 0.45
        let lonDelta = max(latDelta * 0.8, (lons.max()! - lons.min()!) / 0.75 + pad * 2)
        let center = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2 - latDelta * 0.2, longitude: (lons.max()! + lons.min()!) / 2)
        let k = pow(0.25, min(max(crown, 0), 6) / 6)  // the Crown zooms in towards you
        let c = model.location.map { u in CLLocationCoordinate2D(latitude: center.latitude + (u.latitude - center.latitude) * (1 - k),
                                                                   longitude: center.longitude + (u.longitude - center.longitude) * (1 - k)) } ?? center
        withAnimation(.snappy(duration: 0.3, extraBounce: 0)) {
            camera = .region(MKCoordinateRegion(center: c, span: .init(latitudeDelta: latDelta * k, longitudeDelta: lonDelta * k)))
        }
    }

    private var walkKey: String {
        guard let t = model.now, !t.riding, let u = model.location else { return "" }
        return "\(t.stop)|\(Int(u.latitude * 2000))|\(Int(u.longitude * 2000))"  // about every 50 m
    }

    private func findWalk() async {
        guard WatchFlag.on(.walkToStop), let t = model.now, !t.riding, let s = t.stopAt, let u = model.location,
              Geo.distance(u.latitude, u.longitude, s.latitude, s.longitude) > 80 else { walk = nil; model.walkMinutes = nil; return }
        let r = MKDirections.Request()
        r.source = MKMapItem(placemark: MKPlacemark(coordinate: u))
        r.destination = MKMapItem(placemark: MKPlacemark(coordinate: s))
        r.transportType = .walking
        guard let route = try? await MKDirections(request: r).calculate().routes.first else { return }
        var pts = [CLLocationCoordinate2D](repeating: .init(), count: route.polyline.pointCount)
        route.polyline.getCoordinates(&pts, range: NSRange(location: 0, length: pts.count))
        let m = max(1, Int((route.expectedTravelTime / 60).rounded()))
        walk = (pts, m); model.walkMinutes = m
    }

    /// The whole road framed (the Crown zooms in from it).
    @State private var trackedRegion: MKCoordinateRegion?
    /// The bus "go now" already buzzed for.
    @State private var goNowFor: String?
    /// "On a bus?" from the wrist, and the bus you said you're on (its stops to pick from).
    @State private var pickBus = false
    /// Double tap: to the next stop (the default) or open this one (Your Stops → Double Tap).
    @AppStorage("doubleTapNext") private var doubleTapNext = true
    /// A trip's walk to its stop (Apple Maps), for the map.
    @State private var tripWalk: [CLLocationCoordinate2D]?
    /// The walk's turns (Apple Maps): each instruction and where it starts; the one coming up.
    @State private var turns: [(text: String, at: CLLocationCoordinate2D)] = []
    @State private var turnIndex = 0
    /// Directions: the map turns with you (compass) and tilts behind you (3D); both can be turned off.
    @AppStorage("tripCompass") private var followCompass = true
    @AppStorage("trip3D") private var thirdPerson = true
    @State private var pickRide: RideChoice?
    /// Where zoomTracked() last put the map, and when you last moved it yourself: the map leaves you
    /// alone for a while after you pan, then glides back to the bus.
    @State private var trackedPlaced: CLLocationCoordinate2D?
    @State private var lookedAround: Date?
    /// Walking to your stop, when you aren't there yet: the path and its minutes.
    @State private var walk: (path: [CLLocationCoordinate2D], minutes: Int)?
    /// The tracked bus's page, opened from its card.
    @State private var showNow: PhoneTracked?
    @State private var index = 0
    @State private var crown = 0.0
    @State private var camera: MapCameraPosition = .automatic
    @State private var showList = false
    @State private var open: Stop?
    /// The stops changed because you panned the map: pick the one nearest the middle, don't move the map.
    @State private var panned = false
    /// Where focus() last put the map: a camera change ending there is ours, not your finger's.
    @State private var placed: CLLocationCoordinate2D?
    /// The next change of `index` keeps the map where it is (the list moved under the same stop).
    @State private var keepCamera = false
    /// The last region focus() asked for: the same again is left alone (no needless glide).
    @State private var lastRegion: MKCoordinateRegion?

    /// Companion to the iPhone: your usual stop and favourites (the nearest only when you have none).
    private var favourites: Bool { !model.favourites.isEmpty || model.usual != nil }
    /// While the iPhone tracks a bus the home is about that bus only: no stops to scroll through.
    private var stops: [Stop] {
        let busy = (model.now != nil && WatchFlag.on(.onlyTrackedBus)) || (model.trip != nil && WatchFlag.on(.tripSteps))
        return busy ? [] : model.homeStops
    }
    private var selected: Stop? { stops.indices.contains(index) ? stops[index] : nil }

    var body: some View {
        NavigationStack {
            ZStack {
                MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan]) {  // drag to look around; the Crown moves between stops
                    UserAnnotation()
                    trackedPin
                    tripMarks
                    // favourites last, so their pins sit on top of the others (as on the iPhone)
                    stopPins
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                // dragged somewhere else: the stops there (Nearby only; favourites stay yours)
                .onMapCameraChange(frequency: .onEnd) { ctx in
                    // tracking: a move that isn't ours is you looking around
                    if model.now != nil {
                        let c = ctx.region.center
                        if let p = trackedPlaced, Geo.distance(c.latitude, c.longitude, p.latitude, p.longitude) > 40 { lookedAround = .now }
                        return
                    }
                    guard !favourites, let s = selected else { return }
                    let c = ctx.region.center
                    if let p = placed, Geo.distance(c.latitude, c.longitude, p.latitude, p.longitude) < 60 { return }
                    if Geo.distance(c.latitude, c.longitude, s.latitude, s.longitude) > 250 { panned = true; model.lookAround(c) }
                }
                // tap a sign to pick it: watchOS doesn't hand taps to a map's annotations, so the map takes
                // the tap and the nearest sign to it (within a finger's width) is chosen
                .onTapGesture { point in
                    let hits = stops.enumerated().compactMap { i, s -> (Int, CGFloat)? in
                        guard let p = proxy.convert(CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), to: .local) else { return nil }
                        let d = hypot(p.x - point.x, p.y - 10 - point.y)  // the sign stands above its point
                        return d < 36 ? (i, d) : nil  // a fingertip's reach (24 pt was hard to hit)
                    }
                    if let i = hits.min(by: { $0.1 < $1.1 })?.0 { withAnimation(.snappy) { index = i }; crown = Double(i) }
                }
                }
                .ignoresSafeArea()

                // the page dots, as Find My: where you are in the list
                if stops.count > 1 {
                    VStack(spacing: 4) {
                        ForEach(stops.indices, id: \.self) { i in
                            Circle().fill(.white.opacity(i == index ? 1 : 0.4)).frame(width: 5, height: 5)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 2)
                    .accessibilityHidden(true)
                }

                bottom
                // double tap goes to the next stop (round to the first after the last), like a Crown step
                if doubleTapNext && stops.count > 1 {
                    Button {
                        let i = (index + 1) % stops.count
                        withAnimation(.snappy(duration: 0.18, extraBounce: 0)) { index = i }; crown = Double(i)
                    } label: { Color.clear.frame(width: 1, height: 1) }
                    .buttonStyle(.plain).accessibilityHidden(true)
                    .doubleTapAction()
                }
                // "On a bus?" from the wrist, where Find My has its button (nothing tracked, no trip)
                if model.now == nil && model.trip == nil && WatchFlag.on(.wristRide) {
                    VStack {
                        HStack { RoundButton(symbol: "bus.fill", label: "On a bus?") { pickBus = true }; Spacer() }
                        Spacer()
                    }
                    .padding(.leading, 4).padding(.top, 5)
                    .ignoresSafeArea(edges: .top)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .focusable()
            // the Crown: from stop to stop; while a bus is tracked, it zooms in on the bus instead
            .digitalCrownRotation($crown, from: 0, through: zooming ? 6 : Double(max(0, stops.count - 1)), by: zooming ? nil : 1,
                                  sensitivity: zooming ? .medium : .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, v in
                if model.trip != nil, WatchFlag.on(.tripSteps) { following ? followCamera(animated: false) : focusTrip(); return }
                if model.now != nil, WatchFlag.on(.crownZoom), stops.isEmpty { lookedAround = nil; zoomTracked(); return }
                let i = Int(v.rounded())
                if i != index, stops.indices.contains(i) { withAnimation(.snappy(duration: 0.18, extraBounce: 0)) { index = i } }
            }
            .onChange(of: index) { if keepCamera { keepCamera = false } else { focus() } }
            .onChange(of: stops.map(\.id)) { old, new in
                if panned { panned = false; keepCamera = index != 0; index = 0; crown = 0; return }  // stay where you panned to
                // the list came again (a fresh location, a reload): stay on the stop you were on, without
                // moving the map, when it's still there (it jumped back to the first one each time)
                if old.indices.contains(index), let i = new.firstIndex(of: old[index]) {
                    if i != index { keepCamera = true; index = i; crown = Double(i) }
                    return
                }
                if index >= new.count { index = 0; crown = 0 }
                focus()
            }
            .onAppear { model.start(); focus(); if let s = model.pendingOpen { model.pendingOpen = nil; open = s } }
            // "Open on Apple Watch" on the iPhone
            .onChange(of: model.pendingOpen) { _, s in if let s { model.pendingOpen = nil; open = s } }
            .onChange(of: model.location == nil) { if selected == nil { focus() } }
            // the chosen stop's arrivals, every 15 s while the map is on screen
            .task(id: selected?.id) {
                guard let s = selected else { return }
                while !Task.isCancelled {
                    if model.linesAt[s.id] == nil || (model.fetchedAt[s.id].map { Date.now.timeIntervalSince($0) > 10 } ?? true) { await model.refresh(s) }
                    try? await Task.sleep(for: .seconds(15))
                }
            }
            .navigationDestination(item: $open) { WatchStopView(model: model, stop: $0) }
            .modifier(TrackedFollow(model: model, showNow: $showNow) { focusTracked() })
            .modifier(WristMoments(model: model, pickBus: $pickBus, pickRide: $pickRide))
            // a trip's step: the way to walk (from Apple Maps) and the map framing you, the stop and the road
            .task(id: tripKey) { await findTripWalk(); focusTrip() }
            .onChange(of: model.location?.latitude) { advanceTurn(); if following { followCamera() } }
            .onChange(of: model.heading.map { Int($0 / 4) }) { if following && followCompass { followCamera() } }
            .onChange(of: model.trip != nil && followCompass, initial: true) { _, on in model.compass(on) }
            // not at your stop yet: the walk there, from Apple Maps (again when you've moved on)
            .task(id: walkKey) { await findWalk() }
            // "go now": a firm tap on the wrist once per bus, when the walk takes as long as the bus has left
            .task(id: model.now?.bus) {
                while !Task.isCancelled, let t = model.now, !t.riding {
                    if WatchFlag.on(.goNowBuzz), let w = model.walkMinutes, let m = t.minutes(), m <= w + 1, goNowFor != t.bus {
                        goNowFor = t.bus
                        WKInterfaceDevice.current().play(.directionUp)
                        try? await Task.sleep(for: .milliseconds(450))
                        WKInterfaceDevice.current().play(.directionUp)
                    }
                    try? await Task.sleep(for: .seconds(10))
                }
            }
            // after looking around: back to the bus once you've left the map alone for 7 s
            .task(id: lookedAround) {
                guard lookedAround != nil else { return }
                try? await Task.sleep(for: .seconds(7))
                guard !Task.isCancelled else { return }
                lookedAround = nil
                focusTracked(force: true)
            }
            .sheet(isPresented: $showList) { WatchRootView(model: model) }
        }
    }

    /// The bottom card, the iPhone's stop card: the name (★ for a favourite) and "street · Stop 10361" on
    /// the left, the distance on the right (orange for the nearest) with the walk under it. Tap for its buses.
    @ViewBuilder private var card: some View {
        if let s = selected {
            Button { open = s } label: {
                // Find My's card: the name (★ after it for a favourite), and below it the bus coming first;
                // its minutes on the right where Find My has the directions button
                HStack(alignment: .center, spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(model.title(s)).font(.system(.headline, design: .rounded))
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .layoutPriority(1)  // the name before the minutes
                            if model.favourites.contains(where: { $0.id == s.id }) {
                                Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel(Text("Favourite"))
                            }
                        }
                        if let n = cardLine(s) {
                            LineBadge(line: n.line)
                        } else if model.linesAt[s.id] != nil {
                            Text("No bus on its way").font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(1)
                        } else {
                            LineBadge(line: "000").redacted(reason: .placeholder)  // loading: a badge's room, so nothing jumps
                        }
                    }
                    .animation(.snappy(duration: 0.22), value: cardLine(s)?.line)
                    Spacer(minLength: 2)
                    if let m = cardLine(s)?.arrivalsMinutes.first {
                        Text(WatchFormat.minutes(model.minutesNow(m, at: s.id)))
                            .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())  // grows with the text size, but leaves the name room
                            .lineLimit(1).fixedSize()
                            .foregroundStyle(model.offline.contains(s.id) ? Color.orange : .green)  // orange: saved, not live
                            .contentTransition(.numericText(countsDown: true))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)  // the same height loading or loaded
                .glass(in: Self.cardShape)
                .contentShape(Self.cardShape)  // only the card opens the stop
            }
            .buttonStyle(.plain)
            // double tap (pinch twice): opens the stop, unless it's set to go to the next one
            .modifier(DoubleTapIf(on: !doubleTapNext))
            .accessibilityHint(Text("Opens the stop's buses"))
        } else {
            Text(model.problem ?? String(localized: "Star stops in BusMakro on your iPhone and they show here."))
                .font(.footnote).multilineTextAlignment(.center)
                .padding(10)
                .glass(in: Self.cardShape)
        }
    }

    /// The cards at the bottom: the followed trip, then the tracked bus or your stop, and the pull bar.
    private var bottom: some View {
        VStack {
            Spacer()
            if let t = model.trip, WatchFlag.on(.tripSteps) {
                // a trip followed on the iPhone: its step, big; nothing else competes with it
                TripStepCard(trip: t, turn: nextTurn).transition(.move(edge: .bottom).combined(with: .opacity)).padding(.bottom, 14)
            } else if let t = model.trip {
                TripCard(trip: t).transition(.move(edge: .bottom).combined(with: .opacity))
            } else if model.now == nil, let o = model.onBoard, WatchFlag.on(.wristRide) {
                OnBoardWatchCard(line: o.line) { pickRide = RideChoice(line: o.line, bus: o.bus) }
            }
            // what the iPhone is doing comes first: the bus you're waiting for or riding
            if model.trip != nil && WatchFlag.on(.tripSteps) {
                EmptyView()
            } else if let t = model.now {
                NowCard(t: t, walk: model.walkMinutes, open: { showNow = t }, board: !t.riding && t.drop != nil ? { model.board(t) } : nil).transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, 22)  // where the pull bar would be: clear of the screen's rounded corners
            } else {
                card
                    // swipe the card up, as Find My's, for the whole list
                    .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height < -20 { showList = true } })
            }
            // the pull bar, as Find My: drag it up (or tap it) for the whole list (not while tracking a bus)
            if model.now == nil && model.trip == nil {
            Capsule().fill(.white.opacity(0.55)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: 22)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 8).onEnded { if $0.translation.height < -10 { showList = true } })
                .onTapGesture { showList = true }
                .accessibilityElement().accessibilityLabel(Text("All stops")).accessibilityAddTraits(.isButton)
                .accessibilityAction { showList = true }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 5)  // the button where Find My has its own, just under the clock
        .ignoresSafeArea(edges: [.top, .bottom])  // the button up beside the clock, the card and its pull bar low, as Find My
    }

    /// Your stops as signs on the map.
    @MapContentBuilder private var stopPins: some MapContent {
        ForEach(pinOrder, id: \.element.id) { i, s in
            Annotation("", coordinate: CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), anchor: .bottom) {
                pin(i, s)
            }
        }
    }

    private func pin(_ i: Int, _ s: Stop) -> some View {
        StopPin(selected: i == index, favourite: model.favourites.contains { $0.id == s.id })
            .accessibilityLabel(Text(model.title(s)))
            .accessibilityAddTraits(i == index ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { withAnimation(.snappy) { index = i }; crown = Double(i) }  // VoiceOver picks it
    }

    /// The bus you're tracking on the iPhone, where it is now.
    @MapContentBuilder private var tripMarks: some MapContent {
        if let t = model.trip, WatchFlag.on(.tripSteps) {
            // walking: the way there, dotted; riding: the road, in the line's colour
            if t.kind == "walk", let w = tripWalk, w.count > 1 {
                MapPolyline(coordinates: w).stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [1, 6]))
            }
            if t.kind != "walk", t.path.count > 1 {
                MapPolyline(coordinates: t.path).stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: t.path).stroke(Color(hex: t.color) ?? .blue, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
            if let to = t.to {
                Annotation(t.toName, coordinate: to, anchor: .bottom) { StopPin(selected: true) }
            }
        }
    }

    @MapContentBuilder private var trackedPin: some MapContent {
        if let t = model.now {
            // the road from the bus to your stop, then your stop, then the bus on top
            // how to walk to your stop (waiting, and not there yet): dotted, as walking is on the iPhone
            if !t.riding, let w = walk, w.path.count > 1 {
                MapPolyline(coordinates: w.path).stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 6]))
            }
            if t.road.count > 1, WatchFlag.on(.trackedRoad) {
                // as on the iPhone: a blue route with a white edge
                MapPolyline(coordinates: t.road).stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: t.road).stroke(Color(red: 0.09, green: 0.47, blue: 1.0), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
            if let s = t.stopAt {
                Annotation("", coordinate: s, anchor: .bottom) { StopPin(selected: true) }
            }
            if let b = t.busAt {
                Annotation("", coordinate: b) { TrackedBusPin(line: t.line) }
            }
        }
    }

    /// The stops with their place in the list, favourites last (drawn last, on top).
    private var pinOrder: [(offset: Int, element: Stop)] {
        let all = Array(stops.enumerated())
        let fav = Set(model.favourites.map(\.id))
        return all.filter { !fav.contains($0.element.id) } + all.filter { fav.contains($0.element.id) }
    }

    /// The bus the card shows: your favourite line's when one is coming, else the soonest.
    private func cardLine(_ s: Stop) -> StopLine? {
        model.ordered((model.linesAt[s.id] ?? []).filter { !$0.arrivalsMinutes.isEmpty }).first
    }

    /// The card's shape: a floating rounded card, as Find My's.
    static let cardShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    /// The tracked bus and its stop, both in view.
    private func focusTracked(force: Bool = false) {
        guard let t = model.now, let b = t.busAt else { return }
        // you moved the map in the last 7 s: the bus's new position waits (the Crown brings it back at once)
        if !force, let l = lookedAround, Date.now.timeIntervalSince(l) < 7 { return }
        // the bus, your stop and the road between, all in the space above the card
        let pts = t.road + [b] + [t.stopAt].compactMap { $0 } + (t.riding ? [] : (walk?.path ?? []))
        let lats = pts.map(\.latitude), lons = pts.map(\.longitude)
        let pad = 0.0025  // room for the stop's sign, which stands above its point
        let latDelta = max(0.006, (lats.max()! - lats.min()!) + pad * 2) / 0.42
        let lonDelta = max(latDelta * 0.8, (lons.max()! - lons.min()!) / 0.7 + pad * 2)
        // the card covers the bottom ~45 %: the road sits between the clock and the card
        let center = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2 - latDelta * 0.17, longitude: (lons.max()! + lons.min()!) / 2)
        trackedRegion = MKCoordinateRegion(center: center, span: .init(latitudeDelta: latDelta, longitudeDelta: lonDelta))
        zoomTracked(animated: true)
    }

    /// The tracked view zoomed by the Crown: from the whole road (0) in towards the bus (6).
    private func zoomTracked(animated: Bool = false) {
        guard let r = trackedRegion else { return }
        let t = min(max(crown, 0), 6) / 6
        let k = pow(0.22, t)  // up to about 4.5× closer
        var c = r.center
        if let b = model.now?.busAt {  // drifting towards the bus as you zoom in
            c = CLLocationCoordinate2D(latitude: r.center.latitude + (b.latitude - r.span.latitudeDelta * k * 0.17 - r.center.latitude) * t,
                                       longitude: r.center.longitude + (b.longitude - r.center.longitude) * t)
        }
        let region = MKCoordinateRegion(center: c, span: .init(latitudeDelta: r.span.latitudeDelta * k, longitudeDelta: r.span.longitudeDelta * k))
        trackedPlaced = c
        withAnimation(animated ? .easeOut(duration: 0.32) : .linear(duration: 0.12)) { camera = .region(region) }
    }

    /// The map glides to the selected stop, with you in view when you're close.
    private func focus() {
        if model.trip != nil && WatchFlag.on(.tripSteps) { focusTrip(); return }
        if model.now?.busAt != nil { focusTracked(); return }
        guard let s = selected else {
            // nothing to show (no favourites yet): the map around you, not somewhere at random
            if let u = model.location {
                withAnimation(.easeOut(duration: 0.32)) {
                    camera = .region(MKCoordinateRegion(center: u, span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)))
                }
            }
            return
        }
        let c = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
        // frame the stop between 30 % and 65 % down the screen: clear of the clock and button above and the card below
        let lats = [c.latitude], lons = [c.longitude]
        let pad = 0.0012
        let latDelta = max(0.005, (lats.max()! - lats.min()! + pad * 2) / 0.35)
        let lonDelta = max(latDelta, (lons.max()! - lons.min()!) / 0.55 + pad * 2)  // clear of the round buttons at the sides
        let center = CLLocationCoordinate2D(latitude: lats.max()! + pad - latDelta * 0.2, longitude: (lons.max()! + lons.min()!) / 2)
        let region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta))
        // nearly where it is already (the bus moved a little): leave it, a small glide reads as a shake
        if let r = lastRegion, Geo.distance(r.center.latitude, r.center.longitude, center.latitude, center.longitude) < 40,
           abs(r.span.latitudeDelta - latDelta) / latDelta < 0.15 { return }
        lastRegion = region
        placed = center
        // tight, no drift at the end: each Crown step lands on its stop (the ease-out felt loose)
        withAnimation(.snappy(duration: 0.24, extraBounce: 0)) { camera = .region(region) }
    }
}

/// A stop on the map: the iPhone's stop sign (a blue rounded square with a bus, on a short stem), orange
/// when it's the one chosen, pink for favourites.
struct StopPin: View {
    let selected: Bool
    var favourite = false

    var body: some View {
        // one colour for stops, the iPhone's stop blue: the chosen one bigger with a heavier ring, not a new hue
        // (orange means "not live", yellow the bus you track; pink favourites meant nothing on their own)
        let tint = Color(red: 0.09, green: 0.47, blue: 1.0)
        let size: CGFloat = selected ? 28 : 16  // the others small, so the chosen stop and its buses stand out
        VStack(spacing: 0) {
            Image(systemName: "bus.fill")
                .font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(tint, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(.white, lineWidth: selected ? 2.5 : 1.5))
            Rectangle().fill(tint).frame(width: 2, height: selected ? 7 : 4)
        }
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        .opacity(selected ? 1 : 0.7)
        .padding(12).contentShape(Rectangle())  // a bigger target than the 20 pt sign
        .animation(.snappy(duration: 0.18, extraBounce: 0), value: selected)
    }
}

/// The trip followed on the iPhone: its current step ("Take the 040 towards …", "Get off at …"),
/// above the stop card. The iPhone taps your wrist before each change.
struct TripCard: View {
    let trip: PhoneTrip

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: trip.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(trip.headline).font(.system(.footnote, design: .rounded).weight(.semibold)).lineLimit(2)
                Text(trip.detail).font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A round glass button over the map (Find My's people button).
struct RoundButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34)  // Find My's size, inside the screen's rounded corner
                .glass(in: Circle())
                .padding(7).contentShape(Rectangle())  // 48 pt to hit (36 was easy to miss)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

extension View {
    /// The button double tap (index finger and thumb, twice) presses, on Watches that have it (watchOS 11 on).
    @ViewBuilder func doubleTapAction() -> some View {
        if #available(watchOS 11, *) { self.handGestureShortcut(.primaryAction) } else { self }
    }

    /// Liquid Glass on watchOS 26 and later (the frosted material before it).
    @ViewBuilder func glass(in shape: some Shape) -> some View {
        if #available(watchOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

/// The tracked bus's page, and the map following the bus as it moves (apart, so the home's body type-checks).
private struct TrackedFollow: ViewModifier {
    let model: WatchModel
    @Binding var showNow: PhoneTracked?
    let follow: () -> Void
    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $showNow) { t in NowPage(model: model, t: model.tracked.first(where: { $0.bus == t.bus }) ?? t) }
            .animation(.snappy(duration: 0.25), value: model.now?.bus)
            .onChange(of: model.now) { follow() }
    }
}

struct RideChoice: Hashable, Identifiable { var id: String { bus }; let line: String; let bus: String }

/// The wrist's own moments: the pickers for "On a bus?", and a tap for each step of a ride or a trip.
private struct WristMoments: ViewModifier {
    let model: WatchModel
    @Binding var pickBus: Bool
    @Binding var pickRide: RideChoice?
    @State private var lastAway: Int?
    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $pickBus) { BusPickPage(model: model) }
            .navigationDestination(item: $pickRide) { r in RidePickPage(model: model, line: r.line, bus: r.bus) }
            // riding: one stop before, and at your stop
            .onChange(of: model.now?.away) { _, a in
                guard WatchFlag.on(.wristRide), let t = model.now, t.riding, let a, a != lastAway else { lastAway = model.now?.away; return }
                lastAway = a
                if a == 1 { WristTap.play("getoff") } else if a == 0 { WristTap.play("here") }
            }
            // a trip: each new step its own tap
            .onChange(of: model.trip.map { "\($0.step)|\($0.kind)" }) { old, new in
                guard WatchFlag.on(.tripSteps), old != nil, new != nil, let t = model.trip else { return }
                WristTap.play(t.kind == "walk" && t.step > 0 ? "change" : t.kind)
            }
    }
}
