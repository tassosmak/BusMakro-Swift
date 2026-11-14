import BusMakroKit
import CoreSpotlight
import MapKit
import SwiftUI
import StoreKit
#if os(iOS)
import WidgetKit
#endif

/// The main screen, laid out like the Mac app: full-bleed Apple Maps, the floating search bar and
/// recent-stop chips at the top, round map buttons on the right, and the glass panel at the bottom.
struct ContentView: View {
    @State private var model = Model()
    @State private var links = Links.shared
    /// The panel's height, in its own object: dragging changes it every frame, and only the views that
    /// read it (panel, bars, map buttons) redraw, not this whole screen with the map and its pins.
    @State private var panel = Panel()
    @State private var fittedLine: String?
    @State private var menuOpen = false
    @State private var showDebug = false  // Debug builds only
    @State private var refreshing = false
    /// Where the map was before a line opened, to go back there when it closes.
    @State private var beforeLine: MKCoordinateRegion?
    /// The top bar's height (search bar and chips), so the zoom hint sits right under it.
    @State private var topHeight: CGFloat = 0
    @State private var followedAt: CLLocationCoordinate2D?
    @State private var visibleRegion: MKCoordinateRegion?
    /// The stops inside the visible map (from the stop index), worked out when the map stops moving.
    @State private var regionStops: [Stop] = []
    @Environment(\.requestReview) private var requestReview
    @AppStorage("mapStyle") private var mapStyle = "system"
    @AppStorage("showRecents") private var showRecents = true
    @AppStorage("map3D") private var map3D = false
    // map layers (the layers button, or Settings)
    @AppStorage("showStops") private var showStops = true
    @AppStorage("favColor") private var favColor = Style.favouriteColor
    @AppStorage("showBuses") private var showBuses = true
    @AppStorage("showMetro") private var showMetro = true
    @AppStorage("showTram") private var showTram = true
    @State private var camera: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: City.current.center.lat, longitude: City.current.center.lon),  // Syntagma (or the city's centre)
        span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))

    /// The map buttons, measured (the bars above are `topHeight`): the full panel fills what they leave.
    @State private var buttonsHeight: CGFloat = 150
    /// systemSheet: iOS's sheet is up (false: folded into the tab bar), and the detent it sits at.
    @State private var sheetShown = true
    @State private var detent: PresentationDetent = .height(360)
    @Namespace private var tabsNS

    /// The systemSheet layout: one TabView, the map behind it, the panel as iOS's sheet.
    private var systemSheet: Bool {
        if #available(iOS 26, *) { return Flags.on(.systemSheet) }
        return false
    }

    /// The sheet as presented: it steps aside while searching (the results and keyboard need the room).
    private var sheetBinding: Binding<Bool> {
        Binding(get: { sheetShown && !model.searchActive }, set: { up in
            guard !up, !model.searchActive else { return }
            fold()
        })
    }

    /// The app's other sheets come from this screen only while iOS's sheet isn't up (then from it).
    private var presentHere: Bool { !(systemSheet && sheetShown && !model.searchActive) }

    /// A stop, line or station opened (a pin on the map) with the sheet folded: it comes up to show it.
    private func raiseSheet(for s: Model.Screen) {
        if systemSheet, s != .home, !sheetShown { detent = .height(360); sheetShown = true }
    }

    /// Down into the tab bar: a stop, line or station closes with it (the pill is the home screen's).
    private func fold() {
        sheetShown = false
        switch model.screen {
        case .home: break
        // a line closes to home, not back to its stop (that counted as opening a stop: the sheet came back up)
        case .line: withAnimation { model.closeLine(); model.screen = .home }
        default: withAnimation { model.screen = .home }
        }
    }

    /// The tallest the panel can be and still end on screen: a fixed "screen minus 120" was taller
    /// than the room under the map buttons, so the full panel ran off the bottom and its last rows
    /// could never be scrolled to.
    private func fullHeight(_ geo: GeometryProxy) -> CGFloat {
        let room = geo.size.height + geo.safeAreaInsets.bottom - 4 - Style.panelInset - topHeight - buttonsHeight - 8 * 2
        return max(360, min(geo.size.height - 120, room))
    }

    var body: some View {
        GeometryReader { geo in
            if systemSheet { nativeHome(geo) } else { customHome(geo) }
        }
        .modifier(MenuHost(above: systemSheet, open: menuOpen, style: mapStyle, menu: AnyView(sideMenu)))
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(mapStyle == "light" ? .light : mapStyle == "dark" ? .dark : nil)
        .modifier(Presenters(model: model, showDebug: $showDebug, active: presentHere))
        .onChange(of: model.screen) { _, s in raiseSheet(for: s) }
        .onChange(of: model.stopIndex == nil) { if let r = visibleRegion { regionStops = model.stops(in: r) } }
        .task {
            if let link = links.pending { links.pending = nil; Task { await model.follow(link) } }  // launched from a quick action
            await model.start()
            // central Athens until a fix arrives (start() is slow: by now your stops may already be listed)
            if model.userLocation == nil && model.stopsOrigin == nil {
                await model.loadStops(near: CLLocationCoordinate2D(latitude: City.current.center.lat, longitude: City.current.center.lon))
            }
        }
        .modifier(LinkHandling(model: model, links: links, menuOpen: $menuOpen))
        .onChange(of: model.variantID) {
            // a line opened: show its whole route, like the Mac app's fit on the stops
            // once per line: refreshes can re-pick the variant, and must not pull the map away from where you zoomed
            guard case .line(let lineID, _) = model.screen, fittedLine != lineID, let d = model.lineDetail,
                  let vid = model.variantID, let shape = d.variants[vid]?.shape, !shape.isEmpty else { return }
            fittedLine = lineID
            let lats = shape.map { $0[0] }, lons = shape.map { $0[1] }
            let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
            // extra room south for the panel, which covers the lower part of the map
            let span = MKCoordinateSpan(latitudeDelta: (lats.max()! - lats.min()!) * 2.2, longitudeDelta: (lons.max()! - lons.min()!) * 1.3)
            withAnimation { camera = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: center.latitude - span.latitudeDelta * 0.2, longitude: center.longitude), span: span)) }
        }
        .onChange(of: model.tick) {
            // follow the pinned bus: re-centre only once it has moved ~25 m, with a short animation.
            // (Animating the camera every second kept the map always mid-animation, and taps on the
            // panel were lost while following.)
            guard let p = model.pinnedPosition else { followedAt = nil; return }
            if let f = followedAt, Geo.distance(f.latitude, f.longitude, p.latitude, p.longitude) < 25 { return }
            followedAt = p
            withAnimation(.easeInOut(duration: 0.4)) {
                camera = .camera(MapCamera(centerCoordinate: p, distance: 1400, pitch: map3D ? 45 : 0))
            }
        }
        .onChange(of: map3D) {
            // 3D buildings only show on a tilted map: tilt to 55° (and back to flat) around the current centre
            guard let region = visibleRegion else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                camera = .camera(MapCamera(centerCoordinate: region.center,
                                           distance: max(600, region.span.latitudeDelta * 111_000 * 1.6),
                                           pitch: map3D ? 55 : 0))
            }
        }
        .onChange(of: model.screen) { old, new in
            // back home after looking up a stop or line (it worked): the moment to ask for a rating,
            // never while an alert or a followed bus is on
            if new == .home, old != .home, Flags.on(.ratingPrompt), RatingPrompt.due, model.watches.isEmpty, model.pinned == nil {
                RatingPrompt.asked()
                Task { try? await Task.sleep(for: .seconds(1.5)); requestReview() }
            }
            // a line takes over the map; leaving it puts the map back where it was
            if case .line = new { if case .line = old {} else { beforeLine = visibleRegion }; return }
            guard case .line = old else { return }
            fittedLine = nil
            if let r = beforeLine { withAnimation(.easeInOut(duration: 0.5)) { camera = .region(r) } }
            beforeLine = nil
        }
        .onChange(of: model.screen) { _, new in
            guard case .station(let id) = new, let st = Rail.shared?.stations[id] else { return }
            let exits = StationExit.at(id)
            guard !exits.isEmpty else { return }
            let lats = exits.map(\.lat) + [st.lat], lons = exits.map(\.lon) + [st.lon]
            let span = max(0.0025, (lats.max()! - lats.min()!) * 2.2, (lons.max()! - lons.min()!) * 2.2)
            withAnimation(.smooth(duration: 0.8)) {
                camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2 - span * 0.3, longitude: (lons.min()! + lons.max()!) / 2),
                                                    span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
            }
        }
        .modifier(StationCamera(model: model, camera: $camera))
        .onChange(of: model.homeTab) { if model.homeTab == .favourites { Task { await model.loadFavourites() } } }
        .onChange(of: model.userLocation?.latitude) {
            // first fix only: centre on you and list the stops around you (later fixes don't move the map)
            guard let c = model.userLocation, model.screen == .home, !model.centredOnUser else { return }
            model.centredOnUser = true
            withAnimation { camera = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))) }
            Task { await model.loadStops(near: c, force: true) }
        }
    }

    /// The custom panel's layout (systemSheet off).
    private func customHome(_ geo: GeometryProxy) -> some View {
        ZStack(alignment: .bottom) {
            map
            NativeTabs(model: model, panel: panel)  // under the map buttons, which stay tappable
            VStack(spacing: 8) {
                topArea.overlay(alignment: .top) { zoomHintView }  // outside the bars' fade
                Spacer()
                mapButtons
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonsHeight = $0 }
                PanelSlot(model: model, panel: panel, full: fullHeight(geo))
            }
            .padding(.horizontal, Style.panelInset)
            .padding(.top, 4)                  // right under the status bar
            .padding(.bottom, Style.panelInset) // the panel hugs the screen's bottom corners
            .ignoresSafeArea(.container, edges: .bottom)  // measured from the screen edge, not the home indicator
        }
    }

    /// systemSheet: the map, one TabView (its bar the Find My pill) and iOS's sheet growing out of the bar.
    @ViewBuilder private func nativeHome(_ geo: GeometryProxy) -> some View {
        let _ = DispatchQueue.main.async { if bottomInset != geo.safeAreaInsets.bottom, geo.safeAreaInsets.bottom > 0 { bottomInset = geo.safeAreaInsets.bottom } }
        // the sheet's tallest: under the bars and map buttons, so it never reaches iOS's large detent (opaque)
        let full = max(420, geo.size.height + geo.safeAreaInsets.bottom - 4 - topHeight - buttonsHeight - 8 * 3)
        ZStack(alignment: .bottom) {
            map
            if #available(iOS 26, *) {
                NativeTabBar(model: model, hidden: sheetShown && !model.searchActive, source: tabsNS) {
                    Task {
                        for _ in 0..<20 where panel.sheetTop != nil { try? await Task.sleep(for: .milliseconds(50)) }
                        detent = .height(360); sheetShown = true
                    }
                }
            }
            VStack(spacing: 8) {
                topArea.overlay(alignment: .top) { zoomHintView }
                Spacer()
                PanelReader(panel: panel) { p in
                    mapButtons
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonsHeight = $0 }
                        // they sit on the sheet's top edge wherever it is, or on the tab bar when folded
                        .padding(.bottom, buttonsLift(full: full))
                        .animation(.spring(response: 0.42, dampingFraction: 0.9), value: buttonsLift(full: full))
                }
            }
            .padding(.horizontal, Style.panelInset)
            .padding(.top, 4)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .sheet(isPresented: sheetBinding) {
            if #available(iOS 26, *) { NativeSheet(model: model, panel: panel, detent: $detent, full: full, source: tabsNS, showDebug: $showDebug) }
        }
    }

    /// How high the map buttons sit: on the sheet's top at its size, or on the tab bar when folded.
    private func buttonsLift(full: CGFloat) -> CGFloat {
        guard sheetShown && !model.searchActive else { return 96 }
        return (detent == .height(full) ? full : 360) + bottomInset + 10
    }
    @State private var bottomInset: CGFloat = 34

    private var sideMenu: some View {
        SideMenu(open: $menuOpen, onMetroMap: { model.showMetroMap = true }, onSettings: { model.showSettings = true }, onTrip: { model.showTrip = true }, onPlace: { model.takeMe(to: $0) }, trips: Flags.on(.savedTrips) ? model.savedTrips : [], onSavedTrip: { t in model.searchActive = false; model.pendingTrip = t; model.showTrip = true }, onDebug: { showDebug = true })
    }

    /// The search bar, the results that drop down from it, and the recent-stop chips. The bar slides
    /// away as the panel goes down to the strip (the Mac app's map focus); while searching it stays.
    private var topArea: some View {
        VStack(spacing: 8) {
            TopBar(text: $model.searchText, searching: $model.searchActive, refreshing: refreshing, onRefresh: { Task { await refresh() } },
                   onMenu: { menuOpen = true })
            if showResults {
                SearchResults(model: model)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if showRecentSearches {
                RecentSearchList(model: model)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if showChips {
                // two "SYNTAGMA"s (one each side of the road) were told apart by nothing: add their stop number
                let titles = model.recents.map(\.title)
                RecentChips(stops: model.recents.map { s in titles.filter { $0 == s.title }.count > 1 ? "\(s.title) · \(s.id)" : s.title }) { i in model.open(model.recents[i]) }
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 1), value: showResults)
        .animation(.spring(response: 0.32, dampingFraction: 1), value: showRecentSearches)
        .modifier(BarsFollowPanel(panel: panel, searching: model.searchActive || systemSheet))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
    }

    /// "Zoom in to see bus stops": just under the bars, and up near the top as they slide away
    /// (it moves with the panel's height, so it follows the drag and the snap frame by frame).
    private var zoomHintView: some View {
        Group {
            if zoomHint {
                Text("Zoom in to see bus stops")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glass(Capsule(), interactive: false)
                    .transition(.opacity)
            }
        }
        .modifier(HintFollowsPanel(panel: panel, below: topHeight))
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: zoomHint)
    }

    private var showResults: Bool {
        model.searchActive && !model.searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var showRecentSearches: Bool {
        Flags.on(.recents) && model.searchActive && model.searchText.trimmingCharacters(in: .whitespaces).isEmpty && !model.recentSearches.isEmpty
    }

    private var showChips: Bool {
        model.screen == .home && !model.recents.isEmpty && model.searchText.isEmpty && showRecents && !model.searchActive
    }

    /// Expand the map and Locate Me, on the right above the panel (hidden while searching).
    private var mapButtons: some View {
        HStack {
            Spacer()
            GlassGroup { VStack(spacing: 10) {
                if systemSheet {
                    RoundButton(symbol: sheetShown ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                                help: "Expand the map") {
                        if sheetShown { fold() } else { detent = .height(360); sheetShown = true }
                    }
                } else {
                PanelReader(panel: panel) { p in
                let folded = p.height <= 66
                RoundButton(symbol: folded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            help: "Expand the map") {
                    withAnimation(.spring(response: 0.36, dampingFraction: 1)) { p.height = p.height <= 66 ? 360 : 66 }
                }
                }
                }
                RoundButton(symbol: "location", help: "Locate Me") { locate() }
                layersButton
            } }
            .opacity(model.searchActive ? 0 : 1)
            .animation(.spring(response: 0.36, dampingFraction: 1), value: model.searchActive)
        }
    }

    /// What the map shows: bus stops, live buses, metro, tram (each can be hidden).
    private var layersButton: some View {
        Menu {
            Toggle(isOn: $showStops) { Label("Bus Stops", systemImage: "bus") }
            Toggle(isOn: $showBuses) { Label("Live Buses", systemImage: "dot.radiowaves.left.and.right") }
            Toggle(isOn: $showMetro) { Label("Metro", systemImage: "tram.fill.tunnel") }
            Toggle(isOn: $showTram) { Label("Tram", systemImage: "tram.fill") }
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.scaled(15, .medium))
                .frame(width: Style.roundButton, height: Style.roundButton)
                .contentShape(Circle())
        }
        #if os(iOS)
        .menuActionDismissBehavior(.disabled)  // flip several at once
        #endif
        .buttonStyle(.plain)
        .glass(Circle())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel("Map Layers")
    }

    /// 0 with the panel at the strip, 1 from the normal height up.

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            if case .line = model.screen, let d = model.lineDetail, let vid = model.variantID, let v = d.variants[vid] {
                // the route on the roads, with a white casing (map.html's route-casing + route-line)
                let coords = v.shape.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
                MapPolyline(coordinates: coords).stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: coords).stroke(Color(red: 0.09, green: 0.47, blue: 1.0),
                                                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                ForEach(v.stops, id: \.self) { sid in
                    if let st = d.stops[sid] {
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: st.lat, longitude: st.lon)) {
                            let sel = sid == model.lineStop
                            Circle().fill(sel ? Color.orange : Color(red: 0.09, green: 0.47, blue: 1.0))
                                .frame(width: sel ? 15 : 10, height: sel ? 15 : 10)
                                .overlay(Circle().stroke(.white, lineWidth: sel ? 3 : 2))
                                .frame(width: 44, height: 44).contentShape(Circle())  // easier to hit than the 10 pt dot
                                .onTapGesture { model.lineStop = sid }
                                .accessibilityLabel(st.name)
                                .accessibilityAddTraits(sel ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                ForEach(showBuses ? model.vehicles : []) { b in
                    Annotation("", coordinate: model.drawn[b.id] ?? CLLocationCoordinate2D(latitude: b.latitude, longitude: b.longitude)) {
                        BusMarker(bearing: b.bearing, faded: (b.positionAt.map { Date().timeIntervalSince($0) > 120 } ?? false),
                                  pinned: model.pinned == b.id, fix: b.positionAt)
                            .frame(width: 44, height: 44).contentShape(Circle())
                            .accessibilityElement(children: .ignore)
                            .onTapGesture { model.pinned = model.pinned == b.id ? nil : b.id }
                            .accessibilityLabel(Text("Bus \(b.id)"))
                            .accessibilityValue(model.spokenArrival(of: b))
                            .accessibilityHint(model.pinned == b.id ? Text("Stop following") : Text("Follow this bus"))
                            .accessibilityAddTraits(model.pinned == b.id ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
            if case .stop(let stop) = model.screen {
                // the buses on their way to this stop, labelled with their line; tap opens it, following the bus
                ForEach(showBuses ? model.stopBuses : [], id: \.vehicle.id) { b in
                    Annotation("", coordinate: model.drawn[b.vehicle.id] ?? CLLocationCoordinate2D(latitude: b.vehicle.latitude, longitude: b.vehicle.longitude)) {
                        BusMarker(bearing: b.vehicle.bearing, label: b.line, fix: b.vehicle.positionAt)
                            .frame(width: 44, height: 44).contentShape(Circle())
                            .accessibilityElement(children: .ignore)
                            .onTapGesture { model.pendingPin = b.vehicle.id; model.openLine(b.line, at: stop) }
                            .accessibilityLabel(Text("Line \(b.line) bus"))
                            .accessibilityHint(Text("Opens the line and follows this bus"))
                            .accessibilityAddTraits(.isButton)
                    }
                }
            }
            if let rail = Rail.shared, showMetro || showTram || isStation {
                switch model.screen {
                case .home, .station:
                    RailMapLayer(rail: rail, selected: selectedStation,
                                 stations: (visibleRegion?.span.latitudeDelta ?? 0) <= 0.08,
                                 kinds: Set((showMetro ? ["metro"] : []) + (showTram ? ["tram"] : []))) { id in withAnimation { model.openStation(id) } }
                default: EmptyMapContent()
                }
            }
            // a station's entrances: green for step-free (lift or ramp), named when zoomed in
            if case .station(let sid) = model.screen {
                let close = (visibleRegion?.span.latitudeDelta ?? 1) <= 0.006
                ForEach(StationLift.onMap(sid)) { l in
                    Annotation(close ? l.shown : "", coordinate: l.coord) {
                        LiftPin().accessibilityLabel(Text("Lift \(l.shown)"))
                    }
                }
                ForEach(StationExit.at(sid)) { e in
                    Annotation(close ? e.shown : "", coordinate: e.coord) {
                        ExitPin(stepFree: e.stepFree)
                            .accessibilityLabel(Text(e.stepFree ? "Step-free entrance \(e.shown)" : "Entrance \(e.shown)"))
                    }
                }
            }
            // zoomed in to a few streets: each stop's name under its pin (MapKit keeps them from overlapping)
            // (a little closer than MapKit's own labels needed: these don't move out of each other's way)
            let named = Flags.on(.mapStopNames) && (visibleRegion?.span.latitudeDelta ?? 1) <= 0.005
            ForEach(shownStops) { stop in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: stop.latitude, longitude: stop.longitude)) {
                    let selected = model.screen == .stop(stop)
                    StopPin(selected: selected, favourite: model.isFavourite(stop) ? Color(hex: favColor) : nil)
                        // the name in a small glass capsule just under the stop (the pin's foot is the
                        // annotation's centre; an overlay keeps the pin where it was)
                        .overlay(alignment: .center) {
                            if named {
                                StopNameTag(name: stop.title).offset(y: 12)
                                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .top)))
                            }
                        }
                        .animation(.smooth(duration: 0.2), value: named)
                        .accessibilityElement(children: .ignore)
                        .onTapGesture { model.open(stop) }
                        .accessibilityLabel(Text("Stop \(stop.title)"))
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .mapStyle(.standard(elevation: map3D ? .realistic : .flat, pointsOfInterest: .excludingAll))
        .mapControls { }  // no zoom or compass buttons, like the Mac app
        // a fixed inset (the slim strip's height), not the panel's: changing the map's safe area on every
        // animation frame made Apple Maps re-centre continuously, so the whole map jiggled
        .safeAreaPadding(.bottom, 66 + Style.panelInset * 2)
        .onMapCameraChange(frequency: .onEnd) { ctx in
            visibleRegion = ctx.region
            regionStops = model.stops(in: ctx.region)
            // zoomed far out, the nearby list stays around you rather than following the map
            let far = ctx.region.span.latitudeDelta > Model.stopsMaxSpan
            let centre = far ? (model.userLocation ?? ctx.region.center) : ctx.region.center
            // before the map has moved to your first fix, its starting region (central Athens) isn't where you are
            let settling = model.userLocation != nil && !model.centredOnUser
            if model.screen == .home && !settling { fittedLine = nil; Task { await model.loadStops(near: centre) } }
        }
        .ignoresSafeArea()
    }

    /// Faint hint when the map is zoomed too far out for stop pins.
    private var zoomHint: Bool {
        model.screen == .home && model.homeTab != .favourites && showStops && !model.searchActive
            && (visibleRegion?.span.latitudeDelta ?? 0) > Model.stopsMaxSpan
    }

    private var isStation: Bool { if case .station = model.screen { true } else { false } }
    private var selectedStation: String? { if case .station(let id) = model.screen { id } else { nil } }

    private var shownStops: [Stop] {
        switch model.screen {
        case .home:
            if model.homeTab == .favourites { return model.favourites }
            guard showStops else { return [] }
            // zoomed far out the pins would cover the city: only your favourites until you zoom in
            guard (visibleRegion?.span.latitudeDelta ?? 0) <= Model.stopsMaxSpan else { return model.favourites }
            // every stop on screen, plus the nearby list's (OASA's, with street names) where they're missing
            let ids = Set(regionStops.map(\.id))
            let all = regionStops + model.stops.filter { !ids.contains($0.id) }
            // favourites last, so their pins sit on top of the others
            return all.filter { !model.isFavourite($0) } + model.favourites
        case .stop(let s): return [s]
        case .line, .station: return []
        }
    }

    private func locate() {
        guard let c = model.userLocation else { return }
        withAnimation { camera = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))) }
    }

    /// ↻ fetches whatever is on screen again: nearby stops, a stop's lines, or a line's buses (it only
    /// handled the stop screen before, so on home and line views it did nothing).
    /// The ↻ spins while it works, at least one turn, so a fast answer still shows something happened.
    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        async let minimum: Void = { try? await Task.sleep(for: .milliseconds(700)) }()
        await model.retry()
        await minimum
        refreshing = false
    }
}

