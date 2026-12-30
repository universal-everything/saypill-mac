import AppKit
import SwiftUI

/// Draws the pictures for the README and the website from the real views, with made-up content.
public enum Screenshots {
    @MainActor public static func make(in folder: URL, icon: URL) throws {
        let name = "saypill-screenshots", store = UserDefaults(suiteName: name)!, temp = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: temp) }
        NSApplication.shared.applicationIconImage = NSImage(contentsOf: icon)
        let settings = Settings(store: store, folder: temp)
        settings.dictionary = ["SayPill", "Siobhan", "Köpenicker"]; settings.corrections = [Correction(heard: "my email", write: "tom@example.com")]

        func bar(_ phase: DictationController.Phase, _ output: Output = Output()) -> BarView {
            let c = DictationController(settings: settings)
            for v in [0.1, 0.3, 0.7, 0.9, 0.5, 0.2, 0.4, 0.8, 1, 0.6, 0.3, 0.5, 0.2, 0.1] as [Float] { c.meter.push(v) }
            if case .pasteYourself = phase { c.show(phase, seconds: 7.5) } else { c.phase = phase }
            c.output = output
            return BarView(controller: c)
        }
        // Each feature in one picture: what is said or heard, the window, and the pill.
        let email = "Hi Anna,\n\nThanks for the draft. I like the new structure, and the second chapter is much clearer now.\n\nBest regards,\nTom"
        let message = window("New Message", size: CGSize(width: 600, height: 210)) {
            Text(email).font(.system(size: 15)).lineSpacing(3).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color(nsColor: .textBackgroundColor))
        }
        try save(feature("person.wave.2.fill", "“hi Anna um thanks for the draft I like the new structure uh and the second chapter is much clearer now best regards Tom”", picture(message), bar(.recording(handsFree: true))), folder.appendingPathComponent("dictation.png"))

        let languages: Set = ["en", "es", "fr", "de"]
        let page = window("News", size: CGSize(width: 600, height: 186)) { SpanishPage() }
        var heard = Output(reading: ReadingTranslation(from: "es", to: "en", isOn: true, canStop: true), recent: [], usual: ["en", "de", "fr"], available: languages); heard.name(true)
        try save(feature("speaker.wave.2.fill", "“From Saturday, the market is back on the main square.”", picture(page), bar(.reading(.reading), heard)), folder.appendingPathComponent("reading.png"))

        let chat = window("María", size: CGSize(width: 600, height: 146)) { SpanishChat() }
        var written = Output(recent: ["es"], usual: ["fr", "de"], available: languages); written.find("es"); written.toggleRow()
        try save(feature("person.wave.2.fill", "“Yes, I’ll be there at eight, and I’m bringing cake!”", picture(chat), bar(.recording(handsFree: true), written)), folder.appendingPathComponent("translation.png"))

        func state(_ phase: DictationController.Phase, _ text: String) -> some View {
            HStack(spacing: 26) {
                bar(phase).fixedSize().frame(width: 460)
                Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(Color(white: 0.15)).frame(width: 240, alignment: .leading)
            }
        }
        try save(backdrop {
            VStack(spacing: 20) {
                state(.idle, "Waiting, barely visible")
                state(.recording(handsFree: false), "Hold Fn and talk")
                state(.recording(handsFree: true), "Tap Fn twice for hands-free")
                state(.working, "Turning speech into text")
                state(.translated("es", own: false, open: true), "Translated? Your own words are one click away")
                state(.reading(.reading), "Reading your screen to you")
                state(.pasteYourself("Couldn’t type here. Click a text field and paste:"), "No text field? Nothing gets lost")
            }
        }, folder.appendingPathComponent("pill.png"))

        InputSource.isAvailable = true  // as in a signed app
        let fresh = DictationController(settings: settings)
        try save(backdrop { picture(window("Set Up SayPill", size: SetupView.size, before: { fresh.micAllowed = true; fresh.keysAllowed = false; fresh.inputAdded = false; fresh.fullAccess = false; fresh.fnUse = .nothing }) { SetupView(setup: SetupModel(controller: fresh, from: .permissions)) }) }, folder.appendingPathComponent("setup.png"))

        // What people see who come from a version with access to all apps.
        for (n, (allowed, byHand)) in [(false, false), (true, false), (true, true)].enumerated() {
            let old = DictationController(settings: settings)
            let shot = window("SayPill", size: CGSize(width: 640, height: 640), before: { old.micAllowed = true; old.keysAllowed = true; old.inputAdded = allowed; old.fullAccess = true; old.removeByHand = byHand; old.fnUse = .nothing }) { SettingsView(controller: old) }
            try save(backdrop { picture(shot) }, folder.appendingPathComponent("old-\(n + 1).png"))
        }

        let spark = DictationController(settings: settings)
        let shot = window("SayPill", size: CGSize(width: 560, height: 700), before: { spark.fullAccess = false }) { Form { ExtendedAccess(controller: spark, open: true) }.formStyle(.grouped) }
        try save(backdrop { picture(shot) }, folder.appendingPathComponent("extended.png"))

        settings.readAloud = true
        let voices = DictationController(settings: settings), before = settings.voice
        (settings.voice, settings.naturalVoices, settings.naturalVoice) = (.f4, [KokoroPack.western.id], ["en": "am_puck", "es": KokoroPack.usual])
        let choice = window("SayPill", size: CGSize(width: 560, height: 1400), before: { voices.screenAllowed = true }) { Form { ReadAloudSections(controller: voices) }.formStyle(.grouped) }
        try save(backdrop { picture(choice) }, folder.appendingPathComponent("voices.png"))
        (settings.voice, settings.naturalVoices, settings.naturalVoice) = (before, [], [:])
        for page in [SettingsView.Page.general, .languages, .dictation, .translation, .reading, .dictionary, .permissions, .privacy] {
            let c = DictationController(settings: settings)
            let shot = window("SayPill", size: SettingsView.size, before: { c.micAllowed = true; c.keysAllowed = true; c.inputAdded = true; c.screenAllowed = true; c.fullAccess = page == .reading; c.fnUse = .nothing }) { SettingsView(controller: c, page: page, isPicture: true) }
            try save(backdrop { picture(shot) }, folder.appendingPathComponent("settings-\(page).png"))
        }
    }

    /// WRITES=es,fr,it: the languages someone wants to translate into.
    private static var manyLanguages: [String] { (ProcessInfo.processInfo.environment["WRITES"] ?? "").split(separator: ",").map(String.init) }
    /// One page of the settings as people see it, and one so high that everything fits.
    @MainActor public static func page(_ name: String, in folder: URL) throws {
        let store = UserDefaults(suiteName: "saypill-page")!, temp = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-page")
        defer { store.removePersistentDomain(forName: "saypill-page"); try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if name == "setup" {  // the page with the languages, as someone new sees it
            let settings = Settings(store: store, folder: temp), c = DictationController(settings: settings); c.isHere = { _ in ProcessInfo.processInfo.environment["HERE"] != nil }; c.fnUse = ProcessInfo.processInfo.environment["FN"] != nil ? .press : .nothing; c.loads = { model, _ in c.downloads[model.id] = 0.45 }
            settings.spoken = (ProcessInfo.processInfo.environment["SPOKEN"] ?? "de,en").split(separator: ",").compactMap { SpokenLanguage(rawValue: String($0)) }
            settings.writesIn = manyLanguages
            return try save(backdrop { picture(window("Set Up SayPill", size: SetupView.size) { SetupView(setup: SetupModel(controller: c, from: ProcessInfo.processInfo.environment["STEP"].flatMap(Int.init).flatMap(SetupModel.Step.init) ?? .languages)) }) }, folder.appendingPathComponent("setup.png"))
        }
        guard let page = SettingsView.Page.allCases.first(where: { "\($0)" == name }) else { print("pages: \(SettingsView.Page.allCases)"); return }
        let settings = Settings(store: store, folder: temp), language = Bundle.main.preferredLocalizations.first ?? "en"
        // As on a Mac where everything is allowed, and as on a new one.
        InputSource.isAvailable = true
        for (state, isNew) in [("", false), ("-new", true)] {
            settings.readAloud = true; settings.spoken = [.de, .en]; settings.writesIn = manyLanguages.isEmpty ? ["es"] : manyLanguages; if name == "models", let more = ProcessInfo.processInfo.environment["SPOKEN"] { settings.spoken = more.split(separator: ",").compactMap { SpokenLanguage(rawValue: String($0)) } }
            func shot(_ size: CGSize) -> NSImage {
                let c = DictationController(settings: settings); c.isHere = { $0.id == SpeechModel.all[0].id || !isNew && $0.id == Voice.model.id }
                if isNew { c.downloads[Voice.model.id] = 0.45 }
                return window("SayPill", size: size, before: { c.micAllowed = true; c.keysAllowed = !isNew; c.inputAdded = !isNew; c.screenAllowed = !isNew; c.fullAccess = false; c.fnUse = .nothing }) { SettingsView(controller: c, page: page, height: size.height, isPicture: !isNew) }
            }
            try save(backdrop { picture(shot(SettingsView.size)) }, folder.appendingPathComponent("\(name)-\(language)\(state).png"))
            if [.languages, .dictation, .translation, .reading, .models, .permissions].contains(page) { try save(picture(shot(CGSize(width: SettingsView.size.width, height: 1500))), folder.appendingPathComponent("\(name)-\(language)\(state)-all.png")) }
        }
        if page == .emojis { try save(picture(window("SayPill", size: CGSize(width: 640, height: 2500)) { EmojisView(settings: settings) }).padding(30).background(Color(white: 0.9)), folder.appendingPathComponent("\(name)-\(language)-all.png")) }
    }
    /// What someone says or hears is above the window, and the pill below it.
    @MainActor private static func feature(_ icon: String, _ said: String, _ window: some View, _ bar: BarView) -> some View {
        backdrop {
            VStack(spacing: 26) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(LanguageTag.color).frame(width: 28, height: 21)
                    Text(said).font(.system(size: 16, weight: .medium)).lineSpacing(2).foregroundStyle(.black.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                }.padding(.horizontal, 18).padding(.vertical, 14).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.92)))
                    .frame(maxWidth: 600, alignment: .leading)
                window
                bar.fixedSize().scaleEffect(1.25, anchor: .top).padding(.bottom, 22)
            }
        }
    }
    @MainActor private static func picture(_ image: NSImage) -> some View {
        Image(nsImage: image).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.black.opacity(0.12), lineWidth: 0.5)).shadow(color: .black.opacity(0.28), radius: 24, y: -12)
    }
    @MainActor private static func backdrop<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content().padding(.vertical, 48).frame(width: 800)
            .background(LinearGradient(colors: [Color(red: 0.80, green: 0.88, blue: 1), Color(red: 0.96, green: 0.82, blue: 0.90)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    /// A complete window with its title bar, never shown on screen.
    @MainActor private static func window<V: View>(_ title: String, size: CGSize, before: () -> Void = {}, @ViewBuilder _ content: () -> V) -> NSImage {
        let window = FrontWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.title = title; window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: content().frame(width: size.width, height: size.height).environment(\.controlActiveState, .key))
        wait(); before(); wait()
        let frame = window.contentView!.superview!, rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
        frame.cacheDisplay(in: frame.bounds, to: rep)
        return NSImage(size: frame.bounds.size, flipped: false) { rect in
            NSColor(white: 0.96, alpha: 1).setFill(); rect.fill()
            return rep.draw(in: rect)
        }
    }
    @MainActor private static func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.4)) }

    @MainActor private static func save(_ view: some View, _ url: URL) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.appearance = NSAppearance(named: .aqua); host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        host.layoutSubtreeIfNeeded(); wait()
        let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: url)
    }
}

