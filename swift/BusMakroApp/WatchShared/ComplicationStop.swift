import Foundation

/// The stop the complications show, handed from the Watch app to its widget extension through their
/// App Group: your first favourite stop, or the nearest one when you have none. The app writes it
/// whenever favourites or your location change, then asks WidgetKit to redraw.
struct ComplicationStop: Codable, Equatable {
    let id: String
    /// Its nickname or name, as the app shows it.
    let title: String
    /// You're near it (within about 600 m): the Smart Stack raises the widget higher then.
    var near: Bool? = nil
    /// The city it's in (the Watch follows the iPhone's): which source to ask.
    var city: String? = nil

    static let group = "group.com.tassosmak.busmakro"
    private static let key = "complicationStop"

    static var current: ComplicationStop? {
        guard let d = UserDefaults(suiteName: group)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ComplicationStop.self, from: d)
    }

    /// Saves it; true when it changed (so the complications are redrawn only then).
    @discardableResult
    static func save(_ s: ComplicationStop?) -> Bool {
        guard s != current, let defaults = UserDefaults(suiteName: group) else { return false }
        if let s, let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: key) } else { defaults.removeObject(forKey: key) }
        return true
    }
}