/// A live bus: green dot with a white ring and a heading arrow; faded when its fix is old.
struct BusMarker: View {
    let bearing: Double?
    var faded = false
    var label: String? = nil
    var pinned = false
    /// The GPS fix time: a new one sends a ring rippling out (the Mac app's ping).
    var fix: Date? = nil
    @State private var ripple = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Color(red: 0.10, green: 0.53, blue: 0.33), lineWidth: 2)
                .frame(width: 27, height: 27)
                .scaleEffect(ripple ? 2.4 : 1).opacity(ripple ? 0 : 0.8)
            if let b = bearing {
                Image(systemName: "arrowtriangle.up.fill").font(.scaled(10)).foregroundStyle(Color(red: 0.10, green: 0.53, blue: 0.33))
                    .offset(y: -18).rotationEffect(.degrees(b))
            }
            Group {
                if let label { Text(label).font(.scaled(10, .bold)).minimumScaleFactor(0.6) }
                else { Image(systemName: "bus.fill").font(.scaled(12)) }
            }
            .foregroundStyle(.white)
            .frame(width: 27, height: 27)
            .modifier(BusGlass())
            .overlay(Circle().stroke(pinned ? Color.orange : .white, lineWidth: 2))
            .background(Circle().fill(Color.orange.opacity(pinned ? 0.4 : 0)).frame(width: 37, height: 37))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        }
        .opacity(faded ? 0.45 : 1)
        .dynamicTypeSize(...DynamicTypeSize.large)  // a map marker keeps its size (big ones covered the route)
        .animation(.easeInOut(duration: 1.5), value: bearing)
        .onChange(of: fix) {
            ripple = false
            guard !reduceMotion, !LowPower.shared.on else { return }
            withAnimation(.easeOut(duration: 1.2)) { ripple = true }
        }
    }
}

