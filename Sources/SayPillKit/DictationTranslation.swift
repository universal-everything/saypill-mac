import SwiftUI
import Translation

/// Dictations that come out in another language: turning it on, how to choose, and what it needs.
struct DictationTranslation: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    init(controller: DictationController) { self.controller = controller; settings = controller.settings }

    var body: some View {
        Section {
            if controller.languages.translator == nil {
                LabeledContent { Text("Needs macOS 26 or later") } label: { Text("Translate while I dictate") }
            } else {
                if let pair = controller.missingPair { MissingPair(controller: controller, pair: pair) }
                Toggle(isOn: $settings.translatesDictation) {
                    Text("Translate while I dictate")
                    Text("The pill shows the language your words will come out in. The translation happens on this Mac.")
                }
                if settings.translatesDictation {
                    KeyRow(keys: "Tap `⇧ Shift` while you talk", does: "Turns translation on or off")
                    KeyRow(keys: "Then press `⇥ Tab`, `←` or `→`", does: "Changes the language")
                    KeyRow(keys: "Press `↩ Return`", does: "Takes this language")
                    KeyRow(keys: "Say “in Spanish” first", does: "Translates what you say after it")
                    Toggle(isOn: $settings.recognizesChat) {
                        Text("Recognize the language of the chat")
                        Text("When you start to dictate, SayPill looks at the messages in the window you’re writing in. If it isn’t sure about the language, it doesn’t translate.")
                    }
                    if settings.recognizesChat, !controller.screenAllowed {
                        PermissionRow(controller.screenPermission("Lets SayPill see the messages. It looks only once, when you start to dictate. The picture is never saved or sent."))
                    }
                }
            }
        } header: { Text("When you write") }
        if controller.languages.translator != nil, settings.translatesDictation { Section("Try it") { TranslationPractice(controller: controller) } }
    }
}

/// A dictation wasn't translated because this Mac lacks a language. macOS asks before it downloads one.
struct MissingPair: View {
    @ObservedObject var controller: DictationController
    let pair: LanguagePair
    var ready: (() -> Void)?
    @State private var asking = false
    var body: some View {
        let row = LabeledContent { Button("Download…") { asking = true }.buttonStyle(.borderedProminent).disabled(asking) } label: {
            Label { Text(verbatim: Translation.name(pair.unknown())) } icon: { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange) }
            Text("Your Mac needs this language to translate your text.")
        }
        if #available(macOS 26, *) { row.modifier(PairDownload(controller: controller, pair: pair, ready: ready, asking: $asking)) } else { row }
    }
}
@available(macOS 26, *) private struct PairDownload: ViewModifier {
    @ObservedObject var controller: DictationController
    let pair: LanguagePair
    let ready: (() -> Void)?
    @Binding var asking: Bool
    @State private var request: TranslationSession.Configuration?
    func body(content: Content) -> some View {
        content.onChange(of: asking) { _, now in
            guard now else { request = nil; return }
            request = .init(source: .init(identifier: pair.from), target: .init(identifier: pair.to))
            if #available(macOS 26.4, *) { request?.preferredStrategy = UserDefaults.standard.bool(forKey: "smallTranslator") ? .lowLatency : .highFidelity }
        }
        .translationTask(request) { session in
            try? await session.prepareTranslation()
            asking = false
        }
        .task(id: pair) {  // macOS doesn't say when the download is done
            while !Task.isCancelled, let translator = controller.languages.translator {
                if await translator.state(from: pair.from, to: pair.to) == .ready { if let ready { ready() } else { controller.missingPair = nil }; return }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}
