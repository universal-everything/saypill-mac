import AppKit
import Carbon.HIToolbox
import InputLink
import os

/// SayPill Input, the small input source that types for SayPill. It comes inside SayPill, and macOS finds input sources only in ~/Library/Input Methods.
/// With it, SayPill doesn't need control over other apps.
@MainActor
enum InputSource {
    nonisolated private static let log = Logger(subsystem: "io.universaleverything.saypill", category: "input source")
    /// SayPill Input.app, the only app in there.
    private static let inside: URL = {
        let folder = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
        let apps = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "app" }
        return apps?.first ?? folder.appendingPathComponent("SayPill Input.app")
    }()
    private static let id = Bundle(url: inside)?.bundleIdentifier ?? ""
    private static let installed = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Input Methods/\(inside.lastPathComponent)")

    /// Builds without a certificate can't prove who they are to SayPill Input, so they need access to all apps instead.
    static var isAvailable = isSigned && (macOSAsks(ProcessInfo.processInfo.operatingSystemVersion) || isEnabled)
    static let isSigned = !id.isEmpty && InputLink.team != nil
    /// In macOS 27.0 and 27.0.1, Keyboard Settings opens but never asks, and its own list doesn't show SayPill Input either. 15, 26 and 27.3.1 ask.
    /// Until macOS is updated, SayPill needs access to all apps there.
    nonisolated static func macOSAsks(_ v: OperatingSystemVersion) -> Bool { !(v.majorVersion == 27 && v.minorVersion == 0) }
    static var isAdded: Bool { isAvailable && !isStopped && isEnabled }
    private static var isEnabled: Bool { source.map { flag($0, kTISPropertyInputSourceIsEnabled) } == true }
    /// The user stopped it here. macOS doesn't let apps turn an input source off: TISDisableInputSource only changes what this process believes, and then it never notices being allowed again.
    private static var isStopped: Bool {
        get { UserDefaults.standard.bool(forKey: "typingStopped") }
        set { UserDefaults.standard.set(newValue, forKey: "typingStopped") }
    }

    /// After an update of SayPill, the copy is updated too.
    static func start() {
        guard isAdded else { return }
        do { try install() } catch { log.error("not updated: \(error.localizedDescription, privacy: .public)") }
        launch()
    }

    /// macOS asks first, in Keyboard Settings. Returns what went wrong.
    static func add() async -> String? {
        isStopped = false
        do { try install() } catch { return error.localizedDescription }
        if isEnabled { log.info("still allowed"); launch(); return nil }
        let registered = TISRegisterInputSource(installed as CFURL)
        guard let source else { log.error("not found, register: \(registered)"); return String(localized: "Your Mac didn’t accept this. Please restart it and try again.") }
        // Keyboard Settings keeps its own saved list of input sources and doesn't notice new ones. Without this, it opens but shows no question.
        await closeSystemSettings()
        forgetSavedList(in: keyboardSettingsCache)
        let enabled = TISEnableInputSource(source)
        log.info("register \(registered), enable \(enabled), added \(isAdded)")
        launch()
        return nil
    }

    private static func closeSystemSettings() async {
        let open = ["com.apple.systempreferences", keyboardSettings].flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:))
        guard !open.isEmpty else { return }
        open.first?.terminate()
        for _ in 0..<30 where open.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(100)) }
        log.info("System Settings closed: \(open.allSatisfy(\.isTerminated))")
    }

    private static let keyboardSettings = "com.apple.Keyboard-Settings.extension"
    private static var keyboardSettingsCache: URL? {
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &path, path.count) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true).appendingPathComponent(keyboardSettings, isDirectory: true)
    }
    /// Only a cache: macOS makes a new one the next time it is needed.
    static func forgetSavedList(in folder: URL?) {
        guard let folder else { return }
        for name in ["com.apple.IntlDataCache.le", "com.apple.IntlDataCache.le.kbdx"] {
            let file = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            do { try FileManager.default.removeItem(at: file); log.info("saved list removed") } catch { log.error("saved list stays: \(error.localizedDescription, privacy: .public)") }
        }
    }

    static func remove() {
        isStopped = true
        quit()
        log.info("stopped")
    }

    static func wakeUp() { Task { _ = await wake() } }
    /// Dictation starts: makes sure SayPill Input is ready when the text is. The answer is where the cursor is, from the top left of the screen, if the app tells.
    static func wake() async -> CGPoint? {
        guard isAdded else { return nil }
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { launch(); return nil }
        guard let reply = await send(.init(text: "")), let x = reply.caretX, let y = reply.caretY, let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return CGPoint(x: x, y: top - y)
    }

    /// A text that SayPill has just put somewhere.
    struct Inserted: Equatable { var text: String, at: Int }
    /// What SayPill Input put there last. Nil if the app doesn't tell where.
    private(set) static var last: Inserted?
    /// Puts another text in its place. False if it isn't there any more.
    static func replace(_ old: Inserted, with text: String) async -> Bool {
        guard isAdded, let reply = await send(.init(text: text, instead: old.text, at: old.at)) else { return false }
        log.info("replaced: \(reply.result == .inserted) \(reply.why ?? "", privacy: .public)")
        guard reply.result == .inserted else { return false }
        last = Inserted(text: text, at: old.at)
        return true
    }

    /// Nil if the app doesn't tell.
    static func look() async -> Around? { await send(.init(text: "", look: true))?.around }

    /// Nil if SayPill Input doesn't answer. `space`: another word follows directly.
    static func insert(_ text: String, space: Bool = false) async -> Inserter.Outcome? {
        last = nil
        guard let reply = await send(.init(text: space ? text + " " : text)) else { return nil }
        // Only positions, never what was said.
        log.info("into \(reply.app ?? "?", privacy: .public), cursor \(reply.before ?? -1) -> \(reply.after ?? -1)")
        guard reply.result == .inserted else { return .nowhereToPaste }
        if let start = reply.start { last = Inserted(text: text, at: start) }
        if hasMoved(from: reply.before, to: reply.after) { return .inserted }
        // Some apps tell the new position only later. Web pages take a text even if the cursor isn't in any field, and then it is lost.
        try? await Task.sleep(for: .milliseconds(200))
        let now = await send(.init(text: ""))
        log.info("cursor later: \(now?.before ?? -1)")
        if hasMoved(from: reply.before, to: now?.before) { return .inserted }
        // Google Docs and others have a cursor that never moves. Without any cursor, there was probably no field.
        return [reply.before, reply.after, now?.before].allSatisfy { $0 == nil } ? .perhapsLost : .unsure
    }
    static func hasMoved(from before: Int?, to after: Int?) -> Bool { if let before, let after { return after > before }; return false }

    private static func send(_ request: InputLink.Request) async -> InputLink.Reply? {
        let path = InputLink.path(for: id), id = id
        return await Task.detached(priority: .userInitiated) {
            do { return try InputLink.send(request, to: path, server: id) }
            catch { Self.log.error("no answer: \(String(describing: error), privacy: .public)"); return nil }
        }.value
    }

    // MARK: The copy in ~/Library/Input Methods

    private static func install() throws {
        let files = FileManager.default, program = "Contents/MacOS/SayPillInput", list = "Contents/Info.plist"
        if [program, list, "Contents/_CodeSignature/CodeResources"].allSatisfy({ files.contentsEqual(atPath: inside.appendingPathComponent($0).path, andPath: installed.appendingPathComponent($0).path) }) { return }
        quit()
        let folder = installed.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? files.removeItem(at: installed)
        try files.copyItem(at: inside, to: installed)
        // SayPill itself was already checked and opened, so macOS shouldn't ask again for its own part.
        for case let file as URL in files.enumerator(at: installed, includingPropertiesForKeys: nil) ?? .init() { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
        removexattr(installed.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        log.info("installed")
    }
    private static func launch() {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false; how.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: installed, configuration: how) { _, error in if let error { Self.log.error("not started: \(error.localizedDescription, privacy: .public)") } }
    }
    private static func quit() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        running.forEach { $0.forceTerminate() }  // it keeps nothing
        for _ in 0..<20 where running.contains(where: { !$0.isTerminated }) { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }

    private static var source: TISInputSource? {
        (TISCreateInputSourceList([kTISPropertyBundleID as String: id] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first
    }
    private static func flag(_ source: TISInputSource, _ key: CFString) -> Bool {
        TISGetInputSourceProperty(source, key).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
    }
}
