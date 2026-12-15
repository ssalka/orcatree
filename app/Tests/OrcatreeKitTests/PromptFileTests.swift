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

    func testTheImagesListedAfterThePromptAreReadBack() {
        let file = entry("""
            /grill-me Rework the panel

            on the upload page

            Attached images:
            /s/prompts/grill-eng-812/1.png
            /s/prompts/grill-eng-812/2.jpg
            """)
        XCTAssertEqual(file.promptText, "/grill-me Rework the panel\n\non the upload page")
        XCTAssertEqual(file.images, ["/s/prompts/grill-eng-812/1.png", "/s/prompts/grill-eng-812/2.jpg"])
        let parts = file.parts
        XCTAssertEqual(parts.skill, "grill-me")
        XCTAssertEqual(parts.prompt, "Rework the panel\n\non the upload page")
        XCTAssertEqual(parts.images, file.images)
    }

    func testAPromptThatSaysAttachedImagesItselfStaysWhole() {
        let text = "Fix the upload page\n\nAttached images:\nthe two from yesterday"
        XCTAssertEqual(entry(text).promptText, text)
        XCTAssertEqual(entry(text).images, [])
        XCTAssertEqual(entry("Fix it").parts.images, [])
    }

    func testWithoutAListTheImagesAreTheCopiesInTheSessionsFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("prompts-\(UUID().uuidString)")
        let session = folder.appendingPathComponent("lead-eng-812")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "Fix the score panel\n".write(
            to: folder.appendingPathComponent("lead-eng-812.md"), atomically: true, encoding: .utf8)
        for name in ["10.gif", "2.jpg", "1.png", "launch-command", "notes.txt"] {
            try "x".write(to: session.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let file = try XCTUnwrap(PromptFile.load(from: folder).first)
        XCTAssertEqual(file.promptText, "Fix the score panel")
        // The folder as the listing gives it, with /var resolved to /private/var.
        let listed = file.url.deletingPathExtension()
        XCTAssertEqual(file.images, ["1.png", "2.jpg", "10.gif"].map { listed.appendingPathComponent($0).path })
        XCTAssertEqual(file.parts.images, file.images)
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
        // A run's images are in a folder named after its session, which isn't a prompt file.
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("new"), withIntermediateDirectories: true)
        let found = PromptFile.load(from: folder)
        XCTAssertEqual(found.map(\.session), ["new", "old"])
        XCTAssertEqual(found.first?.text, "prompt of new")
        XCTAssertEqual(PromptFile.load(from: folder.appendingPathComponent("missing")), [])
    }
}
