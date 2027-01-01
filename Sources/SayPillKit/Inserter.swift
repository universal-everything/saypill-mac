import AppKit
import ApplicationServices
import Carbon.HIToolbox
import InputLink
import os

/// Puts text at the cursor of whatever app is in front, by pasting, then gives the clipboard back.
@MainActor
enum Inserter {
    private static let log = Logger(subsystem: "io.universaleverything.saypill", category: "insert")
    /// `unsure`: the app took the text, but nothing shows that it arrived. `perhapsLost`: and there was no sign of a cursor either.
    enum Outcome: Equatable { case inserted, unsure, perhapsLost, passwordField, notAllowed, nowhereToPaste }

    /// What was around the cursor at the last dictation. Only until the next one.
    private(set) static var around: Around?

    static func insert(_ text: String, _ rule: Fit.Rule = .init()) async -> Outcome {
        around = nil
        guard !IsSecureEventInputEnabled() else { return .passwordField }
        guard let app = NSWorkspace.shared.frontmostApplication else { return .nowhereToPaste }
        if app.processIdentifier == getpid() {  // SayPill's own practice box needs no pasting
            guard let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable else { return .nowhereToPaste }
            type(text, into: field, rule)
            return .inserted
        }
        // What a terminal shows before the cursor is no sentence.
        let fits = !Place.isTerminal(app.bundleIdentifier ?? "")
        var noField = false
        if InputSource.isAdded {
            if fits { around = await InputSource.look() }
            let fitted = Fit.apply(text, rule, into: around)
            log.info("around the cursor: \(around == nil ? "unknown" : "known", privacy: .public), changed: \(fitted != text)")
            let outcome = await InputSource.insert(fitted, space: Spacing.needsSpace(after: fitted.last, beforeRest: around?.after.first))
            if let outcome, outcome == .unsure || outcome == .perhapsLost {
                let focus = Permissions.allApps ? focus(of: app) : nil
                return unproven(outcome, focus.map(kind) ?? .unknown, role: focus.flatMap(role), app: app.bundleIdentifier)
            }
            if outcome == .inserted || !Permissions.allApps { return outcome ?? .nowhereToPaste }
            noField = outcome == .nowhereToPaste
        }
        guard Permissions.allApps else { return .notAllowed }
        let focus = focus(of: app)
        guard focus.map(isPassword) != true else { return .passwordField }
        let what = focus.map(kind)
        log.info("SayPill Input couldn't type, trying Command V. Focus: \(focus.flatMap { attribute($0, kAXRoleAttribute) as? String } ?? "unknown", privacy: .public)")
        if what == .notText { return .nowhereToPaste }
        around = focus.flatMap(look)
        let spaced = spaced(fits ? Fit.apply(text, rule, into: around) : text, into: around)
        let loan = ClipboardLoan(spaced, on: .general)
        guard pressCommandV() else { loan.giveBack(); return .nowhereToPaste }
        for _ in 0..<24 where !loan.wasRead { try? await Task.sleep(for: .milliseconds(50)) }
        // Nobody asked for the text within 1.2 s: there was no place to paste it.
        guard loan.wasRead else { return .nowhereToPaste }
        // Asked for, but perhaps not by a text field.
        guard what == .text else {
            let role = focus.flatMap(role)
            // Spark tells nothing about its fields, but the text arrives there.
            return unproven(role == nil ? .unsure : .perhapsLost, what ?? .unknown, role: role, app: app.bundleIdentifier, noField: noField)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { loan.giveBack() }
        return .inserted
    }

    /// The words around the cursor when a dictation starts. They tell its language. Nobody waits for them: a slow app answers in the background.
    static func lookAround() async -> Around? {
        guard !IsSecureEventInputEnabled(), let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(), !Place.isTerminal(app.bundleIdentifier ?? "") else { return nil }
        if InputSource.isAdded, let around = await InputSource.look() { return around }
        guard Permissions.allApps else { return nil }
        return await Task.detached(priority: .userInitiated) { focus(of: app).flatMap { isPassword($0) ? nil : look($0) } }.value
    }

    /// What kind of place the cursor is in right now.
    static func place() -> Place {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return .plain }
        guard app.processIdentifier != getpid() else { return .text }
        guard Permissions.allApps else { return .classify(bundleID: id, role: nil, windowTitle: nil) }
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.25)
        let role = element(target, kAXFocusedUIElementAttribute).flatMap { attribute($0, kAXRoleAttribute) as? String }
        return .classify(bundleID: id, role: role, windowTitle: element(target, kAXFocusedWindowAttribute).flatMap { attribute($0, kAXTitleAttribute) as? String })
    }

    /// Not a field of a form, code or a table, where a number by itself needs every digit.
    static func isForMessages() -> Bool {
        guard place() != .plain, let app = NSWorkspace.shared.frontmostApplication else { return false }
        guard Permissions.allApps, app.processIdentifier != getpid() else { return !Place.isTable(app.bundleIdentifier ?? "", windowTitle: nil) }
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.25)
        return !Place.isTable(app.bundleIdentifier ?? "", windowTitle: element(target, kAXFocusedWindowAttribute).flatMap { attribute($0, kAXTitleAttribute) as? String })
    }

    static func type(_ text: String, into field: NSTextView, _ rule: Fit.Rule = .init()) {
        let all = field.string as NSString
        around = Around.read(selection: field.selectedRange(), length: all.length) { all.substring(with: $0) }
        field.insertText(spaced(Fit.apply(text, rule, into: around), into: around), replacementRange: field.selectedRange())
    }
    private static func spaced(_ text: String, into around: Around?) -> String {
        (Spacing.needsSpace(after: around?.before.last, before: text.first) ? " " : "") + text + (Spacing.needsSpace(after: text.last, beforeRest: around?.after.first) ? " " : "")
    }

    nonisolated private static func focus(of app: NSRunningApplication) -> AXUIElement? {
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.25)
        return element(target, kAXFocusedUIElementAttribute)
    }
    private static func role(_ element: AXUIElement) -> String? { attribute(element, kAXRoleAttribute) as? String }
    /// The app took the text, but nothing shows that it arrived. What else tells whether there was a text field?
    /// `noField`: SayPill Input answered that no field is connected.
    static func unproven(_ outcome: Outcome, _ focus: Focus, role: String?, app: String?, noField: Bool = false) -> Outcome {
        if focus == .text { return .inserted }
        // A web page itself has the focus, and no field in it. Safari also connects every field with SayPill Input.
        if role == "AXWebArea" || noField && app?.hasPrefix("com.apple.Safari") == true { return .nowhereToPaste }
        // Terminals take every text and tell little about it.
        return outcome == .perhapsLost && Place.isTerminal(app ?? "") ? .unsure : outcome
    }
    private static func kind(_ element: AXUIElement) -> Focus {
        var settable = DarwinBoolean(false)
        let known = AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success
        return .classify(role: attribute(element, kAXRoleAttribute) as? String, acceptsText: known && settable.boolValue)
    }

    private static func pressCommandV() -> Bool {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down) else { return false }
            event.flags = .maskCommand
            event.post(tap: .cgSessionEventTap)
        }
        return true
    }

    nonisolated private static func element(_ parent: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(parent, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let found = value as! AXUIElement
        AXUIElementSetMessagingTimeout(found, 0.25)
        return found
    }
    nonisolated private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    nonisolated private static func isPassword(_ element: AXUIElement) -> Bool {
        attribute(element, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole
    }
    nonisolated private static func look(_ element: AXUIElement) -> Around? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return Around.read(selection: NSRange(location: range.location, length: range.length), length: attribute(element, kAXNumberOfCharactersAttribute) as? Int) { part in
            var part = CFRange(location: part.location, length: part.length), result: CFTypeRef?
            guard let parameter = AXValueCreate(.cfRange, &part),
                  AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result) == .success else { return nil }
            return result as? String
        }
    }
}

