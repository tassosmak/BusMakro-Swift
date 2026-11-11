#if os(iOS)
import ActivityKit
import Foundation

/// The Live Activity of a followed trip: which step you're on ("Walk to Omonoia", "Take the 227",
/// "Get off in 2 stops"), shared by the app, which moves it on as you go, and the widget extension,
/// which draws it on the Lock Screen and in the Dynamic Island.
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 0-based, out of `steps`.
        var step: Int
        /// An SF Symbol for the step: figure.walk, bus.fill, tram.fill.tunnel…
        var symbol: String
        /// "Take the 227", "Get off at Omonoia", "Walk to Kifissia".
        var headline: String
        /// "From Nomismatiko Mouseio · 2 stops", "In 2 stops", "4 min · 300 m".
        var detail: String
        /// The ride's line ("227", "M1"), and its colour as #RRGGBB; empty while walking.
        var line: String = ""
        var color: String = ""
        /// Stops still to ride (a ride only, once on board).
        var stopsLeft: Int?
        /// The trip's end: there.
        var done = false
    }

    let destination: String
    let steps: Int
    /// When you should get there.
    let arrive: Date
}
#endif
