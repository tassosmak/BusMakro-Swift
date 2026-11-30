import BusMakroKit
import SwiftUI

/// The bottom panel: handle, "Browse a line…" menu, then the home tabs and stop cards, or a stop's
/// lines. One inset (Style.gap) for everything, as in the Mac app.
struct Sheet: View {
    /// Debug: the home tabs' look (redrawn at once when it's changed there).
    @AppStorage(HomeTabsStyle.key) private var tabsStyleRaw = HomeTabsStyle.quiet.rawValue
    private var tabsStyle: HomeTabsStyle {
        #if DEBUG
        HomeTabsStyle(rawValue: tabsStyleRaw) ?? .quiet
        #else
        .quiet
        #endif
    }
    @Bindable var model: Model
    @Binding var height: CGFloat
    let range: ClosedRange<CGFloat>
    @State private var dragStart: CGFloat?
    /// The panel is being (or was just) dragged: a drag that ends on "Browse a line…" mustn't count as a tap.
    @State private var dragged = false
    /// Where the panel last snapped: a light tap of the Taptic Engine each time it settles somewhere new.
    @State private var snapped: CGFloat = 0
    /// The favourite being renamed ("stop:ID" / "line:ID") and the name typed so far.
    @State private var renaming: String?
    @State private var nickname = ""
    /// The line's whole name, shown for a moment after a long press on its number.
    @State private var fullTitle = false
    @State private var showInfo = false
    @State private var tabsWidth: CGFloat = 300
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            handle.opacity(1 - max(folded, strip))
            // the row's 44 pt targets are taller than what shows: the extra overlaps the gaps above and
            // below, so the handle, the menu and the tabs sit evenly and closer
            ZStack(alignment: .top) {
                header.opacity(1 - strip).allowsHitTesting(strip < 0.5)
                // a stop, line or station folded down: its own pill, like home's (the header squeezed in half)
                if strip > 0 { foldedBar.opacity(strip).allowsHitTesting(strip >= 0.5).offset(y: -20 * strip) }
            }
            .padding(.vertical, -8).simultaneousGesture(drag, including: max(folded, strip) > 0.5 ? .subviews : .all)
                .animation(.spring(response: 0.36, dampingFraction: 0.9), value: model.onBoard)  // the menu row drags the panel too (taps still work)
            // fades out as the panel nears the slim strip (the strip shows just the handle and the menu)
            // fades with the panel's height, so it follows the drag and the snap exactly
            content.opacity(Double(min(1, max(0, (height - 90) / 70)))).opacity(folded > 0.9 ? 0 : 1)  // (its scroll bar showed in the pill)
                .accessibilityHidden(height < 120)  // folded away: VoiceOver mustn't read what can't be seen
        }
        // the banner comes and goes with the panel's own spring, not in a jump
        .animation(.spring(response: 0.36, dampingFraction: 1), value: !model.online || model.serviceDown)
        .sensoryFeedback(.impact(weight: .light), trigger: snapped)
        .padding(.horizontal, Style.gap)
        .padding(.bottom, 16)  // clear of the rounded bottom corners and the home indicator
        .frame(height: height - 18 * max(folded, strip), alignment: .top)  // the pill hugs the tabs: same margin above and below as at the sides
        // folded at home: just the two tabs, a pill in the middle (it narrows as it comes down)
        .frame(maxWidth: 480 - (model.screen == .home && tabsStyle == .quiet ? 324 : 180) * folded - 190 * strip)  // two icons: a small pill hugging them; a stop's, 290 pt wide in the middle
        // what doesn't fit stays inside the panel (dragged small, the tabs and list were drawn below it)
        .clipShape(Style.panelShape)
        .panelGlass(Style.panelShape)
        .offset(y: -14 * max(folded, strip))  // the pill floats a little higher off the bottom edge (narrow, clear of the map buttons)
        .alert("Nickname", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Home, Work, Gym…", text: $nickname)
            Button("Save") { if let k = renaming { model.setNickname(nickname, for: k) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Shown instead of its name. Leave empty to use the name again.")
        }
    }

    /// The bus button: the tracked bus, else the one you're noticed on, else pick it from the buses around you.
    private func busAction() {
        guard !dragged else { return }
        if model.tracked != nil { model.openTracked() }
        else if let o = model.onBoard { model.offerRide(line: o.line, bus: o.bus) } else { model.showPickBus = true }
    }

    /// 0 with the panel open, 1 folded down to its strip; only at home (a stop or line keeps its header).
    private var folded: Double {
        guard model.screen == .home else { return 0 }
        return min(1, max(0, (range.lowerBound + 50 - height) / 50))
    }

    /// The same for a stop, line or station: 1 folded down to its pill.
    private var strip: Double {
        guard model.screen != .home else { return 0 }
        return min(1, max(0, (range.lowerBound + 50 - height) / 50))
    }

    /// Opens the panel again to its usual height.
    private func unfold() {
        guard !dragged else { return }
        let target = min(360, range.upperBound)
        snapped = target
        withAnimation(.spring(response: 0.36, dampingFraction: 1)) { height = target }
    }

    /// A stop, line or station folded down: back, and what it is with its next bus (a tap opens it again;
    /// the map's own expand button does too, so no chevron of its own).
    private var foldedBar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation { if case .line = model.screen { model.closeLine() } else { model.screen = .home } }
            } label: {
                Image(systemName: "chevron.left").font(.scaled(15, .semibold)).foregroundStyle(Color.strongBlue)
                    .frame(width: 36, height: 36).background(Color.primary.opacity(0.08), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(Text("Back"))
            Button(action: unfold) {
                HStack(spacing: 8) {
                    if case .line(let id, _) = model.screen { LineBadge(line: id, width: 44) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(foldedTitle).font(.scaled(14, .semibold)).lineLimit(1)
                        if let s = foldedNext { Text(s).font(.scaled(12, .medium)).foregroundStyle(Color.liveText).lineLimit(1) }
                        else if case .line = model.screen, !model.lineScreen.loading, model.lineScreen.stop != nil {
                            Text("No buses on the way.").font(.scaled(12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Opens the panel"))
        }
        .frame(minHeight: 44)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // the folded pill is one strip high: it can't grow for ever
    }

    private var foldedTitle: String {
        switch model.screen {
        case .line(let id, _):
            let l = model.lines.first { $0.id == id }
            return model.lineScreen.stop.flatMap { model.lineScreen.detail?.stops[$0]?.name }.map { Names.place($0, "") }
                ?? l.map { Names.place($0.name, $0.nameEnglish) } ?? id
        default: return placeTitle ?? ""
        }
    }

    /// The soonest bus, in a few words: "X95 in 10 min" at a stop, "5 min · 3 stops away" on a line.
    private var foldedNext: String? {
        switch model.screen {
        case .stop:
            let lines = model.stopScreen.lines ?? []
            if let l = lines.filter({ !$0.arrivalsMinutes.isEmpty }).min(by: { $0.arrivalsMinutes[0] < $1.arrivalsMinutes[0] }) {
                let m = l.arrivalsMinutes[0]
                return m <= 0 ? String(localized: "\(l.line) now") : String(localized: "\(l.line) in \(m) min")
            }
            if let l = lines.compactMap({ l in l.scheduled.map { (l.line, $0.arrive) } }).min(by: { $0.1 < $1.1 }) {
                return String(localized: "\(l.0) at \(l.1.formatted(date: .omitted, time: .shortened))")
            }
            return nil
        case .line:
            let a = model.approaching
            guard let b = model.pinned.flatMap({ p in a.first { $0.vehicle.id == p } }) ?? a.first else { return nil }
            let m = Int((b.seconds / 60).rounded())
            return (m <= 0 ? String(localized: "Now") : String(localized: "\(m) min")) + " · "
                + (b.stopsAway == 1 ? String(localized: "1 stop away") : String(localized: "\(b.stopsAway) stops away"))
        case .station(let id):
            guard let d = Rail.shared?.next(at: id, count: 1).first else { return nil }
            let line = Rail.shared?.line(d.line)?.shown ?? d.line
            return d.minutes <= 0 ? String(localized: "\(line) now") : String(localized: "\(line) in \(d.minutes) min")
        default: return nil
        }
    }

    // Drag the handle to resize; it snaps to the nearest of strip / normal / full.
    private var handle: some View {
        Capsule().fill(.tertiary).frame(width: 40, height: 5)
            .frame(maxWidth: .infinity).padding(.top, Style.gap)
            .contentShape(Rectangle())
            .gesture(drag)
            .accessibilityHidden(true)
            .overlay {
                // VoiceOver can't drag: swipe up or down on the handle to resize the panel
                Color.clear.frame(height: 44).contentShape(Rectangle()).gesture(drag)
                    // a tap fills the screen with the panel; tapped again at full, back to half
                    .onTapGesture {
                        let full = height >= range.upperBound - 20
                        let target = full ? min(360, range.upperBound) : range.upperBound
                        snapped = target
                        withAnimation(.spring(response: 0.36, dampingFraction: 1)) { height = target }
                    }
                    .accessibilityElement()
            .accessibilityLabel(Text("Panel"))
            .accessibilityValue(height <= range.lowerBound + 20 ? Text("Small") : height >= range.upperBound - 20 ? Text("Full screen") : Text("Half"))
            .accessibilityHint(Text("Swipe up or down to resize"))
            .accessibilityAdjustableAction { dir in
                let stops = [range.lowerBound, min(360, range.upperBound), range.upperBound]
                let i = stops.firstIndex { $0 >= height - 20 } ?? stops.count - 1
                let next = dir == .increment ? min(i + 1, stops.count - 1) : max(i - 1, 0)
                withAnimation(.spring(response: 0.36, dampingFraction: 1)) { height = stops[next] }
            }
            }
    }

    /// Drag the panel by its handle or header. Measured in screen coordinates: the handle moves with the
    /// panel, so measuring against itself made the drag fight its own movement (jitter).
    private var drag: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { g in
                if abs(g.translation.height) > 4 { dragged = true }
                let start = dragStart ?? height
                dragStart = start
                let raw = start - g.translation.height
                // past the ends it gives a little, like iOS sheets, instead of stopping dead
                if raw > range.upperBound { height = range.upperBound + (raw - range.upperBound) * 0.2 }
                else if raw < range.lowerBound { height = range.lowerBound - (range.lowerBound - raw) * 0.2 }
                else { height = raw }
            }
            .onEnded { g in
                dragStart = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { dragged = false }
                // where a flick would carry it, then the nearest of strip / normal / full
                let projected = height - (g.predictedEndTranslation.height - g.translation.height)
                let normal = min(360, range.upperBound)
                let stops = [range.lowerBound, normal, range.upperBound]
                let target = stops.min { abs($0 - projected) < abs($1 - projected) }!
                snapped = target
                withAnimation(.spring(response: 0.36, dampingFraction: 1)) { height = target }
            }
    }

    /// No connection, or the bus service didn't answer: say so; it retries by itself, or tap.
    private var offline: some View {
        Button { Task { await model.retry() } } label: {
            HStack(spacing: 10) {
                Image(systemName: model.online ? "exclamationmark.icloud" : "wifi.slash").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.online ? "Couldn't reach the bus service. Tap to try again."
                                      : "No internet connection. Retrying when you're back online.")
                        .font(.scaled(12, .semibold)).multilineTextAlignment(.leading)
                    if let d = model.lastUpdated {
                        Text("Last updated \(d.formatted(date: Calendar.current.isDateInToday(d) ? .omitted : .abbreviated, time: .shortened))")
                            .font(.scaled(11)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: Style.cardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(model.online ? Text("Tries again") : Text(""))
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            if case .stop = model.screen {
                Button { withAnimation { model.screen = .home } } label: { Label("Back", systemImage: "chevron.left").labelStyle(BackLabel(iconOnly: typeSize.isAccessibilitySize)) }.tint(.strongBlue)
            }
            if case .station = model.screen {
                Button { withAnimation { model.screen = .home } } label: { Label("Back", systemImage: "chevron.left").labelStyle(BackLabel(iconOnly: typeSize.isAccessibilitySize)) }.tint(.strongBlue)
            }
            if case .line = model.screen {
                Button { withAnimation { model.closeLine() } } label: { Label("Back", systemImage: "chevron.left").labelStyle(BackLabel(iconOnly: typeSize.isAccessibilitySize)) }.tint(.strongBlue)
            }
            if let place = placeTitle {
                // in a stop or station: its name where "Browse a line…" was
                // the stop's or station's name as a title, like a line's number (no grey capsule)
                Text(place).font(.scaled(15, .semibold)).lineLimit(2).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading)
                    .frame(minHeight: 44)
                    .accessibilityAddTraits(.isHeader)

            } else if model.screen == .home, tabsStyle != .system {
                // the Debug look (A, B or C): one drawing with the bus in it, open and folded
                HomeTabsRow(style: tabsStyle, tab: model.homeTab,
                            busLine: model.tracked?.line ?? model.onBoard?.line, tracking: model.tracked != nil,
                            select: { tab in
                                model.homeTab = tab
                                if folded > 0.5 {
                                    let target = min(360, range.upperBound)
                                    snapped = target
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { height = target }
                                }
                            },
                            bus: busAction, folded: folded)
                    .padding(.horizontal, (tabsStyle == .quiet ? 0 : 4) * folded)
                    .scaleEffect(1 + (tabsStyle == .quiet ? 0 : 0.08) * folded)  // quiet: true size, so it centres
                    .offset(y: -20 * folded)
            } else if model.screen == .home {
                // home: the Nearby / Favourites tabs right under the handle, the notices beside them
                // (lines are found from the search bar; "Browse a line…" is gone)
                // iOS's own segmented control, open and folded (the same control throughout, so its text
                // never changes mid-fold); folded, a tap on either half picks it and opens the whole panel
                Picker("Stops", selection: $model.homeTab) {
                    Text("Nearby Stops").tag(Model.HomeTab.nearby)
                    Text("Favourites").tag(Model.HomeTab.favourites)
                }
                .pickerStyle(.segmented).labelsHidden()
                .frame(maxWidth: .infinity, minHeight: 44)
                // sliding a finger across still switches (the panel's drag on the header takes the touch)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tabsWidth = $0 }
                .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { g in
                    guard folded < 0.5, abs(g.translation.width) > abs(g.translation.height) else { return }
                    let tab: Model.HomeTab = g.location.x < tabsWidth / 2 ? .nearby : .favourites
                    if model.homeTab != tab { model.homeTab = tab }
                })
                .overlay {
                    if folded > 0.5 {
                        HStack(spacing: 0) {
                            ForEach([Model.HomeTab.nearby, .favourites], id: \.self) { tab in
                                Button {
                                    model.homeTab = tab
                                    let target = min(360, range.upperBound)
                                    snapped = target
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { height = target }
                                } label: { Color.clear.contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(tab == .nearby ? Text("Nearby Stops") : Text("Favourites"))
                            }
                        }
                    }
                }
                .padding(.horizontal, 4 * folded)  // a little room at the sides in the pill
                .scaleEffect(1 + 0.08 * folded)  // a touch bigger in the pill
                .offset(y: -20 * folded)  // up into the handle's place: even margins all round in the pill
            } else {
                // a line: just its number; a long press shows the whole name for a few seconds
                let id: String = { if case .line(let id, _) = model.screen { return id }; return "" }()
                Text(fullTitle ? menuTitle : id)
                    .font(.scaled(fullTitle ? 13 : 17, .semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 2).minimumScaleFactor(0.85)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.35) {
                        withAnimation(.easeInOut(duration: 0.2)) { fullTitle = true }
                        Task { try? await Task.sleep(for: .seconds(4)); withAnimation(.easeInOut(duration: 0.2)) { fullTitle = false } }
                    }
                    .sensoryFeedback(.impact(weight: .light), trigger: fullTitle) { _, on in on }
                    .accessibilityLabel(Text(menuTitle))
                    .accessibilityAddTraits(.isHeader)
            }
            if model.screen == .home && folded < 0.98 && tabsStyle == .system {
                // on a bus? wake me at my stop: the one you're noticed on, else pick it from the buses around you.
                // While a bus is tracked (an alert you're waiting on, or a ride) it breathes yellow, and opens that bus
                let tracked = model.tracked, noticed = model.onBoard
                Button(action: busAction) {
                    HStack(spacing: 4) {
                        Image(systemName: "bus.fill")
                        if let l = tracked?.line ?? noticed?.line { Text(l).font(.scaled(12, .semibold, design: .rounded)) }
                    }
                    .font(.scaled(13)).foregroundStyle(tracked != nil ? Color.trackText : Color.quietText)
                    .padding(.horizontal, 12).frame(minHeight: Style.lineMenuHeight + 6)
                    .background { TrackBreath(on: tracked != nil) }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(1 - folded)
                .accessibilityLabel(tracked.map { Text("Tracking the \($0.line). Open it") }
                                    ?? noticed.map { Text("On the \($0.line)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
                .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
            if case .line(let id, _) = model.screen {
                // share and star as one tight pair, the same size and weight, centred on the same line
                HStack(spacing: -2) {
                    Button { model.toggleFavouriteLine(id) } label: {
                        headerIcon(model.isFavouriteLine(id) ? "star.fill" : "star", tint: model.isFavouriteLine(id) ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.isFavouriteLine(id) ? "Remove from Favourites" : "Add to Favourites")
                    if let share = model.shareMessage() {
                        // the bus you follow (or just the line and your stop) for a friend: opens the app right on it
                        ShareLink(item: share.url, subject: Text("BusMakro"), message: Text(share.text)) {
                            headerIcon("square.and.arrow.up", tint: .secondary).offset(y: -1.5)  // its arrow sits low; lifted to the star's centre
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.pinned != nil ? Text("Share This Bus") : Text("Share This Line"))
                    }
                }
            }
            if case .stop(let s) = model.screen {
                // star and share, the same pair as on a line
                HStack(spacing: -2) {
                    Button { model.toggleFavourite(s) } label: {
                        headerIcon(model.isFavourite(s) ? "star.fill" : "star", tint: model.isFavourite(s) ? .yellow : .secondary)
                    }.buttonStyle(.plain)
                    .accessibilityLabel(model.isFavourite(s) ? "Remove from Favourites" : "Add to Favourites")
                    let share = model.shareStopMessage(s)
                    ShareLink(item: share.url, subject: Text("BusMakro"), message: Text(share.text)) {
                    headerIcon("square.and.arrow.up", tint: .secondary).offset(y: -1.5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Share This Stop"))
                    #if os(iOS)
                    if Flags.on(.appleWatch), WatchSync.shared.watchReady {
                        // the stop on your wrist, before you put the phone away
                        Button { WatchSync.shared.open(onWatch: s) } label: { headerIcon("applewatch", tint: .secondary) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Open on Apple Watch"))
                    }
                    #endif
                    infoButton
                }
            }
            if case .station = model.screen { infoButton }
        }
    }

    /// ⓘ after share: the stop's number, lines and accessibility (the same face as star and share).
    @ViewBuilder private var infoButton: some View {
        Button { showInfo = true } label: { headerIcon("info.circle", tint: .secondary) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Stop number and accessibility"))
            .sheet(isPresented: $showInfo) { PlaceInfoSheet(model: model) }
    }

    /// A header button's face: one size and weight for share and star, a 44 pt target.
    private func headerIcon(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.scaled(17, .medium))
            .foregroundStyle(tint)
            .frame(minWidth: 34, minHeight: 44).contentShape(Rectangle())
    }

    /// The open stop's or station's name (nil on the home and line screens).
    private var placeTitle: String? {
        switch model.screen {
        case .stop(let s): return s.title
        case .station(let id): return Rail.shared?.stations[id]?.shown
        default: return nil
        }
    }

    private var menuLabel: some View {
        HStack(spacing: 6) {
            Text(menuTitle).font(.scaled(12)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "magnifyingglass").font(.scaled(11)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    private var menuTitle: String {
        if case .line(let id, _) = model.screen {
            let name = model.lines.first { $0.id == id }?.shown ?? ""
            return name.isEmpty ? id : "\(id) — \(name)"
        }
        return String(localized: "Browse a line…")
    }

    /// The stops, lines and favourites: its own view, so dragging the panel (which changes only
    /// `height`) doesn't rebuild every card on every frame (the drag and the snap stuttered).
    private var content: some View {
        PanelContent(model: model, renaming: $renaming, nickname: $nickname)
    }
}

/// Drag a favourite onto another of the same kind to put it there.
struct Reorderable: ViewModifier {
    let key: String, on: Bool, model: Model
    func body(content: Content) -> some View {
        if on {
            content
                .draggable(key)
                .dropDestination(for: String.self) { items, _ in
                    guard let k = items.first, k != key else { return false }
                    withAnimation { model.moveFavourite(k, to: key) }
                    return true
                }
        } else { content }
    }
}

/// Rows ease in one after another: fade, slide up a little, scale from 97 % (motion.appear).
/// "‹ Back", or just "‹" at the Accessibility text sizes (the name next to it needs the room);
/// VoiceOver still says "Back".
struct BackLabel: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        if iconOnly { configuration.icon.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
        else { HStack(spacing: 4) { configuration.icon; configuration.title }.frame(minHeight: 44).contentShape(Rectangle()) }
    }
}

struct Appearing: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .scaleEffect(shown ? 1 : 0.97)
            .onAppear {
                if LowPower.shared.on || reduceMotion || Style.auditSolid { shown = true; return }  // rows just appear (Low Power, Reduce Motion, the accessibility audit: it measured rows mid-fade)
                withAnimation(.easeOut(duration: 0.38).delay(Double(min(index, 12)) * 0.035)) { shown = true }
            }
    }
}

extension View {
    func appearing(_ index: Int) -> some View { modifier(Appearing(index: index)) }
}

/// Over a stop's saved times while offline: when they were seen, so "12'" reads as "12' back then".
/// Above the panel, when live times can't come: offline or OASA not answering, and since when the
/// times shown are (a stop's saved ones). One small pill: the two banners it replaces took a third of
/// the panel. A tap tries again.
struct ConnectionPill: View {
    @Bindable var model: Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var saved: Date? {
        guard case .stop = model.screen else { return nil }
        return model.stopScreen.savedAt
    }
    var shown: Bool { !model.online || model.serviceDown || (saved != nil && model.stopScreen.loadFailed) }

    var body: some View {
        if shown {
            Button { Task { await model.retry() } } label: {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    HStack(spacing: 6) {
                        Image(systemName: model.online ? "exclamationmark.icloud" : "wifi.slash")
                            .font(.scaled(12, .semibold)).foregroundStyle(.orange)
                        Text(label(now: ctx.date)).font(.scaled(12, .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 32)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.orange.opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                }
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // a one-line pill between buttons: it can't grow for ever
            .accessibilityLabel(Text(model.online ? "Can't reach OASA. Times shown are from earlier" : "Offline. Times shown are from earlier"))
            .accessibilityHint(Text("Tries again"))
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
        }
    }

    private func label(now: Date) -> String {
        let what = model.online ? String(localized: "Can't reach OASA") : String(localized: "Offline")
        guard let at = saved ?? model.lastUpdated else { return what }
        let ago = now.timeIntervalSince(at)
        // today: the time; days old: "yesterday", "2 days ago"
        let when = ago < 12 * 3600 ? at.formatted(date: .omitted, time: .shortened) : at.formatted(.relative(presentation: .named))
        return what + " · " + when  // ("· times from 7:20 PM" was cut off between the map buttons)
    }
}

struct SavedTimesNote: View {
    let at: Date
    /// The phone has a connection (then it's OASA not answering, or a weak signal).
    var online = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let ago = max(0, Int(ctx.date.timeIntervalSince(at) / 60))
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(.orange).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    // an hour on, every saved time has passed: say when the lines were seen ("yesterday"),
                    // not "2,854 min ago"
                    Text(ago == 0 ? String(localized: "Saved just now")
                         : ago < 60 ? String(localized: "Saved \(ago) min ago, at \(at.formatted(date: .omitted, time: .shortened))")
                         : String(localized: "Last seen \(at.formatted(.relative(presentation: .named)))"))
                        .font(.scaled(13, .semibold))
                    // online but nothing gets through (a weak signal, OASA down): not "you're offline"
                    Text(!online ? (ago < 60 ? String(localized: "You're offline: these are the times as they were then.")
                                             : String(localized: "You're offline: live times come back when you are."))
                         : String(localized: "Can't reach OASA right now: live times come back when it answers."))
                        .font(.scaled(12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .accessibilityElement(children: .combine)
            .card()
        }
    }
}


/// What the panel lists under its header: nearby stops, favourites, a stop's lines, a line, a station.
struct PanelContent: View {
    @Bindable var model: Model
    @Binding var renaming: String?
    @Binding var nickname: String
    @AppStorage("favFilter") private var favFilter = "all"
    @Namespace private var favChip
    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where in the panel you last tapped (0 top … 1 bottom): the next screen grows out of there.
    @State private var tapY: CGFloat = 0.2
    @State private var panelHeight: CGFloat = 1

    var body: some View {
        let anchor = UnitPoint(x: 0.5, y: min(0.9, max(0, tapY)))
        ZStack(alignment: .top) {
            // one column, as before the motion (a ZStack alone drew the favourites filter under the list)
            VStack(alignment: .leading, spacing: 12) { screenContent }
                .id(screenKey)
                .transition(reduceMotion ? .opacity : NavMotion.transition(forward: model.navForward, anchor: anchor))
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : NavMotion.curve, value: screenKey)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = max(1, $0) }
        // the tap's height, read alongside every tap (it never takes one away from the buttons)
        .simultaneousGesture(SpatialTapGesture().onEnded { tapY = $0.location.y / panelHeight })
        .clipped()
    }

    /// One per screen: a new one grows in.
    private var screenKey: String {
        switch model.screen {
        case .home: "home"
        case .stop(let s): "stop:\(s.id)"
        case .line(let id, _): "line:\(id)"
        case .station(let id): "station:\(id)"
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.scaled(11, .semibold)).foregroundStyle(.subtle).padding(.top, 4)
    }

    @ViewBuilder private var screenContent: some View {
        switch model.screen {
        case .home:
            if model.homeTab == .nearby {
                list(model.stops, empty: String(localized: "Finding stops near you…"))
            } else {
                favouritesFilter
                list(favFilter == "lines" ? [] : model.favourites,
                     lines: favFilter == "stops" ? [] : model.favouriteLines,
                     empty: favFilter == "lines" ? String(localized: "No favourite lines yet. Tap the star on a line to add it.")
                          : favFilter == "stops" ? String(localized: "No favourite stops yet. Tap the star on a stop to add it.")
                          : String(localized: "No favourites yet. Tap the star on a stop or a line to add it."))
            }
        case .line:
            LineContent(model: model)
        case .station(let id):
            StationContent(model: model, id: id)
        case .stop(let stop):
            // only when live times can't come (offline, OASA down): online, the saved times just fill in for the
            // second the live ones take, and the note flashed up like an error
            // (offline, or OASA not answering: the pill above the panel says so, and how old these times are)
            if let all = model.stopScreen.lines, !all.isEmpty {
                // your favourite lines first (in the order they come), then the rest as before
                let favs = Set(model.favouriteLines)
                let lines = all.filter { favs.contains($0.line) } + all.filter { !favs.contains($0.line) }
                PullScroll(action: { await model.pullRefresh() }) {
                    LazyVStack(spacing: 6) {
                        if let o = model.onBoard, model.riding == nil {
                            OnBoardCard(line: o.line, detected: true, wake: { model.offerRide(line: o.line, bus: o.bus) },
                                        dismiss: { model.dismissOnBoard() })
                        }
                        if let a = model.stopScreen.askAbout {
                            FeedbackCard(line: a.line) { model.answerFeedback($0, stop: stop) }
                        }
                        ForEach(model.alerts(for: lines.map(\.line))) { AlertCard(alert: $0, onHide: { model.hide($0) }) }
                        ForEach(Array(lines.enumerated()), id: \.element.id) { i, line in
                            Button { withAnimation { model.openLine(line.line, at: stop) } } label: { LineCard(line: line, alerted: !model.alerts(for: [line.line]).isEmpty, favourite: favs.contains(line.line), unseen: model.stopScreen.unseen.contains(line.line), seenAt: model.stopScreen.savedAt) }
                                .buttonStyle(.plain)
                                .appearing(i)
                        }
                        ReportProblemLink(model: model)
                    }
                }
            } else {
                // outside the scroll view: a lone message inside it wasn't drawn
                Text(model.stopScreen.lines == nil ? "Loading the lines at this stop…"
                     : model.error == nil ? "No lines stop here." : "Couldn't reach the bus service. Tap ↻ to try again.")
                    .font(.scaled(12)).foregroundStyle(.subtle)
                    .accessibilityLabel(model.stopScreen.lines == nil ? Text("Loading the lines at this stop…")
                                        : model.error == nil ? Text("No lines stop here.") : Text("Couldn't reach the bus service. Use the Refresh button to try again."))
                    .frame(maxWidth: .infinity).padding(.top, 20)
                Spacer(minLength: 0)
            }
        }
    }

    /// Long-press a favourite: give it a nickname, take it back, or remove the favourite.
    @ViewBuilder private func favouriteMenu(_ key: String, name: String, index: Int, count: Int, remove: @escaping () -> Void) -> some View {
        Button { nickname = model.nicknames[key] ?? ""; renaming = key } label: { Label("Rename…", systemImage: "pencil") }
        if model.nicknames[key] != nil {
            Button { model.setNickname("", for: key) } label: { Label("Remove Nickname", systemImage: "arrow.uturn.backward") }
        }
        if index > 0 {
            Button { withAnimation { model.moveFavourite(key, by: -index) } } label: { Label("Move to Top", systemImage: "arrow.up.to.line") }
            Button { withAnimation { model.moveFavourite(key, by: -1) } } label: { Label("Move Up", systemImage: "arrow.up") }
        }
        if index < count - 1 {
            Button { withAnimation { model.moveFavourite(key, by: 1) } } label: { Label("Move Down", systemImage: "arrow.down") }
        }
        Button(role: .destructive, action: remove) { Label("Remove from Favourites", systemImage: "star.slash") }
    }

    /// Favourites: stops, lines, or both.
    /// All / Stops / Lines: small text chips, the chosen one on a soft chip that slides (as the home tabs).
    private var favouritesFilter: some View {
        HStack(spacing: 4) {
            ForEach([("all", "All"), ("stops", "Stops"), ("lines", "Lines")], id: \.0) { key, title in
                let on = favFilter == key
                Button { withAnimation(.snappy(duration: 0.22)) { favFilter = key } } label: {
                    Text(LocalizedStringKey(title)).font(.scaled(13, on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.primary : Color.quietText)
                        .padding(.horizontal, 12).frame(minHeight: 30)
                        .background {
                            if on {
                                Capsule().fill(Color.primary.opacity(0.08))
                                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "favChip", in: favChip)
                            }
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, -6)
        .sensoryFeedback(.selection, trigger: favFilter)
    }

    private func list(_ stops: [Stop], lines: [String] = [], empty: String) -> some View {
        PullScroll(action: { await model.pullRefresh() }) {
            LazyVStack(spacing: 6) {
                // strike mode: today's strike first, whatever tab
                ForEach(model.strikesToday) { a in StrikeBanner(alert: a) }
                if model.riding == nil, model.homeTab == .nearby {
                    if let o = model.onBoard {
                        OnBoardCard(line: o.line, detected: true, wake: { model.offerRide(line: o.line, bus: o.bus) },
                                    dismiss: { model.dismissOnBoard() })
                    }
                }
                // your usual stop at this time of day (learned), with a weekday reminder
                if model.homeTab == .nearby, let c = Commutes.now() {
                    CommuteCard(commute: c) { model.open(c.stop) }
                }
                if stops.isEmpty && lines.isEmpty {
                    Text(empty).font(.scaled(12)).foregroundStyle(.secondary).padding(.top, 20)
                }
                ForEach(Array(stops.enumerated()), id: \.element.id) { i, stop in
                    Button { model.open(stop) } label: {
                        StopCard(stop: stop, metres: model.distance(to: stop), closest: i == 0 && (model.distance(to: stop) ?? .infinity) < 500,  // only when the list is around you
                                 subtitle: model.homeTab == .favourites ? favouriteSubtitle(model.favLines[stop.id]) : nil,
                                 favourite: model.homeTab == .nearby && model.isFavourite(stop))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { if model.homeTab == .favourites { favouriteMenu("stop:\(stop.id)", name: stop.title, index: i, count: stops.count) { model.toggleFavourite(stop) } } }
                    .modifier(Reorderable(key: "stop:\(stop.id)", on: model.homeTab == .favourites, model: model))
                    .appearing(i)
                }
                ForEach(Array(lines.enumerated()), id: \.element) { i, id in
                    Button { withAnimation { model.openLine(id, at: nil) } } label: {
                        LineRow(line: model.lines.first { $0.id == id } ?? LineSummary(id: id), nickname: model.nicknames["line:\(id)"],
                               alerted: !model.alerts(for: [id]).isEmpty)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { favouriteMenu("line:\(id)", name: model.nicknames["line:\(id)"] ?? id, index: i, count: lines.count) { model.toggleFavouriteLine(id) } }
                    .modifier(Reorderable(key: "line:\(id)", on: true, model: model))
                    .appearing(stops.count + i)
                }
            }
        }
    }
}



/// The bus button's fill: quiet grey, or a soft yellow while a bus is tracked. Steady: it used to
/// breathe, and that endless animation had SwiftUI rebuild the screen every frame for as long as an
/// alert ran (over a second of main-thread work a minute, sitting at home).
struct TrackBreath: View {
    let on: Bool
    var body: some View {
        Capsule().fill(on ? Color.yellow.opacity(0.34) : Color.primary.opacity(0.6 * 0.16))
            .animation(.easeInOut(duration: 0.3), value: on)
    }
}