extension View {
    /// Full-screen on iPhone, a sheet on Mac.
    @ViewBuilder func fullScreenCoverOrSheet<C: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}

/// A bus-stop pin: a small rounded sign with a bus, on a short stem; orange and larger when selected.
/// A stop's name on the map: small, in a glass capsule (Liquid Glass when that's on).
struct StopNameTag: View {
    let name: String
    var body: some View {
        Text(name)
            .font(.system(size: 9, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .glass(Capsule(), interactive: false)
            .fixedSize()
            .accessibilityHidden(true)  // the pin already says "Stop …"
    }
}

struct StopPin: View {
    var selected = false
    /// A favourite's colour (Settings → Favourite Stops); nil for the usual blue.
    var favourite: Color? = nil
    var body: some View {
        let tint = selected ? Color.orange : favourite ?? Color(red: 0.09, green: 0.47, blue: 1.0)
        let size: CGFloat = selected ? 30 : 22
        VStack(spacing: 0) {
            Image(systemName: "bus.fill")
                .font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .modifier(TintedGlass(color: tint, radius: size * 0.3))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(.white.opacity(Flags.on(.liquidGlass) ? 0.8 : 1), lineWidth: Flags.on(.liquidGlass) ? 1 : 1.5))
            Rectangle().fill(tint).frame(width: 2, height: selected ? 8 : 5)
        }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        .frame(width: 44, height: 48).contentShape(Rectangle())  // a finger-sized tap area around the sign (alone it is 22 pt)
        .offset(y: -(size + (selected ? 8 : 5)) / 2)  // the stem's foot is on the stop
        .animation(.smooth(duration: 0.25), value: selected)
    }
}

/// Links from outside (quick actions, Siri, Spotlight, busmakro:// URLs) followed in the model, and
/// the quick actions and Spotlight kept in step with your stops. (A modifier of its own: in the main
/// body it made the expression too big for the compiler.)
struct LinkHandling: ViewModifier {
    let model: Model
    let links: Links
    @Binding var menuOpen: Bool

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in if let link = AppLink(url: url) { links.pending = link } }
            .onContinueUserActivity(CSSearchableItemActionType) { a in if let link = SpotlightStops.link(a) { links.pending = link } }
            // a shared https://tassosmak.github.io/b/… link can come as a web-browsing activity, not a URL
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in if let url = a.webpageURL, let link = AppLink(url: url) { links.pending = link } }
            .onChange(of: links.pending) {
                guard let link = links.pending else { return }
                links.pending = nil
                menuOpen = false
                Task { await model.follow(link) }
            }
            .onChange(of: model.favourites, initial: true) {
                SpotlightStops.index(favourites: model.favourites, recents: model.recents)
                #if os(iOS)
                QuickActions.update(favourites: model.favourites, places: SavedPlace.allCases.filter { model[place: $0] != nil })
                WidgetFavourites.save(model.favourites.map { .init(id: $0.id, title: $0.title) })
                WidgetCenter.shared.reloadTimelines(ofKind: "NextBuses")
                #endif
            }
            .onChange(of: model.recents) { SpotlightStops.index(favourites: model.favourites, recents: model.recents) }
            #if os(iOS)
            .onChange(of: [model.home?.name, model.work?.name]) {
                QuickActions.update(favourites: model.favourites, places: SavedPlace.allCases.filter { model[place: $0] != nil })
            }
            #endif
            #if os(iOS)
            .onChange(of: model.nicknames) {  // a renamed favourite shows its new name on the widget
                WidgetFavourites.save(model.favourites.map { .init(id: $0.id, title: $0.title) })
                WidgetCenter.shared.reloadTimelines(ofKind: "NextBuses")
            }
            #endif
    }
}

