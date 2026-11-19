import XCTest
@testable import BusMakroKit

/// Offline, a stop's lines still come from the saved copy, but its arrivals can't: stopLines must fail
/// then, not answer lines without times (that answer was saved over the stop's last seen times, and
/// the stop came up blank offline). An arrivals call OASA answers badly still gives the lines.
final class OfflineStopTests: XCTestCase {
    final class Stub: URLProtocol {
        nonisolated(unsafe) static var arrivalsError: URLError.Code?
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let act = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "act" }?.value
            if act == "getStopArrivals", let code = Self.arrivalsError {
                client?.urlProtocol(self, didFailWithError: URLError(code)); return
            }
            let body = act == "webRoutesForStop"
                ? #"[{"LineID":"040","RouteCode":"1","LineCode":"40","RouteDescr":"Σύνταγμα","RouteDescrEng":"Syntagma","hidden":"0","RouteType":"1"}]"#
                : #"[{"route_code":"1","veh_code":"9","btime2":"7"}]"#
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    func client() -> OASAClient {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [Stub.self]
        return OASAClient(session: URLSession(configuration: c))
    }

    func testNoConnectionFails() async {
        Stub.arrivalsError = .notConnectedToInternet
        do {
            _ = try await client().stopLines(stopID: "test-offline-\(UUID().uuidString)")
            XCTFail("offline, stopLines answered lines without times")
        } catch {}
    }

    func testBadArrivalsStillGivesLines() async throws {
        Stub.arrivalsError = .badServerResponse
        let lines = try await client().stopLines(stopID: "test-bad-\(UUID().uuidString)")
        XCTAssertEqual(lines.map(\.line), ["040"])
        XCTAssertTrue(lines[0].arrivalsMinutes.isEmpty)
    }

    func testOnline() async throws {
        Stub.arrivalsError = nil
        let lines = try await client().stopLines(stopID: "test-on-\(UUID().uuidString)")
        XCTAssertEqual(lines.first?.arrivalsMinutes, [7])
    }
}
