@testable import OrcatreeKit
import XCTest

final class ShellEnvironmentTests: XCTestCase {
    func testOnlyWhatIsBetweenTheMarkersCounts() {
        let output = "a profile said hello\n__ORCATREE_ENV_START__PATH=/a:/b\0NOTE=two\nlines\0EMPTY=\0__ORCATREE_ENV_END__bye"
        XCTAssertEqual(
            ShellEnvironment.parse(output), ["PATH": "/a:/b", "NOTE": "two\nlines", "EMPTY": ""])
    }

    func testOutputWithoutTheMarkersIsRejected() {
        XCTAssertNil(ShellEnvironment.parse("PATH=/a"))
        XCTAssertNil(ShellEnvironment.parse("__ORCATREE_ENV_START____ORCATREE_ENV_END__"))
    }

    func testTheFallbackFoldersComeAfterWhatIsAlreadyOnThePath() {
        let path = ShellEnvironment.path("/mine:/opt/homebrew/bin", home: "/Users/richard")
        XCTAssertEqual(
            path, "/mine:/opt/homebrew/bin:/Users/richard/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")
    }

    func testTheShellIsntAskedWhenTheEnvironmentIsInherited() async {
        let environment = await ShellEnvironment.load(
            base: ["ORCATREE_APP_INHERIT_ENV": "1", "PATH": "/fakes", "HOME": "/h", "SHELL": "/nonexistent"])
        XCTAssertEqual(environment["PATH"]?.hasPrefix("/fakes:/h/.local/bin"), true)
    }

    func testAProfileThatLeavesSomethingRunningDoesntHoldTheAppUp() async throws {
        // This stands in for a shell whose profile starts a daemon, which keeps the shell's
        // output open long after the shell is done.
        let shell = FileManager.default.temporaryDirectory.appendingPathComponent("shell-\(UUID().uuidString)")
        try """
            #!/bin/sh
            sleep 8 &
            for last; do :; done
            eval "$last"

            """.write(to: shell, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shell.path)
        defer { try? FileManager.default.removeItem(at: shell) }

        let started = Date()
        let environment = await ShellEnvironment.load(base: ["SHELL": shell.path, "HOME": "/h", "MARK": "kept"])
        XCTAssertEqual(environment["MARK"], "kept")
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)
    }

    func testAShellThatNeverAnswersIsGivenUpOn() async throws {
        let shell = FileManager.default.temporaryDirectory.appendingPathComponent("shell-\(UUID().uuidString)")
        try "#!/bin/sh\nsleep 30\n".write(to: shell, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shell.path)
        defer { try? FileManager.default.removeItem(at: shell) }

        let started = Date()
        let environment = await ShellEnvironment.load(
            base: ["SHELL": shell.path, "HOME": "/h", "PATH": "/mine"], timeout: 0.5)
        // Both tries time out, and the app goes on with the environment it has.
        XCTAssertEqual(environment["PATH"]?.hasPrefix("/mine:/h/.local/bin"), true)
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)
    }

    func testTheLoginShellsEnvironmentIsRead() async {
        let environment = await ShellEnvironment.load(base: ["SHELL": "/bin/sh", "HOME": "/h", "MARK": "kept"])
        XCTAssertEqual(environment["MARK"], "kept")
        XCTAssertEqual(environment["PATH"]?.contains("/usr/bin"), true)
    }
}
