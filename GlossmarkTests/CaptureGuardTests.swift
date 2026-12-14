import XCTest
@testable import Glossmark

final class CaptureGuardTests: XCTestCase {

    func testKindleIsAllowed() {
        XCTAssertTrue(CaptureGuard.isAllowedKindle(bundleID: "com.amazon.Lassen", applicationName: "Kindle"))
        XCTAssertTrue(CaptureGuard.isAllowedKindle(bundleID: "com.amazon.Kindle", applicationName: "Kindle"))
    }

    func testPasswordManagersAreDenied() {
        for id in ["com.apple.Passwords", "com.1password.1password", "com.agilebits.onepassword7",
                   "com.apple.keychainaccess", "com.bitwarden.desktop", "org.keepassxc.keepassxc"] {
            XCTAssertTrue(CaptureGuard.isDenied(bundleID: id), id)
            // Adında "Kindle" geçse bile reddedilmeli.
            XCTAssertFalse(CaptureGuard.isAllowedKindle(bundleID: id, applicationName: "Kindle"), id)
        }
    }

    func testNonAmazonKindleNameIsDenied() {
        XCTAssertFalse(CaptureGuard.isAllowedKindle(bundleID: "com.evil.kindle", applicationName: "Kindle"))
        XCTAssertFalse(CaptureGuard.isAllowedKindle(bundleID: "com.apple.Safari", applicationName: "Safari"))
        // Tarayıcılar, IDE'ler ve terminaller adında "Kindle" geçse bile reddedilir.
        for id in ["com.brave.Browser", "com.google.Chrome", "com.microsoft.VSCode", "com.apple.Terminal",
                   "com.googlecode.iterm2", "dev.zed.Zed", "com.todesktop.230313mzl4w4u92"] {
            XCTAssertFalse(CaptureGuard.isAllowedKindle(bundleID: id, applicationName: "Kindle"), id)
        }
    }

    func testIsolationDeniesPermissionPrompts() {
        let args = ClaudeCLI.isolationArguments
        guard let i = args.firstIndex(of: "--permission-prompts") else { return XCTFail("eksik") }
        XCTAssertEqual(args[i + 1], "none")
        guard let t = args.firstIndex(of: "--tools") else { return XCTFail("eksik") }
        XCTAssertEqual(args[t + 1], "", "Claude hiçbir araca erişmemeli")
    }
}
