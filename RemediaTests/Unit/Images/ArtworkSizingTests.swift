import XCTest
@testable import Remedia

final class ArtworkSizingTests: XCTestCase {
    private func fitted(_ string: String) -> String {
        ArtworkSizing.fitted(URL(string: string)!, maxPixel: 900).absoluteString
    }

    func test_jellyfinGainsASizeBox() {
        XCTAssertEqual(
            fitted("http://h:8096/Items/abc/Images/Primary?tag=t1"),
            "http://h:8096/Items/abc/Images/Primary?tag=t1&MaxWidth=900&MaxHeight=900&Quality=95")
        XCTAssertEqual(
            fitted("http://h:8097/jellyfin/Items/7/Images/Backdrop/0?Tag=t2"),
            "http://h:8097/jellyfin/Items/7/Images/Backdrop/0?Tag=t2&MaxWidth=900&MaxHeight=900&Quality=95")
        XCTAssertEqual(
            fitted("http://h:8096/Items/abc/Images/Thumb"),
            "http://h:8096/Items/abc/Images/Thumb?MaxWidth=900&MaxHeight=900&Quality=95")
    }

    func test_jellyfinLogosAndSizedRequestsAreUnchanged() {
        for url in [
            "http://h:8096/Items/abc/Images/Logo?tag=t1",
            "http://h:8096/Items/abc/Images/Primary?tag=t1&fillWidth=520&fillHeight=520",
            "http://h:8097/Items/7/Images/Primary?Tag=t&MaxWidth=3840&MaxHeight=2160",
            "http://h:8096/Users/abc/Images/Primary?tag=t1"
        ] {
            XCTAssertEqual(fitted(url), url)
        }
    }
}
