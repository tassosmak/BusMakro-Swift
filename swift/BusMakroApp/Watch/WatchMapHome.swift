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

    private var favourites: Bool { tab == "favourites" }
    private var stops: [Stop] { favourites ? model.favourites : model.nearby }
    private var selected: Stop? { stops.indices.contains(index) ? stops[index] : nil }

    var body: some View {
        NavigationStack {
            ZStack {
                MapReader { proxy in
                Map(position: $camera, interactionModes: []) {  // the Crown moves between stops, not the zoom
                    UserAnnotation()
                    ForEach(Array(stops.enumerated()), id: \.element.id) { i, s in
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), anchor: .bottom) {
                            StopPin(selected: i == index, favourite: favourites)
                                .accessibilityLabel(Text(model.title(s)))
                                .accessibilityAddTraits(i == index ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                // tap a sign to pick it: watchOS doesn't hand taps to a map's annotations, so the map takes
                // the tap and the nearest sign to it (within a finger's width) is chosen
                .onTapGesture { point in
                    let hits = stops.enumerated().compactMap { i, s -> (Int, CGFloat)? in
                        guard let p = proxy.convert(CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), to: .local) else { return nil }
                        let d = hypot(p.x - point.x, p.y - 10 - point.y)  // the sign stands above its point
                        return d < 24 ? (i, d) : nil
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
            // a swipe up or down does what the Crown does: the next or previous stop
            .gesture(DragGesture(minimumDistance: 20).onEnded { g in
                guard abs(g.translation.height) > abs(g.translation.width) else { return }
                let i = min(max(0, index + (g.translation.height < 0 ? 1 : -1)), max(0, stops.count - 1))
                withAnimation(.snappy) { index = i }
                crown = Double(i)
            })
            .focusable()
            .digitalCrownRotation($crown, from: 0, through: Double(max(0, stops.count - 1)), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, v in
                let i = Int(v.rounded())
                if i != index, stops.indices.contains(i) { withAnimation(.snappy) { index = i } }
            }
            .onChange(of: index) { focus() }
            .onChange(of: stops.map(\.id)) { if index >= stops.count { index = 0; crown = 0 }; focus() }
            .onAppear { model.start(); focus() }
            .navigationDestination(item: $open) { WatchStopView(model: model, stop: $0) }
            .sheet(isPresented: $showList) { WatchRootView(model: model) }
        }
    }

    /// The bottom card: the stop, its distance and walk, and its next bus. Tap for its line pages.
    @ViewBuilder private var card: some View {
        if let s = selected {
            Button { open = s } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.title(s)).font(.system(.footnote).weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 2)
                        if let m = model.distance(to: s) {
                            // the walk there, as "🚶 3′" in orange (the distance said less)
                            HStack(spacing: 2) {
                                Image(systemName: "figure.walk").font(.system(size: 12, weight: .semibold))
                                Text("\(max(1, Int((m / 80).rounded())))′").font(.system(.footnote, design: .rounded).weight(.bold).monospacedDigit())
                            }
                            .foregroundStyle(.orange)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text("\(max(1, Int((m / 80).rounded()))) minutes' walk"))
                        }
                    }
                    if let n = model.linesAt[s.id]?.first, let m = n.arrivalsMinutes.first {
                        HStack(spacing: 6) {
                            LineBadge(line: n.line, large: true)
                            Spacer(minLength: 2)
                            Text(WatchFormat.minutes(m))
                                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.green)
                                .contentTransition(.numericText(countsDown: true))
                        }
                    } else if model.linesAt[s.id] != nil {
                        Text("No bus on its way").font(.caption2).foregroundStyle(WatchFormat.subtle)
                    } else {
                        ProgressView().frame(height: 22)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 16)  // clear of the curved bottom corners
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
        withAnimation(.easeInOut(duration: 0.5)) {
            // a little south of the stop, so the pin sits above the card
            camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.latitude - 0.0008, longitude: c.longitude),
                                                span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)))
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
        let size: CGFloat = selected ? 28 : 20
        VStack(spacing: 0) {
            Image(systemName: "bus.fill")
                .font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(tint, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(.white, lineWidth: 1.5))
            Rectangle().fill(tint).frame(width: 2, height: selected ? 7 : 4)
        }
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        .padding(8).contentShape(Rectangle())  // a bigger target than the 20 pt sign
        .animation(.snappy, value: selected)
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
                .frame(width: 36, height: 36)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
