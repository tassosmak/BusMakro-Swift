import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BusMakroWidgets: WidgetBundle {
    var body: some Widget {
        BusLiveActivity()
        TripLiveActivity()
        NextBusesWidget()
        if #available(iOS 18.0, *) {  // Control Center buttons
            NextBusesControl()
            TakeMeHomeControl()
            PlanTripControl()
        }
    }
}

/// The bus alert on the lock screen and in the Dynamic Island: line, stop, a live countdown and
/// how many stops the bus still has to go.
struct BusLiveActivity: Widget {
    /// The last stops: the minutes turn orange so they catch your eye.
    static func close(_ s: BusActivityAttributes.ContentState) -> Bool { s.arrived || s.stopsAway <= 2 }
    /// The app's colours: green live minutes, orange for "act now".
    static let live = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemGreen : UIColor(red: 0.106, green: 0.498, blue: 0.227, alpha: 1) })
    static let act = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.702, green: 0.361, blue: 0.0, alpha: 1) })
    static func tint(_ s: BusActivityAttributes.ContentState) -> Color { close(s) || s.leaveNow ? act : live }

    // (on an Apple Watch, iOS 18 shows it in the Smart Stack by itself, from the compact views below)
    var body: some WidgetConfiguration { Self.configuration().onWatchToo() }

    static func configuration() -> some WidgetConfiguration {
        ActivityConfiguration(for: BusActivityAttributes.self) { ctx in
            // the app's card: the system's light (or dark) Lock Screen material, not a black slab
            LockScreenOrWatch(ctx: ctx)
                .activityBackgroundTint(nil)
                // a ride opens its line (your bus on the map); an alert opens the stop you're waiting at
                .widgetURL(URL(string: "busmakro://line/\(ctx.attributes.line)?stop=\(ctx.attributes.stopID)&bus=\(ctx.attributes.bus)"))  // that bus, followed (the line or stop alone lost which one)
        } dynamicIsland: { ctx in
            DynamicIsland {
                // long press: the app's arrival card on the island's black: badge and stop, the minutes, the stops to go
                DynamicIslandExpandedRegion(.leading) {
                    LineBadge(line: ctx.attributes.line, small: true).padding(.leading, 6).padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Minutes(state: ctx.state, size: 26).foregroundStyle(tint(ctx.state).island)
                        .padding(.trailing, 6).padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        HStack {
                            SubLine(state: ctx.state).font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 8)
                            StopsDots(state: ctx.state, alertAt: ctx.attributes.alertAt)
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 4)
                }
            } compactLeading: {
                LineBadge(line: ctx.attributes.line, small: true)
            } compactTrailing: {
                Minutes(state: ctx.state, size: 15).foregroundStyle(tint(ctx.state).island).frame(maxWidth: 64)
            } minimal: {
                // sharing the island: just the minutes
                Minutes(state: ctx.state, size: 13, unit: false).foregroundStyle(tint(ctx.state).island).minimumScaleFactor(0.6)
            }
            .widgetURL(URL(string: "busmakro://line/\(ctx.attributes.line)?stop=\(ctx.attributes.stopID)&bus=\(ctx.attributes.bus)"))  // that bus, followed (the line or stop alone lost which one)
        }
    }
}

private extension Color {
    /// The island is always black: the dark mode shade of a colour.
    var island: Color { Color(UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))) }
}

extension WidgetConfiguration {
    /// Its own Apple Watch layout in the Smart Stack (iOS 18 on; before it the Watch draws the
    /// Dynamic Island's compact views).
    func onWatchToo() -> some WidgetConfiguration {
        if #available(iOS 18.0, *) { return supplementalActivityFamilies([.small]) }
        return self
    }
}

/// The Lock Screen's card, or on an Apple Watch (the .small family) the Watch's.
private struct LockScreenOrWatch: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    var body: some View {
        if #available(iOS 18.0, *) { FamilySwitch(ctx: ctx) } else { LockScreenView(ctx: ctx) }
    }
}

@available(iOS 18.0, *)
private struct FamilySwitch: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    @Environment(\.activityFamily) private var family
    var body: some View {
        if family == .small { WatchActivityView(ctx: ctx) } else { LockScreenView(ctx: ctx) }
    }
}

