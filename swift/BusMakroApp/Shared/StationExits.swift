import BusMakroKit
import CoreLocation
import Foundation

/// A metro or tram station's entrances (StationExits.json, from OpenStreetMap through
/// tools/station_exits.py): where each is, its street name, and whether it's step-free (a lift or
/// a ramp). Data © OpenStreetMap contributors.
struct StationExit: Decodable, Hashable, Identifiable {
    let name: String
    let nameEnglish: String
    let lat: Double
    let lon: Double
    let stepFree: Bool
    var id: String { "\(lat),\(lon)" }
    var coord: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    /// The name in the app's language (Greek, else English when there is one).
    var shown: String {
        let n = Names.place(name, nameEnglish)
        return n.isEmpty ? String(localized: "Entrance") : n
    }

    enum CodingKeys: String, CodingKey { case name, nameEnglish = "name_en", lat, lon, stepFree = "step_free" }

    static var all: [String: [StationExit]] { CityMemo.value("stationExits") {  // per city: a switch of city loads the new one's
        guard let url = Bundle.main.url(forResource: (City.current == .thessaloniki ? "Thess" : City.current.isAthens ? "" : "None") + "StationExits", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [StationExit]].self, from: data)) ?? [:]
    } }

    static func at(_ station: String) -> [StationExit] { Flags.on(.stationExits) ? all[station] ?? [] : [] }
}

import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// An entrance on the map: a small door, green when it's step-free.
struct ExitPin: View {
    let stepFree: Bool
    var body: some View {
        Image(systemName: stepFree ? "figure.roll" : "door.left.hand.open")
            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(stepFree ? Color.green : Color.indigo, in: RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous).stroke(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }
}

/// The station screen's entrances: how many, which are step-free, nearest first; tap to see one on the map.
struct StationExitsRow: View {
    let id: String
    var user: CLLocationCoordinate2D?
    var onShow: (StationExit) -> Void
    @State private var open = false

    var body: some View {
        let exits = StationExit.at(id).sorted { a, b in
            guard let u = user else { return false }
            return Geo.distance(u.latitude, u.longitude, a.lat, a.lon) < Geo.distance(u.latitude, u.longitude, b.lat, b.lon)
        }
        if !exits.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(.spring(duration: 0.35)) { open.toggle() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "door.left.hand.open").foregroundStyle(.indigo)
                        let free = exits.filter(\.stepFree).count
                        Text(exits.count == 1 ? String(localized: "1 entrance") : String(localized: "\(exits.count) entrances"))
                            .font(.scaled(12, .semibold))
                        if free > 0 {
                            Label(String(localized: "\(free) step-free"), systemImage: "figure.roll")
                                .font(.scaled(11, .semibold)).foregroundStyle(Color.liveText)
                        }
                        let lifts = StationLift.at(id).count
                        if lifts > 0 {
                            Label(lifts == 1 ? String(localized: "1 lift") : String(localized: "\(lifts) lifts"), systemImage: "arrow.up.arrow.down")
                                .font(.scaled(11, .semibold)).foregroundStyle(Color.laterText)
                        }
                        Spacer()
                        Image(systemName: "chevron.down").font(.scaled(11, .semibold)).foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open {
                    ForEach(exits) { e in
                        Button { onShow(e) } label: {
                            HStack(spacing: 8) {
                                ExitPin(stepFree: e.stepFree).scaleEffect(0.8)
                                Text(e.shown).font(.scaled(12)).lineLimit(1)
                                Spacer()
                                if let u = user {
                                    Text(Geo.format(metres: Geo.distance(u.latitude, u.longitude, e.lat, e.lon)))
                                        .font(.scaled(11)).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    Text("Entrances © OpenStreetMap contributors").font(.scaled(10)).foregroundStyle(.subtle)
                }
            }
            .padding(10)
            .card()
        }
    }
}

/// A lift at a metro or tram station (StationLifts.json, OpenStreetMap).
struct StationLift: Decodable, Hashable, Identifiable {
    let name: String
    let nameEnglish: String
    let lat: Double
    let lon: Double
    let level: String
    var id: String { "\(lat),\(lon)" }
    var coord: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var shown: String { let n = Names.place(name, nameEnglish); return n.isEmpty ? String(localized: "Lift") : n }

    enum CodingKeys: String, CodingKey { case name, nameEnglish = "name_en", lat, lon, level }

    static var all: [String: [StationLift]] { CityMemo.value("stationLifts") {  // per city: a switch of city loads the new one's
        guard let url = Bundle.main.url(forResource: (City.current == .thessaloniki ? "Thess" : City.current.isAthens ? "" : "None") + "StationLifts", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [StationLift]].self, from: data)) ?? [:]
    } }

