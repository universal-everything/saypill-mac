import AppKit
import SwiftUI

/// Someone else's work that SayPill uses, credited the way its licence asks for.
struct Credit: Identifiable {
    let name: String, use: LocalizedStringResource, license: String
    /// The full text inside the app, where the licence asks for it to travel along.
    var file: String?
    let source: URL, licenseURL: URL
    var id: String { name }

    private static let apache = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!
    /// Keep this in step with Package.swift and SpeechModel.all.
    static let all = [
        Credit(name: "FluidAudio", use: "By FluidInference. Runs the speech models and voices. Included unchanged.", license: "Apache 2.0", file: "Apache-2.0",
               source: URL(string: "https://github.com/FluidInference/FluidAudio")!, licenseURL: apache),
        Credit(name: "llama.cpp", use: "By the ggml authors. Runs the model for more natural translation. Included unchanged.", license: "MIT", file: "llama.cpp",
               source: URL(string: "https://github.com/ggml-org/llama.cpp")!, licenseURL: URL(string: "https://github.com/ggml-org/llama.cpp/blob/b13721/LICENSE")!),
        Credit(name: "Sparkle", use: "By Andy Matuschak, the Sparkle Project and contributors. Finds and installs updates. Included unchanged, except for two parts that SayPill doesn’t need.", license: "MIT", file: "Sparkle",
               source: URL(string: "https://github.com/sparkle-project/Sparkle")!, licenseURL: URL(string: "https://github.com/sparkle-project/Sparkle/blob/2.11.0/LICENSE")!),
        Credit(name: "Cohere Transcribe 2.0 Nano", use: "By Cohere and Cohere Labs. A speech model. SayPill downloads it if your languages need it. FluidInference converted it for Macs (Core ML).", license: "Apache 2.0", file: "Apache-2.0",
               source: URL(string: "https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano")!, licenseURL: apache),
        Credit(name: "Parakeet Ultra", use: "By Moondream, based on Parakeet TDT 0.6B v3 by NVIDIA. A speech model. SayPill downloads it if your languages need it. FluidInference converted it for Macs (Core ML).", license: "CC BY 4.0",
               source: URL(string: "https://huggingface.co/moondream/parakeet-ultra")!, licenseURL: URL(string: "https://creativecommons.org/licenses/by/4.0/")!),
        Credit(name: "TinyASR", use: "By Telegram. Small speech models for some languages, and the code that runs them. SayPill downloads the ones your languages need. They use Silero VAD (MIT) to notice when someone speaks.", license: "Apache 2.0", file: "Apache-2.0",
               source: URL(string: "https://github.com/dkaraush/tinyasr")!, licenseURL: apache),
        Credit(name: "Supertonic 3", use: "By Supertone. The voices that read your screen to you. SayPill downloads them while Read Screen is on. The licence forbids some uses, such as deceiving or harming people. FluidInference converted it for Macs (Core ML).", license: "OpenRAIL-M", file: "OpenRAIL-M",
               source: URL(string: "https://huggingface.co/Supertone/supertonic-3")!, licenseURL: URL(string: "https://huggingface.co/FluidInference/supertonic-3-coreml/blob/main/LICENSE")!),
        Credit(name: "Kokoro", use: "By hexgrad. More natural voices for some languages. SayPill downloads them if they fit your languages, or if you choose them. FluidInference converted it for Macs (Core ML).", license: "Apache 2.0, MIT, BSD", file: "Kokoro",
               source: URL(string: "https://huggingface.co/hexgrad/Kokoro-82M")!, licenseURL: apache),
        Credit(name: "Index-Translate 2B", use: "By the Index team of Bilibili. The model for more natural translation and more languages. SayPill downloads it only if you choose it, or a language that needs it.", license: "Apache 2.0", file: "Apache-2.0",
               source: URL(string: "https://huggingface.co/IndexTeam/Index-Translate-2B")!, licenseURL: apache),
    ]
    /// The licence of the default voices limits what people may do with them and wants everyone to agree to that. The rules are at its end, so they come first here.
    static func rulesFirst(_ license: String) -> String {
        guard let rules = license.range(of: "\nAttachment A\n") else { return license }
        // Each rule in one piece, so that the window can break the lines where they fit.
        let whole = license[rules.upperBound...].trimmingCharacters(in: .newlines).replacingOccurrences(of: #"(?<=[^\n:])\n(?=[^\n(])"#, with: " ", options: .regularExpression)
        return whole.replacingOccurrences(of: "\n(", with: "\n\n(") + "\n\n\n" + license
    }
    static var voiceRules: String { rulesFirst(all.first { $0.name == Voice.model.name }?.text ?? "") }
    var text: String? {
        file.flatMap { Bundle.main.url(forResource: $0, withExtension: "txt", subdirectory: "Licenses") }.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

struct AboutView: View {
    static let copyright = "© 2026 Universal Everything GmbH"
    var showNews: (() -> Void)?
    @State private var reading: Credit?
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1" }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "SayPill").font(.title2.weight(.semibold))
                        Text("Version \(version)").foregroundStyle(.secondary)
                        Text(Self.copyright).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let showNews { Button("What’s New…", action: showNews) }
                }
                LabeledContent("Publisher") { Link(destination: Links.publisher) { Text(verbatim: "Universal Everything GmbH") } }
                VStack(alignment: .leading, spacing: 3) {
                    Text("SayPill’s code is public. Anyone may read, build and use it, but not to make a competing product.").font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) { Link("Source code", destination: Links.sourceCode); Link("Licence: \("PolyForm Shield 1.0.0")", destination: Links.license) }.font(.callout)
                }
            }
            Section {
                ForEach(Credit.all) { credit in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(credit.name)
                        Text(credit.use).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 14) { Link("Source", destination: credit.source);
                            if credit.text != nil { Button("Licence: \(credit.license)") { reading = credit }.buttonStyle(.link) } else { Link("Licence: \(credit.license)", destination: credit.licenseURL) }
                        }.font(.callout)
                    }.padding(.vertical, 2)
                }
            } header: { Text("Made with") } footer: {
                Text("These parts belong to their authors and come without warranty. Their names don’t mean that they endorse SayPill.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.formStyle(.grouped)
        .sheet(item: $reading) { credit in
            LicenceText(text: credit.text ?? "") { reading = nil }
        }
    }
}

/// The full text of a licence, in a sheet.
struct LicenceText: View {
    let text: String, done: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { Text(verbatim: text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).padding(20) }
            Divider()
            Button("Done", action: done).keyboardShortcut(.defaultAction).padding(14)
        }.frame(width: 600, height: 520)
    }
}
