import AppKit
import Carbon.HIToolbox
import InputLink
import InputMethodKit
import os

// SayPill Input: puts dictated text at the cursor, the way Apple's own dictation does, without controlling other apps.
// It is an input source of the "palette" kind, like the emoji viewer: it works next to the keyboard and never replaces it.
// It takes text only from SayPill, and never sees keys.

let log = Logger(subsystem: "io.universaleverything.saypill", category: "input source")

/// macOS makes one for every text field that gets the cursor.
@objc(SayPillInputController)
final class FieldController: IMKInputController {
    /// The field that has the cursor now.
    static weak var current: FieldController?
    /// The field that got the last text.
    static var typed: FieldController?
    override func activateServer(_ sender: Any!) { super.activateServer(sender); Self.current = self }
    override func deactivateServer(_ sender: Any!) { if Self.current === self { Self.current = nil }; super.deactivateServer(sender) }
    override func recognizedEvents(_ sender: Any!) -> Int { 0 }
}

func insert(_ text: String) -> InputLink.Reply {
    guard !text.isEmpty else {  // a dictation has just begun
        keepOn()
        var reply = InputLink.Reply(.noField), line = NSRect.zero
        _ = FieldController.current?.client()?.attributes(forCharacterIndex: 0, lineHeightRectangle: &line)
        if let cursor = FieldController.current?.client()?.selectedRange().location, cursor != NSNotFound { reply.before = cursor }
        if line.height > 0 { reply.caretX = line.midX; reply.caretY = line.midY }
        return reply
    }
    guard let field = FieldController.current?.client() else { return .init(.noField) }
    FieldController.typed = FieldController.current
    let before = field.selectedRange().location
    var last: Character?
    if before != NSNotFound, before > 0 { last = field.attributedSubstring(from: NSRange(location: before - 1, length: 1))?.string.last }
    let spaced = Spacing.needsSpace(after: last, before: text.first) ? " " + text : text
    field.insertText(spaced, replacementRange: NSRange(location: NSNotFound, length: 0))
    let after = field.selectedRange().location
    var reply = InputLink.Reply(.inserted, app: field.bundleIdentifier(), before: before == NSNotFound ? nil : before, after: after == NSNotFound ? nil : after)
    if before != NSNotFound { reply.start = before + (spaced as NSString).length - (text as NSString).length }
    return reply
}

/// The few words around the cursor. SayPill writes "tomorrow" in the middle of a sentence and "Tomorrow" at its beginning.
func look() -> InputLink.Reply {
    guard let field = FieldController.current?.client() else { return .init(.noField) }
    var reply = InputLink.Reply(.noField, app: field.bundleIdentifier())
    let length = field.length(), start = Date()
    // A busy app must not hold up the text itself.
    reply.around = Around.read(selection: field.selectedRange(), length: length > 0 ? length : nil) { Date().timeIntervalSince(start) < 0.4 ? field.attributedSubstring(from: $0)?.string : nil }
    return reply
}

/// Puts one text in the place of another. Only if that one is really still there: people may have sent the message or typed on.
func replace(_ old: String, at start: Int, with text: String) -> InputLink.Reply {
    // A click on the pill can take the cursor away from the field for a moment.
    guard !text.isEmpty, let field = (FieldController.current ?? FieldController.typed)?.client() else { var no = InputLink.Reply(.noField); no.why = "no field"; return no }
    let length = (old as NSString).length, range = NSRange(location: start, length: length), cursor = field.selectedRange()
    let there = field.attributedSubstring(from: range)?.string
    guard there.map({ Spacing.isSame($0, old) }) ?? (cursor == NSRange(location: NSMaxRange(range), length: 0)) else {
        var no = InputLink.Reply(.noField, app: field.bundleIdentifier())
        no.why = "\(there == nil ? "text not readable" : "other text"), \(there.map { ($0 as NSString).length } ?? 0) of \(length) characters, cursor \(cursor.location == NSNotFound ? -1 : cursor.location), expected \(NSMaxRange(range))"
        return no
    }
    field.insertText(text, replacementRange: range)
    return .init(.inserted, app: field.bundleIdentifier(), before: start, after: start + (text as NSString).length)
}

func source() -> TISInputSource? {
    (TISCreateInputSourceList([kTISPropertyBundleID as String: Bundle.main.bundleIdentifier ?? ""] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first
}
func flag(_ source: TISInputSource, _ key: CFString) -> Bool {
    TISGetInputSourceProperty(source, key).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
}
/// macOS or other tools can switch it off. Without this, no field would connect.
func keepOn() {
    guard let source = source(), flag(source, kTISPropertyInputSourceIsEnabled), !flag(source, kTISPropertyInputSourceIsSelected) else { return }
    log.info("switched on: \(TISSelectInputSource(source))")
}

let info = Bundle.main.infoDictionary ?? [:]
guard let id = Bundle.main.bundleIdentifier, let name = info["InputMethodConnectionName"] as? String, let main = info["SayPillID"] as? String else { exit(1) }
let server = IMKServer(name: name, bundleIdentifier: id)
do {
    try InputLink.listen(at: InputLink.path(for: id), client: main) { request in DispatchQueue.main.sync { if let old = request.instead, let at = request.at { return replace(old, at: at, with: request.text) }; return request.look == true ? look() : insert(request.text) } }
} catch { log.error("cannot listen: \(String(describing: error), privacy: .public)"); exit(1) }
let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in keepOn() }
timer.tolerance = 10
keepOn()
log.info("ready")
withExtendedLifetime((server, timer)) { NSApplication.shared.run() }
