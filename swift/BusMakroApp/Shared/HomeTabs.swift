import SwiftUI

/// How the home panel's Nearby / Favourites tabs and the bus button are drawn (Debug → Feature Flags →
/// Home tabs). Each is one drawing, open and folded alike (the fold only scales it).
enum HomeTabsStyle: String, CaseIterable, Identifiable {
    /// iOS's segmented control, the bus button apart (as shipped)
    case system
    /// A: one pill in three parts, the bus the third
    case pill
    /// B: icons only (location, star, bus)
    case icons
    /// C: quiet text tabs without a track, the bus a round button
    case quiet
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Segmented (old)"
        case .pill: "A · One pill, bus included"
        case .icons: "B · Icons only"
        case .quiet: "C · Quiet text tabs (shipped)"
        }
    }
    static let key = "homeTabsStyle"
    /// The chosen one; releases always draw the shipped one.
    static var current: HomeTabsStyle {
        #if DEBUG
        return UserDefaults.standard.string(forKey: key).flatMap(HomeTabsStyle.init) ?? .quiet
        #else
        return .quiet
        #endif
    }
}

/// The custom tab rows (A, B, C). `select` picks a tab (and opens a folded panel); `bus` is the bus
/// button's action; `tracked` / `noticed` light it as the shipped one does.
struct HomeTabsRow: View {
    let style: HomeTabsStyle
    let tab: Model.HomeTab
    let busLine: String?
    let tracking: Bool
    let select: (Model.HomeTab) -> Void
    let bus: () -> Void
    /// 0 open, 1 folded into the pill.
    var folded: Double = 0
    @Environment(\.colorScheme) private var scheme
    @Namespace private var chip

    private let height: CGFloat = 36

    var body: some View {
        switch style {
        case .quiet: quiet
        default: track
        }
    }

