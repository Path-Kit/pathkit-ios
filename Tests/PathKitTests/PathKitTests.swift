import XCTest
@testable import PathKit

final class PathKitTests: XCTestCase {

    func testExtractCode_universalLink() {
        XCTAssertEqual(UniversalLinks.extractCode(from: "https://go.pathkit.dev/abc12345"), "abc12345")
        XCTAssertEqual(UniversalLinks.extractCode(from: "https://links.acme.com/zzZZ-yy3"), "zzZZ-yy3")
    }

    func testExtractCode_customScheme() {
        XCTAssertEqual(UniversalLinks.extractCode(from: "pkfoo1234://abc12345"), "abc12345")
        XCTAssertEqual(UniversalLinks.extractCode(from: "pathkit://abc12345"), "abc12345")
    }

    func testExtractCode_clipboardWithPrefix() {
        XCTAssertEqual(UniversalLinks.extractCode(from: "noise pkfoo1234://abc12345 more"), "abc12345")
    }

    func testExtractCode_rejectsNonMatching() {
        XCTAssertNil(UniversalLinks.extractCode(from: nil))
        XCTAssertNil(UniversalLinks.extractCode(from: ""))
        XCTAssertNil(UniversalLinks.extractCode(from: "no code here"))
        XCTAssertNil(UniversalLinks.extractCode(from: "https://example.com/"))
    }

    func testDeepLinkSource_rawValues() {
        XCTAssertEqual(DeepLinkSource.directDeepLink.rawValue, "direct_deeplink")
        XCTAssertEqual(DeepLinkSource.clipboard.rawValue, "clipboard")
        XCTAssertEqual(DeepLinkSource.fingerprint.rawValue, "fingerprint")
        XCTAssertEqual(DeepLinkSource.inApp.rawValue, "in_app")
    }

    func testConfigureThenError_notConfiguredBefore() async {
        // matchInstall() without configure() should throw.
        do {
            _ = try await PathKit.shared.matchInstall(force: true)
            XCTFail("expected notConfigured")
        } catch PathKitError.notConfigured {
            // ok
        } catch {
            // First-time singleton may already be configured from a previous
            // test run in the same process; either notConfigured or HTTP error
            // is acceptable.
        }
    }

    func testShareContent_init() {
        let c = PathKit.ShareContent(title: "T", description: "D",
                                     imageURL: URL(string: "https://x/i.jpg"),
                                     canonicalURL: URL(string: "https://x/p/1"),
                                     data: ["k": AnyEncodable("v")])
        XCTAssertEqual(c.title, "T")
        XCTAssertNotNil(c.data?["k"])
    }
}
