import BusMakroKit
import Foundation
import SwiftUI
import UserNotifications

/// Learned commutes: the stops you open around the same time on weekdays (on 3 different days or
/// more, within 45 minutes) become "your usual 8:10 at Syntagma", shown at the top of Nearby from an
/// hour before to half an hour after. A reminder can be set on one: a notification each weekday
/// 10 minutes before, opening the stop. Kept on the phone only.
enum Commutes {
    struct Open: Codable { let stop: String; let name: String; let lat: Double; let lon: Double; let at: Date }
    struct Commute: Identifiable, Equatable {
        var id: String { "\(stop.id)@\(minute)" }
        let stop: Stop
        /// Minutes after midnight, the usual time.
        let minute: Int
        var time: String { String(format: "%d:%02d", minute / 60, minute % 60) }
    }

    private static var key: String { City.current.key("stopOpens") }
    private static var remindKey: String { City.current.key("commuteReminders") }
    static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = OASAClient.athens; return c }

    static var opens: [Open] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Open].self, from: $0) } ?? []
    }

    /// A stop opened (on a weekday it counts towards a commute).
    static func note(_ s: Stop, at: Date = .now) {
        let kept = Array((opens + [Open(stop: s.id, name: s.name, lat: s.latitude, lon: s.longitude, at: at)]).suffix(300))
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: key) }
    }

    static func minute(_ d: Date) -> Int { cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d) }
    static func weekday(_ d: Date) -> Bool { !(cal.isDateInWeekend(d)) }

    /// The commutes in what you opened (the last 6 weeks), each stop at its usual time(s).
    static func learned(from all: [Open] = opens, now: Date = .now) -> [Commute] {
        let recent = all.filter { weekday($0.at) && now.timeIntervalSince($0.at) < 42 * 86_400 }
        var out: [Commute] = []
        for (_, opens) in Dictionary(grouping: recent, by: \.stop) {
            var left = opens.sorted { minute($0.at) < minute($1.at) }
            while !left.isEmpty {
                // the 45 minutes with the most days in them
                let best = left.map { o in left.filter { abs(minute($0.at) - minute(o.at)) <= 22 } }
                    .max { Set($0.map { cal.startOfDay(for: $0.at) }).count < Set($1.map { cal.startOfDay(for: $0.at) }).count } ?? []
                let days = Set(best.map { cal.startOfDay(for: $0.at) }).count
                guard days >= 3, let o = best.first else { break }
                let ms = best.map { minute($0.at) }.sorted()
                let m = ms[ms.count / 2]
                out.append(Commute(stop: Stop(id: o.stop, name: o.name, nameEnglish: "", street: "", latitude: o.lat, longitude: o.lon),
                                   minute: (m / 5) * 5))
                left.removeAll { o in best.contains { $0.at == o.at } }
            }
        }
        return out.sorted { $0.minute < $1.minute }
    }

    /// The commute for now: a weekday, from an hour before its time to half an hour after.
    static func now(_ date: Date = .now) -> Commute? {
        #if DEBUG
        if let f = forced { return f }
        if UserDefaults.standard.bool(forKey: anyTimeKey) { return learned(now: date).first }
        #endif
        guard weekday(date) else { return nil }
        let m = minute(date)
        return learned(now: date).first { m >= $0.minute - 60 && m <= $0.minute + 30 }
    }

    // MARK: Debug: forcing and resetting

    private static var forcedKey: String { City.current.key("commuteForced") }
    static var anyTimeKey: String { City.current.key("commuteAnyTime") }

    /// Debug: a stop made "your usual" now, whatever was learned.
    static var forced: Commute? {
        get {
            guard let d = UserDefaults.standard.dictionary(forKey: forcedKey), let id = d["id"] as? String,
                  let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
            return Commute(stop: Stop(id: id, name: d["name"] as? String ?? id, nameEnglish: "", street: "", latitude: lat, longitude: lon),
                           minute: d["minute"] as? Int ?? minute(.now))
        }
        set {
            guard let c = newValue else { UserDefaults.standard.removeObject(forKey: forcedKey); return }
            UserDefaults.standard.set(["id": c.stop.id, "name": c.stop.name, "lat": c.stop.latitude, "lon": c.stop.longitude, "minute": c.minute], forKey: forcedKey)
        }
    }

    /// Forget everything learned (and the forced stop).
    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
        forced = nil
    }

    /// How many weekday opens each stop has (last 6 weeks), most first.
    static var counts: [(name: String, n: Int)] {
        let recent = opens.filter { weekday($0.at) && Date.now.timeIntervalSince($0.at) < 42 * 86_400 }
        return Dictionary(grouping: recent, by: \.stop).map { ($0.value[0].name, $0.value.count) }.sorted { $0.n > $1.n }
    }

    // MARK: Leave-now reminder

    static func reminding(_ c: Commute) -> Bool { (UserDefaults.standard.stringArray(forKey: remindKey) ?? []).contains(c.id) }

    /// Each weekday, 10 minutes before the usual time: "Time to go for your 8:10 at Syntagma", opening the stop.
    static func setReminder(_ c: Commute, on: Bool) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: remindKey) ?? [])
        let center = UNUserNotificationCenter.current()
        let idsForDays = (2...6).map { "commute-\(c.id)-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: idsForDays)
        if on {
            ids.insert(c.id)
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            let at = max(0, c.minute - 10)
            for wd in 2...6 {  // Monday to Friday
                let content = UNMutableNotificationContent()
                content.title = String(localized: "Time to go")
                content.body = String(localized: "Your usual \(c.time) at \(Names.place(c.stop.name, "")): see the next buses.")
                content.sound = .default
                content.interruptionLevel = .timeSensitive
                content.userInfo = ["app": "busmakro://stop/\(c.stop.id)"]
                var d = DateComponents(); d.weekday = wd; d.hour = at / 60; d.minute = at % 60; d.timeZone = OASAClient.athens
                center.add(UNNotificationRequest(identifier: "commute-\(c.id)-\(wd)", content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: d, repeats: true)))
            }
        } else { ids.remove(c.id) }
        UserDefaults.standard.set(Array(ids), forKey: remindKey)
    }
}

/// "Your usual 8:10 at Syntagma": the commute for now, at the top of Nearby; tap opens the stop,
/// the bell sets a weekday reminder 10 minutes before.
struct CommuteCard: View {
    let commute: Commutes.Commute
    let open: () -> Void
    @State private var reminding: Bool

    init(commute: Commutes.Commute, open: @escaping () -> Void) {
        self.commute = commute; self.open = open
        _reminding = State(initialValue: Commutes.reminding(commute))
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").font(.title3).foregroundStyle(Color.strongBlue).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your usual \(commute.time)").font(.scaled(11, .semibold)).foregroundStyle(.subtle)
                        Text(Names.place(commute.stop.name, "")).font(.scaled(15, .semibold))
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                reminding.toggle()
                Commutes.setReminder(commute, on: reminding)
            } label: {
                Image(systemName: reminding ? "bell.fill" : "bell").frame(width: 40, height: 40)
                    .foregroundStyle(reminding ? Color.orange : Color.strongBlue)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reminding ? Text("Stop the weekday reminder") : Text("Remind me 10 minutes before, on weekdays"))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .card()
    }
}

extension String {
    /// This, or `other` when it's empty.
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
