import SwiftUI

/// One way to use SayPill, shown in a few seconds.
enum Clip: String, CaseIterable, Identifiable {
    case hold, handsFree, emojis, lists, translate, shift, pick, read, readTranslated
    var id: String { rawValue }
    static let dictation: [Clip] = [.hold, .handsFree, .emojis, .lists], translation: [Clip] = [.translate, .shift, .pick]
    static func reading(translates: Bool) -> [Clip] { translates ? [.read, .readTranslated] : [.read] }

    var length: Double {
        switch self { case .hold: 6.8; case .handsFree: 7.8; case .emojis: 7.4; case .lists: 9.4; case .translate: 7.2; case .shift: 7.6; case .pick: 8.8; case .read, .readTranslated: 7.4 }
    }
    /// The moment that says the most, for people who don't want things to move.
    var telling: Double {
        switch self { case .hold: 2.9; case .handsFree: 3.2; case .emojis: 3.6; case .lists: 6.6; case .translate: 2.9; case .shift: 2.6; case .pick: 2.9; case .read, .readTranslated: 4.2 }
    }
    /// Ways that are ticked off once they have worked.
    var style: DictationController.Style? { switch self { case .hold: .hold; case .handsFree: .handsFree; case .emojis: .emojis; case .lists: .lists; default: nil } }
    var isReading: Bool { self == .read || self == .readTranslated }
    var translates: Bool { Self.translation.contains(self) }
}

/// Plays one clip and then the next. The keys, the pill, what happens to the text, and the same in words.
@MainActor struct Film: View {
    let clips: [Clip]
    @Binding var clip: Clip
    var talkKey = TriggerKey.fn.label, readKey = ReadKey.control.label, isClear = false
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var calm
    /// For pictures of the setup.
    static var standsStill = false
    private var still: Bool { calm || Self.standsStill }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: still)) { now in
            FilmScene(clip: clip, talkKey: talkKey, readKey: readKey, isClear: isClear, t: still ? clip.telling : min(max(0, now.date.timeIntervalSince(start)), clip.length))
        }
        .accessibilityHidden(true)  // the text next to it says the same
        .onChange(of: clip, initial: true) { start = Date() }
        .task(id: [clip.rawValue, "\(start)", "\(still)"]) {
            guard !still else { return }
            try? await Task.sleep(for: .seconds(clip.length))
            guard !Task.isCancelled, let i = clips.firstIndex(of: clip) else { return }
            if clips.count == 1 { start = Date() } else { clip = clips[(i + 1) % clips.count] }
        }
    }
}

/// The background of every page of the setup.
struct StageBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.74, green: 0.84, blue: 1), Color(red: 0.85, green: 0.82, blue: 1), Color(red: 0.98, green: 0.84, blue: 0.91)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: .init(x: 0.2, y: 0.1), startRadius: 0, endRadius: 300)
        }
    }
}

/// One moment of a clip. Everything follows from `t`, so every picture can be drawn by itself.
struct FilmScene: View {
    let clip: Clip
    /// Clear if something else draws the background.
    var talkKey = TriggerKey.fn.label, readKey = ReadKey.control.label, isClear = false
    let t: Double
    static let size = CGSize(width: 720, height: 318)

    /// From 0 to 1, soft at both ends.
    private func ramp(_ from: Double, _ to: Double) -> Double { let x = line(from, to); return x * x * (3 - 2 * x) }
    private func line(_ from: Double, _ to: Double) -> Double { min(max((t - from) / (to - from), 0), 1) }
    private func during(_ from: Double, _ to: Double) -> Bool { t >= from && t < to }
    /// Texts come in and leave before the clip starts again.
    private func shown(_ from: Double) -> Double { ramp(from, from + 0.25) * (1 - ramp(clip.length - 0.35, clip.length - 0.05)) }

    // MARK: What is said and written

