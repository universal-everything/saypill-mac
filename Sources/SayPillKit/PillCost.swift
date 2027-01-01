import AppKit

extension DevTools {
    /// How much of the main thread the pill needs in each state, in a real app with its own run loop. In the tests, the same drawing looks forty times as expensive.
    @MainActor public static func pillCost() -> Never {
        func cpu() -> Double { var t = timespec(); clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let name = "saypill-pill-cost", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        Task { @MainActor in
            for (name, phase, talks) in [("small", DictationController.Phase.idle, false), ("listening, quiet", .recording(handsFree: false), false), ("listening, talking", .recording(handsFree: true), true), ("writing", .working, false), ("reading", .reading(.reading), true)] {
                controller.phase = phase
                try? await Task.sleep(for: .seconds(1))
                let before = cpu(), at = Date()
                for i in 0..<30 { if talks { controller.meter.push(Float((i * 37) % 100) / 100) }; try? await Task.sleep(for: .milliseconds(100)) }
                print("\(name): \(String(format: "%.1f", (cpu() - before) / Date().timeIntervalSince(at) * 100)) % of the main thread")
            }
            bar.panel.orderOut(nil); store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder)
            exit(0)
        }
        app.run(); exit(0)
    }
}
