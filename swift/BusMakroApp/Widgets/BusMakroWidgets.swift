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
    private static let green = Color(red: 0.10, green: 0.53, blue: 0.33)
    /// The last stops: the island turns orange so it catches your eye.
    static func close(_ s: BusActivityAttributes.ContentState) -> Bool { s.arrived || s.stopsAway <= 2 }

    // (on an Apple Watch, iOS 18 shows it in the Smart Stack by itself, from the compact views below)
    var body: some WidgetConfiguration { Self.configuration().onWatchToo() }

    static func configuration() -> some WidgetConfiguration {
        ActivityConfiguration(for: BusActivityAttributes.self) { ctx in
            LockScreenOrWatch(ctx: ctx)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
                // a ride opens its line (your bus on the map); an alert opens the stop you're waiting at
                .widgetURL(URL(string: ctx.attributes.riding ? "busmakro://line/\(ctx.attributes.line)" : "busmakro://stop/\(ctx.attributes.stopID)"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                // long press: the Lock Screen's look, smaller — line, big minutes and the stop on the
                // left, the road to your stop on the right fading in from the black
                // one card, as on the Lock Screen: the map takes the whole right side, full height
                DynamicIslandExpandedRegion(.bottom) {
                    ZStack(alignment: .leading) {
                        // past the island's inner margins to its edge: right, bottom and up under the camera
                        RouteMap(file: ctx.state.mapFile, width: 228, soft: true)
                            .padding(.trailing, -18).padding(.bottom, -16).padding(.top, -12)
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 5) {
                                Image(systemName: ctx.attributes.riding ? "figure.seated.side" : "bus.fill").font(.system(size: 12, weight: .bold))
                                Text(ctx.attributes.line).font(.system(size: 15, weight: .heavy, design: .rounded))
                            }
                            .foregroundStyle(.white.opacity(0.75))
                            Countdown(state: ctx.state, stale: ctx.isStale)
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                                .foregroundStyle(Self.close(ctx.state) || ctx.state.leaveNow ? Color.orange : .white)
                                .minimumScaleFactor(0.6).lineLimit(1)
                            Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                            SubLine(state: ctx.state).font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.leading, 8)
                        .frame(maxWidth: 190, alignment: .leading)
                    }
                    .frame(height: 104)
                    .padding(.bottom, 2)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: ctx.state.leaveNow ? "figure.walk.motion" : "bus.fill").font(.system(size: 12, weight: .bold))
                    Text(ctx.attributes.line).font(.system(size: 15, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(ctx.state.leaveNow ? Color.orange : .white)
            } compactTrailing: {
                Countdown(state: ctx.state, stale: ctx.isStale).font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Self.close(ctx.state) || ctx.state.leaveNow ? Color.orange : .white)
                    .frame(maxWidth: 64)
            } minimal: {
                // sharing the island: just the minutes
                Countdown(state: ctx.state, stale: ctx.isStale).font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Self.close(ctx.state) || ctx.state.leaveNow ? Color.orange : .white)
                    .minimumScaleFactor(0.6)
            }
            .widgetURL(URL(string: ctx.attributes.riding ? "busmakro://line/\(ctx.attributes.line)" : "busmakro://stop/\(ctx.attributes.stopID)"))
        }
    }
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

/// On the Watch's Smart Stack: the line's badge and the stop on top, the minutes big below, orange
/// in the last stops (as the island), and how far the bus still is.
private struct WatchActivityView: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(ctx.attributes.line)
                    .font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color(red: 0.0, green: 0.36, blue: 0.85), in: RoundedRectangle(cornerRadius: 6))
                Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline) {
                Countdown(state: ctx.state, stale: ctx.isStale)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(BusLiveActivity.close(ctx.state) || ctx.state.leaveNow ? Color.orange : .green)
                Spacer(minLength: 4)
                if !ctx.state.arrived {
                    Text(ctx.state.stopsAway == 1 ? String(localized: "1 stop") : String(localized: "\(ctx.state.stopsAway) stops"))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The Lock Screen: black; on the left, big and bold, the line, the minutes and the stop; on the
/// right, the map of the road from the bus to your stop, fading into the black.
private struct LockScreenView: View {
    let ctx: ActivityViewContext<BusActivityAttributes>

    private var accent: Color { BusLiveActivity.close(ctx.state) || ctx.state.leaveNow ? .orange : .white }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black
            RouteMap(file: ctx.state.mapFile, width: 210)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: ctx.attributes.riding ? "figure.seated.side" : "bus.fill").font(.system(size: 13, weight: .bold))
                    Text(ctx.attributes.line).font(.system(size: 17, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.75))
                Countdown(state: ctx.state, stale: ctx.isStale)
                    .font(.system(size: 50, weight: .heavy, design: .rounded))
                    .foregroundStyle(accent)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                SubLine(state: ctx.state).font(.system(size: 13, weight: .semibold)).padding(.top, 2)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: 200, alignment: .leading)
        }
        .frame(height: 140)
        .accessibilityElement(children: .combine)
    }
}

