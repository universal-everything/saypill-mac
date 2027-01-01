import AppKit
import Combine
import SwiftUI

/// The bubble below the pill while someone dictates: a button for only emojis, the ones used last, and three dots for all others.
struct EmojiRow: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var emojis: Emojis
    static let height: CGFloat = 34, count = 6, place: CGFloat = 29
    /// `first`: where the emojis begin.
    static let edge: CGFloat = 7, first = edge + 32, width = first + place * CGFloat(count) + 34 + edge

    init(controller: DictationController) { self.controller = controller; emojis = controller.settings.emojis }
    var body: some View {
        HStack(spacing: 0) {
            Button(action: controller.switchToEmojis) { EmojiKeyboard().frame(width: Self.first - Self.edge, height: Self.height).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Just an emoji").help("Just an emoji")
            ForEach(emojis.shown.prefix(Self.count), id: \.self) { emoji in EmojiButton(emoji: emoji, size: 18, place: CGSize(width: Self.place, height: Self.height)) { controller.pick(emoji, from: $0) } }
            EmojiDots(controller: controller, size: CGSize(width: 34, height: Self.height))
        }
        .foregroundStyle(.white).padding(.horizontal, Self.edge).frame(width: Self.width, height: Self.height)
    }
    /// It gets small in the middle, like the bar with only emojis, while the pill moves over it.
    static let shrink = AnyTransition.modifier(active: Shrink(gone: 1), identity: Shrink(gone: 0))
    /// Also draws the bubble, and is there while nothing moves too. The emojis fade first, and the bubble only once it is small.
    struct Shrink: ViewModifier, Animatable {
        var gone: Double
        var animatableData: Double { get { gone } set { gone = newValue } }
        func body(content: Content) -> some View {
            let shape = Capsule().size(width: size.width, height: size.height).offset(x: (EmojiRow.width - size.width) / 2, y: (EmojiRow.height - size.height) / 2)
            content.opacity(1 - min(gone / 0.4, 1)).clipShape(shape).background(shape.fill(.black.opacity(0.92))).opacity(1 - max(gone - 0.8, 0) / 0.2)
        }
        /// At the end a small round spot, hidden by the pill.
        private var size: CGSize { let p = min(max(gone, 0), 1), end: CGFloat = 20; return CGSize(width: EmojiRow.width + (end - EmojiRow.width) * p, height: EmojiRow.height + (end - EmojiRow.height) * p) }
    }
}

/// A keyboard with a face.
struct EmojiKeyboard: View {
    @State private var isOver = false
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(systemName: "keyboard").font(.system(size: 14.5, weight: .medium))
                .mask { Rectangle().overlay(alignment: .bottomTrailing) { Circle().frame(width: 13.5, height: 13.5).offset(x: 4.2, y: 4.2).blendMode(.destinationOut) }.compositingGroup() }
            Image(systemName: "face.smiling").font(.system(size: 10, weight: .bold)).offset(x: 3.2, y: 3.2)
        }.offset(x: -1.5, y: -1).frame(width: 29, height: 26).background(Capsule().fill(.white.opacity(isOver ? 0.18 : 0))).onHover { isOver = $0 }
    }
}

