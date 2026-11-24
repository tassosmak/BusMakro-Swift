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
        case .system: "Segmented (shipped)"
        case .pill: "A · One pill, bus included"
        case .icons: "B · Icons only"
        case .quiet: "C · Quiet text tabs"
        }
    }
    static let key = "homeTabsStyle"
    /// The chosen one; releases always draw the shipped one.
    static var current: HomeTabsStyle {
        #if DEBUG
        return UserDefaults.standard.string(forKey: key).flatMap(HomeTabsStyle.init) ?? .system
        #else
        return .system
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
    @Environment(\.colorScheme) private var scheme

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

    /// C: two text tabs with no track (the chosen one on a soft chip), the bus a round button at the end.
    private var quiet: some View {
        HStack(spacing: 4) {
            ForEach([Model.HomeTab.nearby, .favourites], id: \.self) { t in
                let on = tab == t
                Button { select(t) } label: {
                    Text(t == .nearby ? "Nearby Stops" : "Favourites")
                        .font(.scaled(14, on ? .semibold : .regular)).lineLimit(1)
                        .foregroundStyle(on ? Color.primary : Color.quietText)
                        .padding(.horizontal, 14).frame(minHeight: height - 4)
                        .background { if on { Capsule().fill(Color.primary.opacity(scheme == .dark ? 0.16 : 0.08)) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected] : [])
                .animation(.snappy(duration: 0.2), value: tab)
            }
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
            .accessibilityLabel(busLine.map { Text(tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
        }
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}

/// Debug → the home tabs' look.
struct HomeTabsPicker: View {
    @AppStorage(HomeTabsStyle.key) private var style = HomeTabsStyle.system.rawValue
    var body: some View {
        Picker("Home tabs", selection: $style) {
            ForEach(HomeTabsStyle.allCases) { Text($0.title).tag($0.rawValue) }
        }
    }
}
