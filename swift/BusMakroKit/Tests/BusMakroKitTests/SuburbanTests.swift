import Foundation
import Testing
@testable import BusMakroKit

struct SuburbanTests {
    @Test func decodesATrain() throws {
        let json = #"{"train":"1230","corridor":"PIRAIR","service":"Suburban","lat":37.97,"lon":23.70,"course":41.5,"speed_kmh":39.5,"delay_min":3,"from":"Πειραιάς","to":"Αεροδρόμιο","next_station":"Ρουφ","position_at":1794765384}"#
        let t = try JSONDecoder().decode(SuburbanTrain.self, from: Data(json.utf8))
        #expect(t.id == "1230" && t.isSuburban && t.delayMin == 3 && t.to == "Αεροδρόμιο" && t.nextStation == "Ρουφ")
    }

    @Test func missingFieldsAreFine() throws {
        let t = try JSONDecoder().decode(SuburbanTrain.self, from: Data(#"{"train":"61","lat":38,"lon":23}"#.utf8))
        #expect(t.delayMin == nil && !t.isSuburban)
    }
}
