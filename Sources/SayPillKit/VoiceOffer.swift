import SwiftUI

/// What is missing. The first four are about a text that no voice can read as it is, with its language, such as "zh". The others are about a language that only the bigger translation model knows.
enum MissingVoice: Equatable {
    case download(String), loading(String), failed(String), none(String)
    case big(String), loadingBig(String), failedBig(String)
    var isLoading: Bool { switch self { case .loading, .loadingBig: true; default: false } }
    var isBig: Bool { switch self { case .big, .loadingBig, .failedBig: true; default: false } }
    var language: String { switch self { case .download(let l), .loading(let l), .failed(let l), .none(let l), .big(let l), .loadingBig(let l), .failedBig(let l): l } }
    /// It has a button. Return does the same, except for the big ones.
    var canLoad: Bool { switch self { case .download, .failed, .big, .failedBig: true; default: false } }
}

/// Takes the place of the languages above the pill when someone wants no translation, but no voice on this Mac speaks the language of the text.
struct VoiceOffer: View {
    @ObservedObject var controller: DictationController
    let voice: MissingVoice
    static func text(_ voice: MissingVoice) -> String {
        switch voice {
        case .download(let language): String(localized: "\(Translation.name(language)) needs its own voice")
        case .loading(let language): String(localized: "Downloading the voice for \(Translation.name(language))")
        case .failed, .failedBig: String(localized: "The download didn’t work")
        case .big(let language): String(localized: "\(Translation.name(language)) needs a big download")
        case .loadingBig(let language): String(localized: "Loading \(Translation.name(language))")
        case .none(let language): String(localized: "SayPill has no voice for \(Translation.name(language)) yet")
        }
    }
    private static func button(_ voice: MissingVoice) -> String? {
        switch voice {
        case .download(let language): String(localized: "Download \(KokoroPack.with(language)?.model.megabytes ?? 0) MB")
        case .failed, .failedBig: String(localized: "Try Again")
        case .big: String(localized: "Download \(BetterTranslation.size)")
        default: nil
        }
    }
    private static let bar: CGFloat = 84
    /// Spinner, percent, minutes and the button to stop.
    private static let big: CGFloat = 26 + 44 + 74 + 34
    private static func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: LanguageTag.font]).width.rounded(.up) }
    static func width(_ voice: MissingVoice) -> CGFloat { 14 + width(text(voice)) + (button(voice).map { 10 + 12 + width($0) + (voice.isBig ? 12 : 7 + 22 + 6) + 4 } ?? (voice.isBig ? big : voice.isLoading ? 10 + bar + 18 : 18)) }

    var body: some View {
        HStack(spacing: 10) {
            if case .loadingBig = voice { ProgressView().controlSize(.small).frame(width: 16) }
            Text(Self.text(voice)).font(Font(LanguageTag.font as CTFont)).lineLimit(1).fixedSize()
            if let button = Self.button(voice) {
                Button(action: controller.loadVoice) {
                    HStack(spacing: 7) {
                        Text(button).font(Font(LanguageTag.font as CTFont)).lineLimit(1).fixedSize()
                        if !voice.isBig { Image(systemName: "return").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.26))).accessibilityHidden(true) }
                    }.padding(.leading, 12).padding(.trailing, voice.isBig ? 12 : 6).frame(height: 32).background(Capsule().fill(LanguageTag.color)).contentShape(Capsule())
                }.buttonStyle(.plain)
            } else if case .loadingBig = voice {
                HStack(spacing: 0) {
                    Text(controller.downloads[BetterTranslation.model.id] ?? 1, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 44, alignment: .leading)
                    Text(verbatim: DownloadPace.text(controller.pace[BetterTranslation.model.id]?.left) ?? "").foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 64, alignment: .leading)
                    Button(action: controller.stopBig) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 34, height: 32).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Stop").help("Stop")
                }.font(Font(LanguageTag.font as CTFont))
            } else if case .loading(let language) = voice {
                let done = KokoroPack.with(language).map { controller.downloads[$0.id] ?? 1 } ?? 1
                Capsule().fill(.white.opacity(0.22)).frame(width: Self.bar, height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(LanguageTag.color).frame(width: max(5, Self.bar * done), height: 5) }
                    .accessibilityElement().accessibilityValue(Text(done, format: .percent.precision(.fractionLength(0))))
            }
        }
        .foregroundStyle(.white).padding(.leading, 14).padding(.trailing, voice == .loadingBig(voice.language) || Self.button(voice) != nil ? 4 : 18).frame(height: LanguageRow.height)
        .background(Capsule().fill(.black.opacity(0.92))).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .environment(\.colorScheme, .dark).onHover { controller.isOverRow = $0 }
    }
}
