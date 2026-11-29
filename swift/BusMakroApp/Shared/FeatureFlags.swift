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
    case circularLines
    case serviceAlerts
    case noticeNotifications
    case swipeToHide
    case savedTrips
    case twoChangeTrips
    case tapHandleToExpand
    case tips
    case ratingPrompt
    case liquidGlass
    case nativeTabBar
    case lastBus
    case reportProblem
    case shareStop
    case weekdayTabs
    case routeChanges
    case mapStopNames
    case tripMap
    case tripFilters
    case tripFares
    case tripSort
    case tripTypeInField, tripFocusPick, tripChoicesFirst, tripOptionsMenu
    case recents
    case shareTrip
    case stationExits
    case followTrip
    case feedGliding
    case missedRuns
    case suburban
    case citybus
    case placeInfo
    case railFrequencies
    case thessaloniki
    case appleWatch
    case departureBoard
    case mapClusters
    case tripFlow, tripRunOrWait, tripSmartDeparture, lastRideHome, transferRescue
    case openData
    case gtfsStopTimes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circularLines: "Circular lines"
        case .serviceAlerts: "Service alerts"
        case .noticeNotifications: "Notice notifications"
        case .swipeToHide: "Swipe to hide notices"
        case .savedTrips: "Saved trips"
        case .twoChangeTrips: "Trips with two changes"
        case .tapHandleToExpand: "Tap the handle to expand"
        case .tips: "First-time tips"
        case .ratingPrompt: "Rating prompt"
        case .liquidGlass: "Liquid Glass"
        case .departureBoard: "Departure board look"
        case .mapClusters: "Stop clusters and pin sizes"
        case .tripFlow: "Trips: any suitable bus"
        case .tripRunOrWait: "Trips: run or wait, catch it further on"
        case .tripSmartDeparture: "Trips: smart departure"
        case .lastRideHome: "Trips: last ride home"
        case .transferRescue: "Trips: transfer rescue"
        case .openData: "OASA open data"
        case .gtfsStopTimes: "OASA's planned stop times"
        case .nativeTabBar: "Native tab bar"
        case .lastBus: "Last-bus warning"
        case .reportProblem: "Report a Problem"
        case .shareStop: "Share a stop"
        case .weekdayTabs: "Timetable: a tab per day"
        case .routeChanges: "Temporary routes"
        case .mapStopNames: "Stop names on the map"
        case .tripMap: "Trip on the map"
        case .tripFilters: "Trip filters"
        case .tripFares: "Trip fares"
        case .tripSort: "Sort trips"
        case .tripTypeInField: "Plan: type in From/To"
        case .tripFocusPick: "Plan: only the field while picking"
        case .tripChoicesFirst: "Plan: choices before the keyboard"
        case .tripOptionsMenu: "Plan: modes in one Options button"
        case .recents: "Recent trips and searches"
        case .shareTrip: "Share a trip"
        case .stationExits: "Station exits on the map"
        case .followTrip: "Follow a trip"
        case .placeInfo: "Stop and station info"
        case .railFrequencies: "Metro: how often, not times"
        case .thessaloniki: "Thessaloniki (experiment)"
        case .appleWatch: "Apple Watch"
        case .feedGliding: "Buses glide on the live feed"
        case .missedRuns: "Cancelled runs in the timetable"
        case .suburban: "Suburban railway (Proastiakos)"
        case .citybus: "Other cities (citybus.gr)"
        }
    }

    var note: String {
        switch self {
        case .circularLines: "Route tab split into the two halves of a loop line (824–826), and estimated times from the turnaround in the timetable."
        case .serviceAlerts: "OASA's notices: the ⚠ button, ⚠ on affected lines, and notices on planned trips."
        case .noticeNotifications: "A notification when OASA posts a new notice about one of your lines, or a strike."
        case .swipeToHide: "Swipe a notice left to hide it. Off: notices only open when tapped."
        case .savedTrips: "★ a trip in the planner and plan it again in one tap; saved trips in the side menu."
        case .twoChangeTrips: "The planner looks for trips with two changes when one change isn't enough."
        case .tapHandleToExpand: "Tapping the panel's handle opens it full size, and tapping again brings it back."
        case .tips: "The bubbles that explain the bell and Follow buttons the first time. Takes effect at the next launch."
        case .ratingPrompt: "Asks for an App Store rating after 3 days of use. Debug builds never really send one."
        case .lastBus: "A stop's card says \"Last bus today\" when the next bus is the day's last (live buses checked from 19:00)."
        case .reportProblem: "A link at the end of a stop's and a line's list: an email with the line, stop, time and version filled in."
        case .shareStop: "A share button beside a stop's star: a link that opens the app at the stop, or a web page for friends without it."
        case .routeChanges: "A line running a diversion says so, and lists the usual stops it doesn't serve now (OASA's route today against the usual one)."
        case .mapStopNames: "Zoomed in, the stops on the map show their names."
        case .tripFares: "Each planned trip shows what it costs: €1.20 for a 90-minute ticket, the airport fares for the airport."
        case .tripSort: "Sort planned trips by fastest, fewest changes or least walking."
        case .tripTypeInField: "The From or To field itself is where you type (no second search box under it)."
        case .tripFocusPick: "While choosing a place, the time and the mode chips step aside: just the field and the list."
        case .tripChoicesFirst: "The list of places opens without the keyboard; it comes up when you tap the field."
        case .tripOptionsMenu: "Bus, metro, tram, step-free and sort in one Options button instead of a row of chips."
        case .recents: "The last trips planned show in the planner, and the last lines, stations and stops chosen show when the search at home opens."
        case .shareTrip: "A share button on the trip map: the steps in words, and a link that opens the planner to the same place."
        case .stationExits: "A station's screen shows the entrances, exits and lifts around it on the map (Apple's transit points)."
        case .thessaloniki: "Thessaloniki as a second city: a City picker in Settings, and chosen by itself at the first launch when you're there. Its buses: lines, stops, routes and timetables from OSETH's open GTFS (data.gov.gr), live buses and arrivals from the staseis-rt server for Thessaloniki (OASTH); the metro (lines 1 and 2) on the map and in the planner; OSETH's notices and fares; accessibility from OpenStreetMap. Its own favourites, recents and saved trips. Turning the flag on or off takes effect at the next launch."
        case .feedGliding: "Buses drive on athens-transit-rt's own positions, road and pace (as before OASA's fixes were mixed in), without jumps: a new position eases the marker over in a few seconds, and a bus waiting at its terminus stays put. OASA still adds buses the feed doesn't have. Takes effect at the next launch."
        case .missedRuns: "Today's timetable strikes out the departures no bus ran (athens-transit-rt saw none on them), once 15 minutes have passed, and only between runs it did see, so a gap in the feed isn't taken for cancellations."
        case .suburban: "The Proastiakos on the map: lines A1-A4 along their tracks and their stations (OpenStreetMap), and Hellenic Train's trains live (athens-transit-rt), with where each is going, its next station and its delay. A Suburban Railway switch in the map's layers."
        case .citybus: "Another Greek city's buses instead of Athens's (Patras, Heraklion, Larissa… pick it in Debug → Map): stops, live arrivals with bus positions, line routes and timetables from citybus.gr. Experiment: their API isn't public. Takes effect at the next launch."
        case .appleWatch: "BusMakro on the Watch kept in step with the iPhone: favourites, recents, Home and Work, saved trips, bus alerts and the followed trip sent over; the Watch's stars, alerts, arrivals and Take Me answered; Open on Apple Watch on a stop; Handoff from the Watch; the Apple Watch section in Debug. Off: the iPhone doesn't talk to the Watch (its app still works on its own). Takes effect at the next launch."
        case .railFrequencies: "When STASY's timetable has run out, stations show how often trains run (every ~N min) instead of exact times from the last timetable."
        case .placeInfo: "ⓘ beside a stop's or station's name: its number, lines, and accessibility (wheelchair access, shelter, bench, lifts, step-free entrances) from OpenStreetMap."
        case .followTrip: "Follow a planned trip step by step on the Lock Screen and Dynamic Island, with a buzz before each stop to get off at."
        case .tripFilters: "Bus / Metro / Tram chips in the trip planner: leave a kind out, or long-press for only that one."
        case .tripMap: "A planned trip's Show on the Map: walking routes along the streets, where to get on and off, the route ridden, and Look Around at each boarding stop."
        case .weekdayTabs: "The old timetable picker with all seven days (Mon … Sun). Off: days with the same timetable share one tab (Mon–Fri, Sat, Sun)."
        case .nativeTabBar: "Test: folded at home, the panel gives way to iOS's own tab bar (Nearby, Favourites), the Find My pill; a tab opens the panel again. Needs iOS 26."
        case .tripFlow: "A ride other lines make too (same stops on and off): the card says 'or 830 in 6 min', and the wait is the first of them."
        case .tripRunOrWait: "Leaving now and the bus comes before you'd walk there: 'Run for it' when you'd make it, else the stop further along where you can still catch it."
        case .tripSmartDeparture: "A long wait at the first stop: leave at the time that gets you there as the bus comes ('10 min less waiting')."
        case .lastRideHome: "In the evening: the last bus of the trip's first ride, when to leave for it, and a reminder 10 minutes before."
        case .transferRescue: "Following a trip: the change will be missed, so it says which other line makes the same ride in time, or the next of the same."
        case .gtfsStopTimes: "A scheduled bus's time at your stop from OASA's own plan for every stop (its GTFS, by hour and day) instead of a guess from the distance at 3.2 m/s. Takes effect from the next launch."
        case .openData: "From OASA's open data: stops with a raised kerb for wheelchairs, Line 1 lifts, and in a stop's ⓘ the nearest ticket point, ATH.ENA card office and taxi rank."
        case .mapClusters: "Zoomed out, stops close together gather into a numbered bubble (a tap zooms in) and pins get smaller. Tune it in Debug → Map pins."
        case .departureBoard: "The identity try-out: live minutes in amber, condensed like the countdown signs at Athens stops, on dark ink panels over a muted map. Forces dark mode while on."
        case .liquidGlass: "iOS 26's Liquid Glass for the panel, search bar, buttons and side menu, instead of the frosted material. It flashed dark during the panel animation on iOS 26.0, so check that. Needs iOS 26."
        }
    }

    /// Where it sits in Debug → Feature Flags.
    var category: FlagCategory {
        switch self {
        case .tripFlow, .tripRunOrWait, .tripSmartDeparture, .lastRideHome, .transferRescue,
             .savedTrips, .twoChangeTrips, .tripMap, .tripFilters, .tripFares, .tripSort, .tripTypeInField, .tripFocusPick, .tripChoicesFirst, .tripOptionsMenu, .shareTrip, .followTrip: .trips
        case .serviceAlerts, .noticeNotifications, .swipeToHide, .routeChanges: .notices
        case .circularLines, .weekdayTabs, .lastBus, .railFrequencies, .missedRuns, .gtfsStopTimes: .lines
        case .stationExits, .placeInfo, .mapStopNames, .shareStop, .recents, .openData: .stops
        case .liquidGlass, .departureBoard, .mapClusters, .nativeTabBar, .tapHandleToExpand, .tips, .ratingPrompt, .reportProblem, .thessaloniki, .appleWatch, .feedGliding, .suburban, .citybus: .app
        }
    }

    /// What release builds use.
    var shipped: Bool {
        switch self {
        // 1.2 (5) ships Thessaloniki and the Proastiakos; the Apple Watch app waits for 1.3
        case .circularLines, .nativeTabBar, .weekdayTabs, .railFrequencies, .feedGliding, .missedRuns, .citybus,
             .tripTypeInField, .tripFocusPick, .tripChoicesFirst, .tripOptionsMenu,
             .appleWatch, .departureBoard, .mapClusters,
             .tripFlow, .tripRunOrWait, .tripSmartDeparture, .lastRideHome, .transferRescue, .openData, .gtfsStopTimes: false  // the Apple Watch app is still being built: off in releases, not embedded (on in Debug builds)
        default: true
        }
    }
}