/// A page in another language, with the line below the words that are read.
private struct SpanishPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Los sábados, mercado").font(.system(size: 23, weight: .bold)).padding(.bottom, 4)
            Text(verbatim: "Desde el sábado, el mercado estará otra vez en la plaza mayor.").overlay(alignment: .bottomLeading) {
                GeometryReader { g in Capsule().fill(Color(nsColor: ReadingLine.color)).frame(width: g.size.width * 0.62, height: 3.5).offset(y: g.size.height + 1) }
            }.overlay(alignment: .bottomLeading) {
                Image(systemName: "cursorarrow").font(.system(size: 22, weight: .medium)).foregroundStyle(.black).shadow(color: .white, radius: 1).offset(x: 52, y: 20)
            }
            Text(verbatim: "Habrá fruta, pan y flores de los pueblos de la región.")
            Text(verbatim: "Abre a las ocho y cierra a las dos de la tarde.")
        }.font(.system(size: 17)).foregroundStyle(.black.opacity(0.88)).padding(26).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.white)
    }
}

/// A chat in another language.
private struct SpanishChat: View {
    var body: some View {
        VStack(spacing: 14) {
            Text(verbatim: "¿Vienes a cenar esta noche?").foregroundStyle(.black.opacity(0.88)).padding(.horizontal, 15).padding(.vertical, 9).background(Capsule().fill(Color(white: 0.92))).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "Sí, llego a las ocho, ¡y llevo tarta!").foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 9).background(Capsule().fill(LanguageTag.color)).frame(maxWidth: .infinity, alignment: .trailing)
        }.font(.system(size: 16)).padding(26).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.white)
    }
}

/// Draws its controls as in the window in front, without being shown.
private final class FrontWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
