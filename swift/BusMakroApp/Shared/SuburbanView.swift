import BusMakroKit
import MapKit
import SwiftUI

/// Athens's suburban railway (Proastiakos A1-A4): tracks and stations from OpenStreetMap
/// (tools/suburban_shapes.py → Suburban.json), live trains from athens-transit-rt.
enum Suburban {
    struct Station: Decodable, Hashable {
        let name: String
        let name_en: String
        let lat: Double
        let lon: Double
        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        var shown: String { Names.place(name, name_en) }
    }
    struct Line: Decodable, Identifiable {
        let id: String
        let name: String
        let name_en: String
        let shape: [[Double]]
        let stations: [Station]
        var coordinates: [CLLocationCoordinate2D] { shape.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) } }
    }

    static let lines: [Line] = City.current.isAthens ? load("Suburban") : []  // Athens's Proastiakos A1-A4

    /// The lines in a bundled file made by tools/suburban_shapes.py (or thess_metro.py).
    static func load(_ name: String) -> [Line] {
        struct File: Decodable { let lines: [Line] }
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.lines
    }

    /// Each station once (several lines share most of them).
    static let stations: [Station] = {
        var seen = Set<String>(), out: [Station] = []
        for l in lines { for s in l.stations where seen.insert(s.name).inserted { out.append(s) } }
        return out
    }()

    /// Proastiakos's colour on the map.
    static let tint = Color(red: 0.55, green: 0.27, blue: 0.68)
}

/// The suburban railway on the map: its tracks, stations (zoomed in) and the trains on them.
struct SuburbanMapLayer: MapContent {
    let trains: [SuburbanTrain]
    var stations = true
    var names = false

    var body: some MapContent {
        ForEach(Suburban.lines) { line in
            MapPolyline(coordinates: line.coordinates)
                .stroke(Suburban.tint.opacity(0.7), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round, dash: [8, 4]))
        }
        if stations {
            ForEach(Suburban.stations, id: \.name) { s in
                // the name in a solid pill of our own, not MapKit's title (drawn straight on the tiles, it failed contrast)
                Annotation("", coordinate: s.coordinate, anchor: .top) {
                    VStack(spacing: 2) {
                        Circle().fill(.white).frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Suburban.tint, lineWidth: 2.5))
                        if names {
                            Text(s.shown).font(.scaled(11, .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color(white: 0.2), in: Capsule())
                        }
                    }
                    .padding(.top, -5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Suburban railway station \(s.shown)"))
                    .accessibilityIdentifier("mapMarker")
                }
            }
        }
        ForEach(trains) { t in
            Annotation("", coordinate: CLLocationCoordinate2D(latitude: t.lat, longitude: t.lon)) {
                TrainMarker(train: t)
            }
        }
    }
}

/// A train: a purple roundel with the train's heading; tap for where it's going and how late it is.
struct TrainMarker: View {
    let train: SuburbanTrain
    @State private var open = false

    private var delay: String? {
        guard let d = train.delayMin else { return nil }
        return d <= 0 ? String(localized: "on time") : String(localized: "+\(d) min")
    }

    var body: some View {
        ZStack {
            if let c = train.course {
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: 8))
                    .foregroundStyle(Suburban.tint)
                    .offset(y: -17).rotationEffect(.degrees(c))
            }
            Image(systemName: "train.side.front.car")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(train.isSuburban ? Suburban.tint : Color(white: 0.38), in: Circle())  // 6:1 under the white train (iOS's gray was 2.3:1)
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        }
        .overlay(alignment: .top) {
            if open {
                VStack(alignment: .leading, spacing: 2) {
                    Text("→ \(Names.place(train.to ?? "", ""))").font(.scaled(13, .semibold))
                    if let n = train.nextStation { Text("Next: \(Names.place(n, ""))").font(.scaled(11)) }
                    if let d = delay {
                        Text(d).font(.scaled(11, .semibold))
                            .foregroundStyle((train.delayMin ?? 0) > 0 ? Color.laterText : Color.liveText)
                    }
                }
                .fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.thickMaterial, in: RoundedRectangle(cornerRadius: Style.controlRadius, style: .continuous))
                .offset(y: 34)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }
        }
        .frame(width: 44, height: 44).contentShape(Circle())
        .onTapGesture { withAnimation(.smooth(duration: 0.2)) { open.toggle() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Train to \(Names.place(train.to ?? "", ""))"))
        .accessibilityIdentifier("mapMarker")
        .accessibilityValue(Text([train.nextStation.map { String(localized: "next station \(Names.place($0, ""))") }, delay].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
    }
}
