import AppKit
import Combine
import SwiftUI

/// What the bar shows. It follows the controller, but only changes once the window has room for the new size.
@MainActor
final class BarStage: ObservableObject {
    @Published var phase: DictationController.Phase
    @Published var output: Output
    /// The pill is where the emojis were.
    @Published var isCovered = false
    @Published var jump: Jump?
    /// An emoji was taken, and the bar gets small around it. `isGone`: and then fades out.
    @Published var taken: Int?
    @Published var isGone = false
    /// The mouse is on the small pill, which shows what it can do.
    @Published var isOver = false
    /// Tells the window that the mouse moves on the small pill.
    var mouseMoved: () -> Void = {}
    /// The small pill has been open for a moment, so that a click means what it hits.
    var isSettled = false
    init(_ phase: DictationController.Phase, _ output: Output = Output()) { self.phase = phase; self.output = output }
}

public struct BarView: View {
    @ObservedObject private var stage: BarStage
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    var openSettings: () -> Void
    public init(controller: DictationController, openSettings: @escaping () -> Void = {}) {
        self.init(controller: controller, stage: BarStage(controller.phase, controller.output), openSettings: openSettings)
    }
    init(controller: DictationController, stage: BarStage, openSettings: @escaping () -> Void) {
        self.stage = stage; self.controller = controller; settings = controller.settings; self.openSettings = openSettings
    }

    /// The pill, below it the emojis, and above it the row of languages if it is open.
    static func size(for phase: DictationController.Phase, output: Output = Output(), isCovered: Bool = false, jumps: Bool = false, isOver: Bool = false) -> CGSize {
        if phase == .idle, isOver { return CGSize(width: SmallPill.size.width + 6, height: 32) }
        let pill = pillSize(for: phase, output: output)
        if case .reading = phase {
            let width = pill.width + (jumps ? JumpBubble.room : 0)
            return isOpen(phase, output) ? CGSize(width: max(width, LanguageRow.width(output) + 6), height: pill.height + LanguageRow.height + 4) : CGSize(width: width, height: pill.height)
        }
        guard case .recording = phase else { return pill }
        return CGSize(width: max(pill.width, isCovered ? 0 : EmojiRow.width + 6, output.isOpen ? LanguageRow.width(output) + 6 : 0), height: pill.height + (isCovered ? 0 : EmojiRow.height) + (output.isOpen ? LanguageRow.height + 4 : 0))
    }
    /// The part of the pill without buttons, from its bottom left corner.
    static func wave(for phase: DictationController.Phase, output: Output) -> CGRect {
        guard case .recording(let free) = phase else { return .zero }
        let size = pillSize(for: phase, output: output), button: CGFloat = free ? 44 : 3
        let left = button + (output.isOn ? LanguageTag.width(output) + (free ? 0 : edge) : 0), right = button + WaitingEmojis.width(output.waiting)
        return CGRect(x: left, y: 3, width: max(size.width - left - right, 0), height: size.height - 6)
    }
    static func pillSize(for phase: DictationController.Phase, output: Output = Output()) -> CGSize {
        switch phase {
        case .idle: return CGSize(width: 72, height: 32)
        case .recording(let free) where output.isDeaf: return CGSize(width: fit(Self.noSound, (free ? 92 : 32) + LanguageTag.width(output) + WaitingEmojis.width(output.waiting), atLeast: 190), height: 44)
        case .recording(let free): return CGSize(width: (free ? 190 : 130 + (output.isOn ? Self.edge : 0)) + LanguageTag.width(output) + WaitingEmojis.width(output.waiting), height: 44)
        case .working: return CGSize(width: 130, height: 44)
        case .emojis: return CGSize(width: EmojiBar.size.width + 6, height: EmojiBar.size.height + 6)
        case .patience(let text): return CGSize(width: fit(text, 74, atLeast: 200), height: 44)
        case .translated(_, _, open: false): return CGSize(width: 72, height: 32)
        case .translated(let language, let own, _): return CGSize(width: LanguageTag.width(own ? String(localized: "My own words") : Translation.name(language)) + LanguageTag.width(own ? Translation.name(language) : String(localized: "Use my words")) + 82, height: 44)
        case .preparing: return CGSize(width: fit(Self.preparing, 60, atLeast: 270), height: 44)
        case .screenNotAllowed: return CGSize(width: fit(Self.noScreen, 60, atLeast: 200) + LanguageTag.width(Self.allow), height: 44)
        case .unwritten: return CGSize(width: fit(Self.unwritten, 60, atLeast: 200) + LanguageTag.width(Self.again), height: 44)
        case .message(let text): return CGSize(width: fit(text, 40, atLeast: 400), height: 44)
        case .pasteYourself(let text): return CGSize(width: fit(text, 172, atLeast: 392), height: 44)
        case .reading(let state): return CGSize(width: state == .waitingForScroll ? fit(Self.scrollDown, 100, atLeast: 262) : 170 + (Self.shows(output, state) ? LanguageTag.width(output) : 0), height: 44)
        }
    }

