import AppKit
import OrcatreeKit
@testable import OrcatreeUI
import TestSupport
import XCTest

/// The window's state, driven the way the views drive it, against the fake orca and claude.
@MainActor
final class AppModelTests: XCTestCase {
    private var world: FakeWorld!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() async throws {
        world = try FakeWorld()
        try world.installModes()
        suite = "orcatree.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        world = nil
    }

    private func startedModel() async -> AppModel {
        let model = AppModel(bridge: world.bridge, defaults: defaults)
        await model.start()
        return model
    }

    /// Waits for something that happens a moment after an edit, such as finding the issue.
    private func wait(for what: String, until condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(condition(), "timed out waiting for \(what)")
    }

    func testStartingLoadsTheToolsTheProjectsAndYourModes() async {
        let model = await startedModel()
        XCTAssertEqual(model.doctor?.orca, .running)
        XCTAssertEqual(model.projects.count, 4)
        XCTAssertNil(model.request.project)
        XCTAssertEqual(model.modes.map(\.name), ["grill", "proto"])
        XCTAssertEqual(model.blocker, "pick a project")
        XCTAssertFalse(model.isLoading)
    }

    func testTheDefaultProjectIsPickedAndTheLastOneUsedWinsOverIt() async {
        world.environment["ORCATREE_DEFAULT_PROJECT"] = "aviato-web"
        var model = await startedModel()
        XCTAssertEqual(model.selectedProject?.name, "aviato-web")

        model.request.project = "github:pied-piper/pied-piper"
        model = await startedModel()
        XCTAssertEqual(model.selectedProject?.name, "pied-piper")
    }

