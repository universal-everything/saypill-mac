import AppKit
import SayPillKit

// saypill-dev clips <folder> <model id>  |  saypill-dev render <folder>
TextRecognition.prepareIfAsked()
let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: saypill-dev clips <folder> <model> | render <folder>"); exit(2) }
let folder = URL(fileURLWithPath: args[2])
if args[1] == "render" {
    NSApplication.shared.setActivationPolicy(.prohibited)
    try DevTools.render(to: folder)
} else if args[1] == "screenshots" {
    NSApplication.shared.setActivationPolicy(.prohibited)
    try Screenshots.make(in: folder, icon: URL(fileURLWithPath: "Icon.icns"))
} else if args[1] == "page" {  // page <folder> <general, emojis, …>: one page of the settings
    NSApplication.shared.setActivationPolicy(.prohibited)
    try Screenshots.page(args[3], in: folder)
} else if args[1] == "start" {  // start <folder>: how reading begins, picture by picture
    try await DevTools.readingStart(folder)
} else if args[1] == "repair" {  // repair <any folder>: empties its own cache like macOS sometimes does, and reads again
    try await DevTools.repair()
} else if args[1] == "pill" {  // pill <any folder>: how much of the main thread the pill needs
    DevTools.pillCost()
} else if args[1] == "waveforms" {
    try DevTools.waveforms(folder)
} else if args[1] == "layout" {
    try await DevTools.layout(folder)
} else if args[1] == "type" {  // type <log file> <seconds,seconds> <text>: goes to whatever has the cursor. An empty text only tests the connection.
    try await DevTools.type(args.count > 4 ? args[4] : "", times: args[3].split(separator: ",").compactMap { Double($0) }, log: folder)
} else if args[1] == "long" {
    try await DevTools.long(folder, model: args.count > 3 ? args[3] : "nano")
} else if args[1] == "hours" {  // hours <folder with .wav and .txt> [model] [de]
    NSApplication.shared.setActivationPolicy(.prohibited)
    try await DevTools.hours(folder, model: args.count > 3 ? args[3] : "nano", translate: args.count > 4 ? args[4] : nil)
} else if args[1] == "spoken" {  // spoken <folder with .wav> [model]
    try await DevTools.spoken(folder, model: args.count > 3 ? args[3] : "nano")
} else if args[1] == "places" {  // places <folder with .wav and .json> [model]: where clicked emojis land
    try await DevTools.places(folder, model: args.count > 3 ? args[3] : "nano")
} else if args[1] == "sound" {  // would a dictation interrupt the music right now? Opens nothing
    print(DevTools.sound())
} else if args[1] == "words" {
    try await DevTools.words(folder, list: URL(fileURLWithPath: args[3]), model: args.count > 4 ? args[4] : "nano")
} else if args[1] == "numbers" {
    try await DevTools.numbers(folder, model: args.count > 3 ? args[3] : "nano")
} else if args[1] == "stop-allow" {
    await DevTools.stopAndAllow()
} else if args[1] == "say" {  // say <folder for the sound files> <voice> <text file, one passage per line>
    try await DevTools.say(to: folder, voice: args[3], URL(fileURLWithPath: args[4]))
} else if args[1] == "aloud" {  // aloud <table> <voice> [natural]: which way of writing a number the voice says best
    try await DevTools.aloud(folder, voice: args.count > 3 ? args[3] : "F1", natural: args.contains("natural"))
} else if args[1] == "ears" {  // ears <text file>: which of two speech models should write it
    try await DevTools.ears(folder)
} else if args[1] == "natural" {  // natural <folder for the sound files> <kokoro-en> <en> <F1> <text file>
    try await DevTools.natural(to: folder, pack: args[3], language: args[4], voice: args[5], URL(fileURLWithPath: args[6]))
} else if args[1] == "follow" {  // follow <web page> <x> <y> [film.mp4] [seconds]: reads it in a real window and checks the line under the text
    try await DevTools.follow(folder, at: CGPoint(x: Double(args[3])!, y: Double(args[4])!), film: args.count > 5 && args[5] != "-" ? URL(fileURLWithPath: args[5]) : nil, seconds: args.count > 6 ? Double(args[6])! : 40)
} else if args[1] == "read" {  // read <web page> <x> <y> [noscroll] [de]: reads it like a window, without sound, translated if there is a language
    NSApplication.shared.setActivationPolicy(.prohibited)
    try await DevTools.read(folder, at: CGPoint(x: Double(args[3])!, y: Double(args[4])!), scrolls: !args.dropFirst(5).contains("noscroll"), translateTo: args.dropFirst(5).first { $0 != "noscroll" })
} else if args[1] == "translate" {  // translate <model file> <test.json> <out.json>: with the better translator; test.json has text, src and tgt
    try await DevTools.translate(URL(fileURLWithPath: args[2]), URL(fileURLWithPath: args[3]), URL(fileURLWithPath: args[4]))
} else if args[1] == "download" {  // download <from> <to> [-smallTranslator YES]
    NSApplication.shared.setActivationPolicy(.accessory)
    Task { @MainActor in await DevTools.download(args[2], to: args[3]); exit(0) }
    NSApplication.shared.run()
} else if args[1] == "window" {  // window mouse  |  window <x> <y>
    NSApplication.shared.setActivationPolicy(.prohibited)
    try await DevTools.window(at: args.count > 3 ? CGPoint(x: Double(args[2])!, y: Double(args[3])!) : nil)
} else if args[1] == "ends" {  // ends <file with sentences>
    try await DevTools.ends(folder)
} else if args[1] == "endings" {  // endings <file> <voice>
    try await DevTools.endings(folder, voice: args[3])
} else if args[1] == "compare" {  // compare <file> <voice>
    try await DevTools.compare(folder, voice: args[3])
} else if args[1] == "start" {  // start <web page>
    NSApplication.shared.setActivationPolicy(.prohibited)
    try await DevTools.readingStart(folder)
} else if args[1] == "chats" {  // chats all
    _ = NSApplication.shared
    try await DevTools.chats()
} else if args[1] == "samples" {  // samples <folder with chats as web pages> <what to dictate>
    NSApplication.shared.setActivationPolicy(.prohibited)
    try await DevTools.samples(folder, say: args[3])
} else if args[1] == "setup-film" {  // setup-film <file.mp4> <step> <seconds>
    NSApplication.shared.setActivationPolicy(.prohibited)
    try await DevTools.film(step: Int(args[3])!, seconds: Double(args[4])!, to: folder)
} else if args[1] == "demos" {  // demos <folder>
    NSApplication.shared.setActivationPolicy(.prohibited)
    try DevTools.demos(to: folder, only: args.dropFirst(3).prefix { !$0.hasPrefix("-") })
} else if args[1] == "clipboard" {
    try await DevTools.clipboard()
} else {
    try await DevTools.clips(folder, model: args.count > 3 ? args[3] : "nano")
}