    private static func shows(_ output: Output, _ state: ReadingState) -> Bool { output.isOn && (state == .reading || state == .paused) }
    /// The row of languages is above the pill.
    static func isOpen(_ phase: DictationController.Phase, _ output: Output) -> Bool {
        switch phase { case .recording: output.isOpen; case .reading(let state): output.isOpen && shows(output, state); default: false }
    }
    /// The round end of the pill needs more room next to something with corners.
    private static let edge: CGFloat = 7
    static var preparing: String { String(localized: "SayPill is getting ready. This can take a minute.") }
    private static var noSound: String { String(localized: "No sound from the microphone") }
    private static var noScreen: String { String(localized: "SayPill isn’t allowed to see the screen") }
    private static var allow: String { String(localized: "Allow…") }
    private static var unwritten: String { String(localized: "That didn’t work. Your recording is still here.") }
    private static var again: String { String(localized: "Try Again") }
    private static var scrollDown: String { String(localized: "Scroll down to hear more") }
    /// Other languages need more room. `rest` is what stands next to the text.
    private static func fit(_ text: String, _ rest: CGFloat, atLeast: CGFloat) -> CGFloat {
        min(max(((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium)]).width + rest).rounded(.up), atLeast), 620)
    }

    /// One pill for everything, so it can grow and shrink between states.
    public var body: some View {
        let idle = stage.phase == .idle, isOver = idle && stage.isOver, small = isSmall, whole = Self.size(for: stage.phase, output: stage.output, isCovered: stage.isCovered, jumps: stage.jump != nil, isOver: isOver), size = isOver ? whole : Self.pillSize(for: stage.phase, output: stage.output)
        let isTaking = stage.phase == .emojis && stage.taken != nil, aside = isTaking ? EmojiBar.middle(stage.taken ?? 0) - EmojiBar.size.width / 2 : 0
        let pill = isTaking ? CGSize(width: EmojiBar.circle, height: EmojiBar.circle) : isOver ? SmallPill.size : idle ? CGSize(width: 42, height: 9) : small ? CGSize(width: 42, height: 20) : CGSize(width: size.width - 6, height: size.height - 6)
        VStack(spacing: 0) {
        if Self.isOpen(stage.phase, stage.output) { Group { if let offer = stage.output.offer { VoiceOffer(controller: controller, voice: offer) } else { LanguageRow(controller: controller, output: stage.output) } }.padding(.bottom, 4).transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity)) }
        ZStack(alignment: .bottom) {
            ZStack {
                Capsule().fill(idle && !isOver ? Color(white: 0.5).opacity(0.22) : .black.opacity(0.92))  // grey stays see-through on dark backgrounds too
                content.frame(width: size.width - 6, height: size.height - 6).transition(.opacity)
                    .opacity(isTaking ? 0 : 1).animation(isTaking ? .easeOut(duration: 0.12) : nil, value: isTaking).offset(x: -aside)
            }
            .frame(width: pill.width, height: pill.height)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(idle && !isOver ? 0.14 : 0.22), lineWidth: 1))
            .overlay { ZStack { if let jump = stage.jump, isReading {
                JumpBubble(jump: jump).id(jump.isBack).transition(.scale(scale: 0.6, anchor: jump.isBack ? .trailing : .leading).combined(with: .opacity))
                    .offset(x: (jump.isBack ? -1 : 1) * (pill.width / 2 + JumpBubble.gap + JumpBubble.size.width / 2))
            } }.environment(\.layoutDirection, .leftToRight) }  // the right arrow key is on the right in Arabic too
            .padding(.bottom, (size.height - pill.height) / 2).offset(x: aside).opacity(stage.isGone ? 0 : 1)
            if idle {
                Button(action: controller.barClicked) { Color.clear.frame(width: size.width, height: size.height).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Start dictation")
                    .onContinuousHover { if case .active = $0 { stage.mouseMoved() } }
                if isOver {
                    SmallPill(controller: controller, isSettled: { stage.isSettled }).frame(width: pill.width, height: pill.height).clipShape(Capsule())
                        .padding(.bottom, (size.height - pill.height) / 2).transition(.opacity)
                }
            }
            if small { Button(action: controller.openPill) { Color.clear.frame(width: size.width, height: size.height).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Use my words") }
        }
        .contentShape(Rectangle()).onContinuousHover { if case .active = $0 { controller.pointer(over: true) } else { controller.pointer(over: false) } }
        .zIndex(1)
        // The pill has 3 points of air around it, so the gap is as small as the one above.
        if isRecording, !stage.isCovered { EmojiRow(controller: controller).transition(EmojiRow.shrink) }
        }
        .contextMenu {
            ListenPicker(controller: controller)
            Divider()
            Button(settings.showBar ? "Hide When Not in Use" : "Always Show") { settings.showBar.toggle() }
            Button("Settings…", action: openSettings)
        }
        .frame(minWidth: whole.width, maxWidth: .infinity, minHeight: whole.height, maxHeight: .infinity, alignment: .bottom)
    }

    private var isRecording: Bool { if case .recording = stage.phase { true } else { false } }
    private var isReading: Bool { if case .reading = stage.phase { true } else { false } }
    private var isSmall: Bool { if case .translated(_, _, open: false) = stage.phase { true } else { false } }

    @ViewBuilder private var content: some View {
        switch stage.phase {
        case .idle:
            Color.clear
        case .recording(let free):
            pill {
                if free { round("xmark", .white.opacity(0.18), String(localized: "Discard"), controller.cancelClicked) }
                if stage.output.isOn { LanguageTag(output: stage.output, action: controller.toggleLanguages).onHover { controller.pointer(overKey: $0) }.padding(.leading, free ? 0 : Self.edge) }
                if stage.output.isDeaf { label(Self.noSound).frame(maxWidth: .infinity) } else { Waveform(meter: controller.meter).frame(maxWidth: .infinity) }
                if !stage.output.waiting.isEmpty { WaitingEmojis(emojis: stage.output.waiting, action: controller.takeEmojiBack) }
                if free { round("checkmark", .white, String(localized: "Stop and insert"), controller.barClicked) }
            }
        case .working:
            pill { Dots() }
        case .emojis:
            EmojiBar(controller: controller)
        case .patience(let text):
            pill { Dots(name: text).padding(.leading, 8); label(text) }
        case .translated(_, let own, open: false):
            Image(systemName: own ? "arrow.uturn.forward" : "arrow.uturn.backward").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
        case .translated(let language, let own, _):
            pill {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.8)).padding(.leading, 8).accessibilityHidden(true)
                label(own ? String(localized: "My own words") : Translation.name(language)).fixedSize()
                Spacer(minLength: 0)
                Button(action: controller.swapWords) { LanguageTag.text(own ? Translation.name(language) : String(localized: "Use my words"), on: own) }.buttonStyle(.plain)
                round("xmark", .white.opacity(0.18), String(localized: "Close"), controller.dismissNotice)
            }
        case .preparing:
            pill { ProgressView().controlSize(.small).colorScheme(.dark); label(Self.preparing) }
        case .message(let text):
            pill { label(text) }
        case .screenNotAllowed:
            pill {
                label(Self.noScreen).padding(.leading, 8).contentShape(Rectangle()).onTapGesture(perform: controller.allowScreen)
                Spacer(minLength: 0)
                Button(action: controller.allowScreen) { LanguageTag.text(Self.allow, on: true) }.buttonStyle(.plain)
                round("xmark", .white.opacity(0.18), String(localized: "Close"), controller.dismissNotice)
            }
        case .unwritten:
            pill {
                label(Self.unwritten).padding(.leading, 8)
                Spacer(minLength: 0)
                Button(action: controller.tryAgain) { LanguageTag.text(Self.again, on: true) }.buttonStyle(.plain)
                round("xmark", .white.opacity(0.18), String(localized: "Discard"), controller.giveUpUnwritten)
            }
        case .reading(let state):
            pill {
                round("xmark", .white.opacity(0.18), String(localized: "Stop reading"), controller.reader.stop)
                if Self.shows(stage.output, state) { LanguageTag(output: stage.output, action: controller.toggleLanguages).onHover { controller.pointer(overKey: $0) } }
                switch state {
                case .paused: label(String(localized: "Paused")).frame(maxWidth: .infinity)
                case .waitingForScroll: label(Self.scrollDown).frame(maxWidth: .infinity)
                case .reading: Waveform(meter: controller.meter, name: String(localized: "Reading your screen")).frame(maxWidth: .infinity)
                default: Dots(name: String(localized: "Getting ready to read")).frame(maxWidth: .infinity)
                }
                switch state {
                case .reading: round("pause.fill", .white, String(localized: "Pause"), controller.reader.togglePause)
                case .paused: round("play.fill", .white, String(localized: "Continue reading"), controller.reader.togglePause)
                default: Image(systemName: "speaker.wave.2.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8)).padding(.trailing, 6).accessibilityHidden(true)
                }
            }
        case .pasteYourself(let text):
            pill {
                Image(systemName: "doc.on.clipboard").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8)).padding(.leading, 6)
                label(text)
                HStack(spacing: 3) { keycap("⌘"); keycap("V") }.environment(\.layoutDirection, .leftToRight).accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "Command V"))
                Spacer(minLength: 0)
                Countdown(ends: controller.noticeEnds, total: DictationController.pasteNoteSeconds) { round("xmark", .white.opacity(0.18), String(localized: "Close"), controller.dismissNotice) }
            }
        }
    }

    private func pill<C: View>(@ViewBuilder _ inner: () -> C) -> some View {
        HStack(spacing: 8, content: inner).padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
    }
    private func keycap(_ key: String) -> some View {
        Text(key).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(width: 21, height: 21)
            .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.22)))
    }
    /// The way out is grey and on the left. What people want most is white and on the right.
    private func round(_ icon: String, _ fill: Color, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BarView.circle(icon, fill)
                .frame(width: 38, height: 38).contentShape(Rectangle())  // clicks next to the circle count too
        }.buttonStyle(.plain).padding(-6).accessibilityLabel(name).help(name)
    }
}

