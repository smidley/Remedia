// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// A picture's download stops at the cache's limit: a channel logo's address is the provider's own,
/// and a body past the limit is no picture.
@MainActor
final class RemediaImageDownloadLimitTests: XCTestCase {

    private func picture(paddedTo size: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        var data = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).pngData { context in
            UIColor.brown.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
        if data.count < size { data.append(Data(count: size - data.count)) }
        return data
    }

    private func load(_ body: Data) async throws -> UIImage? {
        let pictures = try HeldPictures(picture: body)
        pictures.release()
        let address = try await pictures.address()
        let url = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Logo"))
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder.appendingPathComponent(url.absoluteString.sha256Hash())) }
        return await ImageCacheManager.shared.image(for: url, quality: .full)
    }

    func test_aPictureJustUnderTheLimit_stillComes() async throws {
        let image = try await load(picture(paddedTo: ImageCacheManager.downloadLimit - 1))
        XCTAssertEqual(image?.cgImage?.width, 64)
    }

    func test_aBodyPastTheLimit_isNoPicture() async throws {
        let image = try await load(picture(paddedTo: ImageCacheManager.downloadLimit + 1))
        XCTAssertNil(image, "a download past the limit was kept as a picture")
    }

    func test_anAddressThatIsNoWebAddress_isNotRead() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try picture(paddedTo: 0).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let image = await ImageCacheManager.shared.image(for: file, quality: .full)
        XCTAssertNil(image, "a file address was read as a picture")
    }
}