/// The small pill while the mouse is on it: to dictate, only emojis, and the three used last.
struct SmallPill: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var emojis: Emojis
    @State private var isOverMicrophone = false
    /// Someone who clicks as soon as the mouse is there wants to dictate, wherever the click lands.
    let isSettled: () -> Bool
    static let count = 3, place: CGFloat = 24, edge: CGFloat = 4, microphone: CGFloat = 34, keyboard: CGFloat = 32
    static let size = CGSize(width: 2 * edge + microphone + keyboard + place * CGFloat(count) + 2, height: 24)

    init(controller: DictationController, isSettled: @escaping () -> Bool = { true }) { self.controller = controller; emojis = controller.settings.emojis; self.isSettled = isSettled }
    var body: some View {
        HStack(spacing: 0) {
            Button(action: controller.barClicked) {
                Image(systemName: "mic.fill").font(.system(size: 11, weight: .semibold)).frame(width: 30, height: 19).background(Capsule().fill(.white.opacity(isOverMicrophone ? 0.18 : 0)))
                    .frame(width: Self.microphone, height: Self.size.height).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { isOverMicrophone = $0 }.accessibilityLabel("Start dictation").help("Click to dictate hands-free, or hold \(controller.settings.trigger.label)")
            Button { isSettled() ? controller.switchToEmojis() : controller.barClicked() } label: { EmojiKeyboard().scaleEffect(0.8).frame(width: Self.keyboard, height: Self.size.height).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Just an emoji").help("Just an emoji")
            ForEach(emojis.shown.prefix(Self.count), id: \.self) { emoji in
                EmojiButton(emoji: emoji, size: 14, place: CGSize(width: Self.place, height: Self.size.height)) { isSettled() ? controller.pickFromSmallPill(emoji, from: $0) : controller.barClicked() }
            }
        }
        .foregroundStyle(.white).padding(.leading, Self.edge).padding(.trailing, Self.edge + 2).frame(width: Self.size.width, height: Self.size.height)
    }
}

/// After three taps on the main key, in place of the pill: twice as many emojis, a bit larger, for the mouse and for the arrow keys.
struct EmojiBar: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var emojis: Emojis
    /// `first`: where the emojis begin. The circle around the first one follows the round end of the bar.
    static let count = 12, place: CGFloat = 33, first: CGFloat = 3.5, dots: CGFloat = 36, size = CGSize(width: first + place * CGFloat(count) + dots + 6.5, height: 40)

    /// The middle of one of them, from the left edge.
    static func middle(_ n: Int) -> CGFloat { first + place * (CGFloat(n) + 0.5) }
    static let circle: CGFloat = 34, chosenSize = 21 * EmojiButton.grows
    init(controller: DictationController) { self.controller = controller; emojis = controller.settings.emojis }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(emojis.shown.prefix(Self.count).enumerated()), id: \.element) { n, emoji in
                EmojiButton(emoji: emoji, size: 21, place: CGSize(width: Self.place, height: Self.size.height), isChosen: controller.chosenEmoji == n, isRound: true) { controller.pick(emoji, from: $0) }
            }
            EmojiDots(controller: controller, size: CGSize(width: Self.dots, height: Self.size.height))
        }
        .foregroundStyle(.white).padding(.leading, Self.first).padding(.trailing, 6.5).frame(width: Self.size.width, height: Self.size.height)
        .environment(\.layoutDirection, .leftToRight)  // the right arrow key is on the right in Arabic too
    }
}

/// How long the bar takes to get small around the emoji that was taken.
enum EmojiShrink { static let seconds = 0.28 }

/// Opens the window with all emojis.
private struct EmojiDots: View {
    @ObservedObject var controller: DictationController
    let size: CGSize
    var body: some View {
        Button { controller.picksEmojis.toggle() } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 26, height: 22).background(Capsule().fill(.white.opacity(controller.picksEmojis ? 0.24 : 0)))
                .frame(width: size.width, height: size.height).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("All emojis").help("All emojis")
    }
}

/// When the pill slides over the emojis: a few seconds after someone starts to talk, at the moment the translation button gets small, unless the mouse comes. With the mouse on the pill it goes up again, and the emojis are right under the mouse.
struct EmojiCover: Equatable {
    static let atFirst = DictationController.nameSeconds, afterMouse = 0.6, mouseRests = 0.12
    private(set) var isCovered = false
    private var end: TimeInterval, mouseCame: TimeInterval?
    /// The translation button is wide. The pill waits for it, so that both move together.
    private var waits = false
    /// Where the mouse was when the pill last moved. One that only lies there doesn't count, or the pill would go up and down under it.
    private var still: CGPoint?
    /// The mouse was there at the last look. The time counts from the first look without it: on a busy Mac, the one before can be long ago.
    private var wasThere = false
    init(at now: TimeInterval, mouse: CGPoint, atFirst: Double = Self.atFirst) { end = now + atFirst; still = mouse }