    private static var own: String { Translation.base(Bundle.main.preferredLocalizations.first ?? "en") }
    /// Arabic runs from the right.
    static var direction: LayoutDirection { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight }
    /// A language that isn't the reader's own, and one more.
    static var other: String { own == "en" ? "es" : "en" }
    static var third: String { own == "fr" ? "de" : "fr" }
    private static let answers = ["en": "Yes, I’ll be there at eight.", "es": "Sí, llego a las ocho.", "fr": "Oui, j’arrive à huit heures.", "de": "Ja, ich bin um acht da."]
    private var question: String { clip.translates ? Self.other == "es" ? "¿Vienes esta noche?" : "Are you coming tonight?" : String(localized: "Are you coming tonight?") }
    /// A new chat has no messages yet, so SayPill can't know its language, and people choose it themselves.
    private static var friend: String { third == "fr" ? "Marie" : "Anna" }
    private var answer: String { String(localized: "Yes, I’ll be there at eight.") }
    /// SayPill has no voice for some languages it is shown in. There it reads English.
    private static var market: String { Voice.speaksByDefault(own) ? String(localized: "The market opens at eight.") : "The market opens at eight." }
    /// The film for lists: what is said, and what SayPill makes of it. A test compares the two.
    static var saidList: String { String(localized: "My list is milk, cheese and bread.") }
    static var writtenList: String { String(localized: "My list is:\n• Milk\n• Cheese\n• Bread") }
    private var written: String { switch clip { case .translate, .shift: Self.answers[Self.other]!; case .pick: Self.answers[Self.third]!; default: answer } }
    private var page: String { clip == .readTranslated ? Self.other == "es" ? "El mercado abre a las ocho." : "The market opens at eight." : Self.market }

