import AppKit
import OrcatreeKit
@testable import OrcatreeUI
import XCTest

/// The prompt's AppKit side: where drags and pastes of images go, and when the text fades above
/// the row of images. The window is never shown.
@MainActor
final class PromptBoxTests: XCTestCase {
    private var window: NSWindow!
    private var box: PromptBox!
    private var pasteboard: NSPasteboard!
    private var taken: [[ImageSource]] = []
    private var offers: [Bool] = []

    override func setUp() async throws {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 220), styleMask: [.borderless],
            backing: .buffered, defer: false)
        box = PromptBox()
        box.frame = window.contentView!.bounds
        window.contentView!.addSubview(box)
        box.drop.onImages = { [unowned self] in taken.append($0.sources) }
        box.drop.onOffer = { [unowned self] in offers.append($0) }
        pasteboard = NSPasteboard(name: NSPasteboard.Name("orcatree.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        taken = []
        offers = []
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        window.close()
    }

    private func png() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func type(_ text: String) {
        box.textView.string = text
        box.textView.sizeToFit()
        box.layoutSubtreeIfNeeded()
    }

    func testAnImageDroppedOnTheTextOrOnTheRowGoesToThePrompt() throws {
        let data = try png()
        pasteboard.setData(data, forType: .png)
        let drag = FakeDrag(pasteboard)

        XCTAssertEqual(box.textView.draggingEntered(drag), .copy)
        XCTAssertTrue(box.textView.prepareForDragOperation(drag))
        XCTAssertTrue(box.textView.performDragOperation(drag))
        XCTAssertEqual(taken, [[.data(data)]])
        // The frame lights up while the drag is over it, and goes back once it's dropped.
        XCTAssertEqual(offers, [true, false])

        XCTAssertEqual(box.draggingEntered(drag), .copy)
        XCTAssertTrue(box.performDragOperation(drag))
        XCTAssertEqual(taken.count, 2)
    }

    func testWhileARunIsGoingADropIsTurnedDown() throws {
        pasteboard.setData(try png(), forType: .png)
        box.drop.isEnabled = false
        XCTAssertEqual(box.draggingEntered(FakeDrag(pasteboard)), [])
        XCTAssertFalse(box.performDragOperation(FakeDrag(pasteboard)))
        XCTAssertEqual(taken, [])
    }

    func testADragOfTextIsLeftToTheTextView() {
        pasteboard.setString("middle-out", forType: .string)
        _ = box.textView.draggingEntered(FakeDrag(pasteboard))
        XCTAssertEqual(offers, [])
    }

    func testAPastedImageGoesToTheRowAndNotInTheText() throws {
        let data = try png()
        pasteboard.setData(data, forType: .png)
        box.textView.clipboard = pasteboard
        box.textView.paste(nil)
        XCTAssertEqual(taken, [[.data(data)]])
        XCTAssertEqual(box.textView.string, "")
    }

    func testTheTextFadesAboveTheImagesWhileThereIsMoreBelow() {
        let long = Array(repeating: "Rework the Weissman score panel.", count: 30).joined(separator: "\n")
        box.show(images: ["/i/1.png"], isEnabled: true, remove: { _ in })
        type(long)
        XCTAssertTrue(box.isFading)

        // Scrolled to the end, the last line sits above the row, and nothing fades.
        box.textView.scrollToEndOfDocument(nil)
        XCTAssertFalse(box.isFading)
        box.textView.scrollToBeginningOfDocument(nil)
        XCTAssertTrue(box.isFading)

        // Without images there's no row to fade into.
        box.show(images: [], isEnabled: true, remove: { _ in })
        box.layoutSubtreeIfNeeded()
        XCTAssertFalse(box.isFading)

        // A short prompt doesn't reach the row.
        box.show(images: ["/i/1.png"], isEnabled: true, remove: { _ in })
        type("Fix it")
        XCTAssertFalse(box.isFading)
    }
}

/// A drag that only has a pasteboard, which is all the prompt reads.
private final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard

    init(_ pasteboard: NSPasteboard) {
        draggingPasteboard = pasteboard
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
