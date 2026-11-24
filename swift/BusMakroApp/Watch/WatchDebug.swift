import BusMakroKit
import SwiftUI
import WatchConnectivity
import WidgetKit

/// The Watch's own feature flags: what each new Watch feature does can be switched off here to compare,
/// in Debug and TestFlight-from-Xcode builds only. Releases use each flag's shipped value.
enum WatchFlag: String, CaseIterable, Identifiable {
    case crownZoom, walkToStop, goNowBuzz, rideProgress, doubleTap, trackedRoad, onlyTrackedBus, stopHere, wristRide, tripSteps
    var id: String { rawValue }

    var title: String {
        switch self {
        case .crownZoom: "Crown zooms while tracking"
        case .walkToStop: "Walk to your stop"
        case .goNowBuzz: "Go-now wrist tap"
        case .rideProgress: "Ride progress bar"
        case .doubleTap: "Double tap: I'm On It"
        case .trackedRoad: "Road to your stop"
        case .onlyTrackedBus: "Only the tracked bus"
        case .stopHere: "Your stop as you arrive"
        case .wristRide: "On a bus? from the wrist"
        case .tripSteps: "Trip steps with wrist taps"
        }
    }

    var about: String {
        switch self {
        case .crownZoom: "Tracking a bus, the Crown zooms from the whole road in to the bus. Off: it does nothing then."
        case .walkToStop: "Not at your stop yet: the walk there on the map and its minutes on the card."
        case .goNowBuzz: "Two firm taps when the walk takes as long as the bus has left."
        case .rideProgress: "On the bus: a bar filling up as you pass stops, and the next stop."
        case .doubleTap: "Pinch twice for I'm On It while waiting."
        case .trackedRoad: "The bus's road to your stop, blue as on the iPhone."
        case .onlyTrackedBus: "Tracking a bus hides your other stops (no Crown scrolling). Off: they stay."
        case .stopHere: "Within 70 m of a stop, it comes first on the home and the complication."
        case .wristRide: "The bus button and On the 810?: pick where you get off from the wrist; taps one stop before and at it."
        case .tripSteps: "A trip followed on the iPhone: its step big, a different tap for each moment."
        }
    }

    /// In releases.
    var shipped: Bool { true }

    static let key = "watchFlags"

    static func on(_ f: WatchFlag) -> Bool {
        #if DEBUG
        if let v = (UserDefaults.standard.dictionary(forKey: key) as? [String: Bool])?[f.rawValue] { return v }
        #endif
        return f.shipped
    }

    static func set(_ f: WatchFlag, _ on: Bool) {
        var d = UserDefaults.standard.dictionary(forKey: key) as? [String: Bool] ?? [:]
        d[f.rawValue] = on == f.shipped ? nil : on
        UserDefaults.standard.set(d, forKey: key)
    }
}

#if DEBUG
/// Debug on the Watch: the flags, the link to the iPhone, and what it last sent.
struct WatchDebugView: View {
    let model: WatchModel
    @State private var tick = 0
    @State private var note: String?

    var body: some View {
        List {
            Section("Flags") {
                ForEach(WatchFlag.allCases) { f in
                    Toggle(isOn: Binding(get: { _ = tick; return WatchFlag.on(f) }, set: { WatchFlag.set(f, $0); tick += 1 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.title).font(.footnote)
                            Text(f.about).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Reset Flags") { UserDefaults.standard.removeObject(forKey: WatchFlag.key); tick += 1 }
            }
            Section("iPhone") {
                LabeledContent("Link", value: link)
                LabeledContent("Tracked", value: "\(model.tracked.count)")
                LabeledContent("Favourites", value: "\(model.favourites.count)")
                LabeledContent("Usual stop", value: model.usual.map { model.title($0) } ?? "none")
                LabeledContent("City", value: City.current.rawValue)
                Button("Ask the iPhone Now") { Task { await model.helloPhone(); note = "Asked"; tick += 1 } }
                if let note { Text(note).font(.caption2).foregroundStyle(.secondary) }
            }
            Section("Complications") {
                LabeledContent("Stop", value: ComplicationStop.current?.title ?? "none")
                LabeledContent("Tracked", value: TrackedBus.current.map { "\($0.line) → \($0.stop)" } ?? "none")
                Button("Reload Complications") { WidgetCenter.shared.reloadAllTimelines() }
            }
        }
        .navigationTitle("Debug")
    }

    private var link: String {
        let s = WCSession.default
        guard s.activationState == .activated else { return "not active" }
        return [s.isCompanionAppInstalled ? "app" : "no app", s.isReachable ? "reachable" : "not reachable"].joined(separator: " · ")
    }
}
#endif