    static func at(_ station: String) -> [StationLift] { Flags.on(.stationExits) ? merged(station) : [] }

    /// OpenStreetMap's lifts and OASA's (Line 1), each lift once (OASA's when both have one within 25 m).
    static func merged(_ station: String) -> [StationLift] {
        let oasa = OASAOpenData.lifts(station)
        return oasa + (all[station] ?? []).filter { l in !oasa.contains { Geo.distance(l.lat, l.lon, $0.lat, $0.lon) < 25 } }
    }

    /// For the map: lifts that aren't at an entrance already shown (OpenStreetMap often puts a lift
    /// on the same spot as the step-free entrance it serves, and the two pins sat on top of each other).
    static func onMap(_ station: String) -> [StationLift] {
        let exits = StationExit.at(station)
        return at(station).filter { l in !exits.contains { Geo.distance(l.lat, l.lon, $0.lat, $0.lon) < 10 } }
    }
}

/// Step-free trips: every ride gets on and off where there's no step in the way, as far as
/// OpenStreetMap knows: a bus or tram stop not marked "no wheelchair access", a metro station with a lift.
enum StepFree {
    static func ok(_ trip: TripPlanner.Trip) -> Bool {
        trip.rides.allSatisfy { leg in [leg.from, leg.to].allSatisfy { ok($0, leg.mode) } }
    }
    static func ok(_ p: TripPlanner.Place, _ mode: TripPlanner.Mode) -> Bool {
        switch mode {
        case .metro: return !StationLift.merged(p.id).isEmpty
        default:
            let s = Stop(id: p.id, name: p.name, nameEnglish: "", street: "", latitude: p.lat, longitude: p.lon)
            return StopAccess.of(s).value("w") != .no
        }
    }
}

/// What OpenStreetMap knows about a bus stop (StopAccess.json): wheelchair access, a shelter, a
/// bench, lighting, a live departures screen, tactile paving. Each is yes, no, limited or unknown.
struct StopAccess {
    enum Value: String { case yes, no, limited }
    let values: [String: Value]
    func value(_ k: String) -> Value? { values[k] }
    var isEmpty: Bool { values.isEmpty }

    private struct File: Decodable {
        let ref: [String: [String: String]]
        let pos: [Pos]
        struct Pos: Decodable {
            let lat: Double, lon: Double, info: [String: String]
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                lat = try c.decode(Double.self); lon = try c.decode(Double.self); info = try c.decode([String: String].self)
            }
        }
    }

    private static var file: File? { CityMemo.value("stopAccess") {  // per city: a switch of city loads the new one's
        guard let url = Bundle.main.url(forResource: (City.current == .thessaloniki ? "Thess" : City.current.isAthens ? "" : "None") + "StopAccess", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(File.self, from: data)
    } }

    /// By the stop's number, else the OpenStreetMap stop within 20 m of it.
    static func of(_ stop: Stop) -> StopAccess {
        guard let f = file else { return OASAOpenData.raisedKerb(stop.id) ? StopAccess(values: ["k": .yes, "w": .yes]) : StopAccess(values: [:]) }
        var info = f.ref[stop.id]
        if info == nil {
            let near = f.pos.map { ($0, Geo.distance(stop.latitude, stop.longitude, $0.lat, $0.lon)) }.min { $0.1 < $1.1 }
            if let (p, d) = near, d <= 20 { info = p.info }
        }
        var values = (info ?? [:]).compactMapValues(Value.init(rawValue:))
        if OASAOpenData.raisedKerb(stop.id) { values["k"] = .yes; values["w"] = .yes }  // OASA's own list, newer than the map's
        return StopAccess(values: values)
    }
}

/// ⓘ beside a stop's or station's name: its number, its lines, and what's there for getting on
/// (step-free entrances, lifts, a shelter, a bench…).
struct PlaceInfoSheet: View {
    @Bindable var model: Model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                switch model.screen {
                case .stop(let stop): stopInfo(stop)
                case .station(let id): stationInfo(id)
                default: EmptyView()
                }
                Section {
                } footer: {
                    Text(OASAOpenData.on ? "Accessibility details © OpenStreetMap contributors; raised kerbs, Line 1 lifts, ticket points, card offices and taxi ranks: OASA open data (CC BY 4.0). They can be missing or out of date."
                                         : "Accessibility details © OpenStreetMap contributors. They can be missing or out of date.")
                }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var title: String {
        switch model.screen {
        case .stop(let s): s.title
        case .station(let id): Rail.shared?.stations[id]?.shown ?? ""
        default: ""
        }
    }