extension BarView {
    static func circle(_ icon: String, _ fill: Color) -> some View {
        Image(systemName: icon).font(.system(size: fill == .white ? 11 : 10, weight: .bold)).foregroundStyle(fill == .white ? .black : .white).frame(width: 26, height: 26).background(Circle().fill(fill))
    }
}

/// Seconds left, and a ring around the button that runs down with them.
struct Countdown<B: View>: View {
    let ends: Date, total: Double
    @ViewBuilder let button: B

    static func left(until ends: Date, at now: Date, total: Double) -> (seconds: Int, share: Double) {
        let left = min(max(ends.timeIntervalSince(now), 0), total)
        return (max(1, Int(left.rounded(.up))), left / total)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { time in
            let left = Self.left(until: ends, at: time.date, total: total)
            HStack(spacing: 7) {
                Text(verbatim: "\(left.seconds)").font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                    .accessibilityLabel("Time left: \(Duration.seconds(left.seconds).formatted(.units(allowed: [.seconds], width: .wide)))")
                button.overlay {
                    Circle().trim(from: 0, to: left.share).stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(1).allowsHitTesting(false)
                }
            }
        }
    }
}

struct Waveform: View {
    @ObservedObject var meter: LevelMeter
    var name = String(localized: "Listening")
    var body: some View {
        HStack(spacing: 3) {
            ForEach(meter.levels.indices, id: \.self) { i in
                Capsule().fill(.white).frame(width: 3, height: 3 + 16 * CGFloat(meter.levels[i]))
            }
        }.animation(.linear(duration: 0.08), value: meter.levels).accessibilityLabel(name)
    }
}

