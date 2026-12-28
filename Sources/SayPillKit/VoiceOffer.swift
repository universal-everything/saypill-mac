import SwiftUI

/// Why a text can't be read as it is. The language is the one of the text, such as "zh".
enum MissingVoice: Equatable {
    case download(String), loading(String), failed(String), none(String)
    var isLoading: Bool { if case .loading = self { true } else { false } }
    /// Return loads it.
    var canLoad: Bool { switch self { case .download, .failed: true; default: false } }
}

/// Takes the place of the languages above the pill when someone wants no translation, but no voice on this Mac speaks the language of the text.
struct VoiceOffer: View {
    @ObservedObject var controller: DictationController
    let voice: MissingVoice
    static func text(_ voice: MissingVoice) -> String {
        switch voice {
        case .download(let language): String(localized: "\(Translation.name(language)) needs its own voice")
        case .loading(let language): String(localized: "Downloading the voice for \(Translation.name(language))")
        case .failed: String(localized: "The download didn’t work")
        case .none(let language): String(localized: "SayPill has no voice for \(Translation.name(language)) yet")
        }
    }
    private static func button(_ voice: MissingVoice) -> String? {
        switch voice {
        case .download(let language): String(localized: "Download \(KokoroPack.with(language)?.model.megabytes ?? 0) MB")
        case .failed: String(localized: "Try Again")
        default: nil
        }
    }
    private static let bar: CGFloat = 84
    private static func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: LanguageTag.font]).width.rounded(.up) }
    static func width(_ voice: MissingVoice) -> CGFloat { 14 + width(text(voice)) + (button(voice).map { 10 + 12 + width($0) + 7 + 22 + 6 + 4 } ?? (voice.isLoading ? 10 + bar + 18 : 18)) }

    var body: some View {
        HStack(spacing: 10) {
            Text(Self.text(voice)).font(Font(LanguageTag.font as CTFont)).lineLimit(1).fixedSize()
            if let button = Self.button(voice) {
                Button(action: controller.loadVoice) {
                    HStack(spacing: 7) {
                        Text(button).font(Font(LanguageTag.font as CTFont)).lineLimit(1).fixedSize()
                        Image(systemName: "return").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.26))).accessibilityHidden(true)
                    }.padding(.leading, 12).padding(.trailing, 6).frame(height: 32).background(Capsule().fill(LanguageTag.color)).contentShape(Capsule())
                }.buttonStyle(.plain)
            } else if case .loading(let language) = voice {
                let done = KokoroPack.with(language).map { controller.downloads[$0.id] ?? 1 } ?? 1
                Capsule().fill(.white.opacity(0.22)).frame(width: Self.bar, height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(LanguageTag.color).frame(width: max(5, Self.bar * done), height: 5) }
                    .accessibilityElement().accessibilityValue(Text(done, format: .percent.precision(.fractionLength(0))))
            }
        }
        .foregroundStyle(.white).padding(.leading, 14).padding(.trailing, Self.button(voice) == nil ? 18 : 4).frame(height: LanguageRow.height)
        .background(Capsule().fill(.black.opacity(0.92))).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .environment(\.colorScheme, .dark).onHover { controller.isOverRow = $0 }
    }
}
