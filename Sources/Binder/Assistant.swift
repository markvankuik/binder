import Foundation

/// How cards get named: a command line tool already signed in on this Mac, or copy and paste.
enum Assistant: String, CaseIterable, Identifiable {
    case claude, codex, paste
    var id: Self { self }
    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex (ChatGPT)"
        case .paste: "Copy and paste"
        }
    }
    var company: String { self == .codex ? "OpenAI" : "Anthropic" }

    /// Apps don't get the Terminal's PATH, so look where these tools are usually installed.
    private static var folders: [String] {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/bin"]
    }
    var tool: URL? {
        guard self != .paste else { return nil }
        return Self.folders.map { URL(fileURLWithPath: $0).appending(path: rawValue) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
    static var available: [Assistant] { allCases.filter { $0 == .paste || $0.tool != nil } }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// Runs the tool in `folder`, which holds nothing but the card pictures, and returns what it answered.
    func ask(_ prompt: String, files: [String], folder: URL) async throws -> String {
        guard let tool else { throw Failure(errorDescription: "\(title) isn't installed on this Mac.") }
        let input = folder.appending(path: "prompt.txt"), output = folder.appending(path: "output.txt"), answer = folder.appending(path: "answer.txt")
        try Data(prompt.utf8).write(to: input)
        FileManager.default.createFile(atPath: output.path, contents: nil)

        let process = Process()
        process.executableURL = tool
        process.currentDirectoryURL = folder
        process.arguments = switch self {
        // Only able to read, with the user's own add-ons switched off.
        case .claude: ["-p", "--safe-mode", "--tools", "Read", "--allowedTools", "Read", "--no-session-persistence", "--output-format", "text"]
        case .codex: ["exec", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--sandbox", "read-only"]
            + files.flatMap { ["--image", $0] } + ["--output-last-message", answer.path, "-"]
        case .paste: []
        }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (Self.folders + [environment["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        process.environment = environment
        process.standardInput = try FileHandle(forReadingFrom: input)
        let sink = try FileHandle(forWritingTo: output)
        process.standardOutput = sink
        process.standardError = sink

        let limit = Task { try await Task.sleep(for: .seconds(480)); process.terminate() }
        defer { limit.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in done.resume() }
                do { try process.run() } catch { process.terminationHandler = nil; done.resume(throwing: error) }
            }
        } onCancel: { if process.isRunning { process.terminate() } }
        try Task.checkCancellation()

        let said = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        guard process.terminationStatus == 0 else {
            let tail = said.split(separator: "\n").suffix(3).joined(separator: " ")
            throw Failure(errorDescription: "\(title) stopped with an error. Open Terminal, run “\(rawValue)” once and check you are signed in. It said: \(tail.prefix(300))")
        }
        return self == .codex ? (try? String(contentsOf: answer, encoding: .utf8)) ?? said : said
    }
}
