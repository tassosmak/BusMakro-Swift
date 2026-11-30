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
    @State private var refreshTask: Task<Void, Never>?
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
    @AppStorage(BusButtonStyle.key) private var busStyleStored = BusButtonStyle.shipped.rawValue
    /// Debug: the try-out chosen in Debug → Looks; releases: the shipped one (a value left from Debug never leaks in).
    private var busStyleRaw: String {
        #if DEBUG
        busStyleStored
        #else
        BusButtonStyle.shipped.rawValue
        #endif
    }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// VoiceOver can't pull the list to refresh: with it on, refresh keeps its button and the bus goes in the tabs.
    private var busStyle: String { voiceOver && busStyleRaw == BusButtonStyle.topRight.rawValue ? BusButtonStyle.tab.rawValue : busStyleRaw }
    // map layers (the layers button, or Settings)
    @AppStorage("showStops") private var showStops = true
    @AppStorage("favColor") private var favColor = Style.favouriteColor
    @AppStorage("showBuses") private var showBuses = true
    @AppStorage("showMetro") private var showMetro = true
    @AppStorage("showTram") private var showTram = true
    @AppStorage("showSuburban") private var showSuburban = true
    /// Hellenic Train's trains with a position now (the Proastiakos layer).
    @State private var trains: [SuburbanTrain] = []
    /// A long press on the map: the pin, its name, and the "Plan a Trip Here" question.
    @State private var droppedPin: CLLocationCoordinate2D?
    @State private var droppedName = ""
    @State private var showDropped = false
    @State private var camera: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: City.current.center.lat, longitude: City.current.center.lon),  // Syntagma (or the city's centre)
        span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))

    /// The map buttons, measured (the bars above are `topHeight`): the full panel fills what they leave.
    @State private var buttonsHeight: CGFloat = 150

    /// The tallest the panel can be and still end on screen: a fixed "screen minus 120" was taller
    /// than the room under the map buttons, so the full panel ran off the bottom and its last rows
    /// could never be scrolled to.
    private func fullHeight(_ geo: GeometryProxy) -> CGFloat {
        let room = geo.size.height + geo.safeAreaInsets.bottom - 4 - Style.panelInset - topHeight - buttonsHeight - 8 * 2
        return max(360, min(geo.size.height - 120, room))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                map.accessibilitySortPriority(-1)  // VoiceOver: the search, panel and buttons first, the map's pins last
                NativeTabs(model: model, panel: panel)  // under the map buttons, which stay tappable
                if Self.isWide(geo) {
                    wideLayout(geo)
                } else {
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
                .accessibilitySortPriority(1)
                }
            }
            .accessibilityElement(children: .contain)
        }
        .overlay { SideMenu(open: $menuOpen, onMetroMap: { model.showMetroMap = true }, onSettings: { model.showSettings = true }, onTrip: { model.showTrip = true }, onPlace: { model.takeMe(to: $0) }, trips: model.savedTrips, onSavedTrip: { t in model.searchActive = false; model.pendingTrip = t; model.showTrip = true }, onDebug: { showDebug = true }, onNotices: { model.showNotices = true }, notices: model.badgeAlerts.count) }
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(Style.board ? .dark : mapStyle == "light" ? .light : mapStyle == "dark" ? .dark : nil)  // the departure board is dark ink
        .modifier(Presenters(model: model, showDebug: $showDebug))
        .onChange(of: model.stopIndex == nil) { if let r = visibleRegion { regionStops = model.stops(in: r) } }
        .task {
            #if os(iOS)
            WatchSync.shared.model = model  // the alerts and the followed trip, for the Watch
            #endif
            if let link = links.pending { links.pending = nil; Task { await model.follow(link) } }  // launched from a quick action
            #if DEBUG
            if CommandLine.arguments.contains("-testLiveActivity") { DebugView.testActivity() }
            if CommandLine.arguments.contains("-testTripActivity") { TripLive.test() }  // the simulator, without tapping through Debug
            #endif
            model.warmCache()  // favourites and usual stops kept on the phone (once a day, in the background)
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
            guard case .line(let lineID, _) = model.screen, fittedLine != lineID, let d = model.lineScreen.detail,
                  let vid = model.variantID, let shape = d.variants[vid]?.shape, !shape.isEmpty else { return }
            fittedLine = lineID
            let lats = shape.map { $0[0] }, lons = shape.map { $0[1] }
            let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
            // extra room south for the panel, which covers the lower part of the map
            let span = MKCoordinateSpan(latitudeDelta: (lats.max()! - lats.min()!) * 2.2, longitudeDelta: (lons.max()! - lons.min()!) * 1.3)
            withAnimation { camera = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: center.latitude - span.latitudeDelta * 0.2, longitude: center.longitude), span: span)) }
        }
        .background { FollowPinned(model: model, camera: $camera, followedAt: $followedAt, map3D: map3D) }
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
            if new == .home, old != .home, RatingPrompt.due, model.watches.isEmpty, model.pinned == nil {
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
            // a stop off the map (from search, a link, a widget, Siri): the map glides to it, at the same
            // zoom, a little above centre so the panel doesn't cover it; one already in view stays put
            if case .stop(let stop) = new, let r = visibleRegion {
                let c = CLLocationCoordinate2D(latitude: stop.latitude, longitude: stop.longitude)
                let la = r.span.latitudeDelta, lo = r.span.longitudeDelta
                // the part of the map above the panel: the top 60%
                let inView = abs(c.longitude - r.center.longitude) < lo * 0.45
                    && c.latitude < r.center.latitude + la * 0.45 && c.latitude > r.center.latitude - la * 0.1
                if !inView {
                    let span = MKCoordinateSpan(latitudeDelta: min(la, 0.03), longitudeDelta: min(lo, 0.03 * lo / max(la, 0.0001)))
                    withAnimation(.smooth(duration: 0.8)) {
                        camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.latitude - span.latitudeDelta * 0.25, longitude: c.longitude), span: span))
                    }
                }
                return
            }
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
            // the first launch: the city you're in (Thessaloniki), once; the screen comes up anew for it
            CitySwitch.shared.pick(for: c)
            // far from the city shown (Thessaloniki tried from Athens): stay on the city, its stops listed
            guard City.current.contains(c.latitude, c.longitude) else { return }
            withAnimation { camera = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))) }
            Task { await model.loadStops(near: c, force: true) }
        }
    }

    /// A wide screen (the iPhone Duo unfolded, wider than tall and at least 700 pt): the iPad and Maps
    /// layout instead of the phone's. On the iPhone layout the panel was a short box in the middle of the
    /// bottom and the search bar ran the whole width into the clock.
    static func isWide(_ geo: GeometryProxy) -> Bool { geo.size.width >= 700 && geo.size.width > geo.size.height }

    /// The wide layout: a sidebar down the left (search, then the panel the whole height, always open)
    /// and the map filling the rest, its buttons bottom right.
    private func wideLayout(_ geo: GeometryProxy) -> some View {
        let sidebar = min(420, geo.size.width * 0.38)
        let full = geo.size.height + geo.safeAreaInsets.bottom - topHeight - 4 - Style.panelInset - 8
        return HStack(alignment: .bottom, spacing: Style.panelInset) {
            VStack(spacing: 8) {
                topArea.overlay(alignment: .top) { zoomHintView }
                PanelSlot(model: model, panel: panel, full: max(360, full))
                    .onAppear { panel.height = max(360, full) }
                    .onChange(of: full) { panel.height = max(360, full) }  // turned or resized: still the whole height
            }
            .frame(width: sidebar)
            Spacer(minLength: 0)
            mapButtons(expand: false).fixedSize()
        }
        .padding(.horizontal, Style.panelInset)
        .padding(.top, 4)
        .padding(.bottom, Style.panelInset)
        .ignoresSafeArea(.container, edges: .bottom)
        .accessibilitySortPriority(1)
    }

    /// The search bar, the results that drop down from it, and the recent-stop chips. The bar slides
    /// away as the panel goes down to the strip (the Mac app's map focus); while searching it stays.
    private var topArea: some View {
        VStack(spacing: 8) {
            TopBar(text: $model.searchText, searching: $model.searchActive, refreshing: refreshing, onRefresh: { Task { await refresh() } },
                   onMenu: { menuOpen = true },
                   bus: busStyle == BusButtonStyle.search.rawValue && model.screen == .home
                       ? (model.busButtonLine, model.tracked != nil, { model.busButtonTapped() }) : nil,
                   busTopRight: busStyle == BusButtonStyle.topRight.rawValue && model.screen == .home
                       ? (model.busButtonLine, model.tracked != nil, { model.busButtonTapped() }) : nil)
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
                RecentChips(stops: model.recents.map { s in titles.filter { $0 == s.title }.count > 1 ? "\(s.title) · \(s.id)" : s.title },
                            onTap: { i in model.open(model.recents[i]) },
                            usual: Commutes.now().map { (Names.place($0.stop.name, nil), $0.time) },
                            onUsual: { if let c = Commutes.now() { model.open(c.stop) } })
            }
            if case .home = model.screen, !model.searchActive { ActiveTripPill(model: model) }
        }
        .animation(.spring(response: 0.32, dampingFraction: 1), value: showResults)
        .animation(.spring(response: 0.32, dampingFraction: 1), value: model.badgeAlerts.count)
        .animation(.spring(response: 0.32, dampingFraction: 1), value: showRecentSearches)
        .modifier(BarsFollowPanel(panel: panel, searching: model.searchActive))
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
        model.searchActive && model.searchText.trimmingCharacters(in: .whitespaces).isEmpty && !model.recentSearches.isEmpty
    }

    private var showChips: Bool {
        model.screen == .home && (!model.recents.isEmpty || Commutes.now() != nil) && model.searchText.isEmpty && showRecents && !model.searchActive
    }

    /// Expand the map and Locate Me, on the right above the panel (hidden while searching).
    private var mapButtons: some View { mapButtons(expand: true) }

    /// `expand`: the expand-the-map button (not in the wide layout, whose sidebar is always open).
    private func mapButtons(expand: Bool) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
            // Debug try-out: the bus control as a map button (with "+ pill", the pill takes over while it matters)
            if model.screen == .home, busStyle == BusButtonStyle.map.rawValue || (busStyle == BusButtonStyle.mapPill.rawValue && model.busButtonLine == nil) {
                PanelReader(panel: panel) { p in
                    BusMapButton(model: model)
                        .opacity(p.height <= 66 || model.searchActive ? 0 : 1)
                        .allowsHitTesting(p.height > 66 && !model.searchActive)
                }
                .transition(.opacity)
            }
            // notices for you: a round button on the left, at the bottom (hidden with the panel folded)
            if model.screen == .home && !model.badgeAlerts.isEmpty {
                PanelReader(panel: panel) { p in
                    let strike = model.badgeAlerts.contains(where: \.strike)
                    Button { model.showNotices = true } label: {
                        Image(systemName: strike ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .font(.scaled(15, .medium))  // plain, like the other map buttons
                            .symbolEffect(.bounce, value: model.badgeAlerts.count)
                            .frame(width: Style.roundButton, height: Style.roundButton)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glass(Circle())
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityLabel(strike ? Text("Strike notice") : model.badgeAlerts.count == 1 ? Text("Service notice") : Text("\(model.badgeAlerts.count) service notices"))
                    .opacity(p.height <= 66 || model.searchActive ? 0 : 1)
                    .allowsHitTesting(p.height > 66 && !model.searchActive)
                    .animation(.spring(response: 0.36, dampingFraction: 1), value: p.height <= 66)
                }
                .transition(.opacity)
            }
            }
            Spacer()
            GlassGroup { VStack(spacing: 10) {
                if expand {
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

    private var suburbanShown: Bool { showSuburban }

    /// What the map shows: bus stops, live buses, metro, tram (each can be hidden).
    private var layersButton: some View {
        Menu {
            Toggle(isOn: $showStops) { Label("Bus Stops", systemImage: "bus") }
            Toggle(isOn: $showBuses) { Label("Live Buses", systemImage: "dot.radiowaves.left.and.right") }
            Toggle(isOn: $showMetro) { Label("Metro", systemImage: "tram.fill.tunnel") }
            if City.current.isAthens { Toggle(isOn: $showTram) { Label("Tram", systemImage: "tram.fill") } }  // Thessaloniki has no tram
            Toggle(isOn: $showSuburban) { Label("Suburban Railway", systemImage: "train.side.front.car") }
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.scaled(15, .medium))
                .frame(width: Style.roundButton, height: Style.roundButton)
                .contentShape(Circle())
        }
        .accessibilityLabel(Text("Map layers"))  // (VoiceOver read the symbol's own name)
        #if os(iOS)
        .menuActionDismissBehavior(.disabled)  // flip several at once
        #endif
        .buttonStyle(.plain)
        .glass(Circle())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel("Map Layers")
    }

    /// 0 with the panel at the strip, 1 from the normal height up.

    /// The map, with a long press dropping a pin to plan a trip to (anywhere, not only a stop).
    private var map: some View {
        MapReader { proxy in
            mapCore.modifier(MapLongPress { p in
                guard model.screen == .home, let c = proxy.convert(p, from: .local) else { return }
                drop(at: c)
            })
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: droppedPin.map { "\($0.latitude),\($0.longitude)" })
        .confirmationDialog(droppedName, isPresented: $showDropped, titleVisibility: .visible) {
            Button("Plan a Trip Here") {
                if let p = droppedPin {
                    model.searchActive = false
                    model.pendingTrip = SavedTrip(from: nil, to: SavedTrip.Place(TripPlanner.Place(name: droppedName, lat: p.latitude, lon: p.longitude)))
                    model.showTrip = true
                }
                droppedPin = nil
            }
            Button("Cancel", role: .cancel) { droppedPin = nil }
        }
        .onChange(of: showDropped) { _, open in if !open { droppedPin = nil } }  // also closed by tapping outside it
    }

    /// A long press on the map, beside MapKit's own gestures (a SwiftUI gesture never reached it:
    /// MapKit takes the touch). UIKit's recogniser, iOS 18 on; iOS 17 has no long press.
    struct MapLongPress: ViewModifier {
        let action: (CGPoint) -> Void
        func body(content: Content) -> some View {
            #if os(iOS)
            if #available(iOS 18.0, *) { content.gesture(Recognizer(action: action)) } else { content }
            #else
            content
            #endif
        }
        #if os(iOS)
        @available(iOS 18.0, *)
        struct Recognizer: UIGestureRecognizerRepresentable {
            let action: (CGPoint) -> Void
            func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
                let g = UILongPressGestureRecognizer(); g.minimumPressDuration = 0.45; return g
            }
            func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
                if g.state == .began { action(context.converter.localLocation) }
            }
        }
        #endif
    }

    /// A pin where you pressed, named after the street there (Apple's reverse geocoding) once it's known.
    private func drop(at c: CLLocationCoordinate2D) {
        droppedPin = c
        droppedName = String(localized: "Dropped Pin")
        showDropped = true
        Task {
            let place = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first
            if let n = place?.name ?? place?.thoroughfare, droppedPin?.latitude == c.latitude { droppedName = n }
        }
    }

    private var mapCore: some View {
        Map(position: $camera) {
            UserAnnotation()
            if let p = droppedPin {
                Marker(droppedName, systemImage: "mappin", coordinate: p).tint(.red)
            }
            if case .line = model.screen, let d = model.lineScreen.detail, let vid = model.variantID, let v = d.variants[vid] {
                // a detour: the usual route faded and dashed under today's, its stops not served crossed out
                if let c = model.lineScreen.routeChange {
                    ForEach(Array(c.usualShapes.enumerated()), id: \.offset) { _, shape in
                        MapPolyline(coordinates: shape.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) })
                            .stroke(Color.gray.opacity(0.7), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [6, 7]))
                    }
                    ForEach(c.notServed.map(\.id), id: \.self) { sid in
                        if let p = c.notServedAt[sid] {
                            Annotation("", coordinate: CLLocationCoordinate2D(latitude: p[0], longitude: p[1])) {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                                    .frame(width: 14, height: 14).background(Color.gray, in: Circle())
                                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                    .accessibilityLabel(Text("\(Names.place(c.notServed.first { $0.id == sid }?.name ?? sid, "")), not served now"))
                            }
                        }
                    }
                }
                // the route on the roads, with a white casing (map.html's route-casing + route-line)
                let coords = v.shape.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
                MapPolyline(coordinates: coords).stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: coords).stroke(Color(red: 0.09, green: 0.47, blue: 1.0),
                                                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                ForEach(v.stops, id: \.self) { sid in
                    if let st = d.stops[sid] {
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: st.lat, longitude: st.lon)) {
                            let sel = sid == model.lineScreen.stop
                            Circle().fill(sel ? Color.orange : Color(red: 0.09, green: 0.47, blue: 1.0))
                                .frame(width: sel ? 15 : 10, height: sel ? 15 : 10)
                                .overlay(Circle().stroke(.white, lineWidth: sel ? 3 : 2))
                                .frame(width: 44, height: 44).contentShape(Circle())  // easier to hit than the 10 pt dot
                                .onTapGesture { model.lineScreen.stop = sid }
                                .accessibilityLabel(st.name)
                                .accessibilityAddTraits(sel ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                // trips that should be running by OASA's plan, where no live bus is: faded, dashed, never a bus
                ForEach(showBuses ? Array(model.plannedDrawn.keys).sorted() : [], id: \.self) { k in
                    if let c = model.plannedDrawn[k] {
                        Annotation("", coordinate: c) {
                            PlannedBusMarker()
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text("Scheduled bus, no live position"))
                        }
                    }
                }
                ForEach(showBuses ? model.lineScreen.vehicles : []) { b in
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
                ForEach(showBuses ? model.stopScreen.buses : [], id: \.vehicle.id) { b in
                    Annotation("", coordinate: model.drawn[b.vehicle.id] ?? CLLocationCoordinate2D(latitude: b.vehicle.latitude, longitude: b.vehicle.longitude)) {
                        BusMarker(bearing: b.vehicle.bearing,
                                  faded: model.stopScreen.staleBuses.contains(b.vehicle.id) || (b.vehicle.positionAt.map { Date().timeIntervalSince($0) > 120 } ?? false),
                                  label: b.line, fix: b.vehicle.positionAt)
                            .frame(width: 44, height: 44).contentShape(Circle())
                            .accessibilityElement(children: .ignore)
                            .onTapGesture { model.pendingPin = b.vehicle.id; model.openLine(b.line, at: stop) }
                            .accessibilityLabel(Text("Line \(b.line) bus"))
                            .accessibilityHint(Text("Opens the line and follows this bus"))
                            .accessibilityAddTraits(.isButton)
                    }
                }
            }
            if suburbanShown, case .home = model.screen {
                let span = visibleRegion?.span.latitudeDelta ?? 1
                SuburbanMapLayer(trains: trains, stations: span <= 0.25, names: span <= 0.04)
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
            let named = (visibleRegion?.span.latitudeDelta ?? 1) <= 0.005
            let layout = pinLayout
            let pinScale = Self.pinScale(visibleRegion?.span.latitudeDelta ?? 0)
            ForEach(layout.stops) { stop in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: stop.latitude, longitude: stop.longitude)) {
                    let selected = model.screen == .stop(stop)
                    StopPin(selected: selected, favourite: model.isFavourite(stop) ? Color(hex: favColor) : nil, scale: pinScale)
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
            // stops close together, zoomed out: one bubble with how many; a tap zooms in on them
            ForEach(layout.clusters) { c in
                Annotation("", coordinate: c.centre) {
                    StopCluster(count: c.count)
                        .onTapGesture {
                            let span = (visibleRegion?.span.latitudeDelta ?? 0.03) / 3
                            withAnimation(.smooth(duration: 0.6)) {
                                camera = .region(MKCoordinateRegion(center: c.centre, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("\(c.count) stops"))
                        .accessibilityHint(Text("Zooms in on them"))
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .task(id: suburbanShown) {
            // the trains every 20 s while the layer is on (the tracker updates about that often)
            guard suburbanShown else { trains = []; return }
            while !Task.isCancelled {
                if let t = try? await TransitClient().suburbanTrains() { withAnimation(.linear(duration: 1)) { trains = t } }
                try? await Task.sleep(for: .seconds(NetHealth.weak ? 60 : 20))  // a weak signal: the buses first
            }
        }
        // the departure board: a muted map, so the buses and the amber minutes carry the colour
        .mapStyle(.standard(elevation: map3D ? .realistic : .flat, emphasis: Style.board ? .muted : .automatic, pointsOfInterest: .excludingAll))
        .mapControls { }  // no zoom or compass buttons, like the Mac app
        // a fixed inset (the slim strip's height), not the panel's: changing the map's safe area on every
        // animation frame made Apple Maps re-centre continuously, so the whole map jiggled
        .safeAreaPadding(.bottom, 66 + Style.panelInset * 2)
        .onMapCameraChange(frequency: .onEnd) { ctx in
            visibleRegion = ctx.region
            regionStops = model.stops(in: ctx.region)
            // zoomed far out, the nearby list stays around you rather than following the map
            let far = ctx.region.span.latitudeDelta > Model.stopsMaxSpan
            let mine = model.userLocation.flatMap { City.current.contains($0.latitude, $0.longitude) ? $0 : nil }
            let centre = far ? (mine ?? ctx.region.center) : ctx.region.center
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

    struct PinCluster: Identifiable { let id: String; let centre: CLLocationCoordinate2D; let count: Int }

    /// The pins on the map: zoomed out, stops that would crowd each other gathered into clusters (a grid
    /// of about 10 cells top to bottom, sized in powers of two so the groups stay put while you pan).
    /// Favourites and the open stop are never gathered in.
    private var pinLayout: (stops: [Stop], clusters: [PinCluster]) {
        let all = shownStops
        let o = MapPins.self
        guard o.clusters, case .home = model.screen, model.homeTab != .favourites, let r = visibleRegion,
              r.span.latitudeDelta > o.clusterFrom, all.count > 12 else { return (all, []) }
        let cellLat = pow(2, (log2(r.span.latitudeDelta / o.cells)).rounded())
        let cellLon = cellLat / cos(r.center.latitude * .pi / 180)
        var groups: [String: [Stop]] = [:], single: [Stop] = []
        for s in all {
            if model.isFavourite(s) { single.append(s); continue }
            groups["\(Int(floor(s.latitude / cellLat)))|\(Int(floor(s.longitude / cellLon)))", default: []].append(s)
        }
        var clusters: [PinCluster] = []
        for (k, g) in groups {
            if g.count < o.minGroup { single += g; continue }  // two stops (both sides of a street) stay pins, by default
            let lat = g.map(\.latitude).reduce(0, +) / Double(g.count), lon = g.map(\.longitude).reduce(0, +) / Double(g.count)
            clusters.append(PinCluster(id: k, centre: CLLocationCoordinate2D(latitude: lat, longitude: lon), count: g.count))
        }
        // favourites last, so their pins sit on top
        return (single.filter { !model.isFavourite($0) } + single.filter { model.isFavourite($0) }, clusters)
    }

    /// Pins smaller as you zoom out: full size within a few streets, about two thirds across a district.
    static func pinScale(_ span: Double) -> CGFloat {
        guard MapPins.sizing else { return 1 }
        let small = MapPins.smallest
        return span <= 0.008 ? 1 : span <= 0.02 ? (1 + small) / 2 : small
    }

    private func locate() {
        guard let c = model.userLocation else { return }
        withAnimation { camera = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))) }
    }

    /// ↻ fetches whatever is on screen again: nearby stops, a stop's lines, or a line's buses (it only
    /// handled the stop screen before, so on home and line views it did nothing).
    /// The ↻ spins while it works, at least one turn, so a fast answer still shows something happened.
    /// The refresh button: what's on screen fetched again. The spinner stops after 6 s at most (OASA slow,
    /// a stop's refresh took 30 s and more: "an endless spin"), and what comes later still shows.
    private func refresh() async {
        if refreshing { refreshTask?.cancel() }  // a tap while it spins starts over (it used to be ignored)
        refreshing = true
        let work = Task { await OASAClient.forgetRecent(); await model.retry() }  // a real retry, nothing from memory
        refreshTask = work
        async let minimum: Void = { try? await Task.sleep(for: .milliseconds(600)) }()
        await withTaskGroup(of: Void.self) { g in
            g.addTask { await work.value }
            g.addTask { try? await Task.sleep(for: .seconds(6)) }
            await g.next(); g.cancelAll()
        }
        await minimum
        if refreshTask == work { refreshing = false }
    }
}

/// A live bus: green dot with a white ring and a heading arrow; faded when its fix is old.
/// Follows the pinned bus with the map. On its own, invisible view: `.onChange(of: model.tick)` on the
/// main screen made the whole screen (map, every pin, the panel) depend on the once-a-second tick, so all
/// of it was invalidated every second while a bus was followed (a third of the main thread's work).
private struct FollowPinned: View {
    let model: Model
    @Binding var camera: MapCameraPosition
    @Binding var followedAt: CLLocationCoordinate2D?
    let map3D: Bool

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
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
            .accessibilityHidden(true)
    }
}

/// A trip that should be here by OASA's timetable and plan, with no live bus seen: the bus's shape,
/// hollow and dashed, with a clock, so it never reads as a real bus.
struct PlannedBusMarker: View {
    private let green = Color(red: 0.06, green: 0.45, blue: 0.27)
    var body: some View {
        Image(systemName: "bus.fill").font(.scaled(11)).foregroundStyle(green.opacity(0.7))
            .frame(width: 25, height: 25)
            .background(Color.white.opacity(0.75), in: Circle())
            .overlay(Circle().stroke(green.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "clock.fill").font(.system(size: 9)).foregroundStyle(green.opacity(0.8))
                    .background(Circle().fill(.white).frame(width: 11, height: 11)).offset(x: 3, y: -3)
            }
            .frame(width: 44, height: 44)
    }
}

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
            Circle().stroke(Color(red: 0.06, green: 0.45, blue: 0.27), lineWidth: 2)
                .frame(width: 27, height: 27)
                .scaleEffect(ripple ? 2.4 : 1).opacity(ripple ? 0 : 0.8)
            if let b = bearing {
                Image(systemName: "arrowtriangle.up.fill").font(.scaled(10)).foregroundStyle(Color(red: 0.06, green: 0.45, blue: 0.27))
                    .offset(y: -18).rotationEffect(.degrees(b))
            }
            Group {
                if let label { Text(label).font(.scaled(10, .bold)).minimumScaleFactor(0.6) }
                else { Image(systemName: "bus.fill").font(.scaled(12)) }
            }
            .foregroundStyle(.white)
            .frame(width: 27, height: 27)
            .background(Color(red: 0.06, green: 0.45, blue: 0.27), in: Circle())  // flat: glass on every moving bus cost every frame
            .overlay(Circle().stroke(pinned ? Color.orange : .white, lineWidth: 2))
            .background(Circle().fill(Color.orange.opacity(pinned ? 0.4 : 0)).frame(width: 37, height: 37))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        }
        .opacity(faded ? 0.45 : 1)
        .dynamicTypeSize(...DynamicTypeSize.large)  // a map marker keeps its size (big ones covered the route)
        .accessibilityIdentifier("mapMarker")  // (the audit skips map markers' Dynamic Type: capped on purpose)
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
            .background(.thinMaterial, in: Capsule())  // a light frost, not a glass layer per name
            .fixedSize()
            .accessibilityHidden(true)  // the pin already says "Stop …"
    }
}

struct StopPin: View {
    var selected = false
    /// A favourite's colour (Settings → Favourite Stops); nil for the usual blue.
    var favourite: Color? = nil
    /// Smaller as the map zooms out (the chosen stop stays full size).
    var scale: CGFloat = 1
    var body: some View {
        // the chosen stop: a deeper orange, 3.5:1 under its white bus (iOS's orange was 2.2:1)
        let tint = selected ? Color(red: 0.86, green: 0.40, blue: 0.0) : favourite ?? Color(red: 0.09, green: 0.47, blue: 1.0)
        let size: CGFloat = selected ? 30 : (22 * scale).rounded()
        VStack(spacing: 0) {
            Image(systemName: "bus.fill")
                .font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(tint, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))  // flat: dozens of glass pins made the map sluggish
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(.white.opacity(Flags.on(.liquidGlass) ? 0.8 : 1), lineWidth: Flags.on(.liquidGlass) ? 1 : 1.5))
            Rectangle().fill(tint).frame(width: 2, height: selected ? 8 : 5)
        }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        .frame(width: 44, height: 48).contentShape(Rectangle())  // a finger-sized tap area around the sign (alone it is 22 pt)
        .offset(y: -(size + (selected ? 8 : 5)) / 2)  // the stem's foot is on the stop
        .animation(.smooth(duration: 0.25), value: selected)
        .accessibilityIdentifier("mapMarker")
    }
}

