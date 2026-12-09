import AppKit
import OrcatreeKit
@testable import OrcatreeUI
import XCTest

/// What a drag or paste on the prompt takes as images, read from a pasteboard of the tests' own,
/// so the clipboard is left alone.
@MainActor
final class ImagePasteboardTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private var folder: URL!

    override func setUp() async throws {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("orcatree.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pasteboard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: folder)
    }

    private func png() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func read() -> [ImageSource]? {
        var sources: [ImageSource]?
        ImagePasteboard.read(pasteboard) { sources = $0 }
        return sources
    }

    func testImageFilesAreTakenAsFiles() throws {
        let shot = try file("Screenshot.png", try png())
        let notes = try file("notes.txt", Data("notes".utf8))
        pasteboard.writeObjects([shot as NSURL, notes as NSURL])
        XCTAssertTrue(ImagePasteboard.hasImages(pasteboard))
        XCTAssertEqual(read(), [.file(shot)])
    }

    func testAFileThatIsntAnImageIsLeftToTheText() throws {
        pasteboard.writeObjects([try file("notes.txt", Data("notes".utf8)) as NSURL])
        XCTAssertFalse(ImagePasteboard.hasImages(pasteboard))
        XCTAssertNil(read())
    }

    func testAnImagesBytesAreTakenWhenThereIsNoText() throws {
        let data = try png()
        pasteboard.setData(data, forType: .png)
        XCTAssertTrue(ImagePasteboard.hasImages(pasteboard))
        XCTAssertEqual(read(), [.data(data)])
    }

    func testTextCopiedWithItsPicturesIsLeftToTheText() throws {
        let item = NSPasteboardItem()
        item.setString("The score overlaps the ratio", forType: .string)
        item.setData(try png(), forType: .png)
        pasteboard.writeObjects([item])
        XCTAssertFalse(ImagePasteboard.hasImages(pasteboard))
    }
}