    @ViewBuilder private func stopInfo(_ stop: Stop) -> some View {
        Section {
            row("number.square", String(localized: "Stop number"), stop.id, copy: stop.id)
            if !stop.street.isEmpty { row("signpost.right", String(localized: "Street"), Names.place(stop.street, nil)) }
            if let lines = model.stopScreen.lines, !lines.isEmpty {
                row("bus", String(localized: "Lines"), lines.map(\.line).joined(separator: ", "))
            }
        }
        let a = StopAccess.of(stop)
        Section("Accessibility") {
            if a.isEmpty {
                Text("No details for this stop yet.").foregroundStyle(.secondary)
            } else {
                access("figure.roll", String(localized: "Wheelchair access"), a.value("w"))
                if a.value("k") == .yes { access("road.lanes", String(localized: "Raised kerb for the ramp"), .yes) }
                access("tray.full", String(localized: "Shelter"), a.value("s"))
                access("chair.lounge", String(localized: "Bench"), a.value("b"))
                access("lightbulb", String(localized: "Lit at night"), a.value("l"))
                access("display", String(localized: "Live departures screen"), a.value("d"))
                access("circle.grid.3x3", String(localized: "Tactile paving"), a.value("t"))
            }
        }
        OpenDataNearby(lat: stop.latitude, lon: stop.longitude) { c in dismiss(); model.mapFocus = c }
    }

    @ViewBuilder private func stationInfo(_ id: String) -> some View {
        let st = Rail.shared?.stations[id]
        let exits = StationExit.at(id), lifts = StationLift.at(id)
        Section {
            if let st { row("tram.fill.tunnel", String(localized: "Lines"), st.lines.map { Rail.shared?.line($0)?.shown ?? $0 }.joined(separator: ", ")) }
        }
        Section("Accessibility") {
            let free = exits.filter(\.stepFree).count
            if exits.isEmpty && lifts.isEmpty {
                Text("No details for this station yet.").foregroundStyle(.secondary)
            } else {
                access("figure.roll", String(localized: "Step-free entrance"), exits.isEmpty ? nil : free > 0 ? .yes : .no)
                access("arrow.up.arrow.down.square", String(localized: "Lifts"), lifts.isEmpty ? nil : .yes, count: lifts.count)
            }
        }
        if !exits.isEmpty {
            Section("Entrances") {
                ForEach(exits) { e in
                    Button { dismiss(); model.mapFocus = e.coord } label: {
                        HStack { ExitPin(stepFree: e.stepFree); Text(e.shown); Spacer(); if e.stepFree { Text("Step-free").font(.caption).foregroundStyle(Color.liveText) } }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        if !lifts.isEmpty {
            Section("Lifts") {
                ForEach(lifts) { l in
                    Button { dismiss(); model.mapFocus = l.coord } label: {
                        HStack { LiftPin(); Text(l.shown); Spacer() }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        if let st { OpenDataNearby(lat: st.lat, lon: st.lon) { c in dismiss(); model.mapFocus = c } }
    }

    private func row(_ symbol: String, _ title: String, _ value: String, copy: String? = nil) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .contextMenu { if let copy { Button("Copy", systemImage: "doc.on.doc") { UIPasteboardCopy(copy) } } }
    }

    private func access(_ symbol: String, _ title: String, _ v: StopAccess.Value?, count: Int = 0) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Group {
                switch v {
                case .yes: Label(count > 0 ? "\(count)" : String(localized: "Yes"), systemImage: "checkmark.circle.fill").foregroundStyle(Color.liveText)
                case .limited: Label("Limited", systemImage: "exclamationmark.circle.fill").foregroundStyle(Color.laterText)
                case .no: Label("No", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                case nil: Text("Unknown").foregroundStyle(.subtle)
                }
            }
            .labelStyle(TrailingIconLabel())
        }
    }
}

/// "Yes ✓" with the icon after the words, for the value side of a row.
private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon }
    }
}

/// A lift on the map.
struct LiftPin: View {
    var body: some View {
        Image(systemName: "arrow.up.arrow.down")
            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Color.orange, in: RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous).stroke(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }
}

private func UIPasteboardCopy(_ s: String) {
    #if os(iOS)
    UIPasteboard.general.string = s
    #else
    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
    #endif
}