    /// What to do, in words, and when each part begins.
    private var steps: [(from: Double, text: LocalizedStringResource)] {
        let other = Translation.name(Self.other), third = Translation.name(Self.third)
        switch clip {
        case .hold: return [(0.3, "Hold `\(talkKey)`"), (1.5, "Talk"), (4.0, "Let go")]
        case .handsFree: return [(0.3, "Tap `\(talkKey)` twice"), (1.8, "Talk"), (4.4, "Tap `\(talkKey)` once")]
        case .emojis: return withTab ? [(0.3, "Hold `\(talkKey)`"), (1.3, "Tap `⇥ Tab` to choose"), (4.1, "Let go")] : [(0.3, "Tap `\(talkKey)` three times"), (2.0, "Tap `⇥ Tab`, `←` or `→`"), (4.2, "Press `↩ Return`")]
        case .lists: return [(0.3, "Hold `\(talkKey)`"), (1.5, "Say “my list is” and what’s on it"), (4.9, "Let go")]
        case .translate: return [(0.3, "Hold `\(talkKey)`"), (1.5, "Talk in your language"), (4.0, "It comes out in \(other)")]
        case .shift: return [(0.3, "SayPill translates"), (1.5, "Tap `⇧ Shift`: off"), (3.6, "Tap it again: on")]
        case .pick: return [(0.3, "Tap `⇧ Shift`"), (1.9, "Tap `⇥ Tab`, `←` or `→`"), (5.6, "It comes out in \(third)")]
        case .read: return [(0.1, "Point at a text"), (1.4, "Press `\(readKey)` and `\(talkKey)`"), (2.4, "Just listen")]
        case .readTranslated: return [(0.1, "Point at a text"), (1.4, "Press `\(readKey)` and `\(talkKey)`"), (2.4, "Listen in your language")]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 26) {
                VStack(alignment: .leading, spacing: 0) {
                    if clip != .emojis { speech }
                    Spacer(minLength: 8)
                    keys
                }.frame(width: 232, alignment: .leading)
                ZStack(alignment: .bottom) {
                    window
                    VStack(spacing: 6) { if rowOpen { row }; if clip == .emojis { emojiBar } else { pill } }.padding(.bottom, 11)
                }
            }.padding(.horizontal, 32).padding(.top, 34).padding(.bottom, 16)
            words.environment(\.layoutDirection, Self.direction).padding(.bottom, 16)
        }
        .frame(width: Self.size.width, height: Self.size.height).background { if !isClear { StageBackground() } }
        .environment(\.layoutDirection, .leftToRight).environment(\.colorScheme, .light)
    }

    // MARK: Below: the same in words

    private var words: some View {
        let now = steps.lastIndex { t >= $0.from }
        return HStack(spacing: 8) {
            ForEach(steps.indices, id: \.self) { i in
                let on = i == now
                HStack(spacing: 7) {
                    Text(verbatim: "\(i + 1)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(on ? .white : .black.opacity(0.5))
                        .frame(width: 19, height: 19).background(Circle().fill(on ? LanguageTag.color : .white.opacity(0.7)))
                    keyText(steps[i].text, size: 13, tint: nil).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black.opacity(on ? 0.85 : 0.5)).lineLimit(1).minimumScaleFactor(0.7)
                }.padding(.leading, 7).padding(.trailing, 13).frame(height: 32)
                    .background(Capsule().fill(.white.opacity(on ? 1 : 0.35)).shadow(color: .black.opacity(on ? 0.14 : 0), radius: 4, y: 1.5))
                    .animation(.easeOut(duration: 0.2), value: on)
            }
        }.padding(.horizontal, 20)
    }

    // MARK: Left: the voice and the keys

    private var talking: (from: Double, to: Double) {
        switch clip { case .hold, .translate: (1.5, 3.7); case .handsFree: (1.8, 4.1); case .emojis: (98, 99); case .lists: (1.5, 4.6); case .shift: (0.5, 5.0); case .pick: (0.5, 5.3); case .read, .readTranslated: (2.4, 5.6) }
    }
    private var speech: some View {
        let text = clip.isReading ? Self.market : clip == .lists ? Self.saidList : answer, words = text.split(separator: " ", omittingEmptySubsequences: false)
        let part = line(talking.from, talking.from + min(clip == .lists ? 2.9 : 2.4, talking.to - talking.from))
        // Chinese and Japanese have no spaces.
        let letters = words.count > 2 ? words.prefix(Int((Double(words.count) * part).rounded(.up))).joined(separator: " ") : String(text.prefix(Int((Double(text.count) * part).rounded(.up))))
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: clip.isReading ? "speaker.wave.2.fill" : "person.wave.2.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(LanguageTag.color).frame(width: 24, height: 20)
            ZStack(alignment: .topLeading) {
                Text(text).hidden()  // keeps its size while the words come
                Text(letters)
            }.font(.system(size: 16, weight: .medium)).foregroundStyle(.black.opacity(0.85)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12).padding(.vertical, 11).background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(.white.opacity(0.92)).shadow(color: .black.opacity(0.08), radius: 6, y: 2))
        .opacity(shown(talking.from - 0.1)).scaleEffect(0.92 + 0.08 * ramp(talking.from - 0.1, talking.from + 0.15), anchor: .bottomLeading)
    }

    private struct Key: Identifiable { let id: String; let presses: [(Double, Double)] }
    private var shownKeys: [Key] {
        switch clip {
        case .hold, .translate: [Key(id: talkKey, presses: [(0.8, 4.0)])]
        case .lists: [Key(id: talkKey, presses: [(0.8, 4.9)])]
        case .handsFree: [Key(id: talkKey, presses: [(0.7, 0.86), (1.05, 1.21), (4.6, 4.8)])]
        case .emojis where withTab: [Key(id: talkKey, presses: [(0.7, Self.takenAt)]), Key(id: Self.tab, presses: [(1.4, 1.58), (2.4, 2.58), (3.2, 3.38)])]
        case .emojis: [Key(id: talkKey, presses: [(0.6, 0.74), (0.9, 1.04), (1.2, 1.34)]), Key(id: Self.tab, presses: [(2.4, 2.6)]), Key(id: "→", presses: [(3.2, 3.4)]), Key(id: Self.enter, presses: [(4.6, 4.8)])]
        case .shift: [Key(id: Self.shift, presses: [(1.6, 1.82), (3.7, 3.92)])]
        case .pick: [Key(id: Self.shift, presses: [(0.9, 1.12)]), Key(id: Self.tab, presses: [(2.2, 2.42)]), Key(id: "←", presses: [(3.3, 3.52)]), Key(id: "→", presses: [(4.3, 4.52)])]
        case .read, .readTranslated: [Key(id: readKey, presses: [(1.6, 2.2)]), Key(id: talkKey, presses: [(1.7, 2.2)])]
        }
    }
    /// As the texts call them: Umschalt, Maj, Vaihto.
    private static let shift = keyName("Tap `⇧ Shift`"), tab = keyName("Then press `⇥ Tab`, `←` or `→`")
    private static let enter = keyName("Press `↩ Return`")
    static func keyName(_ text: LocalizedStringResource) -> String { let parts = String(localized: text).split(separator: "`", omittingEmptySubsequences: false); return parts.count > 1 ? String(parts[1]) : "" }
    @ViewBuilder private var keys: some View {
        if clip == .emojis, withTab, talkKey != TriggerKey.fn.label {
            VStack(alignment: .leading, spacing: 11) { ForEach(shownKeys) { key($0, isSmall: true) } }
        } else if clip == .emojis, !withTab {
            VStack(alignment: .leading, spacing: 11) { key(shownKeys[0], isSmall: true); HStack(spacing: 9) { ForEach(shownKeys[1...2]) { key($0, isSmall: true) } }; key(shownKeys[3], isSmall: true) }
        } else if clip == .pick {
            VStack(alignment: .leading, spacing: 11) { key(shownKeys[0], isSmall: true); HStack(spacing: 9) { ForEach(shownKeys.dropFirst()) { key($0, isSmall: true) } } }
        } else if clip.isReading, talkKey != TriggerKey.fn.label {  // two long names
            VStack(alignment: .leading, spacing: 11) { ForEach(shownKeys) { key($0, isSmall: true) } }
        } else { HStack(spacing: 10) { ForEach(shownKeys) { key($0) } } }
    }
    private func key(_ key: Key, isSmall: Bool = false) -> some View {
        let down = key.presses.contains { during($0.0, $0.1) }, shape = RoundedRectangle(cornerRadius: isSmall ? 11 : 14, style: .continuous)
        return Text(verbatim: key.id).font(.system(size: isSmall ? 16 : 19, weight: .semibold)).foregroundStyle(down ? .white : .black.opacity(0.75)).lineLimit(1).fixedSize()
            .padding(.horizontal, isSmall ? 14 : 17).frame(minWidth: isSmall ? 50 : 70, minHeight: isSmall ? 46 : 60)
            .background { shape.fill(down ? LanguageTag.color : .white).shadow(color: .black.opacity(down ? 0.1 : 0.26), radius: down ? 1 : 2.5, y: down ? 0.5 : 4) }
            .offset(y: down ? 3.5 : 0).animation(.easeOut(duration: 0.08), value: down)
            // A ring for every press, so that two short ones can be counted.
            .background {
                ForEach(key.presses.indices, id: \.self) { i in
                    let x = line(key.presses[i].0, key.presses[i].0 + 0.6)
                    shape.inset(by: -16 * x).stroke(LanguageTag.color.opacity(x > 0 ? 0.6 * (1 - x) : 0), lineWidth: 3)
                }
            }
    }

    // MARK: Right: a chat, or a page

    private var window: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.75)).frame(width: 9, height: 9) }; Spacer() }.padding(.horizontal, 12).frame(height: 24).background(Color(white: 0.94))
            Group { if clip.isReading { reading } else if clip == .lists { note.environment(\.layoutDirection, Self.direction) } else { chat.environment(\.layoutDirection, clip.translates ? .leftToRight : Self.direction) } }.padding(.horizontal, 16).padding(.top, 13).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.background(.white).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)).compositingGroup().shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }
    private var chat: some View {
        VStack(alignment: .leading, spacing: 12) {
            if clip == .pick {
                HStack(spacing: 9) {
                    Text(verbatim: String(Self.friend.prefix(1))).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(Circle().fill(LanguageTag.color.gradient))
                    Text(verbatim: Self.friend).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black.opacity(0.85))
                }
            } else { Text(question).font(.system(size: 15)).foregroundStyle(.black.opacity(0.85)).padding(.horizontal, 13).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(white: 0.92))) }
            HStack(spacing: 0) {
                Text(clip == .emojis && t >= Self.takenAt + 0.05 ? written + " " + Self.emojis[2] : written).font(.system(size: 15, weight: .medium)).foregroundStyle(.black.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.75).opacity(shown(textAt))
                Spacer(minLength: 0)
            }.padding(.horizontal, 14).frame(height: 36)
                .overlay(alignment: .leading) { Capsule().fill(LanguageTag.color).frame(width: 2, height: 19).padding(.leading, 13).opacity(shown(textAt) > 0 ? 0 : Int(t * 2) % 2 == 0 ? 1 : 0) }
                .background { Capsule().fill(LanguageTag.color.opacity(0.16 * (shown(textAt) - ramp(textAt + 0.5, textAt + 1.3)))) }
                .background { Capsule().strokeBorder(.black.opacity(0.18)) }
        }
    }
    /// A note, because a list needs more than one line.
    private var note: some View {
        let lines = Self.writtenList.split(separator: "\n")
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(lines.indices, id: \.self) { i in Text(verbatim: String(lines[i])).font(.system(size: 16, weight: .medium)).foregroundStyle(.black.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.75).opacity(shown(textAt)) }
        }.padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LanguageTag.color.opacity(0.16 * (shown(textAt) - ramp(textAt + 0.5, textAt + 1.3)))) }
            .overlay(alignment: .topLeading) { Capsule().fill(LanguageTag.color).frame(width: 2, height: 19).padding(.leading, 9).padding(.top, 7).opacity(shown(textAt) > 0 ? 0 : Int(t * 2) % 2 == 0 ? 1 : 0) }
    }
    private var reading: some View {
        VStack(alignment: .leading, spacing: 11) {
            bar(0.55); bar(0.85)
            Text(page).font(.system(size: 18, weight: .semibold)).foregroundStyle(.black.opacity(0.88)).lineLimit(1).minimumScaleFactor(0.7)
                .overlay(alignment: .bottomLeading) {
                    GeometryReader { g in Capsule().fill(Color(nsColor: ReadingLine.color)).frame(width: max(0, g.size.width * line(talking.from, talking.to)), height: 3.5).offset(x: clip == .read && Self.direction == .rightToLeft ? g.size.width * (1 - line(talking.from, talking.to)) : 0, y: g.size.height + 1).opacity(shown(talking.from)) }
                }
                .overlay(alignment: .bottomLeading) {
                    Image(systemName: "cursorarrow").font(.system(size: 23, weight: .medium)).foregroundStyle(.black).shadow(color: .white, radius: 1)
                        .offset(x: 190 - 130 * ramp(0.2, 1.1), y: 74 - 56 * ramp(0.2, 1.1))
                }
            bar(0.9).padding(.top, 7)
        }
    }
    private func bar(_ part: CGFloat) -> some View { Capsule().fill(.black.opacity(0.08)).frame(width: 340 * part, height: 9) }

    // MARK: The pill, as big as the real one

    /// Held, three times Tab, let go. Main keys that don't open it that way: three taps, two steps to the right, Return. The same emojis as in a new SayPill, but one less, so that the bar fits into the window.
    private static let emojis = Array(Emojis.usual.prefix(EmojiBar.count - 1)), takenAt = 4.6, place: CGFloat = 27, first: CGFloat = 34
    private var withTab: Bool { TriggerKey.allCases.first { $0.label == talkKey }?.opensWithTab ?? true }
    var chosenEmoji: Int? { t < 2.4 ? 0 : t < 3.2 ? 1 : t < Self.takenAt ? 2 : nil }
    private var emojiBar: some View {
        let start = withTab ? 1.42 : 1.25, open = during(start, Self.takenAt + 0.45), pressed = during(withTab ? 0.75 : 0.65, start), taken = ramp(Self.takenAt, Self.takenAt + EmojiShrink.seconds)
        let full = Self.first + Self.place * CGFloat(Self.emojis.count) + 34, width = full + (28 - full) * taken, aside = (Self.first + Self.place * 2.5 - full / 2) * taken
        let up = RisingEmoji.look((t - Self.takenAt) / RisingEmoji.seconds)
        return ZStack {
            ZStack {
                Capsule().fill(.black.opacity(open || pressed ? 0.92 : 0.35)).overlay(Capsule().strokeBorder(.white.opacity(open || pressed ? 0.22 : 0.5), lineWidth: 1))
                if open {
                    HStack(spacing: 0) {
                        BarView.circle("xmark", .white.opacity(0.18)).scaleEffect(0.84).frame(width: Self.first)
                        ForEach(Self.emojis.indices, id: \.self) { n in
                            Text(verbatim: Self.emojis[n]).font(.system(size: 20)).fixedSize().scaleEffect(n == chosenEmoji ? 1 : 0.84).frame(width: 28, height: 28).background(Circle().fill(.white.opacity(n == chosenEmoji ? 0.32 : 0))).frame(width: Self.place)
                                .animation(.spring(duration: 0.3, bounce: 0.35), value: chosenEmoji)
                        }
                        Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 34)
                    }.fixedSize().offset(x: -aside).opacity(1 - ramp(Self.takenAt, Self.takenAt + 0.12)).transition(.opacity)
                } else if pressed { DemoWave(t: t, isLoud: false).transition(.opacity) }
            }
            .frame(width: open ? width : pressed ? 112 : 42, height: open ? 34 - 6 * taken : pressed ? 38 : 9).clipShape(Capsule()).offset(x: open ? aside : 0)
            .opacity(open ? 1 - ramp(Self.takenAt + 0.2, Self.takenAt + 0.42) : 1).padding(.bottom, open || pressed ? 0 : 5)
            .animation(.spring(duration: 0.28, bounce: 0.18), value: open).animation(.spring(duration: 0.28, bounce: 0.18), value: pressed)
            if t >= Self.takenAt, up.opacity > 0 { Text(verbatim: Self.emojis[2]).font(.system(size: 29)).fixedSize().scaleEffect((1 + (up.scale - 1) / 1.5) / 1.4).opacity(up.opacity).offset(x: Self.first + Self.place * 2.5 - full / 2, y: -up.up * 0.8) }
        }.frame(height: 38, alignment: .bottom)
    }
    private var textAt: Double { switch clip { case .emojis: -1; case .hold, .translate: 4.5; case .handsFree: 5.3; case .lists: 5.4; case .shift: 5.6; case .pick: 6.1; case .read, .readTranslated: 99 } }
    private var active: (from: Double, to: Double) {
        switch clip { case .hold, .translate: (0.85, 4.0); case .handsFree: (0.75, 4.75); case .emojis: (98, 99); case .lists: (0.85, 4.9); case .shift: (-1, 5.1); case .pick: (-1, 5.6); case .read, .readTranslated: (2.1, 6.4) }
    }
    private var isHandsFree: Bool { switch clip { case .handsFree: t >= 1.1; case .shift, .pick: true; default: false } }
    var chosen: String? {
        switch clip {
        case .shift: during(1.65, 3.75) ? nil : Self.other
        case .pick: t < 0.95 ? nil : during(2.25, 3.35) || t >= 4.35 ? Self.third : Self.other
        default: Self.other
        }
    }
    var rowOpen: Bool { switch clip { case .shift: during(1.65, 5.1); case .pick: during(0.95, 5.6); default: false } }
    /// The name of the language, until people have read it.
    private var isNamed: Bool { switch clip { case .translate: during(1.2, 3.8); case .shift: t < 1.65; case .pick: t < 0.95; default: false } }
    private var tagName: String { clip == .pick && chosen == nil ? String(localized: "Translate") : Translation.name(chosen ?? Self.other) }
    private var nameWidth: CGFloat { isNamed ? LanguageTag.nameWidth(tagName) : 0 }
    private var readingWidth: CGFloat { during(2.1, 5) ? LanguageTag.nameWidth(Translation.name(Self.own)) : 0 }
    private var pillWidth: CGFloat {
        if clip.isReading { return 150 + (clip == .readTranslated ? LanguageTag.keyWidth + 7 + readingWidth : 0) }
        return (isHandsFree ? 172 : 112) + (clip.translates ? LanguageTag.keyWidth + 12 + nameWidth : 0)
    }
    private var pill: some View {
        let on = during(active.from, active.to), writing = !clip.isReading && during(active.to, textAt), open = on || writing
        return ZStack {
            Capsule().fill(open ? .black.opacity(0.92) : .black.opacity(0.35)).overlay(Capsule().strokeBorder(.white.opacity(open ? 0.22 : 0.5), lineWidth: 1))
            if on {
                HStack(spacing: 7) {
                    if clip.isReading || isHandsFree { BarView.circle("xmark", .white.opacity(0.18)) }
                    if clip.translates { LanguageTag.label(tagName, width: nameWidth, on: chosen != nil).padding(.leading, isHandsFree ? 0 : 5) }
                    if clip == .readTranslated { LanguageTag.label(Translation.name(Self.own), width: readingWidth, on: true) }
                    wave.frame(maxWidth: .infinity)
                    if clip.isReading || isHandsFree { BarView.circle(clip.isReading ? "pause.fill" : "checkmark", .white) }
                }.padding(.horizontal, 5).transition(.opacity)
            } else if writing {
                HStack(spacing: 6) { ForEach(0..<3, id: \.self) { i in Circle().fill(.white).frame(width: 6, height: 6).opacity(0.35 + 0.65 * max(0, sin(t * 9 - Double(i) * 0.9))) } }
            }
        }
        .frame(width: open ? on ? pillWidth : 112 : 42, height: open ? 38 : 9).padding(.bottom, open ? 0 : 5)
        .animation(.spring(duration: 0.28, bounce: 0.18), value: open).animation(.spring(duration: 0.28, bounce: 0.18), value: pillWidth)
    }
    private var wave: some View { DemoWave(t: t, isLoud: t > talking.from && t < talking.to) }

    /// In the order of the real row: the language of the chat first, or else none.
    var languages: [String?] { clip == .pick ? [nil, Self.other, Self.third] : [Self.other, nil, Self.third] }
    /// Long names, as in Russian, would reach over the edge.
    private var rowScale: CGFloat {
        min(1, 370 / languages.reduce(8) { $0 + (LanguageRow.name($1) as NSString).size(withAttributes: [.font: LanguageTag.font]).width + 22 })
    }
    private var row: some View {
        HStack(spacing: 0) {
            ForEach(languages, id: \.self) { language in
                Text(LanguageRow.name(language)).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize().foregroundStyle(.white).padding(.horizontal, 11).frame(height: 28)
                    .background(Capsule().fill(language == chosen ? LanguageRow.fill(language) : .clear))
            }
        }.padding(4).background(Capsule().fill(.black.opacity(0.92))).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1)).fixedSize().scaleEffect(rowScale, anchor: .bottom)
    }
}

