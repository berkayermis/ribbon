import XCTest
@testable import Glossmark

final class WebKindleTests: XCTestCase {

    func testKindleReaderURLsAreAllowed() {
        for u in ["https://read.amazon.com/?asin=B0CJ8QRG9K",
                  "https://read.amazon.com/kindle-library",
                  "https://READ.amazon.co.uk/?asin=X",
                  "https://read.amazon.de/"] {
            XCTAssertTrue(KindleURLPolicy.isKindleReader(u), u)
        }
    }

    func testLookalikeURLsAreDenied() {
        for u in ["http://read.amazon.com/",                     // https değil
                  "https://read.amazon.com.evil.com/",           // sahte alan adı
                  "https://evil.com/read.amazon.com",            // yol içinde
                  "https://evil.com/?u=https://read.amazon.com", // sorgu içinde
                  "https://user:pw@read.amazon.com/",            // kimlik bilgisi
                  "https://read.amazon.com:8443/",               // farklı port
                  "https://sub.read.amazon.com/",                // alt alan adı
                  "https://www.amazon.com/",                     // mağaza
                  "https://accounts.google.com/",
                  "file:///Users/x/.env",
                  "https://read.amazon.com/ap/signin?openid.return_to=x", // giriş sayfası
                  "https://read.amazon.com/landing/login",
                  "https://read.amazon.com/?redirect=auth",
                  ""] {
            XCTAssertFalse(KindleURLPolicy.isKindleReader(u), u)
        }
    }

    func testParseKeepsOnlyKindleLines() {
        let out = """
        https://read.amazon.com/?asin=B0CJ8QRG9K\t0, 38, 1512, 982
        https://read.amazon.com.evil.com/\t0, 0, 800, 600
        garbage line
        https://read.amazon.com/\t10, 10, 5, 5

        """
        let m = WebKindleLocator.parse(out, browserBundleID: "com.brave.Browser")
        XCTAssertEqual(m.count, 1)
        XCTAssertEqual(m.first?.bounds, CGRect(x: 0, y: 38, width: 1512, height: 944))
    }

    func testScriptFiltersInsideBrowser() {
        for b in WebKindleLocator.supportedBrowsers {
            let s = WebKindleLocator.script(for: b)
            XCTAssertTrue(s.contains(#"if u starts with "https://read.amazon." then"#), b.name)
            XCTAssertFalse(s.contains("name of w"), "başlık okunmamalı")
            XCTAssertFalse(s.contains("execute"), "sayfaya JavaScript çalıştırılmamalı")
        }
    }

    func testWebGuard() {
        XCTAssertTrue(CaptureGuard.isAllowedWebKindle(bundleID: "com.brave.Browser", url: "https://read.amazon.com/"))
        XCTAssertFalse(CaptureGuard.isAllowedWebKindle(bundleID: "com.brave.Browser", url: "https://mail.google.com/"))
        XCTAssertFalse(CaptureGuard.isAllowedWebKindle(bundleID: "org.mozilla.firefox", url: "https://read.amazon.com/"))
        XCTAssertFalse(CaptureGuard.isAllowedWebKindle(bundleID: "com.1password.1password", url: "https://read.amazon.com/"))
    }

    func testFramesMatch() {
        XCTAssertTrue(KindleWindowTracker.framesMatch(CGRect(x: 0, y: 38, width: 1512, height: 944),
                                                      CGRect(x: 1, y: 37, width: 1512, height: 945)))
        XCTAssertFalse(KindleWindowTracker.framesMatch(CGRect(x: 0, y: 0, width: 800, height: 600),
                                                       CGRect(x: 100, y: 0, width: 800, height: 600)))
    }
}
