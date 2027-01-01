import AppKit
import ScreenCaptureKit
import VideoToolbox

/// Where a part of a passage stands: some letters in one line. `from` is where reading begins, so in Arabic it is on the right.
struct Spot: Equatable, Sendable {
    var from: CGFloat, to: CGFloat, top: CGFloat, bottom: CGFloat
    /// How long it takes to say, in letters.
    var letters: Double
    /// The picture it was found in.
    var look = 0
    /// Its letters, to find it again when the page looks different.
    var text: [UInt32] = []

    /// How much of every spot has been said. The voice tells only how long the whole passage takes, so this is an estimate.
    static func said(_ spots: [Spot], at progress: Double) -> [Double] {
        var left = spots.reduce(0) { $0 + $1.letters } * min(max(progress, 0), 1)
        return spots.map { spot in defer { left -= spot.letters }; return min(max(left / max(spot.letters, 0.01), 0), 1) }
    }
}

/// A picture of a window, small and gray, to see how far the page has moved. One row for every point, one column for eight.
struct SmallPicture: Sendable {
    static let cell: CGFloat = 8
    let columns: Int, rows: Int, gray: [UInt8]

    init(columns: Int, rows: Int, gray: [UInt8]) { self.columns = columns; self.rows = rows; self.gray = gray }
    init?(_ picture: CGImage, size: CGSize) {
        let columns = Int(size.width / Self.cell), rows = Int(size.height)
        guard columns > 4, rows > 40 else { return nil }
        var gray = [UInt8](repeating: 0, count: columns * rows)
        let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard drawn else { return nil }
        self.init(columns: columns, rows: rows, gray: gray)
    }
    func columns(from a: CGFloat, to b: CGFloat) -> Range<Int> {
        let first = min(max(Int(min(a, b) / Self.cell), 0), columns - 1)
        return first..<min(max(Int((max(a, b) / Self.cell).rounded(.up)), first + 1), columns)
    }

    /// How far the page went up between `old` and this picture, or nil if they have nothing in common. Looks near `guess` first.
    func moved(since old: SmallPicture, in part: Range<Int>, guess: Int = 0) -> (by: Int, isSame: Bool)? {
        guard old.columns == columns, old.rows == rows else { return nil }
        let furthest = rows * 3 / 4
        return gray.withUnsafeBufferPointer { new in old.gray.withUnsafeBufferPointer { was in
            let most = 20 * part.count
            func difference(_ d: Int, _ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>) -> Double {
                var sum = 0, count = 0
                for row in stride(from: max(0, -d), to: min(rows, rows - d), by: 3) {
                    let x = row * columns, y = (row + d) * columns
                    var here = 0
                    for c in part { here += abs(Int(a[x + c]) - Int(b[y + c])) }
                    sum += min(here, most)  // a dark bar at the top that stays in place must not decide
                    count += part.count
                }
                return Double(sum) / Double(max(count, 1))
            }
            /// How many of the rows with text are the same. Unrelated text can have the same spaces between its lines, but not the same letters.
            func same(_ d: Int) -> Double {
                var busy = 0, equal = 0
                for row in max(0, -d)..<min(rows, rows - d) {
                    let x = row * columns, y = (row + d) * columns
                    var contrast = 0, off = 0
                    for c in part.dropFirst() {  // from letter to letter, because all blocks of text are about equally bright
                        let a = Int(new[x + c]) - Int(new[x + c - 1]), b = Int(was[y + c]) - Int(was[y + c - 1])
                        contrast += abs(a); off += abs(a - b)
                    }
                    if contrast > 4 * part.count { busy += 1; if off * 5 < contrast * 3 { equal += 1 } }
                }
                return busy < 12 ? (d == 0 && difference(0, new, was) < 0.5 ? 1 : 0) : Double(equal) / Double(busy)
            }
            func best(_ range: ClosedRange<Int>) -> (Int, Double) {
                var found = (0, Double.infinity)
                for d in range { let now = difference(d, new, was); if now < found.1 { found = (d, now) } }
                return found
            }
            let low = max(-furthest, guess - 24), high = min(furthest, guess + 24)
            if low <= high { let near = best(low...high).0, share = same(near); if share > 0.6 { return (near, share > 0.85) } }
            let far = best(-furthest...furthest).0, share = same(far)
            return share > 0.6 ? (far, share > 0.85) : nil
        } }
    }
    /// Is this piece of the old picture still to be seen here, or does something cover it?
    func shows(_ rows: Range<Int>, _ part: Range<Int>, of old: SmallPicture, movedBy d: Int) -> Bool {
        guard old.columns == columns, rows.lowerBound >= 0, rows.upperBound <= old.rows else { return false }
        func values(_ p: SmallPicture, _ d: Int) -> [Double]? {
            guard rows.lowerBound - d >= 0, rows.upperBound - d <= p.rows else { return nil }
            let all = rows.flatMap { r in part.map { Double(p.gray[(r - d) * columns + $0]) } }, middle = all.reduce(0, +) / Double(max(all.count, 1))
            return all.map { $0 - middle }
        }
        guard let was = values(old, 0) else { return false }
        let contrast = was.reduce(0) { $0 + abs($1) }
        return (-1...1).contains { more in values(self, d + more).map { zip($0, was).reduce(0) { $0 + abs($1.0 - $1.1) } < max(contrast * 0.6, 0.5 * Double(was.count)) } ?? false }
    }
}

