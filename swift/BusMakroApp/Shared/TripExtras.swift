import BusMakroKit
import Foundation
import SwiftUI

// MARK: fares

/// What a trip costs with OASA's tickets: one 90-minute ticket covers every bus, trolley, metro and
/// tram ride started within 90 minutes; the airport has its own fares (metro to the airport, and
/// the X93/X95/X96/X97 airport buses). Full fares (what a bank card pays, and the most common ticket);
/// a day of 90-minute tickets is capped at the 24-hour ticket's price when paying by card.
enum TripFare {
    static let ticket = 1.20        // 90 minutes, all modes
    static let airportMetro = 9.0   // metro to or from the airport
    static let airportBus = 5.50    // X93, X95, X96, X97
    static let airportStation = "R043"
    static let airportBuses: Set<String> = ["X93", "X95", "X96", "X97"]

    /// The fare and what it is ("90-min ticket"); nil for a walk.
    static func of(_ trip: TripPlanner.Trip) -> (euros: Double, what: String)? {
        let rides = trip.rides
        guard !rides.isEmpty else { return nil }
        if City.current == .thessaloniki { return thessaloniki(trip) }
        if City.current.isCityBus { return nil }  // each city's own fares: not known here
        if rides.contains(where: { $0.mode == .metro && ($0.from.id == airportStation || $0.to.id == airportStation) }) {
            return (airportMetro, String(localized: "airport ticket"))
        }
        if rides.contains(where: { airportBuses.contains($0.line) }) {
            return (airportBus, String(localized: "airport bus ticket"))
        }
        // a ride must start within the 90 minutes: count the tickets needed
        // (the 90 minutes start when the first ride's ticket is validated, not at the front door)
        var tickets = 1, started: Double? = nil, elapsed = 0.0
        for leg in trip.legs {
            elapsed += Double(leg.wait)
            if leg.mode != .walk {
                if let s = started, elapsed - s > 90 { tickets += 1; started = elapsed }
                else if started == nil { started = elapsed }
            }
            elapsed += Double(leg.minutes)
        }
        // the daily cap: paying by bank card, a day's 90-minute tickets never cost more than the 24-hour
        // ticket (OASA's Tap2Ride FAQ); airport fares aren't covered by it
        if ticket * Double(tickets) > dayCap { return (dayCap, String(localized: "daily cap")) }
        return (ticket * Double(tickets), tickets == 1 ? String(localized: "90-min ticket") : String(localized: "\(tickets) tickets"))
    }

    static let dayCap = 4.10        // the 24-hour ticket: the most a day of 90-minute tickets costs by card

    // Thessaloniki (OSETH, oseth.com.gr FAQ): €0.60 a ticket, 70 minutes of changes within the same
    // kind (bus to bus, metro to metro); bus and metro need a ticket each; X1, X2 (airport) and 50 €2.
    static let thessTicket = 0.60
    static let thessMinutes = 70.0
    static let thessSpecial = 2.0
    static let thessSpecialLines: Set<String> = ["01X", "02X", "01Χ", "02Χ", "50"]  // X1, X2 (airport) and the Cultural Line as OASTH numbers them

    static func thessaloniki(_ trip: TripPlanner.Trip) -> (euros: Double, what: String) {
        var tickets = 0, special = 0, started: [TripPlanner.Mode: Double] = [:], elapsed = 0.0
        for leg in trip.legs {
            elapsed += Double(leg.wait)
            if leg.mode != .walk {
                if thessSpecialLines.contains(leg.line) { special += 1 }
                else if let s = started[leg.mode], elapsed - s <= thessMinutes {}  // a change on the same ticket
                else { tickets += 1; started[leg.mode] = elapsed }
            }
            elapsed += Double(leg.minutes)
        }
        let n = tickets + special
        let what = n == 1 ? (special == 1 ? String(localized: "airport bus ticket") : String(localized: "70-min ticket")) : String(localized: "\(n) tickets")
        return (thessTicket * Double(tickets) + thessSpecial * Double(special), what)
    }

    static func text(_ euros: Double) -> String {
        // in the app's language: "1,20 €" in Greek, "€1.20" in English
        euros.formatted(.currency(code: "EUR").locale(Locale(identifier: Names.greek ? "el_GR" : "en_IE")))
    }
}

// MARK: sorting

