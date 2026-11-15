import BusMakroKit
import MapKit
import SwiftUI

/// Thessaloniki's metro on the map (Thessaloniki mode): lines 1 and 2 along their tracks and their
/// stations, from OpenStreetMap (tools/thess_metro.py → ThessMetro.json). THEMA publishes no
/// timetable, so a station says whether trains are running, about how often, and until when.
enum ThessMetroData {
    static let lines: [Suburban.Line] = Suburban.load("ThessMetro")

    struct Station: Identifiable {
        var id: String { name }
        let name: String
        let shown: String
        let coordinate: CLLocationCoordinate2D
        let lines: [String]
    }

    /// Each station once, with the lines that stop there.
    static let stations: [Station] = {
        var order: [String] = [], byName: [String: (Suburban.Station, [String])] = [:]
        for l in lines {
            for s in l.stations {
                if byName[s.name] == nil { order.append(s.name); byName[s.name] = (s, []) }
                byName[s.name]!.1.append(l.id)
            }
        }
        return order.compactMap { n in byName[n].map { Station(name: n, shown: $0.0.shown, coordinate: $0.0.coordinate, lines: $0.1) } }
    }()

    static func tint(_ line: String) -> Color { line == "M2" ? Color(red: 0.10, green: 0.45, blue: 0.80) : Color(red: 0.86, green: 0.16, blue: 0.20) }
}

struct ThessMetroLayer: MapContent {
    var stations = true

    var body: some MapContent {
        // line 2 first: on the shared stretch line 1's red sits on top
        ForEach(ThessMetroData.lines.reversed()) { line in
            MapPolyline(coordinates: line.coordinates)
                .stroke(ThessMetroData.tint(line.id).opacity(0.75), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        if stations {
            ForEach(ThessMetroData.stations) { s in
                Annotation("", coordinate: s.coordinate) { ThessStationPin(station: s) }
            }
        }
    }
}

/// A station: an M square in its line's colour; tap for whether trains run now and how often.
struct ThessStationPin: View {
    let station: ThessMetroData.Station
    @State private var open = false
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = OASAClient.athens; return f }()

    private var status: (text: String, running: Bool) {
        let now = Date(), s = ThessMetro.service(at: now)
        guard ThessMetro.isOpen(at: now) else {
            let next = now < s.first ? s.first : ThessMetro.service(at: s.last.addingTimeInterval(60)).first
            return (String(localized: "Closed · first train \(Self.fmt.string(from: next))"), false)
        }
        let every = ThessMetro.headway(kalamariaBranch: station.lines == ["M2"])
        let mins = every == 3 ? "3" : "4½"
        return (String(localized: "Every ~\(mins) min · until \(Self.fmt.string(from: s.last))"), true)
    }

    var body: some View {
        let st = status
        Image(systemName: "m.square.fill")
            .font(.system(size: open ? 15 : 11, weight: .bold))
            .foregroundStyle(ThessMetroData.tint(station.lines.first ?? "M1"))
            .frame(width: open ? 26 : 18, height: open ? 26 : 18)
            .background(.white, in: RoundedRectangle(cornerRadius: open ? 7 : 5))
            .overlay(RoundedRectangle(cornerRadius: open ? 7 : 5).stroke(open ? Color.orange : .black.opacity(0.15), lineWidth: open ? 2.5 : 1))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .overlay(alignment: .top) {
                if open {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(station.shown).font(.scaled(13, .semibold))
                        HStack(spacing: 4) {
                            ForEach(station.lines, id: \.self) { l in
                                Text(l.dropFirst()).font(.scaled(11, .bold)).foregroundStyle(.white)
                                    .frame(minWidth: 18).padding(.horizontal, 3).padding(.vertical, 1)
                                    .background(ThessMetroData.tint(l), in: RoundedRectangle(cornerRadius: Style.badgeRadius / 2))
                            }
                        }
                        Text(st.text).font(.scaled(11, .semibold)).foregroundStyle(st.running ? Color.liveText : Color.laterText)
                    }
                    .fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.thickMaterial, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
                    .offset(y: 32)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
                }
            }
            .frame(width: 40, height: 40).contentShape(Rectangle())
            .onTapGesture { withAnimation(.smooth(duration: 0.2)) { open.toggle() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Metro station \(station.shown)"))
            .accessibilityValue(Text(st.text))
            .accessibilityAddTraits(.isButton)
    }
}
