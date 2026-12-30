import XCTest
@testable import DuetooCore

final class AuthDeepLinkTests: XCTestCase {
    func testBuildWebAuthURLIncludesHostLangAndRedirect() {
        let url = AuthDeepLink.buildWebAuthURL(
            hostId: "abc123host",
            language: .arabic
        )
        XCTAssertNotNil(url)
        let query = url?.query ?? ""
        XCTAssertTrue(query.contains("host_id=abc123host"))
        XCTAssertTrue(query.contains("lang=ar"))
        XCTAssertTrue(query.contains("redirect=duetoo://auth"))
    }

    func testParseValidTokenDeepLink() {
        let url = URL(string: "duetoo://auth?token=eyJwbGFuIjoidHJpYWxfN2QifQ.sig123")!
        XCTAssertEqual(AuthDeepLink.parse(url), .token("eyJwbGFuIjoidHJpYWxfN2QifQ.sig123"))
    }

    func testParseErrorDeepLink() {
        let url = URL(string: "duetoo://auth?error=cancelled")!
        XCTAssertEqual(AuthDeepLink.parse(url), .error("cancelled"))
    }

    func testParseIgnoresUnrelatedSchemeOrHost() {
        XCTAssertEqual(AuthDeepLink.parse(URL(string: "https://duetoo.app/auth?token=abc")!), .ignored)
        XCTAssertEqual(AuthDeepLink.parse(URL(string: "duetoo://other?token=abc")!), .ignored)
        XCTAssertEqual(AuthDeepLink.parse(URL(string: "duetoo://auth")!), .ignored)
    }
}
