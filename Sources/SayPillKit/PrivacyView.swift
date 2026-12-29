import SwiftUI

enum Links {
    static let sourceCode = URL(string: "https://github.com/universal-everything/saypill-mac")!
    static let publisher = URL(string: "https://universaleverything.io")!
    static let license = URL(string: "https://polyformproject.org/licenses/shield/1.0.0")!
}

/// Every statement here has to stay true in the code.
struct PrivacyView: View {
    var body: some View {
        Form {
            Section {
                fact("lock.fill", "Everything runs on this Mac", "Your voice is turned into text right here. SayPill has no accounts, no tracking and no ads.")
                fact("waveform", "Your voice is never saved", "SayPill keeps the sound only until it has turned it into text. Then it’s gone.")
                fact("network", "When SayPill goes online", "It downloads speech models and voices from huggingface.co, or from GitHub if that doesn’t work. Once a day, it asks saypill.com whether there’s an update, and updates come from GitHub. Your voice and your text are never sent. You can turn off the daily check under General.",
                     "If you dictate in German, your Mac may download word data from Apple, to get capital letters right. Your text is never sent.")
            }
            Section("What SayPill looks at") {
                fact("keyboard", "Your keyboard", "SayPill notices when you press the dictation key. While you dictate, it also notices other keys, so that you can cancel with `Esc`. It never saves what you type.")
                fact("text.cursor", "Where your text goes", "SayPill checks which app you’re using, so that the text fits: emails get a greeting line, and Terminal gets no line breaks. It also reads the words around your cursor, to get spaces and capital letters right. It never saves any of this.", Permissions.allApps ? "Because you allowed extended access, it also checks what kind of text field you’re in and the window title in your browser." : nil)
                fact("speaker.wave.2", "Your screen, when it reads to you", "Only if Read Screen is on: when you press the keys for it, SayPill takes a picture of the window under your mouse and recognizes the text in it, on this Mac. It keeps doing that while it reads and then stops. The pictures and the text are never saved or sent.")
                fact("bubble.left.and.bubble.right", "The chat, when it translates for you", "Only if you turn this on: when you start to dictate, SayPill takes one picture of the window you’re writing in, to recognize the language of the messages. That happens on this Mac. The picture and the text are never saved or sent.")
                fact("character.bubble", "Translation", "If you turn it on, SayPill translates what you dictate or what it reads to you. That happens on this Mac, with Apple’s translation. Your Mac may download languages from Apple for it. Apple can learn that SayPill translates and between which languages, but never the text.",
                     BetterTranslation.isPossible ? "If you choose “More natural”, or a language that Apple doesn’t know, a model in SayPill translates instead, also on this Mac. SayPill downloads it from huggingface.co. Apple’s translation steps in when that model can’t translate something." : nil)
                fact("text.alignleft", "Paragraphs", "On macOS 26 or later, Apple’s AI can help split long dictations into paragraphs. That also happens on this Mac.")
            }
            Section("What SayPill saves") {
                fact("clock", "History", "SayPill saves your last 200 dictations, so that you can copy them again. They stay on this Mac and are not part of your Time Machine backups. You can delete them or turn this off under History.")
                fact("gearshape", "Settings and dictionary", "These also stay on this Mac.")
            }
            Section { Link(destination: Links.sourceCode) { Label("Check it yourself: SayPill’s code is public", systemImage: "chevron.left.forwardslash.chevron.right") } }
        }.formStyle(.grouped)
    }
    private func fact(_ icon: String, _ title: LocalizedStringResource, _ text: LocalizedStringResource, _ more: LocalizedStringResource? = nil) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                keyText(text, size: 12).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let more { Text(more).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        } icon: { Image(systemName: icon).foregroundStyle(.secondary) }
    }
}