/// On the Watch's Smart Stack: the line's badge and the stop on top, the minutes big below.
private struct WatchActivityView: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                LineBadge(line: ctx.attributes.line, small: true)
                Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline) {
                Minutes(state: ctx.state, size: 30).foregroundStyle(BusLiveActivity.tint(ctx.state).island)
                Spacer(minLength: 4)
                if !ctx.state.arrived {
                    Text(ctx.state.stopsAway == 1 ? String(localized: "1 stop") : String(localized: "\(ctx.state.stopsAway) stops"))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The Lock Screen: the app's arrival card. The line's blue badge and the stop, the minutes big in
/// green (orange near the end), what's next and the stops to go; the road to the stop beside it.
private struct LockScreenView: View {
    let ctx: ActivityViewContext<BusActivityAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    LineBadge(line: ctx.attributes.line)
                    Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                        .font(.system(size: 15, weight: .semibold)).lineLimit(2)
                }
                Minutes(state: ctx.state, size: 40).foregroundStyle(BusLiveActivity.tint(ctx.state))
                    .minimumScaleFactor(0.6).lineLimit(1)
                HStack(spacing: 10) {
                    SubLine(state: ctx.state).font(.system(size: 13, weight: .medium))
                    StopsDots(state: ctx.state, alertAt: ctx.attributes.alertAt)
                }
            }
            Spacer(minLength: 0)
            RouteThumb(file: ctx.state.mapFile)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

/// The road from the bus to your stop (drawn by the app into the App Group), as a rounded tile like
/// the app's map. Nothing while the app hasn't drawn one yet.
private struct RouteThumb: View {
    let file: String?
    private var image: UIImage? {
        guard let file, let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.tassosmak.busmakro") else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent("LiveMaps").appendingPathComponent(file).path)
    }
    var body: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
                .accessibilityHidden(true)
        }
    }
}

/// "4 min" as the app writes it (the number big, "min" smaller), counting down by itself between
/// updates, then "Now".
private struct Minutes: View {
    let state: BusActivityAttributes.ContentState
    let size: CGFloat
    var unit = true
    var body: some View {
        if state.arrived || state.arrival <= .now {
            Text("Now").font(.system(size: size, weight: .semibold, design: .rounded))
        } else {
            let m = max(1, Int((state.arrival.timeIntervalSinceNow / 60).rounded(.up)))
            (Text("\(m)").font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
             + Text(unit ? " min" : "").font(.system(size: size * 0.5, weight: .semibold, design: .rounded)))
                .accessibilityLabel(m == 1 ? Text("in 1 minute") : Text("in \(m) minutes"))
        }
    }
}

/// A dot for each stop still to go (up to 8), the alert's stops orange, then the pin of your stop.
private struct StopsDots: View {
    let state: BusActivityAttributes.ContentState
    let alertAt: Int
    var body: some View {
        if !state.arrived, state.stopsAway > 0 {
            HStack(spacing: 3) {
                ForEach(0..<min(8, state.stopsAway), id: \.self) { i in
                    Circle().fill(i >= min(8, state.stopsAway) - alertAt ? BusLiveActivity.act : Color.secondary.opacity(0.45)).frame(width: 5, height: 5)
                }
                Image(systemName: "mappin").font(.system(size: 9, weight: .semibold)).foregroundStyle(BusLiveActivity.act)
            }
            .accessibilityHidden(true)
        }
    }
}

/// Under the stop: "Leave now", "Arriving", "4 stops · 🚶 5 min" or "4 stops away".
private struct SubLine: View {
    let state: BusActivityAttributes.ContentState
    var body: some View {
        Group {
            if state.leaveNow && !state.arrived { Text("Leave now") }
            else if state.arrived || state.stopsAway == 0 { Text("Arriving") }
            else if let w = state.walkMinutes { Text("\(state.stopsAway) stops · \(Image(systemName: "figure.walk")) \(w) min") }
            else { Text(state.stopsAway == 1 ? String(localized: "1 stop away") : String(localized: "\(state.stopsAway) stops away")) }
        }
        .foregroundStyle(state.leaveNow ? BusLiveActivity.act : .secondary)
        .lineLimit(1)
    }
}

private struct LineBadge: View {
    let line: String
    /// The island's compact size.
    var small = false
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        // the app's badge: its strong blue with white text, a rounded rectangle
        let text = Text(line).font(.system(size: small ? 13 : 15, weight: .semibold, design: .rounded))
            .frame(minWidth: small ? 30 : 46).frame(height: small ? 20 : 28).padding(.horizontal, small ? 3 : 4)
        let shape = RoundedRectangle(cornerRadius: small ? 6 : 8, style: .continuous)
        if mode == .fullColor {
            text.foregroundStyle(.white).background(Color(red: 0.0, green: 0.36, blue: 0.85), in: shape)
        } else {
            // a one-colour style (StandBy at night, a tinted or clear Lock Screen): an outline, not a blank box
            text.foregroundStyle(Color.primary).overlay(shape.strokeBorder(Color.primary, lineWidth: 1.5))
        }
    }
}