/// Knows how far a page has scrolled, from one small picture to the next. No system calls, so it can be tested.
struct PageFollower {
    private(set) var offset = 0
    /// Nothing looks familiar, for example after a jump of a whole page.
    private(set) var isLost = false
    private var old: SmallPicture?, oldOffset = 0
    /// Where lines of text were seen, to find the way back.
    private var known: [String: CGFloat] = [:], heights: [String: CGFloat] = [:], widths: [String: CGFloat] = [:]
    /// Lines that don't move with the page, such as a menu.
    private var fixed: Set<String> = []

    mutating func see(_ new: SmallPicture, in part: Range<Int>) {
        guard let old else { self.old = new; return }
        guard let moved = new.moved(since: old, in: part, guess: offset - oldOffset) else { isLost = true; return }
        isLost = false
        offset = oldOffset + moved.by
        // An old picture stays as long as it can, so that small errors don't add up.
        if abs(moved.by) > new.rows * 2 / 5 || !moved.isSame { self.old = new; oldOffset = offset }
    }
    mutating func remember(_ lines: [ScreenLine], at offset: Int) {
        for (key, line) in Self.once(lines) {
            widths[key] = line.box.width
            if fixed.contains(key) {
                guard let height = heights[key], abs(height - line.box.minY) > 6 else { continue }
                fixed.remove(key)  // it does move
            }
            let place = line.box.minY + CGFloat(offset)
            // Text from before a jump, seen again. Only a menu would still be at the same height in the window.
            if let was = known[key], abs(was - place) > 5000, let height = heights[key], abs(height - line.box.minY) > 3 { continue }
            // Only what stays at the same height in the window while the page moves is a menu. Other text got a new place, for example because something above it grew.
            if let was = known[key], let height = heights[key], abs(was - place) > 6, abs(height - line.box.minY) < 3 { known[key] = nil; fixed.insert(key) } else { known[key] = place }
            heights[key] = line.box.minY
        }
    }
    /// Finds the place again by the text.
    @discardableResult mutating func find(_ lines: [ScreenLine], in new: SmallPicture) -> Bool {
        let moves = Self.once(lines).compactMap { key, line in known[key].map { (by: $0 - line.box.minY, weight: key.count) } }
        func weight(_ d: CGFloat) -> Int { moves.reduce(0) { abs($1.by - d) < 4 ? $0 + $1.weight : $0 } }
        guard let best = moves.max(by: { weight($0.by) < weight($1.by) }), weight(best.by) >= 20 else { return false }
        let near = moves.filter { abs($0.by - best.by) < 4 }.map(\.by)
        guard near.count > 1 else { return false }  // one line alone may be a menu
        offset = Int((near.reduce(0, +) / CGFloat(near.count)).rounded())
        old = new; oldOffset = offset; isLost = false
        return true
    }
    /// After a jump the page counts as new. If the person comes back to text from before, it gets its old place again, so that the line fits.
    @discardableResult mutating func comeBack(_ lines: [ScreenLine], in new: SmallPicture) -> Bool {
        let seen = Self.once(lines).filter { !fixed.contains($0.key) }
        let moves = seen.compactMap { key, line in known[key].map { (by: $0 - line.box.minY, weight: key.count) } }
        func all(_ d: CGFloat) -> [(by: CGFloat, weight: Int)] { moves.filter { abs($0.by - d) < 4 } }
        func weight(_ d: CGFloat) -> Int { all(d).reduce(0) { $0 + $1.weight } }
        // A menu is also known from before, but most of the lines around it are not.
        guard let best = moves.max(by: { weight($0.by) < weight($1.by) }), abs(best.by - CGFloat(offset)) > 5000, weight(best.by) >= 20, all(best.by).count > 1, all(best.by).count * 2 > seen.count else { return false }
        let near = all(best.by).map(\.by)
        offset = Int((near.reduce(0, +) / CGFloat(near.count)).rounded())
        old = new; oldOffset = offset; isLost = false
        return true
    }
    /// Everything has another size or other lines now, so nothing from before helps.
    mutating func startOver(_ new: SmallPicture) { startAgain(new); known = [:]; heights = [:]; widths = [:]; fixed = [] }
    /// Do the same lines have another width? Then someone has zoomed, and their distances don't fit any more.
    func isZoomed(_ lines: [ScreenLine]) -> Bool {
        let sizes = Self.once(lines).compactMap { key, line in widths[key].map { line.box.width / max($0, 1) } }.sorted()
        return sizes.count > 1 && abs(sizes[sizes.count / 2] - 1) > 0.03
    }
    /// Everything here is new. It gets a place far away from what was seen before.
    mutating func startAgain(_ new: SmallPicture) { offset += 10_000; old = new; oldOffset = offset; isLost = false }
    private static func once(_ lines: [ScreenLine]) -> [String: ScreenLine] {
        Dictionary(grouping: lines) { $0.text.lowercased().filter { $0.isLetter || $0.isNumber } }.compactMapValues { $0.count == 1 ? $0[0] : nil }.filter { $0.key.count > 5 }
    }
}