    /// `isOver`: the mouse is on the pill or the emojis. `isOnWave`: on the part of the pill that isn't a button. Those must not move away under the mouse.
    /// `isBusy`: the row of languages is open. Nothing moves away under it then.
    mutating func update(at now: TimeInterval, mouse: CGPoint, isOver: Bool, isOnWave: Bool, picksEmojis: Bool, isNamed: Bool = false, isBusy: Bool = false) {
        if mouse != still { still = nil }
        if isCovered {
            guard !picksEmojis else { isCovered = false; end = now + Self.afterMouse; return }
            guard isOnWave, still == nil else { mouseCame = nil; return }
            if mouseCame == nil { mouseCame = now }
            if now - mouseCame! >= Self.mouseRests { isCovered = false; mouseCame = nil; end = now + Self.afterMouse }
        } else if isOver && still == nil || picksEmojis || isBusy { wasThere = true; waits = false }
        else if wasThere { wasThere = false; end = now + Self.afterMouse }
        else if isNamed { waits = true }
        else if waits || now >= end { isCovered = true; waits = false; still = mouse }
    }
}

/// Emojis that were clicked while someone talked, in the pill. They are written with the text. A click takes the last one back.
struct WaitingEmojis: View {
    let emojis: [String], action: () -> Void
    static let most = 3
    private static func rest(_ emojis: [String]) -> Int { max(emojis.count - most, 0) }
    /// With the space next to it. 0 if there are none.
    static func width(_ emojis: [String]) -> CGFloat { emojis.isEmpty ? 0 : CGFloat(min(emojis.count, most)) * 18 + (rest(emojis) > 0 ? 20 : 0) + 12 + 8 }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                if Self.rest(emojis) > 0 { Text(verbatim: "+\(Self.rest(emojis))").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).frame(width: 20) }
                ForEach(Array(emojis.suffix(Self.most).enumerated()), id: \.offset) { Text($0.element).font(.system(size: 14)).fixedSize().frame(width: 18) }
            }.frame(width: Self.width(emojis) - 8, height: 26).background(Capsule().fill(.white.opacity(0.2))).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel("Remove \(emojis.last ?? "")").help("Remove \(emojis.last ?? "")")
    }
}

private struct EmojiButton: View {
    let emoji: String, size: CGFloat, place: CGSize
    /// The arrow keys are here.
    var isChosen = false, isRound = false
    @Environment(\.accessibilityReduceMotion) private var calm
    /// How much the chosen one grows. Drawn that big all the time, so that it is sharp.
    static let grows: CGFloat = 1.22
    let pick: (CGPoint?) -> Void
    @State private var isOver = false
    @State private var spot = EmojiSpot()
    var body: some View {
        Button { pick(spot.middle) } label: {
            Group {
                if isRound {
                    Text(emoji).font(.system(size: size * Self.grows)).fixedSize().scaleEffect(isChosen ? 1 : 1 / Self.grows).animation(calm ? nil : .spring(duration: 0.3, bounce: 0.35), value: isChosen)
                        .frame(width: EmojiBar.circle, height: EmojiBar.circle).background(Circle().fill(.white.opacity(isChosen ? 0.32 : isOver ? 0.18 : 0)).animation(calm ? nil : .easeOut(duration: 0.12), value: isChosen))
                } else {
                    Text(emoji).font(.system(size: size)).fixedSize().frame(width: place.width - 1, height: min(place.height - 4, 34))
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(isOver ? 0.18 : 0)))
                }
            }
                .frame(width: place.width, height: place.height).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { isOver = $0 }.background(EmojiSpotFinder(spot: spot))
    }
}

/// Where a view is on the screen.
@MainActor private final class EmojiSpot {
    weak var view: NSView?
    var middle: CGPoint? { view.flatMap { view in view.window.map { $0.convertPoint(toScreen: view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)) } } }
}
private struct EmojiSpotFinder: NSViewRepresentable {
    let spot: EmojiSpot
    private final class Empty: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    func makeNSView(context: Context) -> NSView { let view = Empty(); spot.view = view; return view }
    func updateNSView(_ view: NSView, context: Context) { spot.view = view }
}

