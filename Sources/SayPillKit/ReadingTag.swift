import SwiftUI

/// From which language a passage is translated while it is read. `isOn` is false after the person stopped the translation.
struct ReadingTranslation: Equatable, Sendable {
    let from: String, to: String
    var isOn = true
    /// The voices speak the original too, so there is something to change to.
    let canStop: Bool
}

/// The translation inside the reading pill: a small icon. It shows the language for a moment, and under the mouse a tiny button to stop translating.
struct ReadingTag: Equatable {
    var translation: ReadingTranslation, isNamed = true, isOver = false
    /// Under the mouse it always says what the button is about.
    var name: String { Translation.name(translation.isOn || isOver ? translation.to : translation.from) }
    private var nameWidth: CGFloat { isNamed || isOver ? ((name as NSString).size(withAttributes: [.font: LanguageTag.font]).width + 9).rounded(.up) : 0 }
    private var buttonWidth: CGFloat { isOver && translation.canStop ? 21 : 0 }
    /// The Shift key, like in the pill of a dictation. Only if there is something to change to.
    private var keyWidth: CGFloat { translation.canStop ? 22 : 0 }
    var width: CGFloat { keyWidth + 28 + nameWidth + buttonWidth }
    var action: String { translation.isOn ? String(localized: "Stop translating") : String(localized: "Translate again") }

    var label: some View {
        HStack(spacing: 0) {
            if translation.canStop { Text(verbatim: "⇧").font(.system(size: 12, weight: .bold)).frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.26))).padding(.leading, 4) }
            Image(systemName: "translate").font(.system(size: 13, weight: .semibold)).frame(width: 28)
            Text(name).font(Font(LanguageTag.font as CTFont)).lineLimit(1).fixedSize().frame(width: nameWidth, alignment: .leading).clipped().opacity(nameWidth > 0 ? 1 : 0)
            Image(systemName: translation.isOn ? "stop.fill" : "play.fill").font(.system(size: 7, weight: .bold)).frame(width: 16, height: 16).background(Circle().fill(.white.opacity(0.3)))
                .frame(width: buttonWidth, alignment: .leading).clipped().opacity(buttonWidth > 0 ? 1 : 0)
        }.foregroundStyle(.white).frame(height: 26).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(translation.isOn ? LanguageTag.color : .white.opacity(0.2)))
    }
}
