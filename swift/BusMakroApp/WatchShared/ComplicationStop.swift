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

/// The bus tracked on the iPhone, for the complications: shown instead of your stop while there is one.
struct TrackedBus: Codable, Equatable {
    let line: String
    /// Your stop (waiting) or where you get off (riding).
    let stop: String
    var arrive: Date?
    var riding: Bool
    var away: Int?

    private static let key = "trackedBus"

    static var current: TrackedBus? {
        guard let d = UserDefaults(suiteName: ComplicationStop.group)?.data(forKey: key),
              let t = try? JSONDecoder().decode(TrackedBus.self, from: d) else { return nil }
        // an arrival long past: the iPhone stopped tracking it without the Watch hearing
        if let a = t.arrive, a < Date().addingTimeInterval(-600) { return nil }
        return t
    }

    @discardableResult
    static func save(_ t: TrackedBus?) -> Bool {
        // only a change worth redrawing for: another bus, on it or not, or the time moved a whole minute
        // (watchOS rations reloads; every 20 s reading would spend them)
        if let t, let c = current, t.line == c.line, t.riding == c.riding, t.stop == c.stop,
           abs((t.arrive ?? .distantPast).timeIntervalSince(c.arrive ?? .distantPast)) < 60 { return false }
        guard t != current, let defaults = UserDefaults(suiteName: ComplicationStop.group) else { return false }
        if let t, let d = try? JSONEncoder().encode(t) { defaults.set(d, forKey: key) } else { defaults.removeObject(forKey: key) }
        return true
    }
}