/// The map pins' clustering and sizing (flag: Stop clusters and pin sizes), tuned in Debug → Map pins.
enum MapPins {
    static var on: Bool { Flags.on(.mapClusters) }
    private static func value(_ key: String, _ fallback: Double) -> Double {
        let v = UserDefaults.standard.double(forKey: key); return v > 0 ? v : fallback
    }
    /// Stops are gathered into bubbles.
    static var clusters: Bool { on && !UserDefaults.standard.bool(forKey: "pinsNoClusters") }
    /// Pins shrink as the map zooms out.
    static var sizing: Bool { on && !UserDefaults.standard.bool(forKey: "pinsNoSizing") }
    /// Gathered from this map height (degrees; 0.012 ≈ 1.3 km) out.
    static var clusterFrom: Double { value("pinsClusterFrom", 0.012) }
    /// Grid cells top to bottom: more is finer (smaller bubbles, more of them).
    static var cells: Double { value("pinsCells", 10) }
    /// The fewest stops a bubble holds.
    static var minGroup: Int { Int(value("pinsMinGroup", 3)) }
    /// The pins' size zoomed out, of full size.
    static var smallest: CGFloat { CGFloat(value("pinsSmallest", 0.68)) }
}

/// Several stops close together on a zoomed-out map: a round blue bubble with how many.
struct StopCluster: View {
    let count: Int
    var body: some View {
        let size: CGFloat = count < 10 ? 28 : count < 30 ? 32 : 36
        Text("\(count)")
            .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(red: 0.09, green: 0.47, blue: 1.0), in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .frame(width: 44, height: 44).contentShape(Circle())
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
            // Handoff from the Watch: the stop it was showing
            .onContinueUserActivity("com.tassosmak.busmakro.stop") { a in if Flags.on(.appleWatch), let id = a.userInfo?["stop"] as? String { links.pending = .stop(id) } }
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
    @Environment(\.scenePhase) private var scenePhase
    func body(content: Content) -> some View {
        content
            // back in the app: the latest notices, in the list and as notifications
            .onChange(of: scenePhase) { _, p in if p == .active { OASAClient.warmUp(); Task { await model.refreshAlerts() } } }
            .fullScreenCoverOrSheet(isPresented: $model.showMetroMap) { MetroMapView() }
            .sheet(isPresented: $model.showLineBrowser) { LineBrowser(model: model) }
            .sheet(isPresented: $model.showNotices) { NoticesSheet(model: model).task { await model.refreshAlerts() } }  // the latest when opened
            .sheet(isPresented: $model.showSettings) { SettingsView(model: model) }
            .sheet(isPresented: $model.showPickBus) {
                PickBusSheet(model: model) { model.showPickBus = false }.presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $model.showTrip) { TripView(model: model) }
            .sheet(isPresented: $showDebug) { DebugView(model: model) }
            .sheet(isPresented: $model.showWhatsNew, onDismiss: WhatsNew.markSeen) {
                WhatsNewView { model.showWhatsNew = false }
            }
            .fullScreenCoverOrSheet(isPresented: $model.showWelcome) {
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
    @Environment(\.accessibilityReduceTransparency) private var systemSolid
    /// Reduce Transparency, or the accessibility audit checking contrast on solid backgrounds
    private var solid: Bool { systemSolid || Style.auditSolid }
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
                // offline or OASA not answering: one small pill just above the panel, left of the map buttons
                .overlay(alignment: .top) {
                    // centred: between the notices button on the left and the map buttons on the right
                    let pill = ConnectionPill(model: model), bus = BusPill(model: model)
                    VStack(spacing: 8) { bus; pill }
                        .padding(.horizontal, Style.roundButton + 10)
                        .alignmentGuide(.top) { $0[.bottom] + 8 }  // the pills' bottom 8 pt above the panel
                        .animation(.spring(response: 0.36, dampingFraction: 0.9), value: pill.shown)
                        .animation(.spring(response: 0.36, dampingFraction: 0.9), value: bus.shown)
                }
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

