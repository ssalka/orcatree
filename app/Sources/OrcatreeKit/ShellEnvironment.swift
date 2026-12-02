import Foundation

/// The environment a terminal would have. An app opened from Finder gets a bare PATH that
/// doesn't reach Homebrew or ~/.local/bin, and none of the variables set in a shell profile, so
/// orca, claude, jq and yq wouldn't be found. The fix is to ask the user's login shell.
public enum ShellEnvironment {
    private static let start = "__ORCATREE_ENV_START__"
    private static let end = "__ORCATREE_ENV_END__"

    /// Folders added to the end of PATH whatever the shell says.
    static let fallbackPath = [
        "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
    ]

    /// The login shell's environment on top of this process's. When `ORCATREE_APP_INHERIT_ENV` is
    /// set, the shell isn't asked, and the app runs with the environment it was started in.
    /// That's for the tests, which put fake commands on PATH.
    public static func load(
        base: [String: String] = ProcessInfo.processInfo.environment, timeout: TimeInterval = 5
    ) async -> [String: String] {
        var environment = base
        if base["ORCATREE_APP_INHERIT_ENV"] == nil {
            let shell = base["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
            // An interactive login shell reads both kinds of profile. When that hangs or fails,
            // a plain login shell is the second try.
            for flags in [["-l", "-i"], ["-l"]] {
                if let found = await capture(shell: shell, flags: flags, base: base, timeout: timeout) {
                    environment.merge(found) { _, new in new }
                    break
                }
            }
        }
        environment["PATH"] = path(environment["PATH"], home: environment["HOME"])
        return environment
    }

    /// PATH with the fallback folders and ~/.local/bin after what's already there.
    static func path(_ path: String?, home: String?) -> String {
        var folders = (path ?? "").split(separator: ":").map(String.init)
        var extra = fallbackPath
        if let home, !home.isEmpty {
            extra.insert("\(home)/.local/bin", at: 0)
        }
        for folder in extra where !folders.contains(folder) {
            folders.append(folder)
        }
        return folders.joined(separator: ":")
    }

    private static func capture(
        shell: String, flags: [String], base: [String: String], timeout: TimeInterval
    ) async -> [String: String]? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: run(shell: shell, flags: flags, base: base, timeout: timeout))
            }
        }
    }

    private static func run(
        shell: String, flags: [String], base: [String: String], timeout: TimeInterval
    ) -> [String: String]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // The markers set the variables apart from anything a profile prints. `env -0` ends each
        // one with a NUL, so a value with newlines in it stays whole.
        process.arguments = flags + ["-c", "printf '%s' \(start); /usr/bin/env -0; printf '%s' \(end)"]
        process.environment = base
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output

        // The output is read as it arrives, and reading stops at the end marker. Waiting for the
        // pipe to close instead would wait on anything a profile leaves running with the pipe
        // still open, such as an ssh-agent, and the app would never get past its first step.
        let collected = Collected()
        let done = DispatchSemaphore(value: 0)
        let endMarker = Data(end.utf8)
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                done.signal()
            } else if collected.append(chunk, lookingFor: endMarker) {
                done.signal()
            }
        }
        process.terminationHandler = { _ in
            // The shell is gone. What it printed last may still be on its way through the pipe.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { done.signal() }
        }
        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        _ = done.wait(timeout: .now() + timeout)
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning {
            process.terminate()
        }
        return parse(collected.text)
    }

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        /// Adds a chunk, and says whether the marker has arrived.
        func append(_ chunk: Data, lookingFor marker: Data) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            data.append(chunk)
            return data.range(of: marker, options: .backwards) != nil
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// Reads the variables between the markers.
    static func parse(_ output: String) -> [String: String]? {
        guard let from = output.range(of: start), let to = output.range(of: end, options: .backwards),
            from.upperBound <= to.lowerBound
        else { return nil }
        var environment: [String: String] = [:]
        for entry in output[from.upperBound..<to.lowerBound].split(separator: "\0") {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            environment[String(entry[..<equals])] = String(entry[entry.index(after: equals)...])
        }
        return environment.isEmpty ? nil : environment
    }
}
