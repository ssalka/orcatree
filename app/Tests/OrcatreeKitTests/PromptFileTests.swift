import OrcatreeKit
import XCTest

final class PromptFileTests: XCTestCase {
    private func entry(_ text: String, session: String = "grill-eng-812") -> PromptFile {
        PromptFile(session: session, url: URL(fileURLWithPath: "/p/\(session).md"), modified: .now, text: text)
    }

    func testAPromptWithASkillSplitsIntoTheSkillAndThePrompt() {
        let parts = entry("/grill-me Rework the panel\non the upload page").parts
        XCTAssertEqual(parts.skill, "grill-me")
        XCTAssertEqual(parts.prompt, "Rework the panel\non the upload page")
        XCTAssertEqual(entry("/impeccable:polish Fix it").parts.skill, "impeccable:polish")
    }

    func testAPromptWithoutASkillStaysWhole() {
        XCTAssertNil(entry("Add a dark mode toggle").parts.skill)
        XCTAssertEqual(entry("see /etc/hosts first").parts.prompt, "see /etc/hosts first")
        XCTAssertNil(entry("/ not a skill").parts.skill)
        XCTAssertNil(entry("/etc/hosts is wrong").parts.skill)
    }

    func testTheRestartCommandIsTheOneTheLibraryLaunches() {
        XCTAssertEqual(
            entry("x").restartCommand, #"claude --name grill-eng-812 -- "$(cat /p/grill-eng-812.md)""#)
    }

    func testThePromptFilesAreTheMarkdownFilesNewestFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("prompts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, age) in [("old", 300.0), ("new", 10.0), ("notes.txt", 5.0)] {
            let url = folder.appendingPathComponent(name.contains(".") ? name : "\(name).md")
            try "prompt of \(name)\n".write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: url.path)
        }
        let found = PromptFile.load(from: folder)
        XCTAssertEqual(found.map(\.session), ["new", "old"])
        XCTAssertEqual(found.first?.text, "prompt of new")
        XCTAssertEqual(PromptFile.load(from: folder.appendingPathComponent("missing")), [])
    }
}