/// Borrows the clipboard and restores it, unless something else was copied in the meantime.
@MainActor
final class ClipboardLoan {
    private let board: NSPasteboard
    private let saved: [NSPasteboardItem]
    private let handover: Handover
    private let ours: Int
    /// Still out. The next one takes over what has to be given back.
    private static var open: ClipboardLoan?
    /// Long enough to find a text field and paste.
    static let keepSeconds = 120.0

    init(_ text: String, on board: NSPasteboard) {
        self.board = board
        handover = Handover(text)
        let open = Self.open.flatMap { $0.board.name == board.name && $0.isCurrent ? $0 : nil }
        saved = open?.saved ?? (board.pasteboardItems ?? []).map { old in
            let copy = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        board.prepareForNewContents(with: .currentHostOnly)  // not to your iPhone or other Macs
        let item = NSPasteboardItem()
        item.setDataProvider(handover, forTypes: [.string])
        // Asks clipboard managers not to keep it.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])
        ours = board.changeCount
        Self.open = self
    }

    /// A dictation that found no text field can be pasted for a while. Then the clipboard gets back what was there before.
    @discardableResult static func keep(_ text: String, on board: NSPasteboard = .general, seconds: Double = keepSeconds) -> ClipboardLoan {
        let loan = ClipboardLoan(text, on: board)
        Task { try? await Task.sleep(for: .seconds(seconds)); loan.giveBack() }
        return loan
    }

    /// An app asked for the text, so a paste really happened.
    var wasRead: Bool { handover.happened }
    /// False once something else was copied.
    var isCurrent: Bool { board.changeCount == ours }

    func giveBack() {
        if Self.open === self { Self.open = nil }
        guard isCurrent else { return }
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
    }
}

/// Hands the text over only when an app asks for it, on whatever thread macOS picks.
private final class Handover: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
    private let text: String, lock = NSLock()
    private var done = false
    var happened: Bool { lock.withLock { done } }
    init(_ text: String) { self.text = text }
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        item.setString(text, forType: .string)
        lock.withLock { done = true }
    }
}

/// Whether the focused element takes text.
enum Focus: Equatable {
    case text, notText, unknown

    /// Only clear cases count as "not text". Web pages and some apps describe themselves poorly, so those stay unknown.
    static func classify(role: String?, acceptsText: Bool) -> Focus {
        if acceptsText { return .text }
        switch role {
        case kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole: return .text
        case kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXSliderRole,
             kAXImageRole, kAXListRole, kAXOutlineRole, kAXToolbarRole, "AXLink": return .notText
        default: return .unknown
        }
    }
}
