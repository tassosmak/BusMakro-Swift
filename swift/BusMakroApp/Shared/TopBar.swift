import BusMakroKit
import SwiftUI

/// The floating search capsule with round buttons beside it. While you search, the capsule grows
/// over the buttons; cleared, it gives them back (layout_bar in core.py).
struct TopBar: View {
    @Binding var text: String
    @Binding var searching: Bool
    var refreshing = false
    var onRefresh: () -> Void
    var onMenu: () -> Void = {}
    /// Debug try-out: the bus control at the end of the field (its line, tracking, the action).
    var bus: (line: String?, tracking: Bool, action: () -> Void)? = nil
    /// Debug try-out: the bus control where refresh was (refresh is then a pull on the panel's list).
    var busTopRight: (line: String?, tracking: Bool, action: () -> Void)? = nil
    /// Whole-network notices (strikes, closures): a drop-down under the search field.
    var alerts: [ServiceAlert] = []
    var onHide: (ServiceAlert) -> Void = { _ in }
    @FocusState private var focused: Bool
    /// Searching: set when the field gets focus, cleared only by ✕ (or emptying it unfocused). Tapping ✕
    /// takes the focus first, so a state tied to focus removed the button before its tap landed.

    private var expanded: Bool { searching || !text.isEmpty }
    /// The capsule grows with the text size (capped, the audit found the field's text didn't follow it).
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var barHeight: CGFloat = Style.barHeight

