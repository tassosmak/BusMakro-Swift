import BusMakroKit
import Foundation

/// The last arrivals seen at each stop, kept on the phone, so underground or offline a stop still
/// shows "10 minutes ago, 810 was due in 12'". The newest 60 stops are kept.
enum ArrivalCache {
    struct Line: Codable {
        let line, name, nameEnglish: String; let minutes: [Int]
        /// The line's code and routes (newer saves): offline, the timetables saved on the phone can still say
        /// when the next bus is due.
        var code: String?, types: [String: String]?
    }
    struct Entry: Codable { let at: Date; let lines: [Line] }
    private static var key: String { City.current.key("arrivalCache") }
    /// This city's stops (read again when the city switches).
    private static var all: [String: Entry] {
        get {
            if loadedFor != City.current {
                loaded = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
                loadedFor = City.current
            }
            return loaded
        }
        set { loaded = newValue; loadedFor = City.current }
    }
    nonisolated(unsafe) private static var loaded: [String: Entry] = [:]
    nonisolated(unsafe) private static var loadedFor: City?

    static func save(stop: String, _ lines: [StopLine]) {
        // an answer without a single time doesn't replace one that had times (it says nothing new, and
        // offline it would leave the stop blank)
        if lines.allSatisfy(\.arrivalsMinutes.isEmpty), let old = all[stop], old.lines.contains(where: { !$0.minutes.isEmpty }),
           Date.now.timeIntervalSince(old.at) < 3600 { return }
        all[stop] = Entry(at: .now, lines: lines.map { Line(line: $0.line, name: $0.name, nameEnglish: $0.nameEnglish, minutes: $0.arrivalsMinutes, code: $0.lineCode, types: $0.routeTypes) })
        if all.count > 60, let oldest = all.min(by: { $0.value.at < $1.value.at })?.key { all[oldest] = nil }
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// The stops seen in the last `maxAge` seconds, for the Watch: stop → when, and each line's minutes.
    static func export(maxAge: TimeInterval) -> [String: Any] {
        all.filter { Date.now.timeIntervalSince($0.value.at) < maxAge }.prefix(30).reduce(into: [String: Any]()) { out, kv in
            out[kv.key] = ["at": kv.value.at.timeIntervalSince1970,
                           "lines": kv.value.lines.map { ["line": $0.line, "name": $0.name, "name_en": $0.nameEnglish, "minutes": $0.minutes] }]
        }
    }

    /// A stop's last arrivals and when they were seen.
    static func load(stop: String) -> (at: Date, lines: [StopLine])? {
        guard let e = all[stop] else { return nil }
        // counted down from when they were seen (offline, "3 min" from 8 minutes ago said 3 min still);
        // buses due before now are gone
        let gone = Int(Date.now.timeIntervalSince(e.at) / 60)
        return (e.at, e.lines.map {
            var l = StopLine(line: $0.line, name: $0.name, nameEnglish: $0.nameEnglish, lineCode: $0.code ?? "",
                             routeCodes: Array(($0.types ?? [:]).keys),
                             arrivalsMinutes: $0.minutes.compactMap { $0 - gone >= 0 ? $0 - gone : nil }, vehicles: [])
            l.routeTypes = $0.types ?? [:]
            return l
        })
    }
}
