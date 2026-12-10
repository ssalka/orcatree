import AppKit
import OrcatreeKit
import XCTest

final class PromptImagesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("images-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A 3 by 2 image, filled with one colour, encoded as `type`.
    private func image(_ type: NSBitmapImageRep.FileType) throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 3, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.setColor(.orange, atX: 0, y: 0)
        return try XCTUnwrap(bitmap.representation(using: type, properties: [:]))
    }

    func testAPNGOrJPEGIsCopiedAsItIs() throws {
        let png = try image(.png)
        let copy = try PromptImages.take(.data(png), into: folder)
        XCTAssertEqual(copy.deletingLastPathComponent().lastPathComponent, folder.lastPathComponent)
        XCTAssertEqual(copy.pathExtension, "png")
        XCTAssertEqual(try Data(contentsOf: copy), png)

        let jpeg = try image(.jpeg)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        try jpeg.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let jpegCopy = try PromptImages.take(.file(file), into: folder)
        XCTAssertEqual(jpegCopy.pathExtension, "jpeg")
        XCTAssertEqual(try Data(contentsOf: jpegCopy), jpeg)
        XCTAssertNotEqual(jpegCopy.lastPathComponent, copy.lastPathComponent)
    }

    func testAnotherKindOfImageIsConvertedToPNG() throws {
        let copy = try PromptImages.take(.data(try image(.tiff)), into: folder)
        XCTAssertEqual(copy.pathExtension, "png")
        let converted = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: copy)))
        XCTAssertEqual([converted.pixelsWide, converted.pixelsHigh], [3, 2])
    }

    func testWhatIsntAnImageIsTurnedDown() throws {
        XCTAssertThrowsError(try PromptImages.take(.data(Data("not an image".utf8)), into: folder)) {
            XCTAssertEqual($0 as? PromptImages.Failure, .notAnImage)
        }
        XCTAssertThrowsError(try PromptImages.take(.file(folder.appendingPathComponent("gone.png")), into: folder))
    }

    func testSweepingDeletesTheImagesNothingKeeps() throws {
        let kept = try PromptImages.take(.data(try image(.png)), into: folder)
        let dropped = try PromptImages.take(.data(try image(.png)), into: folder)
        PromptImages.sweep(folder, keeping: [kept.path, "/elsewhere/other.png"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dropped.path))

        // A folder that isn't there yet has nothing to sweep.
        PromptImages.sweep(folder.appendingPathComponent("missing"), keeping: [])
    }

    func testAHeldImageIsKeptUntilItsTimeRunsOut() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let soon = try PromptImages.take(.data(try image(.png)), into: folder)
        let later = try PromptImages.take(.data(try image(.png)), into: folder)
        let gone = folder.appendingPathComponent("gone.png")
        try PromptImages.hold([soon.path, gone.path], in: folder, until: now + 60)
        try PromptImages.hold([later.path], in: folder, until: now + 120)
        // Holding an image again for less time doesn't cut its time short.
        try PromptImages.hold([later.path], in: folder, until: now + 30)

        PromptImages.sweep(folder, keeping: [], now: now)
        XCTAssertTrue(FileManager.default.fileExists(atPath: soon.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: later.path))

        PromptImages.sweep(folder, keeping: [], now: now + 90)
        XCTAssertFalse(FileManager.default.fileExists(atPath: soon.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: later.path))

        // Once nothing is held, the list goes too.
        PromptImages.sweep(folder, keeping: [later.path], now: now + 150)
        XCTAssertTrue(FileManager.default.fileExists(atPath: later.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [later.lastPathComponent])
    }

    func testNothingIsSweptWhenWhatsHeldCantBeRead() throws {
        let image = try PromptImages.take(.data(try image(.png)), into: folder)
        try "not json".write(to: folder.appendingPathComponent(".held.json"), atomically: true, encoding: .utf8)
        PromptImages.sweep(folder, keeping: [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
        XCTAssertThrowsError(try PromptImages.hold([image.path], in: folder, until: .now))
    }
}