    /// A and B: one track, the chosen part raised; the bus is the last part.
    private var track: some View {
        HStack(spacing: 0) {
            part(.nearby, text: "Nearby Stops", icon: "location.fill")
            part(.favourites, text: "Favourites", icon: "star.fill")
            busPart.frame(width: style == .icons ? nil : 56).frame(maxWidth: style == .icons ? .infinity : nil)
        }
        .padding(3)
        .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.07), in: Capsule())
        .frame(maxWidth: .infinity)
    }

    private func part(_ t: Model.HomeTab, text: LocalizedStringKey, icon: String) -> some View {
        let on = tab == t
        return Button { select(t) } label: {
            Group {
                if style == .icons { Image(systemName: icon).font(.scaled(15, .medium)) }
                else { Text(text).font(.scaled(14, on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .foregroundStyle(on ? Color.primary : Color.quietText)
            .frame(maxWidth: .infinity, minHeight: height - 6)
            .background { if on { Capsule().fill(Color(uiColor: .systemBackground).opacity(scheme == .dark ? 0.28 : 0.95)) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(text))
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .animation(.snappy(duration: 0.2), value: tab)
    }

    private var busPart: some View {
        Button(action: bus) {
            HStack(spacing: 4) {
                Image(systemName: "bus.fill")
                if let l = busLine, style != .icons { Text(l).font(.scaled(12, .semibold, design: .rounded)) }
            }
            .font(.scaled(14))
            .foregroundStyle(tracking ? Color.trackText : Color.quietText)
            .frame(maxWidth: .infinity, minHeight: height - 6)
            .padding(.horizontal, 6)
            .background { if tracking { TrackBreath(on: true) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(busLine.map { Text(tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
    }

    /// C: two text tabs with no track, the chosen one on a soft chip that slides across; the bus a round
    /// button at the end. Folded into the pill: the tabs turn to their icons, and the bus goes.
    /// Open and folded drawn together, cross-faded with the fold itself (it swapped in one frame halfway,
    /// the bus button vanishing with it): the text tabs fade out over the first half, the icons fade in
    /// over the second, both following your finger.
    private var quiet: some View {
        let f = min(1, max(0, folded))
        let openA = max(0, 1 - f / 0.55), foldA = max(0, (f - 0.45) / 0.55)
        return ZStack {
            quietOpen
                .opacity(openA)
                .scaleEffect(1 - 0.06 * f, anchor: .center)
                .allowsHitTesting(f < 0.5)
                .accessibilityHidden(f >= 0.5)
            quietFolded
                .opacity(foldA)
                .scaleEffect(0.94 + 0.06 * f, anchor: .center)
                .allowsHitTesting(f >= 0.5)
                .accessibilityHidden(f < 0.5)
        }
    }

    /// Folded into the pill, as the shipped segmented one: a track with the two icons, the chosen one
    /// raised; wide apart from each other, close to the pill's edge.
    private var quietFolded: some View {
        HStack(spacing: 8) {  // two wide chips that fill the pill, even margins all round
            ForEach([Model.HomeTab.nearby, .favourites], id: \.self) { t in
                let on = tab == t
                Button { select(t) } label: {
                    Image(systemName: t == .nearby ? "location.fill" : "star.fill").font(.scaled(15, .medium))
                        .foregroundStyle(on ? Color.primary : Color.quietText)
                        .frame(width: 60, height: height - 6)
                        .background {
                            if on {
                                Capsule().fill(Color(uiColor: .systemBackground).opacity(scheme == .dark ? 0.28 : 0.95))
                                    .matchedGeometryEffect(id: "foldChip", in: chip)  // its own id: the open tabs, drawn alongside, shared "chip" and pulled it out of shape
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t == .nearby ? Text("Nearby Stops") : Text("Favourites"))
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        // no track of its own: the folded panel is the track (a second grey pill inside it sat off-centre)
        .animation(.snappy(duration: 0.25, extraBounce: 0.05), value: tab)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    @AppStorage(BusButtonStyle.key) private var busStyleStored = BusButtonStyle.shipped.rawValue
    private var busStyle: String {
        #if DEBUG
        busStyleStored
        #else
        BusButtonStyle.shipped.rawValue
        #endif
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var quietOpen: some View {
        // the folded look is quietFolded, cross-faded in; at the accessibility text sizes the open tabs are
        // their icons too ("Nearby Stops" and "Favourites" were cut to "Nearb…" and "Favou…")
        let small = typeSize.isAccessibilitySize
        return HStack(spacing: 4) {
            ForEach([Model.HomeTab.nearby, .favourites], id: \.self) { t in
                let on = tab == t
                Button { select(t) } label: {
                    Group {
                        if small {
                            Image(systemName: t == .nearby ? "location.fill" : "star.fill").font(.scaled(15, .medium))
                                .frame(width: 44)
                        } else {
                            Text(t == .nearby ? "Nearby Stops" : "Favourites").font(.scaled(14, on ? .semibold : .regular)).lineLimit(1)
                                .padding(.horizontal, 14)
                        }
                    }
                    .foregroundStyle(on ? Color.primary : Color.quietText)
                    .frame(minHeight: height - 4)
                    .background {
                        // the chip slides from tab to tab, with a hairline catching the light
                        if on {
                            Capsule().fill(Color.primary.opacity(scheme == .dark ? 0.16 : 0.08))
                                .overlay(Capsule().strokeBorder(Color.primary.opacity(scheme == .dark ? 0.14 : 0.08), lineWidth: 0.5))
                                .matchedGeometryEffect(id: "chip", in: chip)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t == .nearby ? Text("Nearby Stops") : Text("Favourites"))
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
            if busStyle == BusButtonStyle.tab.rawValue || (voiceOver && busStyle == BusButtonStyle.topRight.rawValue) {
                Spacer(minLength: 4)
                // a third quiet tab, not a grey disc: "On a bus" in the tabs' own type; the bus you track
                // (or are noticed on) as its line on a soft yellow chip, the tabs' chip shape
                Button(action: bus) {
                    HStack(spacing: 5) {
                        Image(systemName: "bus.fill").font(.scaled(small ? 15 : 12))
                        if !small || busLine != nil {
                            Text(busLine ?? String(localized: "On a bus")).font(.scaled(14, busLine == nil ? .regular : .semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .foregroundStyle(tracking ? Color.trackText : busLine != nil ? Color.primary : Color.quietText)
                    .padding(.horizontal, busLine == nil ? 10 : 14)
                    .frame(minHeight: height - 4)
                    .background {
                        if tracking { TrackBreath(on: true) }
                        else if busLine != nil {
                            Capsule().strokeBorder(Color.primary.opacity(scheme == .dark ? 0.2 : 0.12), lineWidth: 0.5)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
                .accessibilityLabel(busLine.map { Text(tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
            }
        }
        .animation(.snappy(duration: 0.25, extraBounce: 0.05), value: tab)
        .animation(.snappy(duration: 0.22), value: small)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // icons in 44 pt chips: they overlapped at the largest sizes
        .frame(maxWidth: small ? nil : .infinity, minHeight: 44)
        .frame(maxWidth: .infinity)  // centred in the pill
    }
}

/// Debug → the home tabs' look.
struct HomeTabsPicker: View {
    @AppStorage(HomeTabsStyle.key) private var style = HomeTabsStyle.quiet.rawValue
    var body: some View {
        Picker("Home tabs", selection: $style) {
            ForEach(HomeTabsStyle.allCases) { Text($0.title).tag($0.rawValue) }
        }
    }
}


/// How the panel moves between home, a stop and a line: the new screen grows out of where you tapped
/// (the stop card, the line row), the old one recedes into it going back. Reduce Motion: a fade.
enum NavMotion {
    static func transition(forward: Bool, anchor: UnitPoint) -> AnyTransition {
        let small = AnyTransition.scale(scale: 0.93, anchor: anchor).combined(with: .opacity)
        let large = AnyTransition.scale(scale: 1.03, anchor: anchor).combined(with: .opacity)
        return forward ? .asymmetric(insertion: small, removal: large) : .asymmetric(insertion: large, removal: small)
    }
    /// Quick to start, settling without a wobble.
    static let curve = Animation.spring(response: 0.3, dampingFraction: 0.9)
}