@Observable final class Panel {
    var height: CGFloat = 360
    /// systemSheet: the top of iOS's sheet on screen (global), nil while it's folded into the tab bar.
    var sheetTop: CGFloat?
    /// 1 with the panel up, 0 down at the slim strip: the top bars slide away in between.
    var barShown: Double { min(1, max(0, (height - 66) / (360 - 66))) }
}

/// Reads the panel's height in its own body, so only this part redraws while it's dragged.
struct PanelReader<Content: View>: View {
    let panel: Panel
    @ViewBuilder var content: (Panel) -> Content
    var body: some View { content(panel) }
}

/// The search bar and chips fade and rise as the panel goes down (they stay while searching).
struct BarsFollowPanel: ViewModifier {
    let panel: Panel, searching: Bool
    func body(content: Content) -> some View {
        content
            .opacity(searching ? 1 : panel.barShown)
            .offset(y: searching ? 0 : (panel.barShown - 1) * 40)
            .allowsHitTesting(searching || panel.barShown > 0.5)
    }
}

/// The zoom hint sits under the bars, and rises with them.
struct HintFollowsPanel: ViewModifier {
    let panel: Panel, below: CGFloat
    func body(content: Content) -> some View { content.offset(y: 6 + panel.barShown * (below + 2)) }
}

