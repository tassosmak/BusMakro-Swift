import SwiftUI
import BusMakroKit

/// Where the "On a bus" control lives at home (Debug → Looks → Bus button): trying out places other
/// than the panel's tabs, where it didn't fit.
enum BusButtonStyle: String, CaseIterable, Identifiable {
    /// A third quiet tab in the panel (as it was)
    case tab
    /// A round map button on the left, above the notices
    case map
    /// Only when it matters: a pill above the panel when you're noticed on a bus or track one
    case pill
    /// At the end of the search bar
    case search
    /// The map button, and the pill instead of it when you're noticed on a bus or track one
    case mapPill
    /// Where refresh was, top right; refresh by pulling the panel's list down
    case topRight

    static let key = "busButtonStyle"
    /// Shipped in 1.3 (3): top right, pull the list to refresh. Debug can still try the others.
    static let shipped = BusButtonStyle.topRight
    static var current: BusButtonStyle {
        #if DEBUG
        return BusButtonStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? shipped
        #else
        return shipped
        #endif
    }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tab: "In the tabs"
        case .map: "Map button"
        case .pill: "Pill, only when it matters"
        case .search: "In the search bar"
        case .mapPill: "Map button + pill"
        case .topRight: "Top right, pull the list to refresh"
        }
    }
}

extension Model {
    /// The bus you track, else the one you're noticed on.
    var busButtonLine: String? { tracked?.line ?? onBoard?.line }

    /// Pull to refresh (the panel's lists): everything asked again, nothing from memory, like the button.
    func pullRefresh() async {
        await OASAClient.forgetRecent()
        await retry()
    }

    /// The bus control, wherever it is: the tracked bus, else the one you're noticed on, else pick it.
    func busButtonTapped() {
        if tracked != nil { openTracked() }
        else if let o = onBoard { offerRide(line: o.line, bus: o.bus) } else { showPickBus = true }
    }
}

/// The map's round bus button: plain like the others; tracking, yellow with the line.
struct BusMapButton: View {
    @Bindable var model: Model
    var body: some View {
        let line = model.busButtonLine, tracking = model.tracked != nil
        Button { model.busButtonTapped() } label: {
            HStack(spacing: 4) {
                Image(systemName: "bus.fill").font(.scaled(15, .medium))
                if let line { Text(line).font(.scaled(13, .semibold)).lineLimit(1) }
            }
            .foregroundStyle(tracking ? Color.trackText : Color.primary)
            .padding(.horizontal, line == nil ? 0 : 12)
            .frame(minWidth: Style.roundButton, minHeight: Style.roundButton)
            .background { if tracking { Capsule().fill(Color.yellow.opacity(0.34)) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(Capsule())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(line.map { Text(tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
    }
}

/// Above the panel, only while it matters: the bus you track, or the one you seem to be on.
struct BusPill: View {
    @Bindable var model: Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var shown: Bool {
        let s = BusButtonStyle.current
        return model.screen == .home && (s == .pill || s == .mapPill) && model.busButtonLine != nil
    }
    var body: some View {
        if shown, let line = model.busButtonLine {
            let tracking = model.tracked != nil
            Button { model.busButtonTapped() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bus.fill").font(.scaled(12, .semibold)).foregroundStyle(tracking ? Color.trackText : Color.strongBlue)
                    Text(tracking ? String(localized: "Tracking the \(line)") : String(localized: "On the \(line)? Wake me at my stop"))
                        .font(.scaled(12, .semibold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.scaled(10, .semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background { if tracking { Capsule().fill(Color.yellow.opacity(0.3)) } }
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
        }
    }
}

/// Debug → Looks: where the bus control lives.
struct BusButtonPicker: View {
    @AppStorage(BusButtonStyle.key) private var style = BusButtonStyle.shipped.rawValue
    var body: some View {
        Picker("Bus button", selection: $style) {
            ForEach(BusButtonStyle.allCases) { Text($0.title).tag($0.rawValue) }
        }
    }
}

/// A scroll view you pull down to refresh, its spinner in a row of its own above the list: iOS's own
/// (`.refreshable`) let the list spring back while it spun, and the spinner sat on the first stop's card.
struct PullScroll<Content: View>: View {
    let action: () async -> Void
    @ViewBuilder var content: Content
    @State private var pull: CGFloat = 0
    @State private var refreshing = false
    @State private var armed = true
    private let trigger: CGFloat = 56

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // where the list's top is in the scroll view (one measurement: two on-screen ones, the list's and
                // the scroll view's, arrived one after the other, and a quick drag of the panel read as a pull)
                Color.clear.frame(height: 0)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { changed($0) }
                if refreshing {
                    ProgressView().frame(maxWidth: .infinity).frame(height: 44)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                content
            }
            // while pulling: the arrow in the gap above the list, filling in towards the point it refreshes
            .overlay(alignment: .top) {
                if !refreshing && pull > 6 {
                    Image(systemName: pull >= trigger ? "arrow.clockwise" : "arrow.down")
                        .font(.scaled(15, .semibold)).foregroundStyle(.secondary)
                        .opacity(Double(min(1, pull / trigger)))
                        .offset(y: -pull / 2 - 9)
                        .transition(.identity)  // gone at once as the spinner comes (it faded out on top of it)
                        .accessibilityHidden(true)
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: refreshing) { _, now in now }
        // VoiceOver can't pull: Refresh is one of the list's actions
        .accessibilityAction(named: Text("Refresh")) { Task { await action() } }
    }

    /// How far the list is pulled past its top, and the refresh once it's pulled far enough.
    private func changed(_ y: CGFloat) {
        pull = max(0, y)
        if y < 4 { armed = true }
        guard y >= trigger, armed, !refreshing else { return }
        armed = false
        withAnimation(.snappy) { refreshing = true }
        Task {
            async let minimum: Void = { try? await Task.sleep(for: .milliseconds(600)) }()
            await action()
            await minimum
            withAnimation(.snappy) { refreshing = false }
        }
    }
}

