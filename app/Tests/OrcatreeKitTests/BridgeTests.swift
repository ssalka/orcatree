import OrcatreeKit
import TestSupport
import XCTest

/// The bridge run for real, against the fake orca and claude.
final class BridgeTests: XCTestCase {
    func testDoctorReportsTheToolsAndOrca() async throws {
        let world = try FakeWorld()
        guard case .doctor(let doctor) = try await world.bridge.query("doctor").event else {
            return XCTFail("not a doctor")
        }
        XCTAssertNil(doctor.problem)
        XCTAssertEqual(doctor.orca, .running)
        XCTAssertEqual(doctor.dependencies.map(\.name), ["orca", "claude", "codex", "jq", "git", "yq"])
        XCTAssertEqual(doctor.promptDir, world.promptFolder.path)
    }

    func testProjectsListsTheCheckouts() async throws {
        let world = try FakeWorld()
        guard case .projects(let list) = try await world.bridge.query(
            "projects", directory: URL(fileURLWithPath: "/")).event
        else { return XCTFail("not projects") }
        XCTAssertEqual(list.projects.map(\.name), ["pied-piper", "aviato-ios-app", "aviato-web", "remote-only"])
        XCTAssertEqual(list.projects[0].path, world.root.appendingPathComponent("repos/pied-piper").path)
        XCTAssertNil(list.projects[3].path)
        XCTAssertNil(list.default)
    }

    func testAPlanStreamsItsStepsAndEndsWithThePlan() async throws {
        let world = try FakeWorld()
        try world.installModes()
        let process = try world.bridge.start(
            "plan", arguments: ["--project", "pied-piper", "--proto"],
            input: "Rework the score panel (ENG-812)", directory: URL(fileURLWithPath: "/"))
        var steps: [Step] = []
        var plan: Plan?
        for try await line in process.lines {
            switch line.event {
            case .step(let step, _): steps.append(step)
            case .plan(let found): plan = found
            default: break
            }
        }
        XCTAssertEqual(steps, Step.planned)
        XCTAssertEqual(plan?.branch, "eng-812-weissman-score-panel")
        XCTAssertEqual(plan?.session, "proto-eng-812")
        XCTAssertEqual(plan?.link, IssueLink(flag: "--linear-issue", value: "ENG-812"))
        XCTAssertEqual(plan?.commands.count, 2)
        XCTAssertEqual(try world.orcaCalls("worktree create"), [])
    }

    func testAFailedQueryThrowsTheFailure() async throws {
        let world = try FakeWorld()
        do {
            _ = try await world.bridge.query("worktrees", arguments: ["--project", "hooli"])
            XCTFail("the query should have failed")
        } catch let failure as BridgeFailure {
            XCTAssertEqual(failure.code, "project_not_found")
            XCTAssertEqual(failure.exit, 2)
        }
    }

    func testStoppingAPlanReportsThatNothingWasCreated() async throws {
        let world = try FakeWorld()
        world.environment["FAKE_CLAUDE_SLEEP"] = "20"
        let process = try world.bridge.start(
            "plan", arguments: ["--project", "pied-piper"], input: "Fix it",
            directory: URL(fileURLWithPath: "/"))
        var failure: BridgeFailure?
        for try await line in process.lines {
            if case .step(.names, _) = line.event {
                // Haiku is asked just after this step is reported.
                try await Task.sleep(for: .milliseconds(300))
                process.stop()
            }
            if case .failure(let found) = line.event { failure = found }
        }
        XCTAssertEqual(failure?.code, "stopped")
        XCTAssertEqual(failure?.step, .names)
        XCTAssertEqual(failure?.afterCreate, false)
    }

    func testAScriptThatIsntTheBridgeIsAProtocolError() async throws {
        let world = try FakeWorld()
        let script = world.root.appendingPathComponent("not-a-bridge")
        try "echo oops >&2; exit 3\n".write(to: script, atomically: true, encoding: .utf8)
        let bridge = Bridge(script: script, environment: world.environment)
        do {
            _ = try await bridge.query("doctor")
            XCTFail("the query should have failed")
        } catch let error as BridgeProtocolError {
            XCTAssertTrue(error.message.contains("status 3"))
            XCTAssertTrue(error.message.contains("oops"))
        }
    }

    func testTheBridgeScriptIsFoundFromTheCheckout() {
        let script = Bridge.locateScript(environment: [:], bundle: Bundle(for: BridgeTests.self))
        XCTAssertEqual(script?.lastPathComponent, "orcatree-bridge")
        XCTAssertEqual(
            Bridge.locateScript(environment: ["ORCATREE_BRIDGE": "/elsewhere/bridge"])?.path, "/elsewhere/bridge")
    }
}