/// The map goes to a station's entrances when it opens, and to one picked in its list.
private struct StationCamera: ViewModifier {
    @Bindable var model: Model
    @Binding var camera: MapCameraPosition
    func body(content: Content) -> some View {
        content
            .onChange(of: model.mapFocus?.latitude) {
                guard let c = model.mapFocus else { return }
                withAnimation(.smooth(duration: 0.7)) { camera = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.0015, longitudeDelta: 0.0015))) }
                model.mapFocus = nil
            }
    }
}

/// The app's other sheets (a modifier of its own, to keep the main body small enough for the compiler).
struct Presenters: ViewModifier {
    @Bindable var model: Model
    @Binding var showDebug: Bool
    /// False where another presenter is on top (iOS's sheet with the systemSheet flag presents them instead).
    var active = true
    private func gate(_ b: Binding<Bool>) -> Binding<Bool> {
        let on = active
        return Binding(get: { on && b.wrappedValue }, set: { if on { b.wrappedValue = $0 } })
    }
    func body(content: Content) -> some View {
        content
            .fullScreenCoverOrSheet(isPresented: gate($model.showMetroMap)) { MetroMapView() }
            .sheet(isPresented: gate($model.showLineBrowser)) { LineBrowser(model: model) }
            .sheet(isPresented: gate($model.showNotices)) { NoticesSheet(model: model) }
            .sheet(isPresented: gate($model.showSettings)) { SettingsView(model: model) }
            .sheet(isPresented: gate($model.showTrip)) { TripView(model: model) }
            .sheet(isPresented: gate($showDebug)) { DebugView(model: model) }
            .fullScreenCoverOrSheet(isPresented: gate($model.showWelcome)) {
                Onboarding(model: model) {
                    UserDefaults.standard.set(true, forKey: "onboarded")
                    model.showWelcome = false
                    model.askLocation()
                }
            }
    }
}

