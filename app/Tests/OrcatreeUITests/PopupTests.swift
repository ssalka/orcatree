import AppKit
@testable import OrcatreeUI
import XCTest

/// The pop-ups open a menu built by hand, so this checks that a row's pick reaches the caller.
@MainActor
final class PopupTests: XCTestCase {
    override func setUp() async throws {
        // A menu sends its row's action through the application object.
        _ = NSApplication.shared
    }

    func testPickingARowReportsItsID() {
        let anchor = PopupAnchor()
        var picked: [String] = []
        let menu = anchor.menu(
            items: [
                PopupItem(id: "", title: "none, top level"),
                PopupItem(id: "r::/main", title: "pied-piper  (main checkout)", separated: true, section: "Worktrees"),
                PopupItem(id: "r::/x", title: "middle-out"),
                PopupItem(id: "r::/gone", title: "remote-only", isEnabled: false),
            ],
            selection: "r::/x"
        ) { picked.append($0) }

        XCTAssertEqual(
            menu.items.map { $0.isSeparatorItem ? "-" : $0.title },
            ["none, top level", "-", "Worktrees", "pied-piper  (main checkout)", "middle-out", "remote-only"])
        XCTAssertEqual(menu.items.map(\.state), [.off, .off, .off, .off, .on, .off])

        XCTAssertTrue(menu.items[2].isSectionHeader)
        menu.performActionForItem(at: 2)
        menu.performActionForItem(at: 3)
        menu.performActionForItem(at: 0)
        XCTAssertEqual(picked, ["r::/main", ""])

        // A row that's off can't be picked.
        menu.performActionForItem(at: 5)
        XCTAssertEqual(picked, ["r::/main", ""])
    }
}