private struct Dots: View {
    var name = String(localized: "Writing…")
    var body: some View {
        TimelineView(.animation) { time in
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = sin(time.date.timeIntervalSinceReferenceDate * 7 - Double(i) * 0.9)
                    Circle().fill(.white).frame(width: 6, height: 6).opacity(0.35 + 0.65 * max(0, wave))
                }
            }
        }.accessibilityLabel(name)
    }
}

final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Floats above everything on every space and never takes keyboard focus.
@MainActor
final class BarPanel {
    let panel: NSPanel
    private let controller: DictationController
    private var bag = Set<AnyCancellable>()
    private var screen: NSScreen?
    private let stage: BarStage
    private(set) var emojis: EmojiPanel!, rising: RisingPanel!
    private var room = CGSize.zero
    private var changes = 0
    private static let duration = 0.22, slide = 0.36
    /// Whether the pill is over the emojis. Only while someone dictates.
    private(set) var cover: EmojiCover?
    private var watch: Task<Void, Never>?
    /// The mouse is on the small pill. macOS doesn't always say that it has left, so this looks.
    private var isOver = false, overWatch: Task<Void, Never>?
    /// Where the mouse was when the pill got small. One that only lies there doesn't open it.
    private var still: CGPoint?
    /// Until then, a click anywhere starts to dictate, for those who click the pill without looking.
    static let settles = 0.3
    private static let leaves = 0.15
    var coverAfter = EmojiCover.atFirst
    /// People who turned on "Reduce motion" see the new size at once.
    var reduceMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(controller: DictationController, stage: BarStage? = nil, openSettings: @escaping () -> Void) {
        self.controller = controller
        let stage = stage ?? BarStage(.idle)
        self.stage = stage
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.becomesKeyOnlyIfNeeded = true
        stage.mouseMoved = { [weak self] in self?.mouseMoved() }
        let view = FirstClickView(rootView: BarView(controller: controller, stage: stage, openSettings: openSettings))
        view.sizingOptions = []
        panel.contentView = view
        controller.spotInBar = { [weak panel] n in panel.map { CGPoint(x: $0.frame.midX - EmojiBar.size.width / 2 + EmojiBar.middle(n), y: $0.frame.minY + 3 + EmojiBar.size.height / 2) } }
        emojis = EmojiPanel(controller: controller, above: panel)
        rising = RisingPanel(controller: controller) { [weak self] in self?.reduceMotion() ?? true }
        // @Published announces a change before it happens. Resizing at that moment would draw the old state, so wait for the new one.
        controller.$phase.combineLatest(controller.$output, controller.$jump).removeDuplicates { $0 == $1 }.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }.store(in: &bag)
        controller.settings.$showBar.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.screen = nil; self?.refresh() }.store(in: &bag)
    }

    private func mouseMoved() {
        guard !isOver, controller.phase == .idle, stage.phase == .idle, stage.taken == nil, !stage.isGone else { return }
        let mouse = controller.mouse()
        if let still, hypot(mouse.x - still.x, mouse.y - still.y) <= 3 { return }
        still = nil; isOver = true; stage.isSettled = false
        controller.settings.emojis.settle()
        refresh()
        overWatch = Task { [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            var left: TimeInterval?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self else { return }
                let now = ProcessInfo.processInfo.systemUptime, pill = SmallPill.size
                if now - start >= Self.settles { stage.isSettled = true }
                if CGRect(x: panel.frame.midX - pill.width / 2, y: panel.frame.minY, width: pill.width, height: 32).insetBy(dx: -4, dy: -3).contains(controller.mouse()) { left = nil; continue }
                if left == nil { left = now }
                if now - left! >= Self.leaves { isOver = false; overWatch = nil; refresh(); return }
            }
        }
    }

    /// Looks where the mouse is instead of waiting for macOS to tell, because the pill also moves under a mouse that lies still.
    private func watchMouse(_ phase: DictationController.Phase) {
        guard case .recording = phase else { watch?.cancel(); watch = nil; cover = nil; return }
        guard watch == nil else { return }
        cover = EmojiCover(at: ProcessInfo.processInfo.systemUptime, mouse: controller.mouse(), atFirst: coverAfter)
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self else { return }
                if lookAtMouse() { refresh() }
            }
        }
    }
    /// True if the pill has to move.
    @discardableResult private func lookAtMouse() -> Bool {
        guard var next = cover else { return false }
        let mouse = controller.mouse(), pill = BarView.pillSize(for: controller.phase, output: controller.output), corner = CGPoint(x: panel.frame.midX - pill.width / 2, y: panel.frame.minY)
        let all = CGRect(x: panel.frame.midX - max(pill.width, EmojiRow.width) / 2, y: corner.y, width: max(pill.width, EmojiRow.width), height: pill.height + EmojiRow.height)
        next.update(at: ProcessInfo.processInfo.systemUptime, mouse: mouse, isOver: all.contains(mouse), isOnWave: BarView.wave(for: controller.phase, output: controller.output).offsetBy(dx: corner.x, dy: corner.y).contains(mouse), picksEmojis: controller.picksEmojis, isNamed: controller.output.isNamed, isBusy: controller.output.isOpen)
        defer { cover = next }
        return next.isCovered != cover?.isCovered
    }

    /// Looks at the mouse first, so that the translation button and the emojis get small in one movement.
    private func refresh() { watchMouse(controller.phase); lookAtMouse(); update(controller.phase, controller.output) }

    /// The window first grows to fit both sizes, then the pill animates inside it, then the window shrinks to fit.
    private func update(_ phase: DictationController.Phase, _ output: Output) {
        if phase != .idle { overWatch?.cancel(); overWatch = nil; isOver = false } else if stage.phase != .idle, stage.taken == nil { still = controller.mouse() }
        if phase == .idle, stage.phase == .emojis, !reduceMotion() {
            if stage.taken != nil { return }  // on its way out
            if let taken = controller.takenEmoji { return leave(with: taken) }
        }
        if stage.taken != nil || stage.isGone { stage.taken = nil; stage.isGone = false }
        let hide = phase == .idle && !controller.settings.showBar
        if hide, !panel.isVisible { return }
        if screen == nil || phase == .recording(handsFree: false) && stage.phase != phase {
            screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        }
        let isCovered = cover?.isCovered ?? false, slides = isCovered != stage.isCovered && stage.phase == phase, duration = slides ? Self.slide : Self.duration
        let size = BarView.size(for: phase, output: output, isCovered: isCovered, jumps: controller.jump != nil, isOver: isOver)
        changes += 1
        let mine = changes, jump = controller.jump, animated = (phase != stage.phase || output != stage.output || isCovered != stage.isCovered || jump != stage.jump || isOver != stage.isOver) && !reduceMotion()
        place(CGSize(width: max(size.width, room.width), height: max(size.height, room.height)))
        if !hide { panel.orderFrontRegardless() }
        withAnimation(animated ? .smooth(duration: duration) : nil) { stage.phase = phase; stage.output = output; stage.isCovered = isCovered; stage.jump = jump; stage.isOver = isOver }
        Task {
            if animated { try? await Task.sleep(for: .seconds(duration + 0.05)) }
            guard mine == changes else { return }
            place(size)
            if hide { panel.orderOut(nil) }
        }
    }

    private static let fades = 0.22
    /// The bar shrinks into the emoji that was taken and fades out while the emoji rises. Then the small pill comes back, if it is always shown.
    private func leave(with taken: Int) {
        changes += 1
        let mine = changes
        withAnimation(.smooth(duration: EmojiShrink.seconds)) { stage.taken = taken }
        Task {
            try? await Task.sleep(for: .seconds(EmojiShrink.seconds - 0.08)); guard mine == changes else { return }
            withAnimation(.easeOut(duration: Self.fades)) { stage.isGone = true }
            try? await Task.sleep(for: .seconds(Self.fades + 0.1)); guard mine == changes else { return }
            stage.phase = .idle; stage.output = controller.output; stage.taken = nil
            place(BarView.size(for: .idle))
            guard controller.settings.showBar else { panel.orderOut(nil); stage.isGone = false; return }
            try? await Task.sleep(for: .milliseconds(30)); guard mine == changes else { return }
            withAnimation(.easeOut(duration: 0.25)) { stage.isGone = false }
        }
    }

    private func place(_ size: CGSize) {
        guard let area = screen?.visibleFrame else { return }
        room = size
        panel.setFrame(NSRect(x: (area.midX - size.width / 2).rounded(), y: area.minY + 8, width: size.width, height: size.height), display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
    }
}
