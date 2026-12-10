import OrcatreeKit
import XCTest

final class EventTests: XCTestCase {
    func testAStepCarriesTheState() throws {
        let line = try BridgeLine(
            json: #"{"event":"step","step":"names","state":{"project":"pied-piper","repo":"/r","mode":null,"skill":null,"issue":"ENG-812","link":{"flag":"--linear-issue","value":"ENG-812"},"branch":null,"session":null,"promptFile":null,"worktree":null}}"#)
        guard case .step(let step, let state?) = line.event else { return XCTFail("not a step") }
        XCTAssertEqual(step, .names)
        XCTAssertEqual(state.project, "pied-piper")
        XCTAssertEqual(state.link, IssueLink(flag: "--linear-issue", value: "ENG-812"))
        XCTAssertNil(state.branch)
        XCTAssertFalse(line.event.isFinal)
    }

    func testTheFirstStepHasNoState() throws {
        let line = try BridgeLine(json: #"{"event":"step","step":"dependencies"}"#)
        XCTAssertEqual(line.event, .step(.dependencies, nil))
    }

    func testAnErrorCarriesItsExitStatusAndTheWorktree() throws {
        let line = try BridgeLine(
            json: #"{"event":"error","error":{"code":"launch_failed","message":"no terminal"},"worktree":{"id":"r::/w","path":"/w"},"exit":1,"step":"launch","command":"cd /w && claude --name x"}"#)
        guard case .failure(let failure) = line.event else { return XCTFail("not an error") }
        XCTAssertEqual(failure.code, "launch_failed")
        XCTAssertEqual(failure.worktree?.path, "/w")
        XCTAssertEqual(failure.step, .launch)
        XCTAssertTrue(failure.afterCreate)
        XCTAssertEqual(failure.command, "cd /w && claude --name x")
        XCTAssertTrue(line.event.isFinal)
    }

    func testANameCarriesHaikusSlug() throws {
        let line = try BridgeLine(json: #"{"event":"name","slug":"weissman-score-panel"}"#)
        XCTAssertEqual(line.event, .name("weissman-score-panel"))
        XCTAssertTrue(line.event.isFinal)
    }

    func testAnEventTheAppDoesntKnowIsAProtocolError() {
        XCTAssertThrowsError(try BridgeLine(json: #"{"event":"telepathy"}"#)) { error in
            XCTAssertTrue(error is BridgeProtocolError)
        }
    }

    func testTheDoctorNamesTheFirstProblem() throws {
        let line = try BridgeLine(
            json: #"{"event":"doctor","version":"0.1.0","dependencies":[{"name":"orca","path":"/bin/orca","problem":null},{"name":"jq","path":null,"problem":"jq isn't on PATH"}],"orca":"unknown","userConfig":"/c","promptDir":"/p","draftDir":"/d","imageDir":"/i","defaultProject":null}"#)
        guard case .doctor(let doctor) = line.event else { return XCTFail("not a doctor") }
        XCTAssertEqual(doctor.problem, "jq isn't on PATH")
        XCTAssertEqual(doctor.orca, .unknown)
    }
}
