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
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BusActivityAttributes.self) { ctx in
            LockScreenView(ctx: ctx)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
                // a ride opens its line (your bus on the map); an alert opens the stop you're waiting at
                .widgetURL(URL(string: ctx.attributes.riding ? "busmakro://line/\(ctx.attributes.line)" : "busmakro://stop/\(ctx.attributes.stopID)"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                // long press: the Lock Screen's card, smaller — line and stop | minutes, the bar below
                DynamicIslandExpandedRegion(.leading) {
                    LineAndStop(ctx: ctx, size: 26).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Minutes(ctx: ctx, size: 34).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        ArrivalBar(state: ctx.state)
                        SubLine(state: ctx.state).font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 6).padding(.top, 4)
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
                // sharing the island: a ring filling up to the arrival, the minutes inside
                ZStack {
                    ArrivalRing(state: ctx.state)
                    Countdown(state: ctx.state, stale: ctx.isStale).font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white).minimumScaleFactor(0.5)
                }
            }
            .widgetURL(URL(string: ctx.attributes.riding ? "busmakro://line/\(ctx.attributes.line)" : "busmakro://stop/\(ctx.attributes.stopID)"))
        }
    }
}

/// The Lock Screen: black. Left, the line big and bold with the stop under it; right, the minutes;
/// below, a bar filling from when the alert began to when the bus gets there.
private struct LockScreenView: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                LineAndStop(ctx: ctx, size: 34)
                Spacer(minLength: 12)
                Minutes(ctx: ctx, size: 46)
            }
            VStack(alignment: .leading, spacing: 6) {
                ArrivalBar(state: ctx.state)
                SubLine(state: ctx.state).font(.system(size: 13, weight: .semibold))
            }
        }
        .padding(18)
        .background(Color.black)
        .accessibilityElement(children: .combine)
    }
}

/// The line, big and bold, and the stop under it.
private struct LineAndStop: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    let size: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: ctx.attributes.riding ? "figure.seated.side" : "bus.fill").font(.system(size: size * 0.5, weight: .bold))
                Text(ctx.attributes.line).font(.system(size: size, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6)
            }
            .foregroundStyle(.white).lineLimit(1)
            Text(ctx.attributes.riding ? String(localized: "Get off at \(ctx.attributes.stopName)") : ctx.attributes.stopName)
                .font(.system(size: max(12, size * 0.42), weight: .bold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
    }
}

/// The minutes left, big; orange for the last stops and when it's time to leave.
private struct Minutes: View {
    let ctx: ActivityViewContext<BusActivityAttributes>
    let size: CGFloat
    var body: some View {
        Countdown(state: ctx.state, stale: ctx.isStale)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(BusLiveActivity.close(ctx.state) || ctx.state.leaveNow ? Color.orange : .white)
            .minimumScaleFactor(0.6).lineLimit(1)
    }
}

/// The bar: from when the alert began to the arrival, moving by itself between updates (iOS runs the
/// timer); full once the bus is there.
private struct ArrivalBar: View {
    let state: BusActivityAttributes.ContentState
    var body: some View {
        Group {
            if state.arrived || state.arrival <= state.startedAt {
                ProgressView(value: 1)
            } else {
                ProgressView(timerInterval: state.startedAt...state.arrival, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            }
        }
        .progressViewStyle(.linear)
        .tint(BusLiveActivity.close(state) || state.leaveNow ? Color.orange : Color(red: 0.25, green: 0.52, blue: 1))
        .scaleEffect(x: 1, y: 2.4, anchor: .center)
        .padding(.vertical, 3)
    }
}

/// The same as a ring, for the island's smallest form.
private struct ArrivalRing: View {
    let state: BusActivityAttributes.ContentState
    var body: some View {
        Group {
            if state.arrived || state.arrival <= state.startedAt {
                ProgressView(value: 1)
            } else {
                ProgressView(timerInterval: state.startedAt...state.arrival, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            }
        }
        .progressViewStyle(.circular)
        .tint(BusLiveActivity.close(state) || state.leaveNow ? Color.orange : Color(red: 0.25, green: 0.52, blue: 1))
    }
}

/// Under the bar: "Leave now", "Arriving", "4 stops · 🚶 5 min" or "4 stops away".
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