/// The map of the road from the bus to your stop (drawn by the app into the App Group), on the
/// right, fading in from the black on the left. Nothing while the app hasn't drawn one yet.
private struct RouteMap: View {
    let file: String?
    let width: CGFloat
    /// In the Dynamic Island: rounded and fading out on every side, so it melts into the island's
    /// black instead of sitting in it as a rectangle (on the Lock Screen it fills the card's right).
    var soft = false
    private var image: UIImage? {
        guard let file, let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.tassosmak.busmakro") else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent("LiveMaps").appendingPathComponent(file).path)
    }
    var body: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: width).frame(maxHeight: .infinity).clipped()
                // fading in from the left (the text's side); in the island also at the top, bottom and right
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.15), location: 0.18),
                                           .init(color: .black, location: 0.62)],
                                   startPoint: .leading, endPoint: .trailing)
                    .mask {
                        // the island: a short fade at the top, under the camera, so the map doesn't start at a line
                        LinearGradient(stops: [.init(color: soft ? .clear : .black, location: 0), .init(color: .black, location: soft ? 0.3 : 0)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
                .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: soft ? 46 : 0, topTrailingRadius: soft ? 46 : 0, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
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
        .foregroundStyle(state.leaveNow ? Color.orange : .white.opacity(0.6))
        .lineLimit(1)
    }
}

/// "4 min" counting down by itself between updates, then "Now".
/// Minutes to the stop, short: "3'". Set by the app on each reading; if no fresh reading came for a
/// minute (iOS paused the app), the minutes would be stale, so it shows the arrival time ("17:42").
private struct Countdown: View {
    let state: BusActivityAttributes.ContentState
    var stale = false
    var body: some View {
        if state.arrived || state.arrival <= .now {
            Text("Now").foregroundStyle(.orange)
        } else {  // always minutes left (worked out again each time iOS draws it, also once it's stale)
            let m = max(1, Int((state.arrival.timeIntervalSinceNow / 60).rounded(.up)))
            Text("\(m)'").monospacedDigit()
                .accessibilityLabel(m == 1 ? Text("in 1 minute") : Text("in \(m) minutes"))  // not "4 apostrophe"
        }
    }
}

/// "🚶 6 min" to the stop you're waiting at; orange when the bus gets there first ("leave now").
private struct WalkLabel: View {
    let state: BusActivityAttributes.ContentState
    var body: some View {
        if state.leaveNow && !state.arrived {
            Label { Text("Leave now") } icon: { Image(systemName: "figure.walk.motion") }
                .font(.caption.weight(.bold)).labelStyle(.titleAndIcon).foregroundStyle(.orange)
        } else if let w = state.walkMinutes, !state.arrived {
            let tight = state.arrival.timeIntervalSinceNow / 60 <= Double(w)
            Label { Text("\(w) min") } icon: { Image(systemName: "figure.walk") }
                .font(.caption.weight(.semibold)).labelStyle(.titleAndIcon)
                .foregroundStyle(tight ? Color.orange : .secondary)
                .accessibilityLabel(Text("\(w) minutes walk to the stop"))
        }
    }
}

/// Dots for the stops still to go (up to 8), and the words.
private struct StopsBar: View {
    let state: BusActivityAttributes.ContentState
    let alertAt: Int
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<min(8, max(state.stopsAway, 1)), id: \.self) { i in
                    Circle().fill(i < alertAt ? Color.orange : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                }
                Image(systemName: "mappin.circle.fill").foregroundStyle(.orange).font(.system(size: 13))
            }
            .accessibilityHidden(true)  // the dots say what the words next to them say
            Text(state.arrived || state.stopsAway == 0 ? String(localized: "Arriving")
                 : state.stopsAway == 1 ? String(localized: "1 stop away")
                 : String(localized: "\(state.stopsAway) stops away"))
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

private struct LineBadge: View {
    let line: String
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let text = Text(line).font(.system(size: 15, weight: .bold, design: .rounded))
            .frame(minWidth: 46).frame(height: 28).padding(.horizontal, 4)
        let shape = RoundedRectangle(cornerRadius: 8)
        if mode == .fullColor {
            text.foregroundStyle(.white).background(.blue, in: shape)
        } else {
            // a one-colour style (StandBy at night, a tinted or clear Lock Screen): an outline, not a blank box
            text.foregroundStyle(Color.primary).overlay(shape.strokeBorder(Color.primary, lineWidth: 1.5))
        }
    }
}

