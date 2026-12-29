import AppKit
import SayPillKit

answerWhatIsAllowed()
TextRecognition.prepareIfAsked()
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