/// A followed trip on the Lock Screen and in the Dynamic Island, in the app's look (as the bus alert's):
/// the step's badge (the ride's line in its colour, or a walk), the step in words, when you get there,
/// and a bar of the steps.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { ctx in
            TripLockScreen(ctx: ctx)
                .activityBackgroundTint(nil)
                .widgetURL(URL(string: "busmakro://plan"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StepBadge(state: ctx.state, small: true).padding(.leading, 6).padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TripTrailing(state: ctx.state, arrive: ctx.attributes.arrive, size: 22, onIsland: true)
                        .padding(.trailing, 6).padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ctx.state.headline).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        HStack(spacing: 8) {
                            Text(ctx.state.detail).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 8)
                            TripProgress(step: ctx.state.step, steps: ctx.attributes.steps, done: ctx.state.done)
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 4)
                }
            } compactLeading: {
                StepBadge(state: ctx.state, small: true)
            } compactTrailing: {
                TripTrailing(state: ctx.state, arrive: ctx.attributes.arrive, size: 15, onIsland: true, short: true).frame(maxWidth: 64)
            } minimal: {
                StepBadge(state: ctx.state, small: true, iconOnly: true)
            }
            .widgetURL(URL(string: "busmakro://plan"))
        }
    }
}

/// The trip's card: the step's badge and the step in words on the left, the stops left (a ride) or the
/// arrival time big on the right, and below the bar of steps and where you're going.
private struct TripLockScreen: View {
    let ctx: ActivityViewContext<TripActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                StepBadge(state: ctx.state)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.state.headline).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                    Text(ctx.state.detail).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ctx.state.stopsLeft.map { $0 <= 1 } ?? false ? BusLiveActivity.act : .secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                TripTrailing(state: ctx.state, arrive: ctx.attributes.arrive, size: 30)
            }
            HStack(spacing: 10) {
                TripProgress(step: ctx.state.step, steps: ctx.attributes.steps, done: ctx.state.done)
                Spacer(minLength: 8)
                Label {
                    (Text(ctx.attributes.destination) + Text(" · ") + Text(ctx.attributes.arrive, style: .time)).lineLimit(1)
                } icon: { Image(systemName: "mappin") }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

/// A ride: its line as the app's badge, in the line's colour (blue for a bus, the metro line's own);
/// a walk: the walker on a grey tile; there: a green flag.
private struct StepBadge: View {
    let state: TripActivityAttributes.ContentState
    var small = false
    var iconOnly = false
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let tint = state.done ? BusLiveActivity.live.island : state.line.isEmpty ? Color.gray.opacity(0.5)
            : state.color.isEmpty ? Color(red: 0.0, green: 0.36, blue: 0.85) : Color(tripHex: state.color)
        let shape = RoundedRectangle(cornerRadius: small ? 6 : 8, style: .continuous)
        Group {
            if state.done { Image(systemName: "flag.checkered").font(.system(size: small ? 11 : 14, weight: .semibold)) }
            else if state.line.isEmpty || iconOnly { Image(systemName: state.symbol).font(.system(size: small ? 11 : 15, weight: .semibold)) }
            else { Text(state.line).font(.system(size: small ? 13 : 15, weight: .semibold, design: .rounded)) }
        }
        .frame(minWidth: small ? (iconOnly ? 20 : 30) : 46).frame(height: small ? 20 : 28).padding(.horizontal, small ? 3 : 4)
        .foregroundStyle(mode == .fullColor ? Color.white : .primary)
        .background(mode == .fullColor ? tint : .clear, in: shape)
        .overlay(shape.strokeBorder(mode == .fullColor ? Color.clear : .primary, lineWidth: 1.5))
    }
}

/// On a ride: the stops still to go, big ("3 stops", orange in the last); otherwise when you arrive.
private struct TripTrailing: View {
    let state: TripActivityAttributes.ContentState
    let arrive: Date
    let size: CGFloat
    var onIsland = false
    /// The compact island: just the number, or the time.
    var short = false
    var body: some View {
        if let left = state.stopsLeft, !state.done {
            let tint = left <= 1 ? BusLiveActivity.act : BusLiveActivity.live
            VStack(alignment: .trailing, spacing: 0) {
                (Text(left == 0 ? String(localized: "Now") : "\(left)").font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
                 + Text(short || left == 0 ? "" : left == 1 ? String(localized: " stop") : String(localized: " stops"))
                    .font(.system(size: size * 0.5, weight: .semibold, design: .rounded)))
                    .foregroundStyle(onIsland ? tint.island : tint)
            }
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                Text(arrive, style: .time).font(.system(size: short ? 13 : size * 0.7, weight: .semibold, design: .rounded))
                    .foregroundStyle(onIsland ? Color.white : .primary)
                if !short { Text("arrive").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary) }
            }
        }
    }
}

/// One mark a step: done green, now long, to come grey.
private struct TripProgress: View {
    let step: Int, steps: Int, done: Bool
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(1, steps), id: \.self) { i in
                Capsule().fill(done || i < step ? BusLiveActivity.live : i == step ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: i == step && !done ? 18 : 6, height: 6)
            }
        }
        .accessibilityLabel(Text("Step \(min(step + 1, steps)) of \(steps)"))
    }
}

private extension Color {
    /// "#RRGGBB" (the widget extension has no copy of the app's colour helpers).
    init(tripHex: String) {
        let v = Int(tripHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
