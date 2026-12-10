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
        ImagePasteboard.read(pasteboard) { sources = $0.sources }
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
        for text in ["The score overlaps the ratio", "42", "See shot.png\nfor the overlap"] {
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(try png(), forType: .png)
            pasteboard.writeObjects([item])
            XCTAssertFalse(ImagePasteboard.hasImages(pasteboard), text)
        }
    }

    func testAnImageCopiedWithItsAddressOrNameIsTakenAsTheImage() throws {
        let data = try png()
        for text in [
            "https://piedpiper.com/shots/weissman.png?size=2", "file:///Users/richard/shot.png",
            "Screen Shot 2026-12-09 at 5.01.22 PM.png", "  logo.JPG\n",
        ] {
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(data, forType: .png)
            pasteboard.writeObjects([item])
            XCTAssertTrue(ImagePasteboard.hasImages(pasteboard), text)
            XCTAssertEqual(read(), [.data(data)], text)
        }
    }

    func testAPromisedFileThatDoesntComeCountsAsFailed() {
        let shot = URL(fileURLWithPath: "/tmp/drop/shot.png")
        var batches: [ImageBatch] = []
        let arrived = expectation(description: "the batch")
        let delivery = PromiseDelivery(expected: 3) {
            batches.append($0)
            arrived.fulfill()
        }
        delivery.arrived(shot)
        delivery.arrived(nil)
        // The third file never comes, so the wait for it runs out.
        delivery.finish()
        // A file that comes after that, or one more than was promised, is left out.
        delivery.arrived(shot)
        delivery.finish()
        wait(for: [arrived], timeout: 1)
        XCTAssertEqual(batches, [ImageBatch(sources: [.file(shot)], failed: 2)])
    }

    func testPromisedFilesAreHandedOnOnceTheyveAllCome() {
        let one = URL(fileURLWithPath: "/tmp/drop/one.png")
        let two = URL(fileURLWithPath: "/tmp/drop/two.png")
        var batches: [ImageBatch] = []
        let arrived = expectation(description: "the batch")
        let delivery = PromiseDelivery(expected: 2) {
            batches.append($0)
            arrived.fulfill()
        }
        DispatchQueue.global().async {
            delivery.arrived(one)
            delivery.arrived(two)
            delivery.arrived(two)
        }
        wait(for: [arrived], timeout: 1)
        XCTAssertEqual(batches, [ImageBatch(sources: [.file(one), .file(two)])])
    }
}