/// A live bus's disc: green tinted glass with Liquid Glass, flat green otherwise (#198754).
struct BusGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let green = Color(red: 0.10, green: 0.53, blue: 0.33)
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass), !solid, contrast != .increased {
            content.glassEffect(.regular.tint(green.opacity(0.9)), in: Circle())
        } else {
            content.background(green, in: Circle())
        }
    }
}

/// The nativeTabBar test: iOS's own tab bar (the Find My pill) over the map while the panel is folded
/// at home. The tabs hold nothing: the map behind is shared; picking one opens the panel on it.
struct NativeTabs: View {
    @Bindable var model: Model
    let panel: Panel
    /// A tab's page: nothing, see-through (the shared map shows behind the bar).
    static var page: some View {
        Color.clear.allowsHitTesting(false).background(SeeThrough())
    }
    var body: some View {
        PanelReader(panel: panel) { p in
            if #available(iOS 26, *), Flags.on(.nativeTabBar), model.screen == .home, !model.searchActive, p.height <= 66 {
                TabView(selection: Binding(get: { model.homeTab }, set: { tab in
                    model.homeTab = tab
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { p.height = 360 }
                })) {
                    Tab("Nearby", systemImage: "location.fill", value: Model.HomeTab.nearby) { Self.page }
                    Tab("Favourites", systemImage: "star.fill", value: Model.HomeTab.favourites) { Self.page }
                }
                // only the bar's strip at the bottom: the map above stays the map
                .frame(height: 110)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.container, edges: .bottom)
                // the pill grows out of the folding panel and back into it
                .transition(.asymmetric(
                    // appears once the panel has mostly shrunk, disappears as it starts to grow: they crossfade
                    insertion: .scale(scale: 2.2, anchor: .bottom).combined(with: .opacity).animation(.spring(response: 0.7, dampingFraction: 0.86).delay(0.12)),
                    removal: .scale(scale: 2.2, anchor: .bottom).combined(with: .opacity).animation(.spring(response: 0.5, dampingFraction: 0.9))))
            }
        }
        .animation(.spring(response: 0.7, dampingFraction: 0.86), value: panel.height <= 66)
    }
}

