import OrcatreeKit
import XCTest

final class RequestTests: XCTestCase {
    func testAnEmptyRequestHasNoArguments() {
        XCTAssertEqual(RunRequest().arguments, [])
    }

    func testEveryOptionBecomesItsFlag() {
        var request = RunRequest()
        request.prompt = "Fix it"
        request.project = "github:pied-piper/pied-piper"
        request.start = .mode("grill")
        request.issue = " ENG-812 "
        request.branch = "gilfoyle/panel"
        request.base = "main"
        request.model = "opus"
        request.effort = "high"
        request.images = ["/i/1.png", "/i/shot 2.jpeg"]
        request.background = true
        request.parent = Worktree(id: "r::/w", path: "/w", name: "w", branch: "w")
        XCTAssertEqual(
            request.arguments,
            [
                "--project", "github:pied-piper/pied-piper", "--grill", "--issue", "ENG-812", "--branch",
                "gilfoyle/panel", "--base", "main", "--model", "opus", "--effort", "high",
                "--image", "/i/1.png", "--image", "/i/shot 2.jpeg", "--bg", "--child",
            ])
        XCTAssertEqual(request.directory?.path, "/w")
    }

    func testASkillIsPassedWithSkillOnceItsTyped() {
        var request = RunRequest()
        request.start = .skill(" ")
        XCTAssertEqual(request.arguments, [])
        request.start = .skill(" brainstorming ")
        XCTAssertEqual(request.arguments, ["--skill", "brainstorming"])
        XCTAssertNil(request.mode)
    }

    func testTheCommandLineQuotesWhatAShellWouldSplit() {
        var request = RunRequest()
        request.project = "github:pied-piper/pied-piper"
        request.start = .mode("grill")
        request.prompt = "Don't break the Weissman score (ENG-812)"
        XCTAssertEqual(
            request.commandLine(projectName: "pied-piper"),
            #"orcatree --project pied-piper --grill 'Don'\''t break the Weissman score (ENG-812)'"#)
    }

    func testTheCommandLineStartsInTheParentForChild() {
        var request = RunRequest()
        request.prompt = "Fix it"
        request.parent = Worktree(id: "r::/w", path: "/work trees/x", name: "x", branch: "x")
        XCTAssertEqual(request.commandLine(), "cd '/work trees/x' && orcatree --child 'Fix it'")
    }

    func testAPromptThatLooksLikeAnOptionGoesAfterTwoDashes() {
        var request = RunRequest()
        request.prompt = "--bg should be the default"
        XCTAssertEqual(request.commandLine(), "orcatree -- '--bg should be the default'")
    }

    func testShellQuoteLeavesPlainWordsAlone() {
        XCTAssertEqual(shellQuote("eng-812_panel.md"), "eng-812_panel.md")
        XCTAssertEqual(shellQuote(""), "''")
        XCTAssertEqual(shellQuote("a b"), "'a b'")
        XCTAssertEqual(shellWords(["orca", "--title", "a b"]), "orca --title 'a b'")
    }
}
