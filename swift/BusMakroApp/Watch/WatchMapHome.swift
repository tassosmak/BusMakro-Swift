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
                    ForEach(Array(stops.enumerated()), id: \.element.id) { i, s in
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), anchor: .bottom) {
                            StopPin(selected: i == index, favourite: favourites)
                                .accessibilityLabel(Text(model.title(s)))
                                .accessibilityAddTraits(i == index ? [.isButton, .isSelected] : .isButton)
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
                        RoundButton(symbol: "list.bullet", label: "List") { showList = true }
                    }
                    Spacer()
                    card
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 2)
                .ignoresSafeArea(edges: .bottom)  // the card down at the screen's bottom edge, inside its curve
            }
            .toolbar(.hidden, for: .navigationBar)
            .focusable()
            .digitalCrownRotation($crown, from: 0, through: Double(max(0, stops.count - 1)), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, v in
                let i = Int(v.rounded())
                if i != index, stops.indices.contains(i) { withAnimation(.snappy) { index = i } }
            }
            .onChange(of: index) { focus() }
            .onChange(of: stops.map(\.id)) {
                if panned { panned = false; index = 0; crown = 0; return }  // stay where you panned to
                if index >= stops.count { index = 0; crown = 0 }
                focus()
            }
            .onAppear { model.start(); focus() }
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
                // two rows that fit a 40 mm Watch (about 134 pt across): the name with the distance, then
                // "street · Stop N" with the walk ("~1 min walk" beside the stop number cut it to "Sto…")
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if model.favourites.contains(where: { $0.id == s.id }) {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow).accessibilityHidden(true)
                        }
                        Text(model.title(s)).font(.system(.footnote).weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        if let m = model.distance(to: s) {
                            Text(WatchFormat.distance(m))
                                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(index == 0 && !favourites ? Color.orange : .primary)
                                .fixedSize()
                        }
                    }
                    // the bus coming first (its line and the minutes, green as live times are), the walk on the right
                    HStack(alignment: .center, spacing: 5) {
                        if let n = model.linesAt[s.id]?.first, let m = n.arrivalsMinutes.first {
                            LineBadge(line: n.line)
                            Text(WatchFormat.minutes(model.minutesNow(m, at: s.id)))
                                .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                                .lineLimit(1).fixedSize()
                                .foregroundStyle(Color.green)
                                .contentTransition(.numericText(countsDown: true))
                        } else if model.linesAt[s.id] != nil {
                            Text("No bus on its way").font(.caption2).foregroundStyle(WatchFormat.subtle).lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        if let m = model.distance(to: s), m <= 2500 {
                            Text("~\(max(1, Int((m / 80).rounded()))) min").font(.caption2).foregroundStyle(WatchFormat.subtle).fixedSize()
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 14)  // clear of the curved bottom corners
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .background(.ultraThinMaterial, in: Self.cardShape)
                .contentShape(Self.cardShape)  // only the card opens the stop
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens the stop's buses"))
        } else {
            Text(favourites ? "Star stops in BusMakro on your iPhone and they show here."
                            : (model.problem ?? String(localized: "Finding stops…")))
                .font(.footnote).multilineTextAlignment(.center)
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    /// The card's shape: gently rounded on top, and on the bottom the screen's own corner curve (about
    /// 40 pt across the Watch sizes), so it hugs the display instead of running under its corners.
    static let cardShape = UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 40,
                                                  bottomTrailingRadius: 40, topTrailingRadius: 22, style: .continuous)

    /// The map glides to the selected stop, with you in view when you're close.
    private func focus() {
        guard let s = selected else { return }
        let c = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
        // the nearest bus on its way too, when there is one (within ~3 km): the stop and it in view
        let bus = (model.busesTo[s.id] ?? []).min { Geo.distance($0.latitude, $0.longitude, c.latitude, c.longitude) < Geo.distance($1.latitude, $1.longitude, c.latitude, c.longitude) }
        // frame the stop (and the bus) between 30 % and 65 % down the screen: clear of the clock and buttons above and the card below
        var lats = [c.latitude], lons = [c.longitude]
        if let b = bus, Geo.distance(b.latitude, b.longitude, c.latitude, c.longitude) < 3000 { lats.append(b.latitude); lons.append(b.longitude) }
        let pad = 0.0012
        let latDelta = max(0.005, (lats.max()! - lats.min()! + pad * 2) / 0.35)
        let lonDelta = max(latDelta, (lons.max()! - lons.min()!) / 0.55 + pad * 2)  // clear of the round buttons at the sides
        let center = CLLocationCoordinate2D(latitude: lats.max()! + pad - latDelta * 0.2, longitude: (lons.max()! + lons.min()!) / 2)
        placed = center
        withAnimation(.easeInOut(duration: 0.5)) {
            camera = .region(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)))
        }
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
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
                .padding(5).contentShape(Rectangle())  // 48 pt to hit (36 was easy to miss)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