/// The panel in its place (its own view: inline, the main body was too big for the compiler).
/// While searching it steps aside for the keyboard and results; folded at home with the native tab
/// bar, it gives way to the bar.
struct PanelSlot: View {
    @Bindable var model: Model
    let panel: Panel
    let full: CGFloat
    var body: some View {
        PanelReader(panel: panel) { p in
            let bar = Flags.on(.nativeTabBar) && model.screen == .home && p.height <= 66
            let away = model.searchActive || bar
            Sheet(model: model, height: Bindable(p).height, range: 66...full)
                // searching: it slides away; giving way to the tab bar: it shrinks into the pill (and grows out of it)
                .scaleEffect(x: bar ? 0.42 : 1, y: bar ? 0.8 : 1, anchor: .bottom)
                .offset(y: model.searchActive ? p.height + 40 : 0)
                .opacity(away ? 0 : 1)
                .allowsHitTesting(!away)
                .animation(.spring(response: 0.7, dampingFraction: 0.86), value: away)  // slow enough to read as one handing over to the other
                // a stop, line or station opened (a pin on the map) with the panel folded: it comes up to show it
                .onChange(of: model.screen) { _, s in
                    if s != .home, p.height <= 66 { withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { p.height = 360 } }
                }
        }
    }
}

/// Clears the white the tab view's page controllers paint, so the map behind shows through.
private struct SeeThrough: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        DispatchQueue.main.async {
            var p = v.superview
            while let view = p { view.backgroundColor = .clear; p = view.superview; if view is UIWindow { break } }
        }
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// systemSheet: iOS's tab bar, the one TabView of the home screen. Its pages are see-through: the map
/// behind is shared by both tabs. Picking a tab grows the sheet out of the bar.
@available(iOS 26, *)
struct NativeTabBar: View {
    @Bindable var model: Model
    /// The sheet is up and covers it.
    let hidden: Bool
    let source: Namespace.ID
    let onPick: () -> Void
    @State private var pillCentre: CGFloat = 200
    var body: some View {
        TabView(selection: Binding(get: { model.homeTab }, set: { tab in model.homeTab = tab; onPick() })) {
            Tab("Nearby", systemImage: "location.fill", value: Model.HomeTab.nearby) { NativeTabs.page }
            Tab("Favourites", systemImage: "star.fill", value: Model.HomeTab.favourites) { NativeTabs.page }
        }
        // only the bar's strip at the bottom: the map above stays the map
        .frame(height: 110)
        .simultaneousGesture(SpatialTapGesture().onEnded { t in
            if !hidden, t.location.y > 40, abs(t.location.x - pillCentre) < 150 { onPick() }
        })
        .onGeometryChange(for: CGFloat.self) { $0.size.width / 2 } action: { pillCentre = $0 }
        .matchedTransitionSource(id: "tabs", in: source)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(.container, edges: .bottom)
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(!hidden)
        .animation(hidden ? .smooth(duration: 0.25) : .easeOut(duration: 0.12), value: hidden)
    }
}

