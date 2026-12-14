import XCTest
@testable import Glossmark

final class ClaudeCLITests: XCTestCase {

    func testParseLoggedIn() {
        XCTAssertEqual(ClaudeCLI.parseLoggedIn(Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8)), true)
        XCTAssertEqual(ClaudeCLI.parseLoggedIn(Data(#"{"loggedIn": false}"#.utf8)), false)
        XCTAssertNil(ClaudeCLI.parseLoggedIn(Data("not json".utf8)))
    }

    func testParseTestResultAcceptsPong() {
        let json = #"{"type":"result","subtype":"success","is_error":false,"result":"pong"}"#
        XCTAssertNoThrow(try ClaudeCLI.parseTestResult(Data(json.utf8)).get())
        let dotted = #"{"is_error":false,"result":"Pong.\n"}"#
        XCTAssertNoThrow(try ClaudeCLI.parseTestResult(Data(dotted.utf8)).get())
    }

    /// Kullanıcının Stop hook'u cevabın sonuna durum satırı eklerse test bunu yakalamalı.
    func testParseTestResultRejectsHookLeak() {
        let json = #"{"is_error":false,"result":"pong\n\n✅ Bitti"}"#
        XCTAssertThrowsError(try ClaudeCLI.parseTestResult(Data(json.utf8)).get())
    }

    func testParseTestResultReportsError() {
        let json = #"{"is_error":true,"result":"Not logged in"}"#
        guard case .failure(let f) = ClaudeCLI.parseTestResult(Data(json.utf8)) else {
            return XCTFail("hata bekleniyordu")
        }
        XCTAssertEqual(f.message, "Not logged in")
    }

    func testIsolationArgumentsArePresent() {
        let args = ClaudeCLI.isolationArguments
        for flag in ["--safe-mode", "--setting-sources", "--strict-mcp-config", "--mcp-config", "--tools"] {
            XCTAssertTrue(args.contains(flag), "\(flag) eksik")
        }
        XCTAssertFalse(args.contains("--bare"), "--bare abonelik girişini (OAuth) kapatır")
    }

    /// Paradev/terminal değişkenleri claude sürecine geçmemeli.
    func testEnvironmentIsAllowlisted() {
        let env = ProcessRunner.cleanEnvironment(from: [
            "HOME": "/x", "USER": "u", "LANG": "en_US.UTF-8", "LC_ALL": "C",
            "CLAUDECODE": "1", "CLAUDE_CODE_MESSAGING_TOKEN": "t", "CLAUDE_EFFORT": "max", "CLAUDE_PID": "1",
            "SUPERSET_HOME_DIR": "/s", "SUPERSET_AGENT_HOOK_PORT": "1", "SUPERSET_ACCOUNT_ATTRIBUTION_TOKEN": "t",
            "TERM_PROGRAM": "x", "ANTHROPIC_API_KEY": "k", "GH_TOKEN": "t", "AWS_SECRET_ACCESS_KEY": "s",
        ])
        XCTAssertEqual(Set(env.keys), ["HOME", "USER", "LANG", "LC_ALL", "PATH"])
        XCTAssertTrue(env["PATH"]!.contains("/.local/bin"))
    }
}