/// A window that can be watched while it scrolls.
@MainActor protocol FollowedSource: TextSource {
    var id: CGWindowID { get }
    func capture(sharp: Bool) async throws -> (picture: CGImage, size: CGSize)
    func lines(in picture: CGImage, size: CGSize) async throws -> [ScreenLine]
    /// Nobody looks any more.
    func finish()
}
extension FollowedSource { func finish() {} }

/// From time to time macOS asks whether SayPill may still see the screen, also in the middle of a text. Until there is a yes, it refuses every picture,
/// and each new try after a no opens the same question again. So after the first refusal SayPill takes no more pictures until the person starts reading again.
@MainActor final class ScreenRefusal {
    static let shared = ScreenRefusal()
    private var since: Date?
    /// Dictations only look which language a chat has, and nobody starts that by hand. They may try again after an hour.
    func holds(now: Date = Date()) -> Bool { since.map { now.timeIntervalSince($0) < 3600 } ?? false }
    func note(now: Date = Date()) { since = now }
    func forget() { since = nil }
}

/// The pictures of one window, one after the other for as long as it runs. macOS looks up the permission only when it starts.
/// For single pictures it does that three times each. After a thousand or more, macOS 27.3 sometimes no longer found the permission and asked for it again, although it was on.
@MainActor final class WindowStream {
    /// Gets the pictures on its own queue and keeps the newest one.
    private final class Output: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
        private let lock = NSLock()
        struct Shot { let buffer: CVPixelBuffer, size: CGSize, number: Int }
        private var shot: Shot?, trouble: (any Error)?, count = 0
        var newest: Shot? { lock.withLock { shot } }
        var problem: (any Error)? { lock.withLock { trouble } }
        func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
            // While nothing changes, macOS sends no picture.
            guard type == .screen, let buffer = sample.imageBuffer, let about = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
                  about[.status] as? Int == SCFrameStatus.complete.rawValue, let part = about[.contentRect], let rect = CGRect(dictionaryRepresentation: part as! CFDictionary) else { return }
            // A window that has grown is made smaller to fit.
            let scale = about[.contentScale] as? Double ?? 1
            let size = CGSize(width: (rect.width / scale).rounded(), height: (rect.height / scale).rounded())
            lock.withLock { count += 1; shot = Shot(buffer: buffer, size: size, number: count) }
        }
        func stream(_ stream: SCStream, didStopWithError error: any Error) { lock.withLock { trouble = error } }
    }
    private let output = Output(), stream: SCStream, setup: SCStreamConfiguration
    private var size: CGSize, given = 0
    init(_ filter: SCContentFilter) throws {
        size = filter.contentRect.size; setup = WindowCamera.setup(size)
        setup.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        setup.pixelFormat = kCVPixelFormatType_32BGRA; setup.colorSpaceName = CGColorSpace.sRGB
        setup.queueDepth = 6  // some are still looked at while the next ones come
        stream = SCStream(filter: filter, configuration: setup, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "window pictures", qos: .userInteractive))
    }
    func start() async throws { try await stream.startCapture() }
    func stop() { let stream = stream; Task { try? await stream.stopCapture() } }

    /// The next picture, or the same one again if nothing changes for a moment. Nil if there is none at all.
    func picture(of size: CGSize) async throws -> WindowCamera.Picture? {
        if size != self.size {
            self.size = size; setup.width = Int(size.width); setup.height = Int(size.height)
            try await stream.updateConfiguration(setup)
        }
        let start = Date()
        while true {
            if let problem = output.problem { throw problem }
            let newest = output.newest, waited = Date().timeIntervalSince(start)
            // Just after a change of the size, an older one may still come.
            if let newest, newest.number != given && CVPixelBufferGetWidth(newest.buffer) == Int(size.width) || waited > 0.03 && newest.number == given || waited > 0.5 {
                given = newest.number
                var picture: CGImage?
                VTCreateCGImageFromCVPixelBuffer(newest.buffer, options: nil, imageOut: &picture)
                return picture.map { ($0, newest.size) }
            }
            if waited > 1.5 { return nil }
            try await Task.sleep(for: .milliseconds(3))
        }
    }
}

/// Takes pictures of one window: a sharp one to read the text, and a stream of small ones to follow it.
@MainActor final class WindowCamera {
    typealias Picture = (picture: CGImage, size: CGSize)
    private let id: CGWindowID, refusal: ScreenRefusal
    private var filter: SCContentFilter?, stream: WindowStream?, run = 0
    /// Tests have their own.
    private let other: ((Bool) async throws -> Picture)?
    init(_ id: CGWindowID, refusal: ScreenRefusal? = nil, take: ((Bool) async throws -> Picture)? = nil) { self.id = id; self.refusal = refusal ?? .shared; other = take }

