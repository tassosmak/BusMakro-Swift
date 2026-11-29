import SwiftUI
import CoreLocation
import BusMakroKit

/// OASA's own open data (Open Data Hub, CC BY 4.0), made by tools/oasa_open_data.py into
/// OASAOpenData.json: stops with a raised kerb for wheelchairs, Line 1 lifts, ticket points,
/// ATH.ENA card offices and taxi ranks. Athens only.
enum OASAOpenData {
    struct Point: Identifiable, Hashable {
        let lat: Double, lon: Double, name: String, detail: String
        var id: String { "\(lat),\(lon),\(name)" }
        var coord: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    }

    private struct File: Decodable {
        let kerb: [String]
        let tickets: [[Field]], cards: [[Field]], taxi: [[Field]]
        let lifts: [String: [[Field]]]
        enum Field: Decodable {
            case n(Double), s(String)
            init(from d: Decoder) throws {
                let c = try d.singleValueContainer()
                if let v = try? c.decode(Double.self) { self = .n(v) } else { self = .s(try c.decode(String.self)) }
            }
            var n: Double { if case .n(let v) = self { v } else { 0 } }
            var s: String { if case .s(let v) = self { v } else { "" } }
        }
    }

    private struct Loaded {
        var kerb: Set<String> = []
        var tickets: [Point] = [], cards: [Point] = [], taxi: [Point] = []
        var lifts: [String: [StationLift]] = [:]
    }

    private static var data: Loaded { CityMemo.value("oasaOpenData") {
        guard City.current.isAthens, let url = Bundle.main.url(forResource: "OASAOpenData", withExtension: "json"),
              let raw = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: raw) else { return Loaded() }
        func points(_ rows: [[File.Field]]) -> [Point] {
            rows.filter { $0.count >= 4 }.map { Point(lat: $0[0].n, lon: $0[1].n, name: $0[2].s, detail: $0[3].s) }
        }
        let lifts = f.lifts.mapValues { rows in
            rows.filter { $0.count >= 4 }.map { r in
                let towards = r[3].s.isEmpty ? "" : " · " + String(localized: "to \(Names.place(r[3].s, nil))")
                return StationLift(name: r[2].s + towards, nameEnglish: "", lat: r[0].n, lon: r[1].n, level: "")
            }
        }
        return Loaded(kerb: Set(f.kerb), tickets: points(f.tickets), cards: points(f.cards), taxi: points(f.taxi), lifts: lifts)
    } }

    static var on: Bool { Flags.on(.openData) }

    /// OASA lists the stop as having a raised kerb (the bus's ramp meets the pavement).
    static func raisedKerb(_ stopID: String) -> Bool { on && data.kerb.contains(stopID) }

    /// OASA's lifts at a Line 1 station.
    static func lifts(_ station: String) -> [StationLift] { on ? data.lifts[station] ?? [] : [] }

    enum Kind { case tickets, cards, taxi }

    /// The nearest of a kind within `metres`, with its distance.
    static func nearest(_ kind: Kind, to lat: Double, _ lon: Double, within metres: Double) -> (Point, Double)? {
        guard on else { return nil }
        let all = switch kind { case .tickets: data.tickets; case .cards: data.cards; case .taxi: data.taxi }
        return all.map { ($0, Geo.distance(lat, lon, $0.lat, $0.lon)) }.filter { $0.1 <= metres }.min { $0.1 < $1.1 }
    }

    /// What a ticket point is, in words (OASA: ΣΗΜΕΙΟ ΛΙΑΝΙΚΗΣ, ΑΜΕΚ ΟΣΥ, ΕΚΔΟΤΗΡΙΟ ΟΣΥ, ΣΤΑΘΜΟΣ ΜΕΤΡΟ…).
    static func kindName(_ raw: String) -> String {
        let r = raw.uppercased()
        if r.contains("ΛΙΑΝΙΚ") { return String(localized: "Kiosk or shop") }
        if r.contains("ΑΜΕΚ") { return String(localized: "Ticket machine") }
        if r.contains("ΕΚΔΟΤΗΡΙ") { return String(localized: "Ticket office") }
        if r.contains("ΜΕΤΡΟ") { return String(localized: "Metro station") }
        if r.contains("ΤΡΑΜ") { return String(localized: "Tram stop") }
        return Names.place(raw, nil)
    }
}

/// "Nearby" in a stop's or station's ⓘ: the nearest ticket point, card office and taxi rank (OASA).
struct OpenDataNearby: View {
    let lat: Double, lon: Double
    var focus: (CLLocationCoordinate2D) -> Void

    var body: some View {
        let ticket = OASAOpenData.nearest(.tickets, to: lat, lon, within: 600)
        let card = OASAOpenData.nearest(.cards, to: lat, lon, within: 2000)
        let taxi = OASAOpenData.nearest(.taxi, to: lat, lon, within: 500)
        if ticket != nil || card != nil || taxi != nil {
            Section("Nearby") {
                if let (p, d) = ticket { row("ticket", String(localized: "Tickets"), p, OASAOpenData.kindName(p.detail), d) }
                if let (p, d) = card { row("person.text.rectangle", String(localized: "ATH.ENA personal card"), p, OASAOpenData.kindName(p.detail), d) }
                if let (p, d) = taxi { row("car", String(localized: "Taxi rank"), p, Names.place(p.detail, nil), d) }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ p: OASAOpenData.Point, _ kind: String, _ metres: Double) -> some View {
        Button { focus(p.coord) } label: {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        Text([Names.place(p.name, nil), kind].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                } icon: { Image(systemName: symbol) }
                Spacer()
                Text(Self.walk(metres)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
    }

    /// "4 min walk" (at your walking pace), or "350 m" when it's close.
    static func walk(_ metres: Double) -> String {
        let min = Int((metres / TripPlanner.walkPerMinute).rounded())
        return min < 2 ? String(localized: "\(Int(metres.rounded(to: 10))) m") : String(localized: "\(min) min walk")
    }
}

private extension Double {
    func rounded(to step: Double) -> Double { (self / step).rounded() * step }
}
