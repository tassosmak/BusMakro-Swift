import BusMakroKit
import MapKit
import SwiftUI

/// Prototype of a map-first home, after Find My on the Watch: the map fills the screen with the stops as
/// pins; turning the Digital Crown goes from stop to stop (the map glides to each); a card at the bottom
/// shows the stop and its next bus, and opens its line pages; the round button top left switches between
/// Nearby and Favourites; the one top right opens the list.
struct WatchMapHome: View {
    @Bindable var model: WatchModel
    @AppStorage("watchTab") private var tab = "nearby"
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

    private var favourites: Bool { tab == "favourites" }
    private var stops: [Stop] { favourites ? model.favourites : model.nearby }
    private var selected: Stop? { stops.indices.contains(index) ? stops[index] : nil }

    var body: some View {
        NavigationStack {
            ZStack {
                MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan]) {  // drag to look around; the Crown moves between stops
                    UserAnnotation()
                    // the buses on their way to the chosen stop, with their line (as on the iPhone's map)
                    if let s = selected {
                        ForEach(model.busesTo[s.id] ?? []) { b in
                            Annotation("", coordinate: CLLocationCoordinate2D(latitude: b.latitude, longitude: b.longitude)) {
                                BusPin(line: b.line).accessibilityLabel(Text("Bus \(b.line)"))
                            }
                        }
                    }
                    // favourites last, so their pins sit on top of the others (as on the iPhone)
                    ForEach(pinOrder, id: \.element.id) { i, s in
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), anchor: .bottom) {
                            StopPin(selected: i == index, favourite: model.favourites.contains { $0.id == s.id })
                                .accessibilityLabel(Text(model.title(s)))
                                .accessibilityAddTraits(i == index ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction { withAnimation(.snappy) { index = i }; crown = Double(i) }  // VoiceOver picks it
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                // dragged somewhere else: the stops there (Nearby only; favourites stay yours)
                .onMapCameraChange(frequency: .onEnd) { ctx in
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

                VStack {
                    HStack {
                        RoundButton(symbol: favourites ? "star.fill" : "location.fill",
                                    label: favourites ? "Favourites" : "Nearby") {
                            withAnimation(.snappy) { tab = favourites ? "nearby" : "favourites"; index = 0; crown = 0 }
                        }
                        Spacer()
                    }
                    .padding(.leading, -4)
                    Spacer()
                    if let t = model.trip { TripCard(trip: t).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    card
                        // swipe the card up, as Find My's, for the whole list
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height < -20 { showList = true } })
                    // the pull bar, as Find My: drag it up (or tap it) for the whole list
                    Capsule().fill(.white.opacity(0.55)).frame(width: 36, height: 5)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 8).onEnded { if $0.translation.height < -10 { showList = true } })
                        .onTapGesture { showList = true }
                        .accessibilityElement().accessibilityLabel(Text("All stops")).accessibilityAddTraits(.isButton)
                        .accessibilityAction { showList = true }
                }
                .padding(.horizontal, 8)
                .padding(.top, 5)  // the button where Find My has its own, just under the clock
                .ignoresSafeArea(edges: [.top, .bottom])  // the button up beside the clock, the card and its pull bar low, as Find My
            }
            .toolbar(.hidden, for: .navigationBar)
            .focusable()
            .digitalCrownRotation($crown, from: 0, through: Double(max(0, stops.count - 1)), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, v in
                let i = Int(v.rounded())
                if i != index, stops.indices.contains(i) { withAnimation(.snappy) { index = i } }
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
            // the chosen stop's arrivals and buses, every 15 s while the map is on screen
            .task(id: selected?.id) {
                guard let s = selected else { return }
                while !Task.isCancelled {
                    if model.linesAt[s.id] == nil || (model.fetchedAt[s.id].map { Date.now.timeIntervalSince($0) > 10 } ?? true) { await model.refresh(s) }
                    let had = model.busesTo[s.id]?.isEmpty == false
                    await model.loadBuses(s)
                    if !had, model.busesTo[s.id]?.isEmpty == false { focus() }  // first buses: bring the nearest into view
                    try? await Task.sleep(for: .seconds(15))
                }
            }
            .navigationDestination(item: $open) { WatchStopView(model: model, stop: $0) }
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
                    .animation(.snappy, value: cardLine(s)?.line)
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
            .doubleTapAction()  // double tap (pinch twice) opens the stop
            .accessibilityHint(Text("Opens the stop's buses"))
        } else {
            Text(favourites ? "No favourites yet. Star stops in BusMakro on your iPhone and they show here."
                            : (model.problem ?? String(localized: "Finding stops…")))
                .font(.footnote).multilineTextAlignment(.center)
                .padding(10)
                .glass(in: Self.cardShape)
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

    /// The map glides to the selected stop, with you in view when you're close.
    private func focus() {
        guard let s = selected else {
            // nothing to show (no favourites yet): the map around you, not somewhere at random
            if let u = model.location {
                withAnimation(.easeInOut(duration: 0.6)) {
                    camera = .region(MKCoordinateRegion(center: u, span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)))
                }
            }
            return
        }
        let c = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
        // the nearest bus on its way too, when there is one (within ~3 km): the stop and it in view
        let bus = (model.busesTo[s.id] ?? []).min { Geo.distance($0.latitude, $0.longitude, c.latitude, c.longitude) < Geo.distance($1.latitude, $1.longitude, c.latitude, c.longitude) }
        // frame the stop (and the bus) between 30 % and 65 % down the screen: clear of the clock and button above and the card below
        var lats = [c.latitude], lons = [c.longitude]
        if let b = bus, Geo.distance(b.latitude, b.longitude, c.latitude, c.longitude) < 3000 { lats.append(b.latitude); lons.append(b.longitude) }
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
        withAnimation(.easeInOut(duration: 0.6)) { camera = .region(region) }
    }
}

/// A stop on the map: the iPhone's stop sign (a blue rounded square with a bus, on a short stem), orange
/// when it's the one chosen, pink for favourites.
struct StopPin: View {
    let selected: Bool
    var favourite = false

    var body: some View {
        let tint = selected ? Color.orange : favourite ? Color(red: 0.91, green: 0.27, blue: 0.49) : Color(red: 0.09, green: 0.47, blue: 1.0)
        let size: CGFloat = selected ? 28 : 16  // the others small, so the chosen stop and its buses stand out
        VStack(spacing: 0) {
            Image(systemName: "bus.fill")
                .font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(tint, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(.white, lineWidth: 1.5))
            Rectangle().fill(tint).frame(width: 2, height: selected ? 7 : 4)
        }
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        .opacity(selected ? 1 : 0.7)
        .padding(12).contentShape(Rectangle())  // a bigger target than the 20 pt sign
        .animation(.snappy, value: selected)
    }
}

/// The trip followed on the iPhone: its current step ("Take the 040 towards …", "Get off at …"),
/// above the stop card. The iPhone taps your wrist before each change.
struct TripCard: View {
    let trip: PhoneTrip

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: trip.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.cyan)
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

/// A bus on the map: its line number on a green capsule (the iPhone's live colour), white-edged.
struct BusPin: View {
    let line: String

    var body: some View {
        Text(line)
            .font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.white)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(Color(red: 0.0, green: 0.55, blue: 0.25), in: Capsule())
            .overlay(Capsule().stroke(.white, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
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
