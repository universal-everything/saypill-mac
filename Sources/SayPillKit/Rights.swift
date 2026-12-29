import AppKit

/// The permissions that people turn on in System Settings.
enum Right: String, CaseIterable, Sendable {
    case keys = "ListenEvent", screen = "ScreenCapture", apps = "Accessibility"
    var isAllowed: Bool {
        switch self { case .keys: Permissions.keys; case .screen: Permissions.screen; case .apps: Permissions.allApps }
    }
    /// The names `tccutil` knows.
    var services: [String] { self == .apps ? ["Accessibility", "PostEvent"] : [rawValue] }
    var pane: String { "com.apple.preference.security?Privacy_\(rawValue)" }

    static let argument = "--allowed"
    /// What a new process prints: the names of everything that is allowed.
    static func read(_ answer: String) -> Set<Right> { Set(answer.split(whereSeparator: \.isWhitespace).compactMap { Right(rawValue: String($0)) }) }
    /// macOS may tell a running app only at its next start that something was allowed. A new process gets the true answer, so SayPill starts itself once more, only for this question.
    static func allowedAfterRestart() async -> Set<Right> {
        guard Bundle.main.bundleIdentifier?.hasPrefix("io.universaleverything.saypill") == true, let me = Bundle.main.executableURL else { return [] }
        return await Task.detached {
            let one = Process(), pipe = Pipe()
            one.executableURL = me; one.arguments = [argument]; one.standardOutput = pipe; one.standardError = FileHandle.nullDevice
            guard (try? one.run()) != nil else { return [] }
            let answer = pipe.fileHandleForReading.readDataToEndOfFile()
            one.waitUntilExit()
            return read(String(decoding: answer, as: UTF8.self))
        }.value
    }
}

/// For the new process: answers and ends, before anything else of SayPill starts.
public func answerWhatIsAllowed(_ arguments: [String] = CommandLine.arguments) {
    guard arguments.dropFirst().first == Right.argument else { return }
    print(Right.allCases.filter(\.isAllowed).map(\.rawValue).joined(separator: " "))
    exit(0)
}

/// What the Allow buttons do.
/// macOS ties a permission to the exact app it was given to. If that changes, its switch still looks on but does nothing, and macOS doesn't ask again. So the first click clears the old entry, which allows nothing anyway, and macOS asks properly.
@MainActor final class Asking {
    /// Allow was clicked since SayPill started.
    private(set) var asked: Set<Right> = []
    var isAllowed: (Right) -> Bool = { $0.isAllowed }
    var afterRestart: () async -> Set<Right> = Right.allowedAfterRestart
    var forget: (Right) async -> Void = { for one in $0.services { await Permissions.giveUp(one) } }
    var request: (Right) -> Void = { right in
        switch right { case .keys: Permissions.askForKeys(); case .screen: Permissions.askForScreen(); case .apps: Permissions.askForAllApps() }
    }
    var questionIsOpen: () -> Bool = { Permissions.questionIsOpen }
    var open: (Right) -> Void = { openSystemSettings($0.pane) }
    var pause: Duration = .milliseconds(250)

    /// True if it is allowed already, and SayPill only has to start again.
    func ask(for right: Right) async -> Bool {
        let isFirst = asked.insert(right).inserted
        if isAllowed(right) { return false }
        if await afterRestart().contains(right) { return true }
        if isFirst { await forget(right) }
        request(right)
        // After a recent no, macOS ignores the question without a word.
        if isFirst { for _ in 0..<6 { try? await Task.sleep(for: pause); if isAllowed(right) || questionIsOpen() { return false } } }
        open(right)
        return false
    }
}
