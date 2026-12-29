import SwiftUI

/// Every model SayPill can use, what each one is for, and how to get it, switch it off or delete it.
struct ModelsPage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @State private var removesVoices = false
    init(controller: DictationController) { self.controller = controller; settings = controller.settings }

    var body: some View {
        if let problem = controller.downloadProblem ?? controller.voicesProblem { Section { Text("The download didn’t work. \(problem)").foregroundStyle(.orange) } }
        speech
        translation
        voices
        builtIn
    }

    // MARK: Listening

    private var speech: some View {
        Section {
            ForEach(SpeechModel.all) { model in
                ModelRow(controller: controller, model: model, about: [model.about(), "\(model.languageNames)"], canStop: !controller.missingSpeech.contains { $0.id == model.id }) { controller.getSpeech(model) } here: {
                    if controller.isInUse(model) { Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else {
                        Trash(name: model.name) { controller.removeSpeech(model) }
                        Button("Use") { controller.use(model) }
                    }
                }
            }
            small
            Picker(selection: $settings.idleMinutes) {
                Text("1 minute").tag(1); Text("5 minutes").tag(5); Text("15 minutes").tag(15); Text("Never").tag(0)
            } label: {
                Text("Free up memory after")
                Text("SayPill uses about 600 MB of memory while it’s ready to listen. If you don’t dictate for a while, it frees that memory. It gets ready again when you start your next dictation.")
            }
        } header: { ModelsHeader(title: "Speech recognition", about: "Writes down what you say.", more: "SayPill chooses the speech model that fits your languages. You can also do that yourself.") }
    }

    /// The ones for the person's own languages come first. Nobody needs the others unless they say that they speak these languages.
    @ViewBuilder private var small: some View {
        let mine = SmallModels.packs(for: settings.spoken), others = SmallModels.all.filter { one in !mine.contains { $0.id == one.id } }
        LabeledContent { EmptyView() } label: {
            Text(verbatim: SmallModels.all[0].name)
            Text("For languages that the other two don’t know or understand less well. Each one is a small download.")
            Text(SmallModels.all[0].credit).font(.caption)
        }
        ForEach(mine, content: small)
        Disclosure("More languages") { ForEach(others, content: small) }
    }
    private func small(_ model: SpeechModel) -> some View {
        ModelRow(controller: controller, model: model, title: Self.list(model.languages.map(\.label)), about: [], isPart: true, canStop: !controller.missingSpeech.contains { $0.id == model.id }) { controller.getSpeech(model) } here: {
            if controller.isInUse(model) { Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else {
                Trash(name: model.languages.map(\.label).joined(separator: ", ")) { controller.removeSpeech(model) }
                if model.languages.contains(where: settings.spoken.contains) { Button("Use") { controller.use(model) } }
            }
        }
    }

    // MARK: Translating

    private var translation: some View {
        Section {
            if controller.languages.translator == nil {
                LabeledContent { Text("Needs macOS 26 or later") } label: { Text("Apple’s translation") }
            } else {
                LabeledContent { BuiltIn() } label: { Text("Apple’s translation"); Text("Comes from Apple. Uses little memory.") }
                if BetterTranslation.isPossible {
                    let model = BetterTranslation.model
                    ModelRow(controller: controller, model: model, about: [model.note, "More languages: \(Self.list(BetterTranslation.extra.map(Translation.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }))"] + (settings.betterTranslation || !controller.isHere(model) ? [] : ["Switched off. SayPill only uses it for languages that Apple doesn’t know."]),
                             stop: controller.stopBig) { settings.betterTranslation = true; controller.loadBig() } here: {
                        Trash(name: model.name, action: controller.removeBetterTranslation)
                        ModelSwitch(name: model.name, isOn: $settings.betterTranslation)
                    }
                }
            }
        } header: { ModelsHeader(title: "Translation", about: "Translates what you dictate, and what SayPill reads to you.") }
    }

    // MARK: Reading

    private var voices: some View {
        Section {
            ModelRow(controller: controller, model: Voice.model, about: [Voice.model.note, "The default voices. Read Screen needs them, so both are switched on and off together."]) { controller.download(Voice.model) } here: {
                Trash(name: Voice.model.name) { removesVoices = true }
                ModelSwitch(name: Voice.model.name, isOn: $settings.readAloud)
            }
            if KokoroPack.isPossible {
                ForEach(KokoroPack.allCases) { pack in
                    ModelRow(controller: controller, model: pack.model, title: "Kokoro: " + Self.list(pack.languages.map(Translation.name)), about: [pack == .chinese ? "The default voice doesn’t speak this language." : "More natural voices"]) { controller.download(pack) } here: {
                        Trash(name: pack.model.name) { controller.remove(pack) }
                        if pack != .chinese { ModelSwitch(name: pack.model.name, isOn: Binding { controller.isOn(pack) } set: { controller.turn(pack, $0) }) }
                    }
                }
            }
        } header: { ModelsHeader(title: "Voices", about: "For Read Screen. You choose the voices there.") }
        .confirmationDialog("Remove the default voices?", isPresented: $removesVoices) {
            Button("Remove", role: .destructive, action: controller.removeVoices)
            Button("Cancel", role: .cancel) {}
        } message: { Text("This also turns Read Screen off. If you turn it on again, SayPill downloads the voices again.") }
    }

    // MARK: What macOS brings

    private var builtIn: some View {
        Section {
            LabeledContent { BuiltIn() } label: { Text("Text recognition"); Text("Finds the text in a window, for Read Screen and to see the language of a chat.") }
            LabeledContent { BuiltIn() } label: { Text(verbatim: "Apple Intelligence"); Text("Helps to split long dictations into paragraphs, if it’s on.") }
        } header: { ModelsHeader(title: "Part of macOS", about: "SayPill uses these too. They need no download.") }
    }

    static func list(_ names: [String]) -> String {
        let list = ListFormatter(); list.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        return list.string(from: names) ?? ""
    }
}

private struct ModelsHeader: View {
    let title: LocalizedStringResource, about: LocalizedStringResource
    var more: LocalizedStringResource?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            (more.map { Text(about) + Text(verbatim: " ") + Text($0) } ?? Text(about)).font(.callout).fontWeight(.regular).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
private struct BuiltIn: View { var body: some View { Label("Built in", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }
private struct Trash: View {
    let name: String, action: () -> Void
    var body: some View { Button(action: action) { Image(systemName: "trash") }.help("Remove").accessibilityLabel("Remove \(name)") }
}
private struct ModelSwitch: View {
    let name: String
    @Binding var isOn: Bool
    var body: some View { Toggle(isOn: $isOn) { Text(verbatim: name) }.labelsHidden().toggleStyle(.switch).controlSize(.small) }
}

/// One model with its download. `here`: what can be done with it once it's on this Mac.
private struct ModelRow<Here: View>: View {
    @ObservedObject var controller: DictationController
    let model: SpeechModel
    var title: String?
    let about: [LocalizedStringResource]
    /// One of several under the same name, which has the credit.
    var isPart = false
    var canStop = true, stop: (() -> Void)?
    let load: () -> Void
    @ViewBuilder let here: Here

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                if let progress = controller.downloads[model.id] {
                    ProgressView(value: progress).frame(width: 80)
                    Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                    if canStop { Button("Stop") { if let stop { stop() } else { controller.stopByHand(model) } } }
                } else if controller.preparing.contains(model.id) { ProgressView().controlSize(.small); Text("Getting ready…") }
                else if !controller.isHere(model) { Button("Download \(Self.size(model))", action: load) }
                else { here }
            }.fixedSize()
        } label: {
            Text(verbatim: title ?? model.name).padding(.leading, isPart ? 14 : 0)
            ForEach(Array(about.enumerated()), id: \.offset) { Text($1) }
            if isPart {} else if model.id == Voice.model.id { VoiceRules() }  // their licence asks for it wherever they can be downloaded
            else if controller.isHere(model) { (Text(model.credit) + Text(verbatim: " " + Self.size(model))).font(.caption) } else { Text(model.credit).font(.caption) }
        }
    }
    static func size(_ model: SpeechModel) -> String { model.megabytes < 1000 ? "\(model.megabytes) MB" : BetterTranslation.size }
}