/// The bars of the pill, for pictures without a microphone.
struct DemoWave: View {
    let t: Double, isLoud: Bool
    var count = 14, scale: CGFloat = 1
    var body: some View {
        HStack(spacing: 3 * scale) {
            ForEach(0..<count, id: \.self) { i in
                let x = Double(i), level = isLoud ? 0.2 + 0.8 * abs(sin(t * 7 + x * 0.9) * sin(t * 2.3 + x * 0.37)) : 0
                Capsule().fill(.white).frame(width: 3 * scale, height: (3 + 16 * level) * scale)
            }
        }
    }
}

/// The first page: a voice goes into the pill, and text comes out.
struct WelcomeStage: View {
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var calm
    private var still: Bool { calm || Film.standsStill }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: still)) { now in WelcomeScene(t: still ? 3.2 : now.date.timeIntervalSince(start).truncatingRemainder(dividingBy: WelcomeScene.length)) }.accessibilityHidden(true)
    }
}
struct WelcomeScene: View {
    let t: Double
    static let length = 6.0, size = CGSize(width: 720, height: 360)
    var body: some View {
        let text = String(localized: "Yes, I’ll be there at eight."), part = min(max((t - 0.8) / 2.4, 0), 1), leaving = min(max((t - 5.4) / 0.4, 0), 1)
        ZStack {
            StageBackground()
            VStack(spacing: 34) {
                HStack(spacing: 0) {
                    Text(text.prefix(Int((Double(text.count) * part).rounded()))).font(.system(size: 27, weight: .semibold)).foregroundStyle(.black.opacity(0.86)).opacity(1 - leaving)
                    Capsule().fill(LanguageTag.color).frame(width: 3, height: 31).padding(.leading, 3).opacity(part > 0 && part < 1 || Int(t * 2) % 2 == 0 ? 1 : 0)
                    Spacer(minLength: 0)
                }.lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 26).frame(width: 500, height: 84)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white).shadow(color: .black.opacity(0.14), radius: 18, y: 8))
                DemoWave(t: t, isLoud: t > 0.6 && t < 3.3, count: 22, scale: 2).frame(width: 330, height: 84)
                    .background(Capsule().fill(.black.opacity(0.92)).shadow(color: LanguageTag.color.opacity(0.5), radius: 26, y: 10)).overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1.5))
            }.padding(.top, 20)
        }.frame(width: Self.size.width, height: Self.size.height).environment(\.layoutDirection, FilmScene.direction).environment(\.colorScheme, .light)
    }
}