enum TripSort: String, CaseIterable, Identifiable {
    case fastest, changes, walking
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .fastest: "Fastest"
        case .changes: "Fewest changes"
        case .walking: "Least walking"
        }
    }
    var symbol: String {
        switch self {
        case .fastest: "hare"
        case .changes: "arrow.triangle.swap"
        case .walking: "figure.walk"
        }
    }

    func sorted(_ trips: [TripPlanner.Trip]) -> [TripPlanner.Trip] {
        switch self {
        case .fastest: trips.sorted { $0.minutes < $1.minutes }
        case .changes: trips.sorted { ($0.rides.count, $0.minutes) < ($1.rides.count, $1.minutes) }
        case .walking: trips.sorted { ($0.walking, $0.minutes) < ($1.walking, $1.minutes) }
        }
    }
}

// MARK: recent trips

enum RecentTrips {
    private static var key: String { City.current.key("recentTrips") }
    static func load() -> [SavedTrip] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([SavedTrip].self, from: $0) } ?? []
    }
    static func save(_ trips: [SavedTrip]) {
        if let d = try? JSONEncoder().encode(trips) { UserDefaults.standard.set(d, forKey: key) }
    }
}

extension Model {
    /// Keep a planned trip at the top of the recent ones (the same two ends once, six at most).
    func rememberTrip(from: TripPlanner.Place?, to: TripPlanner.Place) {
        guard Flags.on(.recents) else { return }
        let t = SavedTrip(from: from.map(SavedTrip.Place.init), to: SavedTrip.Place(to))
        recentTrips = [t] + recentTrips.filter { !$0.same(from: from, to: to) }
        recentTrips = Array(recentTrips.prefix(6))
    }
}

// MARK: recent searches (home)

/// A line, station or stop chosen from the search at home, shown again the next time the search
/// opens with nothing typed.
struct RecentSearch: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case line, station, stop }
    let kind: Kind
    let id: String
    let title: String
    var subtitle: String = ""
    /// A stop's place, to open it without the index.
    var lat: Double = 0, lon: Double = 0
}

enum RecentSearches {
    private static var key: String { City.current.key("recentSearches") }
    static func load() -> [RecentSearch] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([RecentSearch].self, from: $0) } ?? []
    }
    static func save(_ items: [RecentSearch]) {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

extension Model {
    func rememberSearch(_ item: RecentSearch) {
        guard Flags.on(.recents) else { return }
        recentSearches = [item] + recentSearches.filter { !($0.kind == item.kind && $0.id == item.id) }
        recentSearches = Array(recentSearches.prefix(8))
    }

    func openRecent(_ r: RecentSearch) {
        rememberSearch(r)
        switch r.kind {
        case .line: openLine(r.id, at: nil)
        case .station: openStation(r.id)
        case .stop:
            open(knownStop(r.id) ?? Stop(id: r.id, name: r.title, nameEnglish: r.title, street: "", latitude: r.lat, longitude: r.lon))
        }
    }
}

// MARK: sharing a trip

extension Model {
    /// What "Share" sends from a trip: the steps in words (readable without the app), and a link
    /// that opens the trip planner to the same place.
    func shareTripMessage(_ trip: TripPlanner.Trip, leaving: Date) -> (url: URL, text: String) {
        let dest = trip.legs.last?.to
        var lines: [String] = []
        let arrive = leaving.addingTimeInterval(Double(trip.minutes) * 60).formatted(date: .omitted, time: .shortened)
        lines.append(String(localized: "How to get to \(Names.place(dest?.name ?? "", nil)): \(trip.minutes) min, arriving about \(arrive)."))
        for leg in trip.legs {
            switch leg.mode {
            case .walk:
                if leg.minutes >= 2 { lines.append("🚶 " + String(localized: "Walk \(leg.minutes) min to \(Names.place(leg.to.name, nil))")) }
            case .bus:
                lines.append("🚌 " + String(localized: "\(leg.line) from \(Names.place(leg.from.name, nil)), \(Speak.stopCount(leg.stops)), get off at \(Names.place(leg.to.name, nil))"))
            case .metro, .tram:
                let name = Rail.shared?.line(leg.line)?.shown ?? leg.line
                lines.append((leg.mode == .metro ? "🚇 " : "🚊 ") + String(localized: "\(name) from \(Names.place(leg.from.name, nil)) towards \(Names.place(leg.headsign, nil)), get off at \(Names.place(leg.to.name, nil))"))
            }
        }
        if let f = TripFare.of(trip) { lines.append("🎫 " + TripFare.text(f.euros) + " · " + f.what) }
        let url = dest.map { AppLink.sharedPlace(lat: $0.lat, lon: $0.lon, name: Names.place($0.name, nil)).url } ?? AppLink.plan.url
        return (url, lines.joined(separator: "\n"))
    }
}