/// An emoji that was clicked while someone talked. It rises through the pill and fades out.
struct Rising: Identifiable, Equatable {
    let id = UUID()
    let emoji: String
    let from: CGPoint
    /// Its size where it starts, and how much it grows.
    var size: CGFloat = 18, grows: CGFloat = 1.6
}

struct RisingEmoji: View {
    let emoji: String
    var size: CGFloat = 18, grows: CGFloat = 1.6
    let reduceMotion: Bool, done: () -> Void
    static let seconds = 1.0, height: CGFloat = 96
    struct Look { var up: CGFloat = 0, scale: CGFloat = 1, opacity = 1.0 }
    /// How it looks after a part of the time, 0 to 1. Quick at first, then slower, and gone before it stops.
    static func look(_ t: Double, reduceMotion: Bool = false) -> Look {
        let t = min(max(t, 0), 1), eased = 1 - pow(1 - t, 2.2)
        return Look(up: reduceMotion ? 0 : height * eased, scale: reduceMotion ? 1 : 1 + 0.6 * min(eased * 1.6, 1), opacity: t < 0.3 ? 1 : pow(1 - (t - 0.3) / 0.7, 1.3))
    }
    @State private var began = Date()
    var body: some View {
        TimelineView(.animation) { time in
            let look = Self.look(time.date.timeIntervalSince(began) / Self.seconds, reduceMotion: reduceMotion)
            Text(emoji).font(.system(size: size * grows)).fixedSize().scaleEffect((1 + (look.scale - 1) / 0.6 * (grows - 1)) / grows).opacity(look.opacity).offset(y: -look.up)
        }.accessibilityHidden(true).task { try? await Task.sleep(for: .seconds(Self.seconds)); done() }
    }
}

/// Emojis that rise at this moment. Clicks go through it.
@MainActor
final class RisingPanel {
    let panel: NSPanel
    private final class Sky: ObservableObject { @Published var all: [Rising] = [] }
    private struct SkyView: View {
        @ObservedObject var sky: Sky
        let frame: CGRect, reduceMotion: Bool, done: (UUID) -> Void
        var body: some View {
            ZStack { ForEach(sky.all) { one in RisingEmoji(emoji: one.emoji, size: one.size, grows: one.grows, reduceMotion: reduceMotion) { done(one.id) }.position(x: one.from.x - frame.minX, y: frame.maxY - one.from.y) } }.frame(width: frame.width, height: frame.height)
        }
    }
    private let sky = Sky()
    private var bag = Set<AnyCancellable>()

    init(controller: DictationController, reduceMotion: @escaping () -> Bool) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true
        controller.risen.sink { [weak self] one in
            guard let self else { return }
            // Those that are still rising keep their place on the screen.
            let around = CGRect(x: one.from.x - 40, y: one.from.y - 30, width: 80, height: RisingEmoji.height + 70), frame = sky.all.isEmpty ? around : panel.frame.union(around)
            if frame != panel.frame || panel.contentView == nil || sky.all.isEmpty {
                panel.setFrame(frame.integral, display: false)
                let view = NSHostingView(rootView: SkyView(sky: sky, frame: panel.frame, reduceMotion: reduceMotion()) { [weak self] in self?.end($0) })
                view.sizingOptions = []; panel.contentView = view
            }
            sky.all.append(one)
            panel.orderFrontRegardless()
        }.store(in: &bag)
    }
    private func end(_ id: UUID) {
        sky.all.removeAll { $0.id == id }
        if sky.all.isEmpty { panel.orderOut(nil); panel.contentView = nil }
    }
}

