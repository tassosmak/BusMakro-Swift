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
    private var quiet: some View {
        Group { if folded > 0.5 { quietFolded } else { quietOpen } }
    }

    /// Folded into the pill, as the shipped segmented one: a track with the two icons, the chosen one
    /// raised; wide apart from each other, close to the pill's edge.
    private var quietFolded: some View {
        HStack(spacing: 30) {  // wide apart from each other
            ForEach([Model.HomeTab.nearby, .favourites], id: \.self) { t in
                let on = tab == t
                Button { select(t) } label: {
                    Image(systemName: t == .nearby ? "location.fill" : "star.fill").font(.scaled(15, .medium))
                        .foregroundStyle(on ? Color.primary : Color.quietText)
                        .frame(width: 54, height: height - 6)
                        .background {
                            if on {
                                Capsule().fill(Color(uiColor: .systemBackground).opacity(scheme == .dark ? 0.28 : 0.95))
                                    .matchedGeometryEffect(id: "chip", in: chip)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t == .nearby ? Text("Nearby Stops") : Text("Favourites"))
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.07), in: Capsule())
        .animation(.snappy(duration: 0.25, extraBounce: 0.05), value: tab)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var quietOpen: some View {
        let small = false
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
            if !small {
                Spacer(minLength: 4)
                Button(action: bus) {
                    HStack(spacing: 3) {
                        Image(systemName: "bus.fill")
                        if let l = busLine { Text(l).font(.scaled(12, .semibold, design: .rounded)) }
                    }
                    .font(.scaled(14)).foregroundStyle(tracking ? Color.trackText : Color.quietText)
                    .padding(.horizontal, busLine == nil ? 0 : 10)
                    .frame(minWidth: height, minHeight: height)
                    .background { TrackBreath(on: tracking) }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
                .accessibilityLabel(busLine.map { Text(tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
            }
        }
        .animation(.snappy(duration: 0.25, extraBounce: 0.05), value: tab)
        .animation(.snappy(duration: 0.22), value: small)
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

/// How the panel moves between home, a stop and a line (Debug → Looks → Screen changes).
enum NavMotion: String, CaseIterable, Identifiable {
    /// a cross-fade (as shipped)
    case fade
    /// slides in from the right going deeper, back from the left (as Settings)
    case push
    /// the new screen grows out of where you tapped, the old one recedes
    case grow
    /// the old content sinks a little and fades, the new rises from below
    case rise
    /// the map moves first; the panel swaps a moment later, with a short slide
    case mapLed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fade: "Fade (shipped)"
        case .push: "Push"
        case .grow: "Grow"
        case .rise: "Rise"
        case .mapLed: "Map first"
        }
    }
    static let key = "navMotion"
    static func current(_ raw: String) -> NavMotion {
        #if DEBUG
        NavMotion(rawValue: raw) ?? .fade
        #else
        .fade
        #endif
    }

    func transition(forward: Bool) -> AnyTransition {
        switch self {
        case .fade: .opacity
        case .push:
            .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
        case .grow:
            forward
                ? .asymmetric(insertion: .scale(scale: 0.9, anchor: .top).combined(with: .opacity),
                              removal: .scale(scale: 1.04, anchor: .top).combined(with: .opacity))
                : .asymmetric(insertion: .scale(scale: 1.04, anchor: .top).combined(with: .opacity),
                              removal: .scale(scale: 0.9, anchor: .top).combined(with: .opacity))
        case .rise:
            .asymmetric(insertion: .offset(y: 40).combined(with: .opacity),
                        removal: .offset(y: 24).combined(with: .opacity))
        case .mapLed:
            .asymmetric(insertion: .offset(x: forward ? 30 : -30).combined(with: .opacity).animation(.snappy(duration: 0.28).delay(0.18)),
                        removal: .opacity.animation(.easeOut(duration: 0.12)))
        }
    }

    var curve: Animation {
        switch self {
        case .fade: .easeInOut(duration: 0.25)
        case .push: .snappy(duration: 0.32, extraBounce: 0)
        case .grow: .spring(response: 0.34, dampingFraction: 0.86)
        case .rise: .snappy(duration: 0.3)
        case .mapLed: .snappy(duration: 0.28)
        }
    }
}

/// Debug → the screen-change motion.
struct NavMotionPicker: View {
    @AppStorage(NavMotion.key) private var motion = NavMotion.fade.rawValue
    var body: some View {
        Picker("Screen changes", selection: $motion) {
            ForEach(NavMotion.allCases) { Text($0.title).tag($0.rawValue) }
        }
    }
}
