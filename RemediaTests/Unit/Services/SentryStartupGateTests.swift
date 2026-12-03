// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Sentry
import XCTest
@testable import Remedia

/// Crash reporting starts only with a real DSN, and a breadcrumb is scrubbed
/// before it is kept, as an event is.
final class SentryStartupGateTests: XCTestCase {

    func test_noDSN_andTheTemplatesPlaceholder_startNothing() {
        XCTAssertFalse(SentryStartup.isConfigured(""))
        XCTAssertFalse(SentryStartup.isConfigured("   "))
        XCTAssertFalse(SentryStartup.isConfigured("YOUR_SENTRY_DSN_HERE"))
        XCTAssertFalse(SentryStartup.isConfigured("not a dsn"))
    }

    func test_aRealDSN_starts() {
        XCTAssertTrue(SentryStartup.isConfigured("https://0123abcd@o1.ingest.sentry.io/42"))
    }

    func test_aBreadcrumb_isScrubbedAsAnEventIs() {
        let crumb = Breadcrumb(level: .info, category: "http")
        crumb.message = "GET http://iptv.example/get.php?username=me&password=hunter2"
        crumb.data = ["url": "http://10.0.0.2:8096/Items?api_key=abc123", "status_code": 200]

        let redacted = SentryEventRedaction.redact(crumb)

        XCTAssertFalse(redacted.message?.contains("hunter2") ?? true)
        XCTAssertFalse((redacted.data?["url"] as? String ?? "abc123").contains("abc123"))
        XCTAssertEqual(redacted.data?["status_code"] as? Int, 200)
    }
}
