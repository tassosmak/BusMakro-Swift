import BusMakroKit
import SwiftUI
import WatchKit

// The Watch's own moments: on a bus (wake me at my stop, set from the wrist) and a followed trip, step
// by step with a tap on the wrist for each.

/// The wrist's taps: each moment its own, so you know what's happening without looking.
enum WristTap {
    static func play(_ kind: String) {
        let d = WKInterfaceDevice.current()
        Task { @MainActor in
            switch kind {
            case "leave":  // time to go to the stop: two short
                d.play(.click); try? await Task.sleep(for: .milliseconds(220)); d.play(.click)
            case "board":  // your bus is arriving: one long
                d.play(.notification)
            case "getoff":  // get off next: rising, twice
                d.play(.directionUp); try? await Task.sleep(for: .milliseconds(450)); d.play(.directionUp)
            case "here":  // this is your stop: three firm
                for _ in 0..<3 { d.play(.success); try? await Task.sleep(for: .milliseconds(380)) }
            case "change":  // at a change: walk on
                for _ in 0..<3 { d.play(.click); try? await Task.sleep(for: .milliseconds(180)) }
            default:
                d.play(.click)
            }
        }
    }
}

/// "On a bus?" from the wrist: the buses nearest you (the iPhone's), pick yours.
struct BusPickPage: View {
    let model: WatchModel
    @State private var buses: [[String: Any]]?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let buses, buses.isEmpty {
                Text("No buses near you right now.").font(.footnote).foregroundStyle(WatchFormat.subtle)
            } else if let buses {
                ForEach(Array(buses.enumerated()), id: \.offset) { _, b in
                    let line = b["line"] as? String ?? "", bus = b["bus"] as? String ?? ""
                    NavigationLink { RidePickPage(model: model, line: line, bus: bus, done: { dismiss() }) } label: {
                        HStack(spacing: 8) {
                            LineBadge(line: line)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(WatchNames.place(b["to"] as? String ?? "", nil)).font(.footnote).lineLimit(2)
                                let m = b["metres"] as? Double ?? 0
                                Text(m < 80 ? String(localized: "Here with you") : WatchFormat.distance(m)).font(.caption2).foregroundStyle(WatchFormat.subtle)
                            }
                        }
                    }
                }
            } else {
                HStack { ProgressView().frame(width: 20); Text("Asking your iPhone…").foregroundStyle(WatchFormat.subtle) }
            }
        }
        .navigationTitle("On a Bus?")
        .task { buses = (await model.askPhone(["op": "nearBuses"], timeout: 25))?["buses"] as? [[String: Any]] ?? [] }
    }
}

/// Where you get off: the stops ahead of the bus. One tap and the wrist takes over.
struct RidePickPage: View {
    let model: WatchModel
    let line: String, bus: String
    var done: () -> Void = {}
    @State private var stops: [(id: String, name: String)]?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let stops, stops.isEmpty {
                Text("Couldn't find this bus's stops. Try again in a moment.").font(.footnote).foregroundStyle(WatchFormat.subtle)
            } else if let stops {
                Section {
                    ForEach(Array(stops.enumerated()), id: \.element.id) { i, s in
                        Button {
                            model.tellPhone(["op": "ride", "line": line, "bus": bus, "stop": s.id, "stopName": s.name])
                            model.onBoard = nil
                            WKInterfaceDevice.current().play(.success)
                            dismiss(); done()
                        } label: {
                            HStack {
                                Text(WatchNames.place(s.name, nil)).lineLimit(2)
                                Spacer()
                                Text(i == 0 ? String(localized: "next") : "\(i + 1)").font(.caption2.monospacedDigit()).foregroundStyle(WatchFormat.subtle)
                            }
                        }
                    }
                } footer: { Text("Put your hand down: a tap one stop before, and three at your stop.") }
            } else {
                HStack { ProgressView().frame(width: 20); Text("Finding its stops…").foregroundStyle(WatchFormat.subtle) }
            }
        }
        .navigationTitle(String(localized: "Get Off Where?"))
        .task {
            let r = await model.askPhone(["op": "rideStops", "line": line, "bus": bus], timeout: 25)
            stops = (r?["stops"] as? [[String: Any]] ?? []).compactMap { d in
                (d["id"] as? String).map { ($0, d["name"] as? String ?? $0) }
            }
        }
    }
}

/// "On the 810? Wake me": the bus the iPhone thinks you're on, above the home's card.
struct OnBoardWatchCard: View {
    let line: String
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                LineBadge(line: line)
                VStack(alignment: .leading, spacing: 1) {
                    Text("On the \(line)?").font(.system(.footnote, design: .rounded).weight(.semibold))
                    Text("Wake me at my stop").font(.caption2).foregroundStyle(WatchFormat.subtle)
                }
                Spacer(minLength: 0)
                Image(systemName: "alarm").foregroundStyle(.yellow)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.yellow.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .doubleTapAction()
    }
}

/// A followed trip's step, big: what to do now, and how far along the trip you are.
struct TripStepCard: View {
    let trip: PhoneTrip
    /// Walking: the turn coming up ("In 80 m: Turn left onto Ermou").
    var turn: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: trip.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                if !trip.line.isEmpty { LineBadge(line: trip.line) }
                Spacer(minLength: 0)
                Text("\(trip.step + 1)/\(trip.steps)").font(.caption2.monospacedDigit()).foregroundStyle(WatchFormat.subtle)
            }
            Text(trip.headline).font(.system(.footnote, design: .rounded).weight(.semibold)).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if let turn {
                Label(turn, systemImage: "arrow.turn.up.right").font(.caption2.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
            }
            Text(trip.detail).font(.caption2).foregroundStyle(trip.kind == "getoff" ? .yellow : WatchFormat.subtle).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(tint.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
    /// Yellow only when it's time to act (get off next); otherwise quiet white.
    private var tint: Color { trip.kind == "getoff" ? .yellow : .white }
}

extension Color {
    /// "#1F6BF2" → a colour (the iPhone sends each line's colour so).
    init?(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
