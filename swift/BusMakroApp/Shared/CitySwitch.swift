import BusMakroKit
import CoreLocation
import Foundation
import Observation
import WidgetKit

/// Which city the app shows, and switching it while the app runs.
///
/// Athens unless you chose another: in Settings (City), or by itself at the first location fix after
/// the welcome, when you're in Thessaloniki. Thessaloniki is behind the `thessaloniki` flag
/// (off in releases); without it the app is Athens only. The citybus.gr experiment still takes over
/// from its own flag.
///
/// Switching sets `City.current`, then the app's root view is rebuilt for the new city (a new
/// Model reads that city's favourites, stops and lines); per-city caches follow `City.current`.
@MainActor @Observable
final class CitySwitch {
    static let shared = CitySwitch()
    private static let key = "city"
    private static let pickedKey = "cityPicked"

    /// The city shown. The root view is keyed on it.
    private(set) var city: City

    /// The cities you can choose (Thessaloniki only with its flag on).
    var choices: [City] { Flags.on(.thessaloniki) ? [.athens, .thessaloniki] : [.athens] }

    private init() { city = Self.chosen }

    /// At launch: the city to start in.
    static var chosen: City {
        if Flags.on(.citybus) { return .citybus }
        guard Flags.on(.thessaloniki) else { return .athens }
        return UserDefaults.standard.string(forKey: key).flatMap(City.init(rawValue:)) ?? .athens
    }

    /// Show `c` from now on (kept for next time).
    func switchTo(_ c: City) {
        UserDefaults.standard.set(c.rawValue, forKey: Self.key)
        UserDefaults.standard.set(true, forKey: Self.pickedKey)  // chosen by you: never picked for you again
        guard c != city, c != .citybus || Flags.on(.citybus) else { return }
        City.current = c
        City.shared = c  // the widgets follow
        WidgetCenter.shared.reloadAllTimelines()
        CloudSync.shared.cityChanged()  // the new city's favourites and trips, from iCloud too
        city = c
        if Flags.on(.appleWatch) { WatchSync.shared.send() }  // the Watch follows
    }

    /// The first location fix after the welcome: the city you're in, when it isn't the one shown.
    /// Once only (a trip to Thessaloniki later doesn't switch it: Settings does).
    func pick(for c: CLLocationCoordinate2D) {
        guard !UserDefaults.standard.bool(forKey: Self.pickedKey), !Flags.on(.citybus) else { return }
        UserDefaults.standard.set(true, forKey: Self.pickedKey)
        guard let here = choices.first(where: { $0.contains(c.latitude, c.longitude) }), here != city else { return }
        switchTo(here)
    }
}

extension City {
    /// Its name, for the City picker.
    var title: String {
        switch self {
        case .athens: String(localized: "Athens")
        case .thessaloniki: String(localized: "Thessaloniki")
        case .citybus: CityBus.slug.capitalized
        }
    }
}