    var body: some View {
        GlassGroup(spacing: 8) { HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 0) {
            HStack(spacing: 8) {
                // ☰ opens the side menu (where the magnifier was)
                Button(action: onMenu) {
                    Image(systemName: "line.3.horizontal").font(.scaled(16, .medium))
                        .foregroundStyle(.primary).frame(width: 28, height: barHeight)
                        // a 44 pt target (28 was easy to miss): the extra reaches into the bar's edge and the gap
                        .padding(.leading, 8).padding(.trailing, 8).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Menu")
                .padding(.leading, -8).padding(.trailing, -8)  // the icon stays where it was
                .zIndex(1)  // above the search field, which would take the overlap
                // the largest text sizes: just "Search" (the whole sentence was cut off)
                TextField(typeSize.isAccessibilitySize ? "Search" : "Search stops or lines", text: $text)
                    .textFieldStyle(.plain)
                    .font(.scaled(13))
                    .focused($focused)
                    .onSubmit { focused = false }
                    .onChange(of: focused) { if focused { searching = true } else if text.isEmpty { searching = false } }
                    .onChange(of: searching) { focused = searching }  // a result was chosen: close the keyboard; a Search link: open it
                if let bus, !expanded {
                    Button(action: bus.action) {
                        HStack(spacing: 3) {
                            Image(systemName: "bus.fill").font(.scaled(13))
                            if let l = bus.line { Text(l).font(.scaled(12, .semibold)).lineLimit(1) }
                        }
                        .foregroundStyle(bus.tracking ? Color.trackText : bus.line != nil ? Color.primary : Color.secondary)
                        .padding(.horizontal, bus.line == nil ? 4 : 9).frame(minHeight: 28)
                        .background { if bus.tracking { Capsule().fill(Color.yellow.opacity(0.34)) } }
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(bus.line.map { Text(bus.tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
                }
            }
            .padding(.leading, 8).padding(.trailing, 14)
            .frame(height: barHeight)
                // the notices hang under the field, in the same glass (not while you search)
                if !alerts.isEmpty && !expanded {
                    Divider().padding(.horizontal, 12)
                    AlertsDrop(alerts: alerts, onHide: onHide)
                        .transition(.opacity)
                }
            }
            .glass(RoundedRectangle(cornerRadius: barHeight / 2, style: .continuous))
            if expanded {
                // ✕ ends the search: a full round button beside the field (a small ✕ inside the field
                // lost its taps to the text field)
                RoundButton(symbol: "xmark", help: "Close") { text = ""; focused = false; searching = false }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            } else if let b = busTopRight {
                Button(action: b.action) {
                    HStack(spacing: 4) {
                        Image(systemName: "bus.fill").font(.scaled(15, .medium))
                        if let l = b.line { Text(l).font(.scaled(13, .semibold)).lineLimit(1) }
                    }
                    .foregroundStyle(b.tracking ? Color.trackText : Color.primary)
                    .padding(.horizontal, b.line == nil ? 0 : 12)
                    .frame(minWidth: barHeight, minHeight: barHeight)
                    .background { if b.tracking { Capsule().fill(Color.yellow.opacity(0.34)) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glass(Capsule())
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // like the other round buttons
                .accessibilityLabel(b.line.map { Text(b.tracking ? "Tracking the \($0). Open it" : "On the \($0)? Wake me at my stop") } ?? Text("On a bus? Wake me at my stop"))
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            } else {
                RoundButton(symbol: "arrow.clockwise", help: "Refresh", spinning: refreshing, action: onRefresh)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        } }
        .animation(.easeInOut(duration: 0.28), value: expanded)
    }
}

/// Recent stops as small glass chips under the search bar.
struct RecentChips: View {
    let stops: [String]
    let onTap: (Int) -> Void
    /// Your usual stop for now ("8:10 Syntagma"), first and set apart in orange.
    var usual: (title: String, time: String)? = nil
    var onUsual: () -> Void = {}

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // "recent" said once, before the first chip (on every chip it added nothing)
                Image(systemName: "clock.arrow.circlepath").font(.scaled(12, .medium)).foregroundStyle(.secondary)
                    .padding(.leading, 4).accessibilityHidden(true)
                if let u = usual {
                    Button(action: onUsual) {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles").font(.scaled(10, .semibold))
                            Text(u.title).font(.scaled(11, .semibold)).lineLimit(1)
                            Text(u.time).font(.scaled(11, .regular)).monospacedDigit().opacity(0.85)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4).frame(minHeight: Style.chipHeight)
                        .background(Color(red: 0.86, green: 0.40, blue: 0.0), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Your usual stop \(u.title) at \(u.time)"))
                }
                ForEach(Array(stops.enumerated()), id: \.offset) { i, name in
                    Button { onTap(i) } label: {
                        Text(name)
                            .font(.scaled(11, .semibold)).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 4).frame(minHeight: Style.chipHeight)
                            .glass(Capsule())
                            .frame(minHeight: 44).contentShape(Rectangle())  // a finger-sized target around the slim chip
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Recent stop \(name)"))
                }
            }
        }
    }
}

/// OASA's whole-network notices under the search field: open at first, a tap on the row folds them
/// into one line ("2 service notices ⌄") until new ones are posted.
struct AlertsDrop: View {
    let alerts: [ServiceAlert]
    /// Swiped away: this notice doesn't affect you.
    var onHide: (ServiceAlert) -> Void = { _ in }
    /// The notices that were folded away (their ids); new ones open it again.
    @AppStorage("alertsFolded") private var folded = ""
    @Environment(\.openURL) private var openURL
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM"; return f }()

    private var key: String { alerts.map(\.id).sorted().joined(separator: "|") }
    private var open: Bool { folded != key }
    private var strike: Bool { alerts.contains(where: \.strike) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.spring(response: 0.32, dampingFraction: 1)) { folded = open ? key : "" } } label: {
                HStack(spacing: 8) {
                    Image(systemName: strike ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(strike ? .red : .orange)
                    Text(strike ? String(localized: "Strike") : alerts.count == 1 ? String(localized: "Service notice") : String(localized: "\(alerts.count) service notices"))
                        .font(.scaled(12, .semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.scaled(11, .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, 14).frame(minHeight: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? Text("Hides the notices") : Text("Shows the notices"))
            if open {
                ForEach(alerts.prefix(3)) { a in
                    SwipeToHide(onTap: { if let u = URL(string: a.link), u.scheme == "https" { openURL(u) } },
                                onHide: { withAnimation(.spring(response: 0.32, dampingFraction: 1)) { onHide(a) } }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).font(.scaled(12)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(String(localized: "\(Self.day.string(from: a.date)) · tap to read")).font(.scaled(10)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                    }
                    .accessibilityHint(Text(City.current.isAthens ? "Opens the notice on oasa.gr. Swipe left to hide it." : "Opens the notice on oseth.com.gr. Swipe left to hide it."))
                    .contextMenu { Button(role: .destructive) { onHide(a) } label: { Label("Hide This Notice", systemImage: "eye.slash") } }
                    .accessibilityAction(named: Text("Hide this notice")) { onHide(a) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                Color.clear.frame(height: 6)
            }
        }
        .clipped()
    }
}

/// Swipe a row left to hide it: a red "Hide" shows behind it, and past a third of the way (or a
/// quick flick) it goes; short drags spring back. A tap (no movement) runs `onTap`: the row has no
/// Button inside, or a swipe ending on it would count as a tap too and open the notice.
struct SwipeToHide<Content: View>: View {
    var onTap: () -> Void = {}
    var onHide: () -> Void
    @ViewBuilder var content: Content
    @State private var dx: CGFloat = 0
    @State private var width: CGFloat = 300

    var body: some View {
        swipeable
    }
    /// Dragged far enough that letting go hides it: a tick, and the "Hide" label grows.
    private var armed: Bool { dx < -width / 3 }

    private var swipeable: some View {
        content
            .contentShape(Rectangle())
            .background { if dx < 0 { Rectangle().fill(.regularMaterial) } }  // the red mustn't show through the text
            .offset(x: dx)
            .frame(maxWidth: .infinity)
            // behind the row and only as tall as it (a red layer of its own size stretched the list)
            .background(alignment: .trailing) {
                // only while swiping: always there at 0 % opacity, its white text on the white card was
                // measured by the accessibility audit (and read by nothing, but drawn every frame)
                if dx < -8 {
                HStack(spacing: 6) { Image(systemName: "eye.slash.fill"); Text("Hide") }
                    .font(.scaled(12, .semibold)).foregroundStyle(.white)
                    .scaleEffect(armed ? 1.12 : 1, anchor: .trailing)
                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: armed)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .background(Color.red)
                    .accessibilityHidden(true)
                }
            }
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // a tap opens it; the swipe only starts after a real sideways move (a drag that started at the
            // first touch took the finger from the list, and the notices sheet couldn't scroll)
            .onTapGesture { if dx == 0 { onTap() } }
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { g in
                        // sideways only: a vertical drag is the list scrolling
                        guard abs(g.translation.width) > 10, abs(g.translation.width) > abs(g.translation.height) else { return }
                        dx = min(0, g.translation.width)
                    }
                    .onEnded { g in
                        if dx < -width / 3 || (dx < -20 && g.predictedEndTranslation.width < -width * 0.6) {
                            withAnimation(.easeOut(duration: 0.18)) { dx = -width }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { onHide(); dx = 0 }
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { dx = 0 }
                        }
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, on in on }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
    }
}

/// On the home screen: the trip you're following, or the one you planned in the last 45 minutes, a tap
/// away again (closing the planner lost it). ✕ forgets a planned one.
struct ActiveTripPill: View {
    @Bindable var model: Model
    var body: some View {
        let following = model.followed
        let planned = model.activeTrip.flatMap { Date().timeIntervalSince($0.at) < 45 * 60 ? $0 : nil }
        // a minute's tick, so it goes away by itself 45 minutes after you planned it
        TimelineView(.everyMinute) { _ in pill(following: following, planned: model.activeTrip.flatMap { Date().timeIntervalSince($0.at) < 45 * 60 ? $0 : nil }) }
    }

    @ViewBuilder private func pill(following: FollowedTrip?, planned: (from: TripEnd, to: TripPlanner.Place, at: Date)?) -> some View {
        if following != nil || planned != nil {
            HStack(spacing: 10) {
                Button {
                    if following != nil { model.reopenFollowed = true } else if let p = planned { model.tripFrom = p.from; model.tripTo = p.to }
                    model.showTrip = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: following != nil ? "location.north.line.fill" : "point.topleft.down.to.point.bottomright.curvepath.fill")
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(String(localized: "Trip to \(following?.trip.legs.last?.to.name ?? planned?.to.name ?? "")"))
                                .font(.scaled(13, .semibold)).lineLimit(1)
                            Text(following.map { String(localized: "Following · step \(min($0.step + 1, $0.trip.legs.count)) of \($0.trip.legs.count)") }
                                 ?? String(localized: "Planned \(planned!.at.formatted(date: .omitted, time: .shortened)) · tap to see it again"))
                                .font(.scaled(11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if following == nil {
                    Button { withAnimation(.snappy) { model.activeTrip = nil } } label: {
                        Image(systemName: "xmark").font(.scaled(11, .semibold)).foregroundStyle(.secondary).frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain).accessibilityLabel(Text("Forget this trip"))
                }
            }
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
            .glass(Capsule())
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}
