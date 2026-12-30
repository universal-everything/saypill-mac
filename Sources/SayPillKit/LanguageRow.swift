import AppKit
import SwiftUI

/// The language that the dictation comes out in, inside the pill.
struct LanguageTag: View {
    let output: Output, action: () -> Void
    static let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)

    /// Nobody has chosen anything, and the chat wasn't recognized or is in the user's own language: only a reminder that Shift works.
    static func isHint(_ output: Output) -> Bool { output.chosen == nil && !output.isDecided && (output.found == nil || output.isAtHome) && !output.isOpen }
    static func name(_ output: Output) -> String {
        isHint(output) && !output.isOver ? String(localized: "Translate") : output.chosen.map(Translation.name) ?? String(localized: "Not translated")
    }
    /// With the space next to it. 0 if translation is off.
    static func width(_ output: Output) -> CGFloat { output.isOn ? keyWidth + 8 + nameWidth(output) : 0 }
    static let keyWidth: CGFloat = 52
    private static func nameWidth(_ output: Output) -> CGFloat { output.showsName ? nameWidth(name(output)) : 0 }
    static func nameWidth(_ name: String) -> CGFloat { ((name as NSString).size(withAttributes: [.font: font]).width + 9).rounded(.up) }
    static func width(_ text: String) -> CGFloat { ((text as NSString).size(withAttributes: [.font: font]).width + 28).rounded(.up) }

    var body: some View {
        Button(action: action) { Self.label(Self.name(output), width: Self.nameWidth(output), on: output.chosen != nil).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(Self.name(output)).accessibilityLabel(Self.name(output)).accessibilityHint("Changes the language")
    }
    /// The Shift key and what it is for, blue while SayPill translates. The name slides away to the right.
    static func label(_ name: String, width: CGFloat, on: Bool) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: "⇧").font(.system(size: 12, weight: .bold)).frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.26))).padding(.leading, 4)
            Image(systemName: "translate").font(.system(size: 13, weight: .semibold)).frame(width: keyWidth - 22)
            Text(name).font(Font(font as CTFont)).lineLimit(1).fixedSize().frame(width: width, alignment: .leading).clipped().opacity(width > 0 ? 1 : 0)
        }.foregroundStyle(.white).frame(height: 26).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? color : .white.opacity(0.2)))
    }
    static func text(_ text: String, on: Bool) -> some View {
        Text(text).font(Font(font as CTFont)).foregroundStyle(.white).lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(on ? color : .white.opacity(0.18))).contentShape(Capsule())
    }
    static let color = Color(red: 0x6B / 255, green: 0x78 / 255, blue: 0xF0 / 255)
}

/// The languages to choose from with Tab, the arrow keys or the mouse, above the pill. All others are in a menu at the end.
struct LanguageRow: View {
    @ObservedObject var controller: DictationController
    let output: Output
    static let height: CGFloat = 40
    static func name(_ language: String?) -> String { language.map(Translation.name) ?? String(localized: "Don’t translate") }
    static func width(_ output: Output) -> CGFloat { output.offer.map(VoiceOffer.width) ?? output.choices.reduce(8 + 36 + keyWidth + (loads(output) ? arrow : 0)) { $0 + width($1) } }
    /// "Don't translate" needs a voice that has to be downloaded first.
    private static func loads(_ output: Output) -> Bool { output.needsVoice.map { KokoroPack.isPossible && KokoroPack.with($0) != nil } ?? false }
    private static let arrow: CGFloat = 17
    private static let keyWidth: CGFloat = 34
    /// Not translating isn't a language, so it is gray.
    static func fill(_ language: String?) -> Color { language == nil ? Color(white: 0.42) : LanguageTag.color }
    private static func width(_ language: String?) -> CGFloat { ((name(language) as NSString).size(withAttributes: [.font: LanguageTag.font]).width + 24).rounded(.up) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(output.choices, id: \.self) { language in
                let on = language == output.chosen, loads = language == nil && Self.loads(output)
                Button { controller.choose(language) } label: {
                    HStack(spacing: 5) {
                        Text(Self.name(language)).font(Font(LanguageTag.font as CTFont)).lineLimit(1).fixedSize()
                        if loads { Image(systemName: "arrow.down.circle").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true) }
                    }.foregroundStyle(.white.opacity(language == nil && !on ? 0.55 : 1)).frame(width: Self.width(language) + (loads ? Self.arrow : 0), height: 32)
                        .background(Capsule().fill(on ? Self.fill(language) : .clear)).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Button(action: controller.takeLanguage) {
                Image(systemName: "return").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 20).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.26))).frame(width: Self.keyWidth, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Done").help("Done")
            Menu {
                // The row has room for three. All others that the person has chosen come first here.
                let all = DictationController.parts(controller.offered, mine: controller.settings.writesIn, needsBig: controller.languages.needsBig)
                ForEach(all.mine, id: \.self) { language in Button(Translation.name(language)) { controller.choose(language) } }
                if !all.mine.isEmpty, !all.others.isEmpty { Divider() }
                ForEach(all.others, id: \.self) { language in Button(Translation.name(language)) { controller.choose(language) } }
                // One download brings all of these.
                if !all.big.isEmpty { Section("One download for all of these") { ForEach(all.big, id: \.self) { language in Button("\(Translation.name(language)) (needs a \(BetterTranslation.size) download)") { controller.choose(language) } } } }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 36, height: 32).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).frame(width: 36).accessibilityLabel("More languages").help("More languages")
        }
        .foregroundStyle(.white).padding(.horizontal, 4).frame(height: Self.height)
        .background(Capsule().fill(.black.opacity(0.92))).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .environment(\.colorScheme, .dark).onHover { controller.isOverRow = $0 }
    }
}
