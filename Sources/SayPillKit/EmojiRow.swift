import AppKit
import Combine
import SwiftUI

/// The bubble below the pill while someone dictates: the emojis used last, and three dots for all others.
struct EmojiRow: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var emojis: Emojis
    static let height: CGFloat = 34, count = 6, place: CGFloat = 29
    static let width = place * CGFloat(count) + 34 + 8

    init(controller: DictationController) { self.controller = controller; emojis = controller.settings.emojis }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(emojis.shown.prefix(Self.count), id: \.self) { emoji in EmojiButton(emoji: emoji, size: 18, place: CGSize(width: Self.place, height: Self.height)) { controller.pick(emoji, from: $0) } }
            Button { controller.picksEmojis.toggle() } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 26, height: 22).background(Capsule().fill(.white.opacity(controller.picksEmojis ? 0.24 : 0)))
                    .frame(width: 34, height: Self.height).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("All emojis").help("All emojis")
        }
        .foregroundStyle(.white).padding(.horizontal, 4).frame(width: Self.width, height: Self.height)
    }
    /// It gets as narrow as the pill while the pill slides over it.
    static func slide(under pill: CGFloat) -> AnyTransition { .modifier(active: Bubble(width: min(pill, width), opacity: 0), identity: Bubble()) }
    struct Bubble: ViewModifier {
        var width = EmojiRow.width, opacity = 1.0
        func body(content: Content) -> some View {
            content.mask(Capsule().frame(width: width))
                .background(Capsule().fill(.black.opacity(0.92)).frame(width: width)).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1).frame(width: width).allowsHitTesting(false)).opacity(opacity)
        }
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
    let emoji: String, size: CGFloat, place: CGSize, pick: (CGPoint?) -> Void
    @State private var isOver = false
    @State private var spot = EmojiSpot()
    var body: some View {
        Button { pick(spot.middle) } label: {
            Text(emoji).font(.system(size: size)).fixedSize().frame(width: place.width - 1, height: min(place.height - 4, 34))
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(isOver ? 0.18 : 0)))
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
}

struct RisingEmoji: View {
    let emoji: String, reduceMotion: Bool, done: () -> Void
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
            Text(emoji).font(.system(size: 18 * 1.6)).fixedSize().scaleEffect(look.scale / 1.6).opacity(look.opacity).offset(y: -look.up)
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
            ZStack { ForEach(sky.all) { one in RisingEmoji(emoji: one.emoji, reduceMotion: reduceMotion) { done(one.id) }.position(x: one.from.x - frame.minX, y: frame.maxY - one.from.y) } }.frame(width: frame.width, height: frame.height)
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
        _recent = State(initialValue: EmojiGroup(id: "recent", symbol: "clock", title: String(localized: "Recently used"), all: Array(controller.settings.emojis.shown.prefix(Self.columns * 3))))
    }
    /// They keep their places while the window is open. The bubble below already shows the new order.
    @State private var recent: EmojiGroup
    private var all: [EmojiGroup] { [recent] + Emojis.groups }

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
                    ForEach(all) { one in
                        Button { group = one.id; list.scrollTo(one.id, anchor: .top) } label: {
                            Image(systemName: one.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(group == one.id ? 1 : 0.55)).frame(width: 27, height: 26)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(group == one.id ? 0.2 : 0))).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(one.title).help(one.title)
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
            panel.setFrame(NSRect(x: (bar.frame.midX - size.width / 2).rounded(), y: bar.frame.minY + EmojiRow.height + 4 + 44 + 4, width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
        }.store(in: &bag)
    }
}