/// All emojis, above the pill. It stays open until someone closes it, so that several can be chosen.
struct EmojiPicker: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var emojis: Emojis
    @State private var group = "recent"
    static let columns = 8, place: CGFloat = 37, size = CGSize(width: place * CGFloat(columns) + 20, height: 312)

    init(controller: DictationController) {
        self.controller = controller; emojis = controller.settings.emojis
        let recent = Array(controller.settings.emojis.shown.prefix(Self.columns * 2))
        _own = State(initialValue: [EmojiGroup(id: "recent", symbol: "clock.fill", title: String(localized: "Recently used"), all: recent),
                                    EmojiGroup(id: "popular", symbol: "clock.fill", title: String(localized: "Most used"), all: Emojis.popular(without: recent))])
    }
    /// The ones used last and the most used ones, which share the clock. They keep their places while the window is open. The bubble below already shows the new order.
    @State private var own: [EmojiGroup]
    private var all: [EmojiGroup] { own + Emojis.groups }
    private func isHere(_ one: EmojiGroup) -> Bool { group == one.id || group == "popular" && one.id == "recent" }

    var body: some View {
        ScrollViewReader { list in
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.place), spacing: 0), count: Self.columns), alignment: .leading, spacing: 0, pinnedViews: []) {
                        ForEach(all) { group in
                            Section {
                                // The same emoji can also be among the ones used last.
                                ForEach(group.all.map { (id: group.id + $0, emoji: $0) }, id: \.id) { _, emoji in
                                    let mine = group.id == "recent" ? emoji : emojis.inYourTone(emoji)
                                    EmojiButton(emoji: mine, size: 23, place: CGSize(width: Self.place, height: 36)) { controller.pick(mine, from: $0, atOnce: true) }.contextMenu {
                                        let tones = Emojis.choices(emoji)
                                        ForEach(tones.indices, id: \.self) { n in Button(tones[n]) { emojis.choose(n, for: emoji); controller.pick(tones[n], atOnce: true) } }
                                    }
                                }
                            } header: {
                                Text(group.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.top, 10).padding(.bottom, 4)
                                    .id(group.id).onAppear { seen.insert(group.id); follow() }.onDisappear { seen.remove(group.id); follow() }
                            }
                        }
                    }.padding(.horizontal, 10).padding(.bottom, 8)
                }
                Divider().overlay(.white.opacity(0.16))
                HStack(spacing: 0) {
                    ForEach(all.filter { $0.id != "popular" }) { one in
                        Button { group = one.id; list.scrollTo(one.id, anchor: .top) } label: {
                            Image(systemName: one.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(isHere(one) ? 1 : 0.55)).frame(width: 27, height: 26)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(isHere(one) ? 0.2 : 0))).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(one.title).accessibilityAddTraits(isHere(one) ? .isSelected : []).help(one.title)
                    }
                    Button { controller.picksEmojis = false } label: { BarView.circle("xmark", .white.opacity(0.18)).frame(maxHeight: .infinity).padding(.horizontal, 5).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Close").help("Close")
                }.padding(.horizontal, 6).frame(height: 40)
            }
        }
        .foregroundStyle(.white).frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black.opacity(0.92))).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }
    /// The titles that can be seen. The first one tells where the list is.
    @State private var seen: Set<String> = []
    private func follow() { if let first = all.first(where: { seen.contains($0.id) }) { group = first.id } }
}

/// The window with all emojis. Like the pill, it never takes the keyboard away from the text.
@MainActor
final class EmojiPanel {
    let panel: NSPanel
    private var bag = Set<AnyCancellable>()

    init(controller: DictationController, above bar: NSPanel) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.becomesKeyOnlyIfNeeded = true
        controller.$picksEmojis.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self, weak controller, weak bar] open in
            guard let self, let controller, let bar else { return }
            guard open else { panel.orderOut(nil); panel.contentView = nil; return }  // the pictures of all emojis need memory
            let view = FirstClickView(rootView: EmojiPicker(controller: controller)), size = EmojiPicker.size
            view.sizingOptions = []
            panel.contentView = view
            // Where it opens is where it stays, also when the pill gets smaller below it.
            panel.setFrame(NSRect(x: (bar.frame.midX - size.width / 2).rounded(), y: bar.frame.minY + (controller.phase == .emojis ? EmojiBar.size.height + 6 : EmojiRow.height + 4 + 44) + 4, width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
        }.store(in: &bag)
    }
}