    /// macOS sometimes never answers. Then it is asked again.
    func capture(sharp: Bool) async throws -> (picture: CGImage, size: CGSize) {
        for _ in 0..<3 {
            if refusal.holds() { throw Permissions.ScreenNotAllowed() }
            if let result = await Self.answer({ [self] in try await take(sharp: sharp) }) {
                do { return try result.get() } catch let error as Permissions.ScreenNotAllowed { refusal.note(); throw error }
            }
            try Task.checkCancellation(); filter = nil
        }
        throw ModelDownloader.Failure(errorDescription: String(localized: "SayPill can’t see this window right now"))
    }
    /// Nil if there is no answer in time.
    static func answer<T: Sendable>(within seconds: Double = 2, _ ask: @escaping @MainActor () async throws -> T) async -> Result<T, any Error>? {
        await withCheckedContinuation { continuation in
            var waiting: CheckedContinuation<Result<T, any Error>?, Never>? = continuation
            func finish(_ result: Result<T, any Error>?) { waiting?.resume(returning: result); waiting = nil }
            let late = Task { @MainActor in try? await Task.sleep(for: .seconds(seconds)); finish(nil) }
            Task { @MainActor in
                do { finish(.success(try await ask())) } catch { finish(.failure(error)) }
                late.cancel()
            }
        }
    }
    private func take(sharp: Bool) async throws -> (picture: CGImage, size: CGSize) {
        if let other { return try await other(sharp) }
        do {
            if sharp || filter == nil {  // the window may have a new size
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard let window = content.windows.first(where: { $0.windowID == id }) else { throw ModelDownloader.Failure(errorDescription: String(localized: "The window was closed")) }
                filter = SCContentFilter(desktopIndependentWindow: window)
            }
            let filter = filter!
            if !sharp { return try await next(filter) }
            let size = filter.contentRect.size
            return (try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: Self.setup(size, scale: CGFloat(filter.pointPixelScale))), size)
        } catch { throw Permissions.screenProblem(error) }
    }
    /// The window alone. Apps in full screen have a strip at the top that is a window of its own and may stick out. In single pictures macOS makes everything
    /// smaller so that it fits in, but not in a stream. Then the text is in two different places, and after scrolling the line was gone for good.
    static func setup(_ size: CGSize, scale: CGFloat = 1) -> SCStreamConfiguration {
        let setup = SCStreamConfiguration()
        setup.width = Int(size.width * scale); setup.height = Int(size.height * scale)
        setup.showsCursor = false; setup.ignoreShadowsSingleWindow = true
        if #available(macOS 14.2, *) { setup.includeChildWindows = false }
        return setup
    }
    private func next(_ filter: SCContentFilter) async throws -> Picture {
        do {
            if stream == nil {
                let new = try WindowStream(filter), mine = run
                try await new.start()
                guard mine == run, stream == nil else { new.stop(); throw CancellationError() }  // stopped meanwhile
                stream = new
            }
            guard let picture = try await stream?.picture(of: filter.contentRect.size) else { throw ModelDownloader.Failure(errorDescription: String(localized: "SayPill can’t see this window right now")) }
            return picture
        } catch let error as SCStreamError { finish(); self.filter = nil; throw error }  // look for the window again
    }
    /// Ends the stream.
    func finish() { run += 1; stream?.stop(); stream = nil }
}

/// A line that runs along under the words that are being read. It stays with them while the page scrolls or the window moves.
@MainActor final class ReadingLine {
    static let color = NSColor(srgbRed: 0x8F / 255, green: 0x99 / 255, blue: 0xF7 / 255, alpha: 1)
    static let height: CGFloat = 4
    /// It fades out behind the word that is being read, like a trail.
    nonisolated static let trail: CGFloat = 80
    /// Seconds of the passage that were said so far.
    var time: () -> Double = { 0 }
    /// For tests.
    var onFollow: (PageFollower) -> Void = { _ in }
    private(set) var panel: NSPanel?

    private var source: (any FollowedSource)?
    private var follower = PageFollower(), looks: [Int: (picture: SmallPicture, offset: Int)] = [:], last: (picture: SmallPicture, offset: Int)?, lookCount = 0
    private var now: SmallPicture?
    /// All the letters of the passage that can be heard now, and since when it can't be shown.
    private var passageSpots: [Spot] = [], unseen: Date?
    /// The first picture since the page got its present look, and the text in the newest one.
    private var firstLook = 0, page: (finder: TextFinder, offset: Int, picture: SmallPicture)?
    /// Counts what `look` found out about the place of the page.
    private var changes = 0
    private var watching: Task<Void, Never>?, ticker: Timer?
    /// `begin` is how far the line has run before it gets here, through all the lines of text.
    private struct Mark { let spot: Spot, layer: CAGradientLayer, begin: CGFloat, passage: Int; var end: CGFloat { begin + abs(spot.to - spot.from) } }
    private(set) var passage = 0
    private var marks: [Mark] = [], length = 1.0, pause = 0.3, head: CGFloat = 0, target: CGFloat = 0, drawn = Date()
    /// Pictures come a little late, so while the page moves, the line goes on at the same speed.
    private var speed = 0.0, seen = Date()
    private var size = CGSize.zero, ordered = Date.distantPast

