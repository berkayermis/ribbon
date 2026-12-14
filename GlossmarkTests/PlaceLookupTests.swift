import XCTest
@testable import Glossmark

@MainActor
final class PlaceLookupTests: XCTestCase {
    func testSpan() {
        XCTAssertEqual(PlaceLookup.span(radius: nil, isPOI: false), 50_000)
        XCTAssertEqual(PlaceLookup.span(radius: 500, isPOI: true), 3_000)
        XCTAssertEqual(PlaceLookup.span(radius: 5_000_000, isPOI: false), 4_000_000)
    }

    /// Apple Haritalar'a gerçek istek. Ağ yoksa atlanır.
    func testLasVegasIsInNevada() async throws {
        guard let place = await PlaceLookup.find("Las Vegas, Nevada, USA") else {
            throw XCTSkip("Apple Haritalar'a ulaşılamadı")
        }
        XCTAssertEqual(place.latitude, 36.17, accuracy: 0.5)
        XCTAssertEqual(place.longitude, -115.14, accuracy: 0.5)
        XCTAssertTrue(place.detail?.contains("NV") == true || place.detail?.contains("Nevada") == true, place.detail ?? "nil")
        print("PLACE", place)
    }
}
