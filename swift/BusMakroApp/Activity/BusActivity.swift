#if os(iOS)
import ActivityKit
import Foundation

/// The Live Activity of a bus alert ("notify me when the bus is N stops away"): shared by the app,
/// which starts and updates it, and the widget extension, which draws it on the lock screen and
/// in the Dynamic Island.
struct BusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var stopsAway: Int
        /// When the bus should reach the stop: the lock screen counts down to it between updates.
        var arrival: Date
        /// Set once the bus is there (or the alert ended), for the last look before it closes.
        var arrived = false
        /// Minutes on foot from you to the stop (an alert or a follow, not a ride): nil under 2 min or
        /// over an hour, where it says nothing useful.
        var walkMinutes: Int? = nil
        /// Time to go: the walk is as long as the bus has left (a buzz went out once).
        var leaveNow = false
        /// The next bus of the line after this one, in minutes, if one is on its way: a backup.
        var thenMinutes: Int? = nil
        /// Where the bus is: the next stop on its way ("Panepistimio").
        var nextStop: String? = nil
        /// The map of the road from the bus to the stop: a file in the App Group's LiveMaps folder.
        var mapFile: String? = nil
    }

    let line: String
    let bus: String
    let stopID: String
    let stopName: String
    /// The alert fires at this many stops away.
    let alertAt: Int
    /// "Wake me at my stop": you're on this bus, and the stop is where you get off.
    var riding = false
}
#endif
