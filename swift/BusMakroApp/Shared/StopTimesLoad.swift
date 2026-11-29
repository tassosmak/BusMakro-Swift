import Foundation
import BusMakroKit

/// OASA's planned time at every stop (StopTimes.json, from its GTFS by tools/stop_times.py) for the
/// scheduled times at a stop. Shipped with the app; a newer copy is published with the website every
/// week (as the metro timetable is) and used from the next launch. Athens only, behind its flag.
enum StopTimesLoad {
    private static let remote = URL(string: "https://tassosmak.github.io/BusMakro-Swift/stoptimes.json")!
    private static var savedURL: URL { URL.applicationSupportDirectory.appendingPathComponent("stoptimes.json") }

    /// At launch, off the main thread.
    static func load() {
        guard Flags.on(.gtfsStopTimes), City.current.isAthens else { StopTimes.shared = nil; return }
        let shipped = Bundle.main.url(forResource: "StopTimes", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? StopTimes($0) }
        let saved = (try? Data(contentsOf: savedURL)).flatMap { try? StopTimes($0) }
        StopTimes.shared = if let saved, newer(saved, than: shipped) { saved } else { shipped }
    }

    private static func newer(_ a: StopTimes, than b: StopTimes?) -> Bool { (a.valid?.last ?? "") > (b?.valid?.last ?? "") }

    /// Once a week: the published table, kept when it's newer than ours.
    static func refresh() async {
        guard Flags.on(.gtfsStopTimes) else { return }
        let key = "stopTimesChecked"
        if let last = UserDefaults.standard.object(forKey: key) as? Date, Date().timeIntervalSince(last) < 7 * 86_400 { return }
        let req = URLRequest(url: remote, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200, let got = try? StopTimes(data) else { return }
        UserDefaults.standard.set(Date(), forKey: key)
        guard newer(got, than: StopTimes.shared) else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: savedURL, options: .atomic)
    }
}
