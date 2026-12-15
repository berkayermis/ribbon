import XCTest
@testable import Ribbon

final class LocalizationTests: XCTestCase {
    /// Sistem İngilizceyken arayüz İngilizce: anahtar kendisi döner.
    func testEnglishIsTheBase() {
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
        XCTAssertEqual(String(localized: "Listening"), "Listening")
    }

    /// Türkçe çeviriler pakette ve biçim belirteçleri korunmuş.
    func testTurkishTranslations() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "tr"))
        let table = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
        XCTAssertEqual(table["Listening"], "Dinliyorum")
        XCTAssertEqual(table["Page %lld"], "Sayfa %lld")
        XCTAssertEqual(table["Kindle found — %lld×%lld"], "Kindle bulundu — %lld×%lld")
        for (key, value) in table {
            XCTAssertEqual(key.components(separatedBy: "%").count, value.components(separatedBy: "%").count, key)
        }
    }
}
