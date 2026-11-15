import Foundation

/// Thessaloniki's metro service: THEMA publishes no timetable data, only its hours and how often
/// trains run (as announced when the Kalamaria line opened, 27 August 2026): Sunday to Thursday
/// 05:15-00:30, Friday and Saturday 05:15-02:00; about every 3 minutes between the New Railway
/// Station and 25is Martiou, about every 4½ minutes on to Kalamaria (Mikra).
public enum ThessMetro {
    static let opens = (5, 15)
    static let closesLate = (2, 0)    // Friday and Saturday nights, the next morning
    static let closes = (0, 30)       // other nights, just after midnight

    /// The service day `now` belongs to (before the night's last train, that is still yesterday's)
    /// and its first and last trains.
    public static func service(at now: Date = Date()) -> (first: Date, last: Date) {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let today = cal.startOfDay(for: now)
        func day(_ start: Date) -> (Date, Date) {
            let weekday = cal.component(.weekday, from: start)  // 1 Sunday … 6 Friday, 7 Saturday
            let late = weekday == 6 || weekday == 7
            let end = late ? closesLate : closes
            let first = start.addingTimeInterval(Double(opens.0 * 3600 + opens.1 * 60))
            let last = start.addingTimeInterval(86_400 + Double(end.0 * 3600 + end.1 * 60))
            return (first, last)
        }
        let yesterday = day(cal.date(byAdding: .day, value: -1, to: today)!)
        return now < yesterday.1 ? yesterday : day(today)
    }

    /// Trains running now.
    public static func isOpen(at now: Date = Date()) -> Bool {
        let s = service(at: now)
        return now >= s.first && now < s.last
    }

    /// About how many minutes between trains at a station: on the shared stretch, or (stations only
    /// line 2 serves) on the Kalamaria branch.
    public static func headway(kalamariaBranch: Bool) -> Double { kalamariaBranch ? 4.5 : 3 }
}