/// systemSheet: the panel inside iOS's sheet. Detents are heights under the map buttons, never
/// .large, so it stays Liquid Glass; its top is reported for the map buttons to sit on.
@available(iOS 26, *)
struct NativeSheet: View {
    @Bindable var model: Model
    let panel: Panel
    @Binding var detent: PresentationDetent
    let full: CGFloat
    let source: Namespace.ID
    @Binding var showDebug: Bool
    var body: some View {
        Sheet(model: model, height: .constant(.infinity), range: 66...full, system: true)
            .presentationDetents([.height(360), .height(full)], selection: $detent)
            .presentationBackgroundInteraction(.enabled)
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.scrolls)
            .navigationTransition(.zoom(sourceID: "tabs", in: source))
            // the app's other sheets come from here, the top of the stack (from the screen behind they couldn't)
            .modifier(Presenters(model: model, showDebug: $showDebug))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
                let jump = abs((panel.sheetTop ?? top) - top) > 30
                withAnimation(jump ? .smooth(duration: 0.35) : nil) {
                    panel.sheetTop = top
                    panel.height = 360  // the search bar and chips show while the sheet is up
                }
            }
            .onAppear { panel.height = 360 }
            .onDisappear { withAnimation(.smooth(duration: 0.35)) { panel.sheetTop = nil; panel.height = 66 } }
    }
}

/// Shows its content in a window of its own over everything, iOS's sheets included (the side menu
/// must open above the sheet, which an overlay can't). The window is there only while shown.
@Observable final class OverlayBox { var shown = false }

private struct OverlayRoot<C: View>: View {
    let box: OverlayBox
    let content: (Bool) -> C
    var body: some View { content(box.shown) }
}

struct WindowOverlay<C: View>: UIViewRepresentable {
    let shown: Bool
    let style: String
    @ViewBuilder var content: () -> C

    final class Coordinator { var window: UIWindow?; let box = OverlayBox(); var shown = false }
    func makeCoordinator() -> Coordinator { Coordinator() }
    /// Makes the window as soon as this is on screen, so the first ☰ tap already finds it there.
    final class Anchor: UIView {
        var onWindow: () -> Void = {}
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { onWindow() } }
    }
    func makeUIView(context: Context) -> UIView { Anchor() }

    func updateUIView(_ view: UIView, context: Context) {
        let c = context.coordinator
        let changed = c.shown != shown
        c.shown = shown
        let content = content
        let make = {
            if c.window == nil, let scene = view.window?.windowScene {
                let host = UIHostingController(rootView: OverlayRoot(box: c.box) { _ in content() })
                host.view.backgroundColor = .clear
                let w = UIWindow(windowScene: scene)
                w.windowLevel = .normal + 1
                w.backgroundColor = .clear
                w.rootViewController = host
                w.isHidden = true
                c.window = w
            }
        }
        (view as? Anchor)?.onWindow = make
        guard changed else { return }
        let style = style
        DispatchQueue.main.async {
            make()
            c.window?.overrideUserInterfaceStyle = style == "light" ? .light : style == "dark" ? .dark : .unspecified
            if shown {
                c.window?.isHidden = false
                DispatchQueue.main.async { if c.shown { c.box.shown = true } }  // then it slides in
            } else {
                c.box.shown = false  // slides away
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if !c.shown { c.window?.isHidden = true } }
            }
        }
    }
}

/// The side menu: over the screen, or (systemSheet) in a window of its own above iOS's sheet.
struct MenuHost: ViewModifier {
    let above: Bool, open: Bool, style: String
    let menu: AnyView
    func body(content: Content) -> some View {
        if above {
            content.background { WindowOverlay(shown: open, style: style) { menu } }
        } else {
            content.overlay { menu }
        }
    }
}