    func testPickingAProjectLoadsItsWorktrees() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        XCTAssertEqual(model.worktrees.map(\.name), ["pied-piper", "Feature X"])
        XCTAssertEqual(model.modeList?.project, "pied-piper")
    }

    func testTheIssueIsFoundWhileThePromptIsTyped() async {
        let model = await startedModel()
        model.request.prompt = "Rework the score panel (ENG-812)"
        await wait(for: "the issue") { model.detected?.issue == "ENG-812" }
        XCTAssertEqual(model.readout.issue, "ENG-812")

        model.request.issue = "not a key"
        await wait(for: "the problem") { model.issueProblem != nil }
        XCTAssertNil(model.detected)

        model.request.issue = ""
        model.request.prompt = ""
        XCTAssertNil(model.detected)
        XCTAssertNil(model.issueProblem)
    }

    /// The calls the fake claude logged for `claude -p`, which is how haiku is asked.
    private func haikuCalls() throws -> Int {
        let log = try String(contentsOf: world.root.appendingPathComponent("log/claude.log"), encoding: .utf8)
        return log.split(separator: "\n").filter { $0.hasPrefix(#"["-p""#) }.count
    }

    /// The calls the fake codex logged for `codex exec`, which is how luna is asked.
    private func lunaCalls() throws -> Int {
        let log = try String(contentsOf: world.root.appendingPathComponent("log/codex.log"), encoding: .utf8)
        return log.split(separator: "\n").filter { $0.hasPrefix(#"["exec""#) }.count
    }

    func testTheBranchIsNamedWhileThePromptIsTypedAndTheRunUsesThatName() async throws {
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        await wait(for: "the name") { model.namedSlug?.slug == "weissman-score-panel" }
        await wait(for: "the issue") { model.detected?.issue == "ENG-812" }
        XCTAssertEqual(model.readout.branch, "eng-812-weissman-score-panel")
        XCTAssertEqual(model.expectedBranch, "eng-812-weissman-score-panel")
        XCTAssertEqual(model.readout.session, "lead-eng-812")
        XCTAssertFalse(model.isNaming)
        XCTAssertEqual(try haikuCalls(), 1)

        model.dryRun()
        await model.waitForRun()
        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(plan.branch, "eng-812-weissman-score-panel")
        XCTAssertEqual(try haikuCalls(), 1, "the dry run asked haiku again")
    }

    func testSwitchingToCodexHasLunaNameTheBranchAndTheRunUsesThatName() async throws {
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix the score panel"
        await wait(for: "the Claude branch") { model.expectedBranch == "weissman-score-panel" }

        model.request.model = "codex"
        await wait(for: "the Codex branch") { model.expectedBranch == "nucleus-score-panel" }
        XCTAssertEqual(try lunaCalls(), 1)
        model.run()
        await model.waitForRun()

        guard case .done(let result) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(result.branch, "nucleus-score-panel")
        XCTAssertEqual(model.status.text, "codex is working in lead-nucleus-score-panel")
        let launch = try XCTUnwrap(model.promptFiles.first?.restartCommand)
        XCTAssertTrue(launch.hasPrefix("codex -- "))
        XCTAssertEqual(try haikuCalls(), 1)
        XCTAssertEqual(try lunaCalls(), 1, "the run asked luna again")
    }

    func testTheSessionIsKnownOnceTheBranchIsAndMatchesTheRuns() async throws {
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the modes") { !model.modes.isEmpty }
        model.request.prompt = "Fix the score panel"
        XCTAssertNil(model.readout.session)
        await wait(for: "the name") { model.namedSlug != nil }
        XCTAssertEqual(model.readout.session, "lead-weissman-score-panel")

        // A typed branch names the session after its last part. When the name is too long, it's
        // cut to 40 characters, and the plan's session shows the library cuts it the same way.
        model.toggle(mode: "grill")
        model.request.branch = "gilfoyle/rework-the-weissman-score-panel-upload-page"
        XCTAssertEqual(model.readout.session, "grill-rework-the-weissman-score-panel")
        model.dryRun()
        await model.waitForRun()
        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(plan.session, "grill-rework-the-weissman-score-panel")

        model.request.start = .skill("/prototype")
        XCTAssertEqual(model.readout.session, "prototype-rework-the-weissman-score")
        model.dryRun()
        await model.waitForRun()
        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(plan.session, "prototype-rework-the-weissman-score")
    }

    func testWhenADryRunNamesTheBranchTheNextRunUsesThatName() async throws {
        let model = await startedModel()
        // haiku isn't asked while the prompt is typed, so the dry run asks it.
        model.namingDelay = .seconds(60)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.dryRun()
        await model.waitForRun()
        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(plan.branch, "eng-812-weissman-score-panel")
        XCTAssertEqual(model.currentSlug, "weissman-score-panel")
        XCTAssertEqual(try haikuCalls(), 1)

        model.dryRun()
        await model.waitForRun()
        XCTAssertEqual(try haikuCalls(), 1, "the second dry run asked haiku again")
    }

    func testWhenARunFailsAfterNamingTheBranchTheNextRunUsesThatName() async throws {
        world.environment["FAKE_ORCA_FAIL"] = "worktree create"
        let model = await startedModel()
        model.namingDelay = .seconds(60)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.run()
        await model.waitForRun()
        guard case .failed(let failure, _) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "worktree_create_failed")
        XCTAssertEqual(model.currentSlug, "weissman-score-panel")

        model.dryRun()
        await model.waitForRun()
        XCTAssertEqual(try haikuCalls(), 1, "the dry run asked haiku again")
    }

    func testWhenARunFailsBeforeNamingTheBranchHaikuIsAskedAgain() async throws {
        world.environment["FAKE_CLAUDE_FAIL"] = "1"
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel"
        // The dry run starts before typing pauses, so haiku hasn't been asked yet.
        model.dryRun()
        await model.waitForRun()
        guard case .failed(let failure, _) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "naming_failed")
        XCTAssertEqual(try haikuCalls(), 1)
        await wait(for: "haiku to be asked again") { (try? self.haikuCalls()) == 2 }
    }

    func testTheIssueFieldsKeyIsTheOneLeftOutOfTheName() async throws {
        world.environment["FAKE_CLAUDE_SLUG"] = "eng-812-weissman-score"
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel, as in ENG-900"
        await wait(for: "the name") { model.namedSlug != nil }
        XCTAssertEqual(model.namedSlug?.slug, "eng-812-weissman-score")

        // When the issue field names another key, that key is the one taken out of haiku's
        // reply, so haiku is asked again.
        model.request.issue = "ENG-812"
        await wait(for: "the name for the issue") { model.namedSlug?.slug == "weissman-score" }
        await wait(for: "the issue") { model.detected?.issue == "ENG-812" }
        XCTAssertEqual(model.expectedBranch, "eng-812-weissman-score")
        XCTAssertEqual(try haikuCalls(), 2)

        model.dryRun()
        await model.waitForRun()
        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(plan.branch, "eng-812-weissman-score")
        XCTAssertEqual(try haikuCalls(), 2, "the dry run asked haiku again")
    }

    func testAShortPromptOrATypedBranchIsntNamed() async throws {
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.request.branch = "gilfoyle/fix"
        model.request.prompt = "Fix the score panel"
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(model.namedSlug)
        XCTAssertEqual(try haikuCalls(), 0)
        XCTAssertEqual(model.readout.branch, "gilfoyle/fix")

        // When the branch is cleared, haiku names the prompt again.
        model.request.branch = ""
        await wait(for: "the name") { model.namedSlug?.slug == "weissman-score-panel" }
        XCTAssertEqual(model.readout.branch, "weissman-score-panel")
    }

    func testAnEditWhileHaikuIsNamingStopsIt() async throws {
        world.environment["FAKE_CLAUDE_SLEEP"] = "20"
        let model = await startedModel()
        model.namingDelay = .milliseconds(50)
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix the score panel"
        await wait(for: "haiku to be asked") { (try? self.haikuCalls()) == 1 }
        XCTAssertTrue(model.isNaming)
        let pid = try String(contentsOf: world.root.appendingPathComponent("log/claude.pid"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        model.request.prompt = "Fix"
        XCTAssertFalse(model.isNaming)
        await wait(for: "haiku to stop") { kill(pid_t(pid)!, 0) != 0 }
    }

    func testAnIssueCanStandInForThePrompt() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        XCTAssertEqual(model.blocker, "write a prompt or name an issue")
        model.request.issue = "eng-812"
        XCTAssertTrue(model.canStart)
        // Before the issue is found, the screen says the issue names the branch, not haiku.
        XCTAssertTrue(model.issueNamesBranch)
        XCTAssertNil(model.readout.branch)
        await wait(for: "the issue") { model.detected?.issue == "ENG-812" }
        XCTAssertEqual(model.readout.branch, "eng-812")
        XCTAssertEqual(model.readout.session, "lead-eng-812")

        model.run()
        await model.waitForRun()
        guard case .done(let result) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(result.branch, "eng-812")
        XCTAssertEqual(result.session, "lead-eng-812")
        XCTAssertEqual(model.promptFiles.first?.text, "You have been assigned issue ENG-812")
        XCTAssertEqual(try haikuCalls(), 0)
    }

    func testTheModeKeysTurnOnAndOffOneAtATime() async {
        let model = await startedModel()
        model.toggle(mode: "grill")
        model.toggle(mode: "proto")
        XCTAssertEqual(model.request.start, .mode("proto"))
        XCTAssertEqual(model.readout.skill, "prototype")
        model.toggle(mode: "proto")
        XCTAssertNil(model.request.start)

        model.toggleOther()
        XCTAssertEqual(model.request.start, .skill(""))
        model.request.start = .skill("/brainstorming")
        XCTAssertEqual(model.readout.skill, "brainstorming")
        model.toggle(mode: "grill")
        XCTAssertEqual(model.request.start, .mode("grill"))
        model.toggleOther()
        model.toggleOther()
        XCTAssertNil(model.request.start)
    }

    func testOtherNeedsASkill() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Cut onboarding"
        model.toggleOther()
        XCTAssertEqual(model.blocker, "type a skill for other")
        model.request.start = .skill("brainstorming")
        XCTAssertNil(model.blocker)
    }

    func testAPromptThatStartsWithASkillCantHaveAModeToo() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "/brainstorming Cut onboarding"
        XCTAssertNil(model.blocker)
        model.toggle(mode: "grill")
        XCTAssertEqual(model.blocker, "the prompt already starts with /brainstorming. turn the mode off")
        model.request.start = .skill("prototype")
        XCTAssertNotNil(model.blocker)
        // A path isn't a slash command.
        model.request.prompt = "/etc/hosts is wrong"
        XCTAssertNil(model.blocker)
    }

    func testOtherStartsTheRunWithItsSkill() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.request.start = .skill("/prototype")

        model.dryRun()
        await model.waitForRun()

        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertNil(plan.mode)
        XCTAssertEqual(plan.skill, "prototype")
        XCTAssertEqual(plan.session, "prototype-eng-812")
        XCTAssertTrue(model.readoutText.contains("--skill /prototype"))

        // A skill that isn't installed stops the run before anything is made, at the mode keys.
        model.request.start = .skill("brainstorm")
        model.run()
        await model.waitForRun()

        guard case .failed(let failure, _) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "skill_not_found")
        XCTAssertEqual(model.problemField, .mode)
        XCTAssertEqual(try world.orcaCalls("worktree create"), [])
    }

    func testADryRunPlansAndCreatesNothing() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.request.start = .mode("proto")
        XCTAssertTrue(model.canStart)

        model.dryRun()
        XCTAssertTrue(model.isWorking)
        await model.waitForRun()

        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(plan.session, "proto-eng-812")
        XCTAssertEqual(model.readout.branch, "eng-812-weissman-score-panel")
        XCTAssertEqual(Step.allCases.map(model.lamp), [.done, .done, .done, .done, .done, .off, .off, .off])
        XCTAssertEqual(model.plannedCommands.count, 2)
        XCTAssertEqual(model.status.text, "dry run. nothing was created")
        XCTAssertEqual(try world.orcaCalls("worktree create"), [])

        // The JSON page is what `orcatree --dry-run --json` prints, without what the bridge adds.
        let json = try XCTUnwrap(model.jsonText)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(
            Set(object.keys),
            [
                "project", "mode", "skill", "model", "issue", "branch", "session", "worktree", "terminal", "promptFile",
                "images", "dryRun", "commands",
            ])
        XCTAssertTrue(json.contains(#""session": "proto-eng-812""#))
    }

    func testARunCreatesTheWorktreeAndListsItsPromptFile() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.request.start = .mode("grill")
        model.request.model = "sonnet"
        model.request.effort = "high"
        model.request.background = true

        model.run()
        await model.waitForRun()

        guard case .done(let result) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(result.session, "grill-eng-812")
        XCTAssertEqual(result.terminal, "term_fake-1")
        XCTAssertEqual(Step.allCases.map(model.lamp), Array(repeating: .done, count: 8))
        XCTAssertEqual(model.readout.worktree, world.root.appendingPathComponent("workspaces/eng-812-weissman-score-panel").path)

        let create = try XCTUnwrap(world.orcaCalls("worktree create").first)
        XCTAssertTrue(create.contains("--no-parent"))
        XCTAssertFalse(create.contains("--activate"))
        XCTAssertEqual(model.promptFiles.map(\.session), ["grill-eng-812"])
        XCTAssertEqual(model.promptFiles.first?.text, "/grill-me Rework the score panel (ENG-812)")
        // Copying the restart command starts Claude again with the run's model and effort.
        let restart = try XCTUnwrap(model.promptFiles.first?.restartCommand)
        XCTAssertTrue(restart.hasPrefix("claude --name grill-eng-812 --model sonnet --effort high -- "), restart)
    }

    func testAfterARunTheControlsStartOverInTheSameProject() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.request.start = .mode("grill")
        model.request.parent = model.worktrees[0]
        model.request.branch = "gilfoyle/panel"
        model.request.model = "sonnet"
        model.request.background = true

        model.run()
        await model.waitForRun()

        guard case .done = model.phase else { return XCTFail("\(model.phase)") }
        var expected = RunRequest()
        expected.project = "github:pied-piper/pied-piper"
        XCTAssertEqual(model.request, expected)
        // The result stays on the screen, and so does the command it came from, until the next edit.
        XCTAssertEqual(model.readout.session?.hasPrefix("grill-"), true)
        XCTAssertTrue(model.commandLine.contains("--grill --branch gilfoyle/panel --model sonnet --bg --child"))

        model.request.prompt = "Next"
        XCTAssertEqual(model.phase, .idle)
        XCTAssertFalse(model.commandLine.contains("--grill"))
    }

    func testAFailedRunKeepsTheControls() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.request.base = "nonesuch"

        model.run()
        await model.waitForRun()

        XCTAssertEqual(model.request.prompt, "Fix it")
        XCTAssertEqual(model.request.base, "nonesuch")
    }

    func testAParentNestsTheWorktreeUnderIt() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.parent = model.worktrees[1]
        model.request.prompt = "Fix it"

        model.dryRun()
        await model.waitForRun()

        guard case .planned(let plan) = model.phase else { return XCTFail("\(model.phase)") }
        let create = plan.commands[0]
        let parent = try XCTUnwrap(create.firstIndex(of: "--parent-worktree"))
        XCTAssertEqual(create[parent + 1], "id:\(model.worktrees[1].id)")
        XCTAssertTrue(model.commandLine.hasPrefix("cd \(model.worktrees[1].path) && orcatree --project pied-piper --child"))
    }

    func testAFailedCheckPointsAtItsControl() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.request.base = "nonesuch"

        model.run()
        await model.waitForRun()

        guard case .failed(let failure, .run) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "base_not_found")
        XCTAssertEqual(model.problemField, .base)
        XCTAssertEqual(Step.allCases.map(model.lamp), [.done, .done, .failed, .off, .off, .off, .off, .off])
        // The bad base is found during the mode step, but the status names what it's about.
        XCTAssertEqual(model.status.text, "stopped at base. nothing was created")
    }

    func testAFailureAfterTheWorktreeExistsKeepsItOnTheScreen() async {
        world.environment["FAKE_ORCA_FAIL"] = "terminal create"
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"

        model.run()
        await model.waitForRun()

        guard case .failed(let failure, _) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "launch_failed")
        XCTAssertTrue(failure.afterCreate)
        XCTAssertEqual(model.readout.worktree, world.root.appendingPathComponent("workspaces/weissman-score-panel").path)
        XCTAssertEqual(model.status.text, "failed at launch. the worktree exists")
        XCTAssertEqual(
            failure.command?.hasPrefix("cd \(world.root.path)/workspaces/weissman-score-panel && claude --name lead-weissman-score-panel"),
            true)
    }

    func testStoppingARunSaysNothingWasCreated() async {
        world.environment["FAKE_CLAUDE_SLEEP"] = "20"
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"

        model.run()
        await wait(for: "haiku to be asked") { model.step == .names }
        try? await Task.sleep(for: .milliseconds(300))
        model.stop()
        await model.waitForRun()

        guard case .failed(let failure, _) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "stopped")
        XCTAssertEqual(model.status.text, "stopped. nothing was created")
    }

    func testAnEditClearsThePlanItWasMadeFrom() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.dryRun()
        await model.waitForRun()
        XCTAssertNotEqual(model.phase, .idle)

        model.request.prompt = "Fix it properly"
        XCTAssertEqual(model.phase, .idle)
        XCTAssertNil(model.jsonText)
        XCTAssertEqual(Step.allCases.map(model.lamp), Array(repeating: .off, count: 8))
    }

    func testAnEarlierPromptComesBackWithItsMode() async {
        let model = await startedModel()
        let url = URL(fileURLWithPath: "/p/x.md")
        model.use(PromptFile(session: "proto-x", url: url, modified: .now, text: "/prototype Try drag-to-reorder"))
        XCTAssertEqual(model.request.mode, "proto")
        XCTAssertEqual(model.request.prompt, "Try drag-to-reorder")

        // No mode starts /brainstorming, so the other key takes it.
        model.use(PromptFile(session: "x", url: url, modified: .now, text: "/brainstorming Cut onboarding"))
        XCTAssertEqual(model.request.start, .skill("brainstorming"))
        XCTAssertEqual(model.request.prompt, "Cut onboarding")

        model.use(PromptFile(session: "lead-x", url: url, modified: .now, text: "Add a dark mode toggle"))
        XCTAssertNil(model.request.start)
        XCTAssertEqual(model.request.prompt, "Add a dark mode toggle")
    }

    func testADraftNeedsAPromptOrAnIssue() async {
        let model = await startedModel()
        XCTAssertFalse(model.canSaveDraft)
        model.request.issue = "ENG-812"
        XCTAssertTrue(model.canSaveDraft)
        model.request.issue = ""
        model.request.prompt = "  "
        XCTAssertFalse(model.canSaveDraft)
    }

    func testSavingADraftKeepsTheRequestAndStartsOverInTheSameProject() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.request.start = .mode("grill")
        model.request.parent = model.worktrees[1]
        model.request.model = "sonnet"
        model.request.background = true
        let typed = model.request

        model.saveDraft()

        XCTAssertEqual(model.drafts.map(\.request), [typed])
        XCTAssertEqual(model.drafts.first?.url.deletingLastPathComponent().path, model.doctor?.draftDir)
        var expected = RunRequest()
        expected.project = "github:pied-piper/pied-piper"
        XCTAssertEqual(model.request, expected)
        XCTAssertNil(model.openDraft)
        XCTAssertEqual(model.status.text, "saved as a draft. it's on the prompts page")

        model.request.prompt = "Next"
        XCTAssertEqual(model.status.text, "ready")
    }

    func testADraftComesBackWithItsOptionsAndSavingAgainUpdatesIt() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.prompt = "Rework the score panel"
        model.request.start = .mode("proto")
        model.request.parent = model.worktrees[1]
        model.request.effort = "high"
        let typed = model.request
        model.saveDraft()
        model.page = .prompts

        model.use(try XCTUnwrap(model.drafts.first))
        XCTAssertEqual(model.request, typed)
        XCTAssertEqual(model.openDraft, model.drafts.first)
        XCTAssertEqual(model.page, .plan)

        model.request.prompt = "Rework the score panel and its tooltip"
        model.saveDraft()
        XCTAssertEqual(model.drafts.map(\.request.prompt), ["Rework the score panel and its tooltip"])

        // Clearing the editor leaves the draft as it was saved, and the next save makes another.
        model.use(try XCTUnwrap(model.drafts.first))
        model.newPrompt()
        XCTAssertNil(model.openDraft)
        model.request.prompt = "Something else"
        model.saveDraft()
        XCTAssertEqual(model.drafts.count, 2)
    }

    func testADraftFromAnotherProjectSwitchesToItAndFindsItsParentThere() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.prompt = "Fix it"
        model.request.parent = model.worktrees[1]
        let parent = model.worktrees[1]
        model.saveDraft()

        model.request.project = "repo:r-aviato-web"
        await wait(for: "the other project's worktrees") { model.worktrees.count != 2 }
        model.use(try XCTUnwrap(model.drafts.first))
        XCTAssertEqual(model.request.project, "github:pied-piper/pied-piper")
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        XCTAssertEqual(model.request.parent, parent)
    }

    func testADraftWhoseProjectIsGoneKeepsTheProjectControl() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        var request = RunRequest()
        request.prompt = "Fix it"
        request.project = "github:hooli/nucleus"
        request.parent = Worktree(id: "h::/w/nucleus", path: "/w/nucleus", name: "nucleus", branch: "main")
        let folder = URL(fileURLWithPath: try XCTUnwrap(model.doctor?.draftDir))
        _ = try Draft.save(request, in: folder)
        model.loadDrafts()

        model.use(try XCTUnwrap(model.drafts.first))
        XCTAssertEqual(model.request.project, "github:pied-piper/pied-piper")
        XCTAssertNil(model.request.parent)
        XCTAssertEqual(model.request.prompt, "Fix it")
    }

    func testADraftOpenedWhileOrcaIsStoppedKeepsItsProjectParentAndMode() async throws {
        world.environment["FAKE_ORCA_DOWN"] = "1"
        let model = await startedModel()
        XCTAssertEqual(model.projects, [])
        var request = RunRequest()
        request.prompt = "Fix it"
        request.project = "github:pied-piper/pied-piper"
        request.start = .mode("grill")
        request.parent = Worktree(
            id: "r-pied-piper::\(world.root.path)/workspaces/feature-x",
            path: "\(world.root.path)/workspaces/feature-x", name: "Feature X", branch: "feature-x")
        _ = try Draft.save(request, in: URL(fileURLWithPath: try XCTUnwrap(model.doctor?.draftDir)))
        model.loadDrafts()

        model.use(try XCTUnwrap(model.drafts.first))
        XCTAssertEqual(model.request, request)
        // While Orca is stopped, the worktrees can't be listed and the repo's modes can't be
        // read. Neither makes the parent or the mode gone.
        await model.waitForProjectData()
        XCTAssertEqual(model.request, request)

        model.saveDraft()
        XCTAssertEqual(model.drafts.map(\.request), [request])

        // Once Orca starts, its projects include the draft's, so the project and parent stay.
        model.use(try XCTUnwrap(model.drafts.first))
        await model.startOrca()
        await model.waitForProjectData()
        XCTAssertEqual(model.request.project, request.project)
        XCTAssertEqual(model.request.parent?.id, request.parent?.id)
    }

    func testADraftKeepsItsParentWhenTheWorktreesCantBeListed() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.prompt = "Fix it"
        model.request.parent = model.worktrees[1]
        let typed = model.request
        model.saveDraft()

        model.set(
            EnvironmentSetting(name: "FAKE_ORCA_FAIL", label: "fail", fallback: "", help: ""),
            to: "worktree list")
        await wait(for: "the reload") { model.worktrees.isEmpty && !model.isLoading }
        model.use(try XCTUnwrap(model.drafts.first))
        XCTAssertEqual(model.request, typed)
        model.saveDraft()
        XCTAssertEqual(model.drafts.map(\.request), [typed])
    }

    func testPickingAnotherProjectDropsTheParent() async {
        let model = await startedModel()
        model.select(project: "github:pied-piper/pied-piper")
        await wait(for: "the worktrees") { model.worktrees.count == 2 }
        model.request.parent = model.worktrees[1]

        model.select(project: "github:pied-piper/pied-piper")
        XCTAssertEqual(model.request.parent, model.worktrees[1])
        model.select(project: "repo:r-aviato-web")
        XCTAssertNil(model.request.parent)
    }

    func testARunThatStartsClaudeDeletesItsDraftAndADryRunDoesnt() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        model.request.start = .mode("grill")
        model.saveDraft()
        model.request.prompt = "Another prompt to keep"
        model.saveDraft()
        let draft = try XCTUnwrap(model.drafts.first { $0.request.mode == "grill" })
        model.use(draft)

        model.dryRun()
        await model.waitForRun()
        guard case .planned = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(model.drafts.count, 2)

        model.run()
        await model.waitForRun()
        guard case .done = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(model.drafts.map(\.request.prompt), ["Another prompt to keep"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: draft.url.path))
        XCTAssertNil(model.openDraft)
    }

    func testAFailedRunKeepsItsDraft() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.request.base = "nonesuch"
        model.saveDraft()
        model.use(try XCTUnwrap(model.drafts.first))

        model.run()
        await model.waitForRun()
        guard case .failed = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(model.drafts.count, 1)
        XCTAssertNotNil(model.openDraft)
    }

    func testDeletingADraftTheEditorHoldsKeepsTheEditor() async throws {
        let model = await startedModel()
        var discarded: [URL] = []
        model.discardDraft = {
            discarded.append($0)
            try FileManager.default.removeItem(at: $0)
        }
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.saveDraft()
        let draft = try XCTUnwrap(model.drafts.first)
        model.use(draft)

        model.delete(draft)
        XCTAssertEqual(discarded, [draft.url])
        XCTAssertEqual(model.drafts, [])
        XCTAssertNil(model.openDraft)
        XCTAssertEqual(model.request.prompt, "Fix it")
    }

    func testADraftThatCantBeMovedToTheTrashStaysAndSaysWhy() async throws {
        let model = await startedModel()
        model.discardDraft = { _ in throw CocoaError(.fileWriteNoPermission) }
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.saveDraft()
        let draft = try XCTUnwrap(model.drafts.first)
        model.use(draft)

        model.delete(draft)
        XCTAssertTrue(FileManager.default.fileExists(atPath: draft.url.path))
        XCTAssertEqual(model.drafts, [draft])
        XCTAssertEqual(model.openDraft, draft)
        XCTAssertEqual(model.status.tone, .bad)
        XCTAssertTrue(model.status.text.hasPrefix("the draft wasn't moved to the Trash."), model.status.text)

        model.discardDraft = { try FileManager.default.removeItem(at: $0) }
        model.delete(draft)
        XCTAssertEqual(model.drafts, [])
        XCTAssertNotEqual(model.status.tone, .bad)
    }

    func testADraftThatCantBeSavedSaysWhyAndKeepsTheEditor() async throws {
        let model = await startedModel()
        // A file where the drafts folder should be keeps it from being made.
        let folder = try XCTUnwrap(model.doctor?.draftDir)
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: folder).deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder, contents: nil)
        model.request.prompt = "Fix it"

        model.saveDraft()
        XCTAssertEqual(model.request.prompt, "Fix it")
        XCTAssertEqual(model.status.tone, .bad)
        XCTAssertTrue(model.status.text.hasPrefix("the draft wasn't saved."), model.status.text)
        model.request.prompt = "Fix it now"
        XCTAssertNotEqual(model.status.tone, .bad)
    }

    func testASettingReachesTheLibrary() async {
        let model = await startedModel()
        model.set(.defaultProject, to: "aviato-ios")
        await wait(for: "the reload") { model.doctor?.defaultProject == "aviato-ios" }
        await wait(for: "the default project") { model.selectedProject?.name == "aviato-ios-app" }

        // The setting is kept for the next launch.
        let next = AppModel(bridge: world.bridge, defaults: defaults)
        XCTAssertEqual(next.setting(.defaultProject), "aviato-ios")
    }

    func testWithoutOrcaTheRunWaitsForIt() async {
        world.environment["FAKE_ORCA_DOWN"] = "1"
        let model = await startedModel()
        XCTAssertEqual(model.doctor?.orca, .stopped)
        XCTAssertEqual(model.blocker, "orca isn't running")
        XCTAssertEqual(model.modes.map(\.name), ["grill", "proto"])

        await model.startOrca()
        XCTAssertEqual(model.doctor?.orca, .running)
        XCTAssertEqual(model.projects.count, 4)
    }

    func testAMissingToolIsTheBlocker() async {
        world.environment["PATH"] = world.environment["PATH"]!
            .split(separator: ":").filter { !FileManager.default.fileExists(atPath: "\($0)/yq") }
            .joined(separator: ":")
        let model = await startedModel()
        XCTAssertEqual(model.blocker?.hasPrefix("yq isn't on PATH"), true)
        XCTAssertFalse(model.canStart)
    }

    // MARK: Images

    /// A small PNG.
    private func png() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private var imageFolder: URL {
        URL(fileURLWithPath: world.environment["XDG_STATE_HOME"]!).appendingPathComponent("orcatree/images")
    }

    /// The images in the folder, leaving out the hidden list of what's held.
    private func imagesInFolder() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: imageFolder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
    }

    func testDroppedImagesAreCopiedAndTheRunPassesThemToClaude() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Rework the score panel (ENG-812)"
        let screenshot = world.root.appendingPathComponent("elsewhere/Screenshot.png")
        try png().write(to: screenshot)

        model.addImages([.file(screenshot), .data(try png())])
        XCTAssertEqual(model.request.images.count, 2)
        XCTAssertEqual(model.request.images.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }, [imageFolder, imageFolder])
        XCTAssertEqual(imagesInFolder().count, 2)
        XCTAssertTrue(model.commandLine.contains("--image \(model.request.images[0])"))
        // A screenshot's thumbnail is deleted once it's been dropped. The copy is what's used.
        try FileManager.default.removeItem(at: screenshot)

        model.run()
        await model.waitForRun()

        guard case .done(let result) = model.phase else { return XCTFail("\(model.phase)") }
        let session = world.promptFolder.appendingPathComponent(result.session)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: session.path).sorted(), ["1.png", "2.png", "launch-command"])
        XCTAssertEqual(model.promptFiles.first?.images, [session.path + "/1.png", session.path + "/2.png"])
        XCTAssertEqual(model.promptFiles.first?.promptText, "Rework the score panel (ENG-812)")
        // The run made copies of its own, so the app's are gone.
        XCTAssertEqual(imagesInFolder(), [])
    }

    func testWhatIsntAnImageIsLeftOutAndTheStatusLineSaysSo() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.addImages([.data(Data("not an image".utf8))])
        XCTAssertEqual(model.request.images, [])
        XCTAssertEqual(model.status.text, "that image couldn't be read, so it wasn't added")
        XCTAssertEqual(model.status.tone, .bad)

        model.addImages([.data(try png()), .data(Data("not an image".utf8))])
        XCTAssertEqual(model.request.images.count, 1)
        XCTAssertEqual(model.status.text, "1 of the 2 images couldn't be read, so it wasn't added")

        model.request.prompt = "Fix it"
        XCTAssertEqual(model.status.text, "ready")

        // A drop's promised files that weren't written count too, even when none were.
        model.addImages([], failed: 2)
        XCTAssertEqual(model.status.text, "those images couldn't be read, so they weren't added")
        model.addImages([.data(try png())], failed: 1)
        XCTAssertEqual(model.request.images.count, 2)
        XCTAssertEqual(model.status.text, "1 of the 2 images couldn't be read, so it wasn't added")
    }

    func testAnImageTakenOffThePromptIsDeletedUnlessADraftHasIt() async throws {
        let model = await startedModel()
        model.discardDraft = { try FileManager.default.removeItem(at: $0) }
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.addImages([.data(try png())])
        let image = try XCTUnwrap(model.request.images.first)

        // Saving the draft starts the editor over, and the draft keeps the image.
        model.saveDraft()
        XCTAssertEqual(model.request.images, [])
        let draft = try XCTUnwrap(model.drafts.first)
        XCTAssertEqual(draft.request.images, [image])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image))

        model.use(draft)
        XCTAssertEqual(model.request.images, [image])
        model.removeImage(image)
        XCTAssertEqual(model.request.images, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image))

        // Clearing the prompt deletes the images it had, too.
        model.addImages([.data(try png())])
        XCTAssertEqual(imagesInFolder().count, 2)
        model.newPrompt()
        XCTAssertEqual(imagesInFolder(), [URL(fileURLWithPath: image).lastPathComponent])
    }

    func testADraftPutBackFromTheTrashStillHasItsImages() async throws {
        let model = await startedModel()
        var trashed: [URL: Data] = [:]
        model.discardDraft = {
            trashed[$0] = try Data(contentsOf: $0)
            try FileManager.default.removeItem(at: $0)
        }
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.addImages([.data(try png())])
        let image = try XCTUnwrap(model.request.images.first)
        model.saveDraft()
        let draft = try XCTUnwrap(model.drafts.first)

        // Deleting the draft sweeps the image folder, and the image is held for the draft.
        model.delete(draft)
        XCTAssertEqual(model.drafts, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image))

        try XCTUnwrap(trashed[draft.url]).write(to: draft.url)
        model.loadDrafts()
        XCTAssertEqual(model.drafts.map(\.request.images), [[image]])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image))
    }

    func testADraftThatCantBeReadKeepsEveryImage() async throws {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.addImages([.data(try png())])
        model.saveDraft()
        let image = try XCTUnwrap(model.drafts.first?.request.images.first)
        // A draft a newer version wrote, say, which this one can't read.
        let folder = URL(fileURLWithPath: try XCTUnwrap(model.doctor?.draftDir))
        let draftFile = try XCTUnwrap(model.drafts.first?.url)
        try Data("{\"images\": 7}".utf8).write(to: draftFile)

        model.addImages([.data(try png())])
        model.newPrompt()
        XCTAssertEqual(imagesInFolder().count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: image))

        // Once every draft reads again, the images none of them has go.
        try FileManager.default.removeItem(at: draftFile)
        _ = try Draft.save(RunRequest(), in: folder)
        model.addImages([.data(try png())])
        model.newPrompt()
        XCTAssertEqual(imagesInFolder(), [])
    }

    func testStartingDeletesImagesLeftFromBeforeThatNoDraftHas() async throws {
        try FileManager.default.createDirectory(at: imageFolder, withIntermediateDirectories: true)
        try png().write(to: imageFolder.appendingPathComponent("left-over.png"))
        _ = await startedModel()
        XCTAssertEqual(imagesInFolder(), [])
    }

    func testAnEarlierPromptsImagesComeBackAsNewCopies() async throws {
        let model = await startedModel()
        let session = world.root.appendingPathComponent("elsewhere/grill-eng-812")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let kept = session.appendingPathComponent("1.png")
        try png().write(to: kept)
        let file = PromptFile(
            session: "grill-eng-812", url: URL(fileURLWithPath: session.path + ".md"), modified: .now,
            text: "/grill-me Rework the panel\n\nAttached images:\n\(kept.path)\n\(session.path)/2.png")

        model.use(file)
        XCTAssertEqual(model.request.prompt, "Rework the panel")
        XCTAssertEqual(model.request.mode, "grill")
        let image = try XCTUnwrap(model.request.images.first)
        XCTAssertEqual(model.request.images.count, 1)
        XCTAssertEqual(URL(fileURLWithPath: image).deletingLastPathComponent(), imageFolder)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: image)), try Data(contentsOf: kept))
        // The second image is gone, so it's left out, and the status line says so.
        XCTAssertEqual(model.status.text, "1 of the 2 images couldn't be read, so it wasn't added")
    }

    func testAnImageThatsGoneStopsTheRunAtThePrompt() async {
        let model = await startedModel()
        model.request.project = "github:pied-piper/pied-piper"
        model.request.prompt = "Fix it"
        model.request.images = [world.root.appendingPathComponent("gone.png").path]

        model.run()
        await model.waitForRun()

        guard case .failed(let failure, _) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(failure.code, "image_not_found")
        XCTAssertEqual(model.problemField, .prompt)
        XCTAssertEqual(model.status.text, "stopped at prompt. nothing was created")
    }
}