    /// Shows where it will read, until the line gets there.
    private var sign: ReadingDot?, reduceMotion = false
    /// The line comes out of the dot here, so there is no trail in front of it.
    private var root = -CGFloat.infinity

    /// `point` is the mouse in the window, from its top left.
    func start(_ source: any TextSource, at point: CGPoint? = nil, reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        stop()
        guard let source = source as? any FollowedSource else { return }
        self.source = source
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(); view.wantsLayer = true; view.layer?.masksToBounds = true
        panel.contentView = view; panel.setAccessibilityElement(false)
        self.panel = panel
        WindowText.ignored.insert(CGWindowID(max(panel.windowNumber, 0)))
        let ticker = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.draw() } }
        RunLoop.main.add(ticker, forMode: .common); self.ticker = ticker
        self.reduceMotion = reduceMotion
        if let point, let layer = view.layer { sign = ReadingDot(at: point, in: layer, reduceMotion: reduceMotion); draw() }
    }
    func stop() {
        watching?.cancel(); watching = nil; ticker?.invalidate(); ticker = nil
        source?.finish()
        panel?.orderOut(nil); panel?.close(); panel = nil; source = nil; sign = nil; root = -.infinity
        follower = PageFollower(); looks = [:]; last = nil; marks = []; passageSpots = []; unseen = nil; firstLook = 0; page = nil; passage = 0; now = nil; size = .zero; head = 0; target = 0; speed = 0
    }

    // MARK: Where the text is

    /// Like `source.look()`, and remembers where the page was at that moment.
    func look(_ source: any TextSource) async throws -> (lines: [ScreenLine], height: CGFloat) {
        guard let source = self.source else { return try await source.look() }
        let (picture, size) = try await source.capture(sharp: true)
        if let small = await Self.small(picture, size) {
            let isResized = size != self.size && self.size != .zero
            self.size = size
            follower.see(small, in: part(of: small))
            changes += 1
            var offset = follower.offset
            // Recognizing the text takes a moment. The page may move meanwhile, but this is where it was in the picture.
            let lost = follower.isLost, lines = try await source.lines(in: picture, size: size)
            if isResized || follower.isZoomed(lines) { startOver(small, lines); offset = follower.offset } else if lost ? follower.find(lines, in: small) : follower.comeBack(lines, in: small) { offset = follower.offset } else if lost {
                var then = follower
                if !then.isLost { then.see(small, in: part(of: small)) }  // found again meanwhile
                if then.isLost { follower.startAgain(small); offset = follower.offset } else { offset = then.offset }
            }
            follower.remember(lines, at: offset)
            changes += 1
            lookCount += 1
            last = (small, offset); page = (TextFinder(lines), offset, small)
            if firstLook == lookCount { settle() }
            if watching == nil { watch(source) }
            return (lines, size.height)
        }
        let lines = try await source.lines(in: picture, size: size)
        return (lines, size.height)
    }
    /// Where these spots are on the page, for a page that has scrolled by `scrolled` in the last picture.
    func placed(_ spots: [Spot], scrolled: CGFloat) -> [Spot] {
        guard let last else { return [] }
        // Only pictures with text that is still to be read, or being read, are needed. The person may scroll for as long as they like meanwhile.
        if !spots.isEmpty, looks[lookCount] == nil {
            looks[lookCount] = last
            let used = Set(marks.map(\.spot.look)), recent = Set(looks.keys.sorted().suffix(40))
            looks = looks.filter { used.contains($0.key) || recent.contains($0.key) }
        }
        return spots.map { var s = $0; s.top += CGFloat(last.offset) - scrolled; s.bottom += CGFloat(last.offset) - scrolled; s.look = lookCount; return s }
    }

    /// The person has zoomed, or made the window wider.
    private func startOver(_ small: SmallPicture, _ lines: [ScreenLine]) { if Self.isTalking { print("         line: starts over, zoomed \(follower.isZoomed(lines)), lost \(follower.isLost)") }; follower.startOver(small); firstLook = lookCount + 1 }
    /// Finds the words that are heard now by their text and puts the line there.
    @discardableResult private func settle(exactly: Bool = false) -> Bool {
        guard let page, !passageSpots.isEmpty else { return false }
        let new = page.finder.spots(for: passageSpots, exactly: exactly)
        if Self.isTalking { print("         line: looks for its text, reason \(reason), found \(new.map { "\(Int($0.top)) \(String(String.UnicodeScalarView($0.text.compactMap(Unicode.Scalar.init))))" })") }
        guard !new.isEmpty else { return false }
        lookCount += 1; looks[lookCount] = (page.picture, page.offset)
        for mark in marks { mark.layer.removeFromSuperlayer() }
        marks = []; head = 0; target = 0; root = -.infinity; isNew = true; unseen = nil
        append(new.map { var s = $0; s.top += CGFloat(page.offset); s.bottom += CGFloat(page.offset); s.look = lookCount; return s })
        return true
    }
    private var isNew = false
    private func part(of picture: SmallPicture) -> Range<Int> {
        guard let left = marks.map({ min($0.spot.from, $0.spot.to) }).min(), let right = marks.map({ max($0.spot.from, $0.spot.to) }).max() else { return 0..<picture.columns }
        return picture.columns(from: min(left, right - 240), to: max(right, left + 240))
    }
    nonisolated private static func small(_ picture: CGImage, _ size: CGSize) async -> SmallPicture? { await Task.detached(priority: .userInitiated) { SmallPicture(picture, size: size) }.value }

    private func watch(_ source: any FollowedSource) {
        watching = Task { [weak self] in
            var searched = Date.distantPast, moved = Date(), before = 0
            while !Task.isCancelled {
                // Pages stand still most of the time. Then a few pictures in a second are enough.
                try? await Task.sleep(for: .milliseconds(Date().timeIntervalSince(moved) < 1.5 ? 4 : 40))
                guard let self, !Task.isCancelled else { return }
                let taken = Date()
                let shot: (picture: CGImage, size: CGSize)?
                do { shot = panel?.isVisible == true && sign?.isLeap != false || !marks.isEmpty ? try await source.capture(sharp: false) : nil } catch is Permissions.ScreenNotAllowed {
                    if !Task.isCancelled { stop() }  // without pictures, nobody knows where the text is
                    return
                } catch { shot = nil }
                guard let (picture, size) = shot, let small = await Self.small(picture, size), !Task.isCancelled else { try? await Task.sleep(for: .milliseconds(200)); continue }
                let isResized = size != self.size
                if isResized { if Date().timeIntervalSince(searched) > 0.6 { searched = Date(); _ = try? await look(source); moved = Date() }; continue }
                let part = part(of: small), old = follower, known = changes
                let new = await Task.detached(priority: .userInitiated) { var new = old; new.see(small, in: part); return new }.value
                guard changes == known else { continue }  // `look` knows better
                follower = new.keeping(follower)
                now = small
                let way = Double(follower.offset - before), time = taken.timeIntervalSince(seen)
                speed = follower.isLost || time > 0.2 || abs(way) < 2 ? 0 : way / max(time, 0.01)
                seen = taken
                // Lost, or on another part of the page than the line, and still moving.
                let isAway = marks.last.map { abs($0.spot.bottom - CGFloat(self.follower.offset)) > 5000 } ?? false && Date().timeIntervalSince(moved) < 1.5
                // The word should be in sight, but the text there is not the same as before.
                let isOld = !passageSpots.isEmpty && (marks.last { $0.passage == self.passage }?.spot.look ?? 0) < firstLook  // from before the zoom
                if isOld || place.map({ $0 > 0 && ($0 < size.height || self.follower.isLost) }) ?? false, isOld || !(marks.last { $0.passage == self.passage && $0.begin <= self.head }.map { self.isSeen($0.spot) } ?? false) { unseen = unseen ?? Date() } else { unseen = nil }
                let isOff = unseen.map { Date().timeIntervalSince($0) > 0.5 } ?? false
                if follower.isLost || isAway || isOff, Date().timeIntervalSince(searched) > (isOff && !follower.isLost ? 1.2 : 0.6) {
                    searched = Date()
                    let known = changes
                    if let (picture, size) = try? await source.capture(sharp: true), let small = await Self.small(picture, size), let lines = try? await source.lines(in: picture, size: size), size == self.size {
                        guard changes == known else { continue }  // `look` was faster
                        changes += 1
                        if follower.isZoomed(lines) { startOver(small, lines) } else if follower.isLost ? !follower.find(lines, in: small) : !follower.comeBack(lines, in: small) {
                            // Only if the text that is heard now is really there. Otherwise the person is just somewhere else.
                            if follower.isLost, !TextFinder(lines).spots(for: passageSpots).isEmpty { startOver(small, lines) }
                        }
                        if !follower.isLost {
                            var then = follower
                            then.see(small, in: self.part(of: small))
                            if !then.isLost {
                                page = (TextFinder(lines), then.offset, small)
                                if firstLook > lookCount { if !settle() { lookCount += 1 } } else if isOff { settle(exactly: !isOld) }
                                follower.remember(lines, at: then.offset)
                            }
                        }
                    }
                }
                if follower.offset != before || follower.isLost { before = follower.offset; moved = Date() }
                onFollow(follower)
            }
        }
    }

    /// Where the word is in the window that can be heard now. Infinite if it's out of sight, nil if nobody knows.
    var place: CGFloat? {
        guard source != nil, let mark = marks.last(where: { $0.passage == passage && $0.begin <= head }) ?? marks.first(where: { $0.passage == passage }) else { return nil }
        return follower.isLost ? .infinity : mark.spot.bottom - CGFloat(follower.offset)
    }
    /// Of the window.
    var height: CGFloat { size.height }
    /// Seconds until the passage is over.
    var left: Double { length - time() }
    /// For checks: whether the line can be seen now.
    var isShown: Bool { panel?.isVisible == true && marks.contains { $0.layer.opacity > 0.3 } }
    static var isTalking = false
    /// For checks: why it can't be seen.
    var reason: String {
        if follower.isLost { return "lost" }
        guard panel?.isVisible == true else { let w = source.flatMap { Self.window($0.id) }; return "no panel, window \(w?.isVisible ?? false), same size \(w?.frame.size == size), \(marks.count) marks" }
        guard let mark = marks.last(where: { $0.passage == passage && $0.begin <= head }) else { return marks.contains { $0.passage == passage } ? "not begun" : "no marks" }
        if looks[mark.spot.look] == nil { return "forgotten" }
        return isSeen(mark.spot) ? "faded" : "covered, \(Int(mark.spot.bottom) - follower.offset)"
    }
    /// Changes when the page moves.
    var offset: Int { follower.offset }

    // MARK: Drawing

    /// How much of a passage the line has passed. The voice stops for a moment after it, but the line only slows down and glides over into the next one.
    nonisolated static func progress(at time: Double, seconds: Double, pause: Double) -> Double {
        let slow = min(max(pause * 1.3, 0.5), seconds * 0.6), way = time - (seconds - slow)
        guard way > 0 else { return max(time, 0) / seconds }
        let x = min(way / (slow + pause), 1), a = min((slow + pause) / slow, 2)
        return (seconds - slow + slow * (a * x + (1 - a) * x * x)) / seconds
    }
    /// Someone jumped to another place in this passage. The line is there at once, it doesn't run through all the words in between.
    func jumped() { target = marks.first { $0.passage == passage }?.begin ?? 0; root = -.infinity; isNew = true; sign?.land() }
    /// Someone skips. The line becomes the dot, which waits here until the voice is ready at the new place.
    func leap(back: Bool) {
        guard !reduceMotion, let layer = panel?.contentView?.layer, let source, let frame = Self.window(source.id)?.frame, sign?.stay() != true else { return }
        let offset = CGFloat(follower.offset)
        if let old = sign, old.phase == .flying {  // on its way: it turns around
            old.remove(); sign = ReadingDot(leapFrom: old.place, back: back, length: 0, way: 1, offset: offset, in: layer)
            return draw()
        }
        sign?.remove(); sign = nil
        // Without a line in sight, there is nothing that could leap.
        guard panel?.isVisible == true, !follower.isLost, let (mark, place) = headPlace(offset), place.y > 0, place.y < frame.height else { return }
        sign = ReadingDot(leapFrom: place, back: back, length: max(min(head - mark.begin, Self.trail), 1), way: mark.spot.to < mark.spot.from ? -1 : 1, offset: offset, in: layer)
        draw()
    }
    /// Where this text begins in the window now. Nil if nobody knows.
    func place(of spots: [Spot]) -> CGFloat? { source == nil || follower.isLost ? nil : spots.first.map { $0.bottom - CGFloat(follower.offset) } }
    /// The passage that was being read begins once more.
    func again() { marks.forEach { $0.layer.removeFromSuperlayer() }; marks = []; passageSpots = []; unseen = nil; head = 0; target = 0; root = -.infinity; isNew = true }
    /// The passage that begins now takes `seconds`, and then there is a pause.
    func read(_ spots: [Spot], seconds: Double, pause: Double = 0.3) {
        guard panel != nil else { return }
        sign?.land()
        length = max(seconds, 0.1); self.pause = pause; passage += 1; passageSpots = spots; unseen = nil
        if let look = spots.first?.look, look < firstLook, settle() { return }
        append(spots)
    }
    private func append(_ spots: [Spot]) {
        guard let root = panel?.contentView?.layer else { return }
        var begin = max(target, marks.last?.end ?? 0)
        for spot in Self.joined(spots, after: marks.last?.spot) {
            let layer = CAGradientLayer()
            layer.startPoint = CGPoint(x: spot.to < spot.from ? 1 : 0, y: 0.5); layer.endPoint = CGPoint(x: 1 - layer.startPoint.x, y: 0.5)
            layer.cornerRadius = Self.height / 2; layer.opacity = 0
            root.addSublayer(layer)
            marks.append(Mark(spot: spot, layer: layer, begin: begin, passage: passage))
            begin = marks.last!.end
        }
    }
    /// Between two sentences in the same line of text, the line goes on without a gap. In front of the next column, it stops.
    nonisolated static func joined(_ spots: [Spot], after last: Spot?) -> [Spot] {
        var last = last
        return spots.map { spot in
            var new = spot
            if let last {
                let height = last.bottom - last.top, left = last.to < last.from, gap = left ? last.to - spot.from : spot.from - last.to
                if (spot.to < spot.from) == left, abs(spot.bottom - last.bottom) < height * 0.4, gap > -height * 0.5, gap < height * 2 { new.from = last.to; new.bottom = last.bottom }
            }
            last = new
            return new
        }
    }
    /// How strong the line is at two places, with its head at `head`.
    nonisolated static func strength(from a: CGFloat, to b: CGFloat, head: CGFloat) -> (CGFloat, CGFloat) { (max(0, 1 - (head - a) / trail), max(0, 1 - (head - b) / trail)) }

    private func draw() {
        guard let panel, let source else { return }
        let window = Self.window(source.id), isLine = window.map { $0.frame.size == size || size == .zero } ?? false && !follower.isLost && !marks.isEmpty
        guard let window, window.isVisible, isLine || sign != nil else {
            if panel.isVisible, marks.isEmpty || !(window?.isVisible ?? false) { panel.orderOut(nil) }
            for mark in marks { mark.layer.opacity = 0 }
            return
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = NSRect(x: window.frame.minX, y: top - window.frame.maxY, width: window.frame.width, height: window.frame.height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        // Directly above the window, so that whatever covers the text also covers the line.
        if !panel.isVisible || Date().timeIntervalSince(ordered) > 0.25 { panel.level = NSWindow.Level(window.level); panel.order(.above, relativeTo: Int(source.id)); ordered = Date() }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        var place: CGPoint?
        let holds = sign?.isHolding == true
        if isLine { place = drawLine(frame.height, isHidden: holds) } else { for mark in marks { mark.layer.opacity = 0 } }
        guard let sign else { return }
        if !sign.draw(in: frame.size, offset: follower.isLost ? nil : CGFloat(follower.offset), target: place) { self.sign = nil }
        if holds, !sign.isHolding { root = head }  // from now on the line runs, and quickly gets to the word that is heard
    }
    /// The place of its head from the top left, if it can be seen. While it is hidden, it doesn't move.
    private func drawLine(_ height: CGFloat, isHidden: Bool) -> CGPoint? {
        let current = marks.filter { $0.passage == passage }
        for (mark, share) in zip(current, Spot.said(current.map(\.spot), at: Self.progress(at: time(), seconds: length, pause: pause))) where share > 0 { target = max(target, mark.begin + (mark.end - mark.begin) * share) }
        if isNew { head = target; isNew = false }  // it was somewhere else before
        // No sudden changes of speed.
        if !isHidden { head += (target - head) * (1 - exp(-min(Date().timeIntervalSince(drawn), 0.2) / 0.1)) }; drawn = Date()
        let offset = CGFloat(follower.offset) + speed * min(Date().timeIntervalSince(seen), 0.06)
        // Nobody reads while the page flies past.
        let calm = Float(min(max(1.6 - abs(speed) / 700, 0), 1))
        for mark in marks {
            let tail = max(mark.begin, head - Self.trail, root), front = min(mark.end, head)
            guard !isHidden, front > tail, isSeen(mark.spot) else { mark.layer.opacity = 0; continue }
            let way: CGFloat = mark.spot.to < mark.spot.from ? -1 : 1, a = mark.spot.from + (tail - mark.begin) * way, b = mark.spot.from + (front - mark.begin) * way
            mark.layer.frame = CGRect(x: min(a, b), y: height - (mark.spot.bottom - offset - 1) - Self.height, width: abs(b - a), height: Self.height)
            let strength = Self.strength(from: tail, to: front, head: head)
            mark.layer.colors = [Self.color.withAlphaComponent(strength.0).cgColor, Self.color.withAlphaComponent(strength.1).cgColor]
            // Only its head is round, so that two parts look like one line.
            mark.layer.maskedCorners = front < head && marks.contains { $0.begin == mark.end && $0.spot.from == mark.spot.to && $0.spot.bottom == mark.spot.bottom } ? [] : way > 0 ? [.layerMaxXMinYCorner, .layerMaxXMaxYCorner] : [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            mark.layer.opacity = calm
        }
        marks.removeAll { mark in
            guard mark.passage < passage, mark.end < head - Self.trail else { return false }
            mark.layer.removeFromSuperlayer(); return true
        }
        return headPlace(offset)?.1
    }
    private func headPlace(_ offset: CGFloat) -> (Mark, CGPoint)? {
        guard let mark = marks.last(where: { $0.passage == passage && $0.begin <= head }) ?? marks.first(where: { $0.passage == passage }), isSeen(mark.spot) else { return nil }
        return (mark, CGPoint(x: mark.spot.from + (min(max(head, mark.begin), mark.end) - mark.begin) * (mark.spot.to < mark.spot.from ? -1 : 1), y: mark.spot.bottom - offset - 1 + Self.height / 2))
    }
    /// Menus that stay at the top of a page, or anything else, may cover the text.
    private func isSeen(_ spot: Spot) -> Bool {
        guard let now, let look = looks[spot.look] else { return looks[spot.look] != nil }
        let rows = Int(spot.top) - look.offset..<max(Int(spot.bottom), Int(spot.top) + 1) - look.offset
        return now.shows(rows, now.columns(from: spot.from, to: spot.to), of: look.picture, movedBy: follower.offset - look.offset)
    }

    private static func window(_ id: CGWindowID) -> (frame: CGRect, level: Int, isVisible: Bool)? {
        guard let window = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first, let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return (frame, window[kCGWindowLayer as String] as? Int ?? 0, window[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
}
private extension PageFollower {
    /// Takes over the lines that were recognized while this one was looking.
    func keeping(_ other: PageFollower) -> PageFollower { var new = self; new.known = other.known; new.heights = other.heights; new.widths = other.widths; new.fixed = other.fixed; return new }
}
