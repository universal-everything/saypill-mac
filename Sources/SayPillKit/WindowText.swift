import AppKit
import ScreenCaptureKit
import Vision

/// Something with text that may scroll: a window, or a web page in tests.
@MainActor protocol TextSource {
    func look() async throws -> (lines: [ScreenLine], height: CGFloat)
    /// Scrolls down by that many points, or up if it is below zero, or less if `stopped` becomes true. False if SayPill may not do that.
    func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool
}

/// The window under the mouse. Its picture is only in memory, and only until the text in it was recognized.
struct WindowText: FollowedSource {
    /// SayPill's own line under the text.
    static var ignored: Set<CGWindowID> = []
    private let camera: WindowCamera
    let id: CGWindowID, mouse: CGPoint
    /// Words the text recognition may not know.
    var words: [String] = []
    /// Off means the person scrolls.
    var scrolls = true
    /// The mouse inside the window.
    let point: CGPoint

    /// `mouse` in screen coordinates from the top left. The windows come front to back; the pill, the Dock and the menu bar are on higher levels.
    init?(under mouse: CGPoint, windows: [[String: Any]]? = nil) {
        let all = windows ?? CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in all {
            guard let level = window[kCGWindowLayer as String] as? Int, (0..<20).contains(level), window[kCGWindowAlpha as String] as? Double ?? 1 > 0.05,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 80, frame.height > 40, frame.contains(mouse), let id = window[kCGWindowNumber as String] as? CGWindowID, !Self.ignored.contains(id) else { continue }
            self.id = id; camera = WindowCamera(id); self.mouse = mouse; point = CGPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY)
            return
        }
        return nil
    }
    static var mouse: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    func look() async throws -> (lines: [ScreenLine], height: CGFloat) {
        let (picture, size) = try await capture(sharp: true)
        return (try await lines(in: picture, size: size), size.height)
    }
    func capture(sharp: Bool) async throws -> (picture: CGImage, size: CGSize) { try await camera.capture(sharp: sharp) }
    func finish() { camera.finish() }
    func lines(in picture: CGImage, size: CGSize) async throws -> [ScreenLine] { try await Self.lines(in: picture, size: size, words: words) }

    /// The same way as a mouse wheel, so it works in every app that scrolls. macOS allows it only with access to all apps.
    func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool {
        guard scrolls, Permissions.allApps else { return false }
        await Self.glide(points, until: stopped) { part in
            guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-part), wheel2: 0, wheel3: 0) else { return }
            event.location = mouse
            event.setIntegerValueField(.eventSourceUserData, value: ScrollingHand.mark)
            event.post(tap: .cghidEventTap)
        }
        return true
    }
    /// Moves in many small parts, slowly at the beginning and at the end, so that the eye can follow.
    static func glide(_ points: CGFloat, until stopped: () -> Bool = { false }, _ move: (Int) async -> Void) async {
        let way = abs(points), start = Date(), seconds = glideTime(way)
        var done = 0
        while done < Int(way), !Task.isCancelled, !stopped() {
            let to = glidePlace(way, at: Date().timeIntervalSince(start) / seconds)
            let part = min(to - done, 16)  // on a busy Mac it takes longer, but it never jumps
            if part > 0 { await move(points < 0 ? -part : part); done += part }
            try? await Task.sleep(for: .milliseconds(12))
        }
    }
    nonisolated static func glideTime(_ points: CGFloat) -> Double { min(2.2, 0.8 + points / 350) }
    nonisolated static func glidePlace(_ points: CGFloat, at time: Double) -> Int {
        let t = min(max(time, 0), 1)
        return Int((points * (t * t * (3 - 2 * t))).rounded(.down))
    }

    static func lines(in picture: CGImage, size: CGSize, words: [String] = []) async throws -> [ScreenLine] {
        try await TextRecognition.withRepair { try await recognize(picture, size: size, words: words) }
    }
    private static func recognize(_ picture: CGImage, size: CGSize, words: [String]) async throws -> [ScreenLine] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate; request.usesLanguageCorrection = true; request.automaticallyDetectsLanguage = true; request.customWords = words
            try VNImageRequestHandler(cgImage: picture).perform([request])
            return (request.results ?? []).compactMap { found in
                guard let text = found.topCandidates(1).first, text.confidence > 0.25 else { return nil }
                let b = found.boundingBox
                let line = ScreenLine(text: text.string, box: CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height))
                return ScreenLine(text: line.text, box: line.box, edges: edges(of: text, in: line, width: size.width))
            }
        }.value
    }
    /// The recognition knows where every word is. Inside a word, all letters get the same width.
    nonisolated private static func edges(of found: VNRecognizedText, in line: ScreenLine, width: CGFloat) -> [CGFloat] {
        var edges = line.letterEdges, text = line.text, start = text.startIndex
        let right = ScreenLine.isFromRight(text)
        text = found.string
        while let first = text[start...].firstIndex(where: { !$0.isWhitespace }) {
            let end = text[first...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            if let box = try? found.boundingBox(for: first..<end)?.boundingBox, box.width > 0 {
                let from = text.distance(from: text.startIndex, to: first), count = text.distance(from: first, to: end)
                for i in 0...count { let part = CGFloat(i) / CGFloat(count); edges[from + i] = (right ? box.maxX - box.width * part : box.minX + box.width * part) * width }
            }
            start = end
        }
        return edges
    }
    /// The first time in every new version of SayPill, macOS prepares its text recognition for up to half a minute. Better before the first text.
    /// Every writing system has its own part, and macOS prepares it only when there is such text in the picture.
    /// Whether it works. `repairs` is off in the process that is itself the repair.
    @discardableResult static func prepare(repairs: Bool = true) async -> Bool {
        var works = true
        for text in ["Good morning, how are you today?", "おはようございます、お元気ですか", "안녕하세요, 잘 지내세요?", "Доброе утро, как у вас дела?", "صباح الخير، كيف حالك اليوم؟"] {
            let size = CGSize(width: 480, height: 60)
            guard let context = CGContext(data: nil, width: 480, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(origin: .zero, size: size))
            context.textPosition = CGPoint(x: 16, y: 22)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])), context)
            guard let picture = context.makeImage() else { return false }
            do { _ = repairs ? try await lines(in: picture, size: size) : try await recognize(picture, size: size, words: []) } catch { works = false }
        }
        return works
    }
}

/// Notices when the person scrolls in the window that is being read. SayPill's own scrolling carries a mark. macOS needs no permission for this.
@MainActor final class ScrollingHand {
    nonisolated static let mark: Int64 = 0x5361_7950
    private(set) var last: Date?
    private var watching: Any?
    /// SayPill is scrolling right now, usually down.
    var gliding = false, glidesUp = false
    /// While SayPill scrolls down, only scrolling up counts, and the other way round. So it can never take its own scrolling for the person's.
    nonisolated static func isPerson(mark: Int64, delta: CGFloat, gliding: Bool, up: Bool = false) -> Bool { mark != Self.mark && (gliding ? (up ? delta < 0 : delta > 0) : delta != 0) }

    func start(in window: @escaping () -> NSRect?) {
        stop()
        watching = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, Self.isPerson(mark: event.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0, delta: event.scrollingDeltaY, gliding: self.gliding, up: self.glidesUp), window()?.contains(NSEvent.mouseLocation) ?? true else { return }
                self.last = Date()
            }
        }
    }
    func stop() { if let watching { NSEvent.removeMonitor(watching) }; watching = nil; last = nil; gliding = false }
    /// For tests.
    func scroll() { last = Date() }
}
