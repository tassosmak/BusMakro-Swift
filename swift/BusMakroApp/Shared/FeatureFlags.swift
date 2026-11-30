import BusMakroKit
import Foundation
import Observation

/// Features that can be turned on or off without deleting their code.
///
/// To add one: add a case, give it a `title`, `note` and `shipped` value, and check
/// `Flags.on(.yourFlag)` where the feature starts. It then shows in Debug → Feature Flags.
///
/// `shipped` is what TestFlight and App Store builds get. Debug builds can override it
/// from the Debug menu; the override is kept on the device until reset. Release builds
/// ignore overrides, so a flag left on in Debug never leaks into a release.
enum Flag: String, CaseIterable, Identifiable {
    // Trip planner
    case tripLayout, smartTrips
    // Stops, stations and lines
    case openData, gtfsStopTimes, circularLines, weekdayTabs, railFrequencies, missedRuns
    // Look and app
    case liquidGlass, departureBoard, mapClusters, nativeTabBar, feedGliding, appleWatch, citybus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tripLayout: "Trip planner: new layout"
        case .smartTrips: "Trip planner: smarter rides"
        case .openData: "OASA open data"
        case .gtfsStopTimes: "OASA's plan for every stop"
        case .circularLines: "Circular lines"
        case .weekdayTabs: "Timetable: a tab per day"
        case .railFrequencies: "Metro: how often, not times"
        case .missedRuns: "Cancelled runs in the timetable"
        case .liquidGlass: "Liquid Glass"
        case .departureBoard: "Departure board look"
        case .mapClusters: "Stop clusters and pin sizes"
        case .nativeTabBar: "Native tab bar"
        case .feedGliding: "Buses glide on the live feed"
        case .appleWatch: "Apple Watch"
        case .citybus: "Other cities (citybus.gr)"
        }
    }

    var note: String {
        switch self {
        case .tripLayout: "Type in the From or To field itself; while choosing a place only the field and the list show, the list before the keyboard; bus, metro, tram, step-free and sort in one Options button."
        case .smartTrips: "Other lines making the same ride ('or 830 in 6 min'); run for it, or catch it a stop further on; when to leave to wait less; the evening's last ride home with a reminder; and while following a trip, another line when a change will be missed."
        case .openData: "From OASA's open data: stops with a raised kerb for wheelchairs, Line 1 lifts, and in a stop's ⓘ the nearest ticket point, ATH.ENA card office and taxi rank."
        case .gtfsStopTimes: "OASA's own plan for every stop (its GTFS, by hour and day): a scheduled bus's time at your stop instead of a guess from the distance, buses gliding at the planned pace where the feed has none, and faded scheduled buses on a line's map where no live one is. On in Debug builds, off in releases. Takes effect from the next launch."
        case .circularLines: "Route tab split into the two halves of a loop line (824–826), and estimated times from the turnaround in the timetable."
        case .weekdayTabs: "The old timetable picker with all seven days (Mon … Sun). Off: days with the same timetable share one tab (Mon–Fri, Sat, Sun)."
        case .railFrequencies: "When STASY's timetable has run out, stations show how often trains run (every ~N min) instead of exact times from the last timetable."
        case .missedRuns: "Today's timetable strikes out the departures no bus ran (athens-transit-rt saw none on them), once 15 minutes have passed, and only between runs it did see, so a gap in the feed isn't taken for cancellations."
        case .liquidGlass: "iOS 26's Liquid Glass for the panel, search bar, buttons and side menu, instead of the frosted material. It flashed dark during the panel animation on iOS 26.0, so check that. Needs iOS 26."
        case .departureBoard: "The identity try-out: live minutes in amber, condensed like the countdown signs at Athens stops, on dark ink panels over a muted map. Forces dark mode while on."
        case .mapClusters: "Zoomed out, stops close together gather into a numbered bubble (a tap zooms in) and pins get smaller. Tune it in Debug → Map pins."
        case .nativeTabBar: "Test: folded at home, the panel gives way to iOS's own tab bar (Nearby, Favourites), the Find My pill; a tab opens the panel again. Needs iOS 26."
        case .feedGliding: "Buses drive on athens-transit-rt's own positions, road and pace (as before OASA's fixes were mixed in), without jumps: a new position eases the marker over in a few seconds, and a bus waiting at its terminus stays put. OASA still adds buses the feed doesn't have. Takes effect at the next launch."
        case .appleWatch: "BusMakro on the Watch kept in step with the iPhone: favourites, recents, Home and Work, saved trips, bus alerts and the followed trip sent over; the Watch's stars, alerts, arrivals and Take Me answered; Open on Apple Watch on a stop; Handoff from the Watch; the Apple Watch section in Debug. Off: the iPhone doesn't talk to the Watch (its app still works on its own). On in Debug builds, off in releases. Takes effect at the next launch."
        case .citybus: "Another Greek city's buses instead of Athens's (Patras, Heraklion, Larissa… pick it in Debug → Map): stops, live arrivals with bus positions, line routes and timetables from citybus.gr. Experiment: their API isn't public. Takes effect at the next launch."
        }
    }

    /// Where it sits in Debug → Feature Flags.
    var category: FlagCategory {
        switch self {
        case .tripLayout, .smartTrips: .trips
        case .openData, .gtfsStopTimes, .circularLines, .weekdayTabs, .railFrequencies, .missedRuns: .lines
        case .liquidGlass, .departureBoard, .mapClusters, .nativeTabBar, .feedGliding, .appleWatch, .citybus: .app
        }
    }

    /// What release builds use. Everything shipped for good is no longer a flag (24 of them went in
    /// November 2026: notices, saved and recent trips, sharing, fares, station exits, Thessaloniki…).
    var shipped: Bool {
        switch self {
        case .liquidGlass, .openData, .gtfsStopTimes: true  // 1.3 (3): OASA's open data and planned stop times ship
        default: false
        }
    }
}

enum FlagCategory: String, CaseIterable, Identifiable {
    case trips, lines, app
    var id: String { rawValue }
    var title: String {
        switch self {
        case .trips: "Trip planner"
        case .lines: "Stops, lines and timetables"
        case .app: "Look and app"
        }
    }
    var symbol: String {
        switch self {
        case .trips: "point.topleft.down.to.point.bottomright.curvepath"
        case .lines: "bus"
        case .app: "paintbrush"
        }
    }
}

@Observable
final class Flags {
    static let shared = Flags()
    private static let key = "featureFlags"

    /// Debug overrides by flag name.
    private(set) var overrides: [String: Bool]

    private init() {
        overrides = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Bool] ?? [:]
        apply()
    }

    static func on(_ flag: Flag) -> Bool { shared.value(flag) }

    func value(_ flag: Flag) -> Bool {
        #if DEBUG
        if let v = overrides[flag.rawValue] { return v }
        if flag == .appleWatch { return true }  // on while it's built, off in releases
        #endif
        return flag.shipped
    }

    func isOverridden(_ flag: Flag) -> Bool { overrides[flag.rawValue] != nil }

    func set(_ flag: Flag, _ on: Bool) {
        overrides[flag.rawValue] = on == flag.shipped ? nil : on
        save()
    }

    /// Hand the flags that live in BusMakroKit to it (at launch and after every change).
    func apply() {}

    func reset() {
        overrides = [:]
        save()
    }

    private func save() {
        UserDefaults.standard.set(overrides, forKey: Self.key)
        apply()
    }
}
