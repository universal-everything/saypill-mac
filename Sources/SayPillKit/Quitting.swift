import AppKit

/// Quitting in the middle of a dictation: first the words, then the end.
@MainActor final class Quitting {
    private var isWaiting = false

    func reply(for controller: DictationController) -> NSApplication.TerminateReply {
        guard controller.isDictating else { return .terminateNow }
        guard !isWaiting else { return .terminateLater }
        isWaiting = true
        var isRunning = false, isLater = true
        // While macOS waits for the answer, nothing else on the main queue runs if the order to quit came from there, for example from an update.
        // Then the words would never be written. So SayPill says no for now, and quits by itself afterwards.
        let check = Timer(timeInterval: 0.5, repeats: false) { _ in
            MainActor.assumeIsolated { if !isRunning { isLater = false; NSApp.reply(toApplicationShouldTerminate: false) } }
        }
        RunLoop.main.add(check, forMode: .common); RunLoop.main.add(check, forMode: .modalPanel)
        Task {
            isRunning = true
            await controller.finishBeforeQuitting()
            isWaiting = false
            if isLater { NSApp.reply(toApplicationShouldTerminate: true) } else { RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } } }
        }
        return .terminateLater
    }
}
