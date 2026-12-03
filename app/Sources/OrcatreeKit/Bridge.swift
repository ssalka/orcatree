import Foundation

/// Runs libexec/orcatree-bridge, the app's only way into orcatree's library.
public struct Bridge: Sendable {
    /// The bridge script.
    public var script: URL
    /// The environment the script runs in. PATH has to reach orca, claude, jq, yq and git.
    public var environment: [String: String]

    public init(script: URL, environment: [String: String]) {
        self.script = script
        self.environment = environment
    }

    /// Starts a command and returns its process, whose lines arrive as the bridge prints them.
    /// `input` goes to stdin, which is where the prompt is passed, and `directory` is the folder
    /// the bridge runs in.
    public func start(
        _ command: String, arguments: [String] = [], input: String? = nil, directory: URL? = nil
    ) throws -> BridgeProcess {
        let process = Process()
        // /bin/bash is the bash 3.2 the library is written for, and it's on every Mac.
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, command] + arguments
        process.environment = environment
        if let directory {
            process.currentDirectoryURL = directory
        }
        return try BridgeProcess(process: process, input: input)
    }

    /// Runs a command to its end. It returns the final event with the warnings that came before
    /// it, and throws the `BridgeFailure` when the command failed.
    public func query(
        _ command: String, arguments: [String] = [], input: String? = nil, directory: URL? = nil
    ) async throws -> BridgeReply {
        let process = try start(command, arguments: arguments, input: input, directory: directory)
        var warnings: [String] = []
        for try await line in process.lines {
            switch line.event {
            case .warning(let message):
                warnings.append(message)
            case .failure(let failure):
                throw failure
            case .step:
                continue
            default:
                return BridgeReply(event: line.event, json: line.json, warnings: warnings)
            }
        }
        throw BridgeProtocolError(message: "the bridge ended \(command) without an answer")
    }
}

public struct BridgeReply: Equatable, Sendable {
    public var event: BridgeEvent
    public var json: String
    public var warnings: [String]
}

/// A running bridge command.
public final class BridgeProcess: @unchecked Sendable {
    /// The events, in the order the bridge prints them. The stream ends after the final event.
    /// When the bridge exits without one, the stream throws a `BridgeProtocolError`.
    public let lines: AsyncThrowingStream<BridgeLine, Error>

    private let process: Process

    init(process: Process, input: String?) throws {
        self.process = process
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let stdin: Pipe?
        if input != nil {
            let pipe = Pipe()
            process.standardInput = pipe
            stdin = pipe
        } else {
            process.standardInput = FileHandle.nullDevice
            stdin = nil
        }

        // What the bridge prints on stderr is kept, to explain a bridge that dies without a
        // final event. It's read as it arrives, so a chatty `orca open` can't fill the pipe and
        // stall, and reading stops when the bridge exits. Waiting for the end of the pipe
        // instead would wait on anything the bridge started that outlives it, such as Orca.
        let stderr = StderrBuffer()
        errors.fileHandleForReading.readabilityHandler = { handle in
            stderr.append(handle.availableData)
        }
        // The exit status comes from the termination handler. Process.waitUntilExit() isn't
        // used: on a thread of Swift's concurrency pool it can wait forever.
        let exit = ExitStatus()
        process.terminationHandler = { process in
            errors.fileHandleForReading.readabilityHandler = nil
            exit.set(process.terminationStatus)
        }
        try process.run()

        if let stdin, let input {
            // Written off the caller's thread, so that a prompt bigger than the pipe's buffer
            // can't block it.
            DispatchQueue.global(qos: .userInitiated).async {
                try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                try? stdin.fileHandleForWriting.close()
            }
        }

        lines = AsyncThrowingStream { continuation in
            let task = Task.detached {
                var finished = false
                do {
                    for try await text in output.fileHandleForReading.bytes.lines {
                        guard !text.isEmpty else { continue }
                        let line = try BridgeLine(json: text)
                        continuation.yield(line)
                        if line.event.isFinal { finished = true }
                    }
                    if finished {
                        continuation.finish()
                        return
                    }
                    let status = await exit.value
                    let detail = stderr.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.finish(throwing: BridgeProtocolError(
                        message: "the bridge exited with status \(status)"
                            + (detail.isEmpty ? "" : ": \(detail)")))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Asks the bridge to stop. It finishes the orca call it's in, then reports an error with
    /// the code `stopped`, which says what already exists.
    public func stop() {
        if process.isRunning {
            process.terminate()
        }
    }
}

private final class StderrBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }

    func append(_ more: Data) {
        lock.lock()
        // The start of what was printed is what explains a failure, so that's what is kept.
        if data.count < 16_384 { data.append(more) }
        lock.unlock()
    }
}

/// A process's exit status, which can be awaited without blocking a thread.
private final class ExitStatus: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []

    func set(_ status: Int32) {
        lock.lock()
        self.status = status
        let waiting = waiters
        waiters = []
        lock.unlock()
        for waiter in waiting { waiter.resume(returning: status) }
    }

    var value: Int32 {
        get async {
            await withCheckedContinuation { continuation in
                lock.lock()
                if let status {
                    lock.unlock()
                    continuation.resume(returning: status)
                } else {
                    waiters.append(continuation)
                    lock.unlock()
                }
            }
        }
    }
}

extension Bridge {
    /// Finds the bridge script: `ORCATREE_BRIDGE` when it's set, then the copy inside the app
    /// bundle, then the repo this source file is in, which is how `swift run` and the tests
    /// find it.
    public static func locateScript(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main, sourceFile: String = #filePath
    ) -> URL? {
        let files = FileManager.default
        if let override = environment["ORCATREE_BRIDGE"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        if let bundled = bundle.resourceURL?.appendingPathComponent("orcatree/libexec/orcatree-bridge"),
            files.fileExists(atPath: bundled.path)
        {
            return bundled
        }
        // app/Sources/OrcatreeKit/Bridge.swift is four levels below the repo's root.
        var root = URL(fileURLWithPath: sourceFile)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let checkout = root.appendingPathComponent("libexec/orcatree-bridge")
        return files.fileExists(atPath: checkout.path) ? checkout : nil
    }
}