/// A followed trip on the Lock Screen and in the Dynamic Island: the step you're on, in words,
/// with the ride's line, the stops left, and when you'll get there.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { ctx in
            TripLockScreen(ctx: ctx)
                .activityBackgroundTint(nil)
                .widgetURL(URL(string: "busmakro://plan"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TripStepIcon(state: ctx.state).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(ctx.attributes.arrive, style: .time).font(.system(size: 17, weight: .bold, design: .rounded))
                        Text("arrive").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ctx.state.headline).font(.headline).lineLimit(1)
                        HStack {
                            Text(ctx.state.detail).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            TripProgress(step: ctx.state.step, steps: ctx.attributes.steps, done: ctx.state.done)
                        }
                    }
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: ctx.state.symbol).foregroundStyle(ctx.state.color.isEmpty ? Color.cyan : Color(tripHex: ctx.state.color))
                    if !ctx.state.line.isEmpty { Text(ctx.state.line).font(.system(size: 14, weight: .bold, design: .rounded)) }
                }
            } compactTrailing: {
                if let left = ctx.state.stopsLeft {
                    Text(left == 0 ? "Now" : "\(left)").font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(left <= 1 ? .orange : .primary)
                } else {
                    Text(ctx.attributes.arrive, style: .time).font(.system(size: 13, weight: .semibold, design: .rounded)).frame(maxWidth: 56)
                }
            } minimal: {
                Image(systemName: ctx.state.symbol)
            }
            .widgetURL(URL(string: "busmakro://plan"))
        }
    }
}

private struct TripLockScreen: View {
    let ctx: ActivityViewContext<TripActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                TripStepIcon(state: ctx.state)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.state.headline).font(.headline).lineLimit(2)
                    Text(ctx.state.detail).font(.subheadline.weight(.semibold))
                        .foregroundStyle(ctx.state.stopsLeft.map { $0 <= 1 } ?? false ? Color.orange : .secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack {
                TripProgress(step: ctx.state.step, steps: ctx.attributes.steps, done: ctx.state.done)
                Spacer()
                Label {
                    (Text(ctx.attributes.destination) + Text(" · ") + Text(ctx.attributes.arrive, style: .time)).lineLimit(1)
                } icon: { Image(systemName: "flag.checkered") }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

private struct TripStepIcon: View {
    let state: TripActivityAttributes.ContentState
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let tint = state.done ? Color.red : state.color.isEmpty ? Color.cyan : Color(tripHex: state.color)
        let shape = RoundedRectangle(cornerRadius: 10)
        VStack(spacing: 1) {
            Image(systemName: state.symbol).font(.system(size: 17, weight: .bold))
            if !state.line.isEmpty { Text(state.line).font(.system(size: 11, weight: .heavy, design: .rounded)) }
        }
        .frame(width: 46, height: 46)
        .foregroundStyle(mode == .fullColor ? Color.white : .primary)
        .background(mode == .fullColor ? tint : .clear, in: shape)
        .overlay(shape.strokeBorder(mode == .fullColor ? Color.clear : .primary, lineWidth: 1.5))
    }
}

/// One dot a step: done, now (long), to come.
private struct TripProgress: View {
    let step: Int, steps: Int, done: Bool
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(1, steps), id: \.self) { i in
                Capsule().fill(done || i < step ? Color.green : i == step ? Color.primary : Color.secondary.opacity(0.4))
                    .frame(width: i == step && !done ? 16 : 7, height: 7)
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