enum FlagCategory: String, CaseIterable, Identifiable {
    case trips, stops, lines, notices, app
    var id: String { rawValue }
    var title: String {
        switch self {
        case .trips: "Trip planner"
        case .stops: "Stops, stations and search"
        case .lines: "Lines and timetables"
        case .notices: "Service notices"
        case .app: "Look and app"
        }
    }
    var symbol: String {
        switch self {
        case .trips: "point.topleft.down.to.point.bottomright.curvepath"
        case .stops: "mappin.and.ellipse"
        case .lines: "bus"
        case .notices: "exclamationmark.triangle"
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
        if flag == .appleWatch || flag == .gtfsStopTimes { return true }  // on while they're tried out, off in releases
        #endif
        return flag.shipped
    }

    func isOverridden(_ flag: Flag) -> Bool { overrides[flag.rawValue] != nil }

    func set(_ flag: Flag, _ on: Bool) {
        overrides[flag.rawValue] = on == flag.shipped ? nil : on
        save()
    }

    /// Hand the flags that live in BusMakroKit to it (at launch and after every change).
    func apply() {
        TripPlanner.twoChanges = value(.twoChangeTrips)
    }

    func reset() {
        overrides = [:]
        save()
    }

    private func save() {
        UserDefaults.standard.set(overrides, forKey: Self.key)
        apply()
    }
}
