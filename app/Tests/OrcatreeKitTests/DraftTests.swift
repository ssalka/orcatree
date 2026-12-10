import OrcatreeKit
import XCTest

final class DraftTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("drafts-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func fullRequest() -> RunRequest {
        var request = RunRequest()
        request.prompt = "Rework the score panel\non the upload page"
        request.project = "github:pied-piper/pied-piper"
        request.start = .mode("grill")
        request.issue = "ENG-812"
        request.branch = "gilfoyle/panel"
        request.base = "main"
        request.model = "sonnet"
        request.effort = "high"
        request.images = ["/s/images/a.png", "/s/images/b.jpeg"]
        request.background = true
        request.parent = Worktree(id: "r::/w/feature-x", path: "/w/feature-x", name: "Feature X", branch: "feature-x")
        return request
    }

    func testADraftReadsBackAsTheRequestItWasSavedFrom() throws {
        let saved = try Draft.save(fullRequest(), in: folder)
        XCTAssertEqual(saved.url.deletingLastPathComponent().lastPathComponent, folder.lastPathComponent)
        XCTAssertEqual(Draft.load(from: folder).map(\.request), [fullRequest()])

        var other = RunRequest()
        other.prompt = "Cut onboarding to one screen"
        other.start = .skill("brainstorming")
        _ = try Draft.save(other, in: folder)
        // Both were saved in the same moment, so their order isn't known.
        let starts = Draft.load(from: folder).map(\.request.start)
        XCTAssertEqual(starts.count, 2)
        XCTAssertTrue(starts.contains(.mode("grill")) && starts.contains(.skill("brainstorming")))
    }

    func testTheFileLeavesOutTheOptionsThatArentSet() throws {
        var request = RunRequest()
        request.prompt = "Fix it"
        request.project = "repo:r-aviato-web"
        let draft = try Draft.save(request, in: folder)
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: draft.url)) as? [String: Any]
        XCTAssertEqual(object?.keys.sorted(), ["project", "prompt"])

        // When the issue stands in for the prompt, the empty prompt is left out too.
        var issueOnly = RunRequest()
        issueOnly.project = "repo:r-aviato-web"
        issueOnly.issue = "AVI-12"
        let issueDraft = try Draft.save(issueOnly, in: folder)
        let issueObject = try JSONSerialization.jsonObject(with: Data(contentsOf: issueDraft.url)) as? [String: Any]
        XCTAssertEqual(issueObject?.keys.sorted(), ["issue", "project"])
        XCTAssertTrue(Draft.load(from: folder).contains { $0.request == issueOnly })

        // The other key can be on before a skill is typed, and a draft keeps it that way.
        request.start = .skill("")
        XCTAssertEqual(try Draft.save(request, in: folder).request.start, .skill(""))
        XCTAssertTrue(Draft.load(from: folder).contains { $0.request.start == .skill("") })
    }

    func testSavingOverADraftReplacesItsFile() throws {
        let first = try Draft.save(fullRequest(), in: folder)
        var changed = fullRequest()
        changed.prompt = "Rework the score panel"
        let second = try Draft.save(changed, replacing: first, in: folder)
        XCTAssertEqual(second.url, first.url)
        XCTAssertEqual(Draft.load(from: folder).map(\.request.prompt), ["Rework the score panel"])
    }

    func testTheDraftsAreTheJSONFilesThatReadAsDraftsNewestFirst() throws {
        var request = RunRequest()
        for (prompt, age) in [("old", 300.0), ("new", 10.0)] {
            request.prompt = prompt
            let draft = try Draft.save(request, in: folder)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: draft.url.path)
        }
        try "not json".write(to: folder.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
        try "{}".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        XCTAssertEqual(Draft.load(from: folder).map(\.request.prompt), ["new", "old"])
        XCTAssertEqual(Draft.load(from: folder.appendingPathComponent("missing")), [])
    }

    func testTheDraftsImagesAreUnknownWhenADraftCantBeRead() throws {
        _ = try Draft.save(fullRequest(), in: folder)
        var other = RunRequest()
        other.images = ["/s/images/c.png", "/s/images/a.png"]
        _ = try Draft.save(other, in: folder)
        try "{}".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        XCTAssertEqual(Draft.images(in: folder), ["/s/images/a.png", "/s/images/b.jpeg", "/s/images/c.png"])
        // Before the first draft is saved, there's no folder and no images.
        XCTAssertEqual(Draft.images(in: folder.appendingPathComponent("missing")), [])

        // A draft that doesn't read, such as one a newer version wrote, may have images too.
        try "not json".write(to: folder.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
        XCTAssertNil(Draft.images(in: folder))
        try FileManager.default.removeItem(at: folder.appendingPathComponent("broken.json"))

        // So may the drafts in a folder that can't be listed.
        try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        XCTAssertNil(Draft.images(in: folder))
    }
}
