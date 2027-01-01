import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let controller = DictationController(settings: Settings())
    lazy var updates = Updates(isBusy: { [controller] in controller.phase != .idle })
    private var bar: BarPanel?
    private var status: NSStatusItem?
    private var window: NSWindow?
    private let place = SettingsPlace()
    private var setupWindow: NSWindow?
    private var setup: SetupModel?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let me = NSRunningApplication.current
        if let id = me.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != me }) {
            NSApp.terminate(nil); return
        }
        NSApp.mainMenu = Self.editMenu()
        bar = BarPanel(controller: controller, openSettings: { [weak self] in self?.openSettings() })
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "SayPill")
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        status = item
        InputSource.start()
        controller.showLanguages = { [weak self] in self?.openLanguages() }
        controller.showTranslation = { [weak self] in if let self { if self.setupWindow != nil { self.openSetup() } else { self.openTranslation() } } }
        controller.showReading = { [weak self] in if let self { if self.setupWindow != nil { self.openSetup() } else { self.openReading() } } }
        controller.willLeave = { [weak self] in if let self, self.setupWindow == nil, self.window?.isVisible == true { controller.settings.leave(self.place.page) } }
        controller.activate()
        _ = updates  // starts the daily check
        let settings = controller.settings
        let ready = controller.allAllowed && settings.model.isInstalled
        settings.setup = Self.stateAtLaunch(settings.setup, ready: ready)
        if settings.setup != .done { settings.seenNews = VersionNews.current }  // everything is new to them
        settings.openAtLoginOnce(isNew: settings.setup != .done)
        let left = settings.comeBack()
        if settings.setup != .done || settings.setupStep != nil { openSetup() }
        else if let left { place.page = left; openSettings() }
        else if !ready || settings.openSettingsOnce || controller.hasOldAccess && !settings.sawOldAccess { if !controller.allAllowed || controller.hasOldAccess { place.page = .permissions }; openSettings() }  // the old access only once
        settings.openSettingsOnce = false
        if controller.hasOldAccess { settings.sawOldAccess = true }
    }

    private let quitting = Quitting()
    /// The words that were said so far come first. macOS waits for the answer, also when the Mac restarts.
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { quitting.reply(for: controller) }

    /// New but ready: used SayPill before there was a setup.
    static func stateAtLaunch(_ state: Settings.SetupState, ready: Bool) -> Settings.SetupState { state == .new && ready ? .done : state }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if controller.settings.setup == .done, setupWindow == nil { openSettings() } else { openSetup() }
        return false
    }

    /// The user may have changed it in System Settings.
    public func applicationDidBecomeActive(_ notification: Notification) { controller.settings.checkLogin() }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // What is still on its way, only to read.
        for one in Loading.names(controller) { menu.addItem(withTitle: String(localized: "Loading: \(one.name), \((controller.downloads[one.id] ?? 0).formatted(.percent.precision(.fractionLength(0))))"), action: nil, keyEquivalent: "") }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        for item in Self.menuItems(hasHistory: !controller.settings.history.isEmpty, microphones: microphoneMenu()) { if !item.isSeparatorItem, item.action != #selector(NSApplication.terminate(_:)) { item.target = self }; menu.addItem(item) }
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            menu.addItem(.separator())
            menu.addItem(withTitle: String(localized: "Version \(version)"), action: nil, keyEquivalent: "")  // no action: grey, only to read
        }
        if let title = updates.menuTitle {  // at the bottom, below the version; an update that is waiting goes to the top
            let update = NSMenuItem(title: title, action: #selector(Updates.check), keyEquivalent: "")
            update.target = updates
            update.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
            if updates.waiting == nil, let news = Self.newsItem(VersionNews.current, settings: controller.settings, all: VersionNews.all) { news.target = self; menu.insertItem(news, at: 0); menu.insertItem(.separator(), at: 1) }
            if updates.waiting != nil { menu.insertItem(update, at: 0); menu.insertItem(.separator(), at: 1) } else { menu.addItem(update) }
        }
    }

    /// Only once after an update, until someone has looked.
    static func newsItem(_ version: String?, settings: Settings, all: [VersionNews]) -> NSMenuItem? {
        guard let version, VersionNews.isUnread(version, seen: settings.seenNews, setup: settings.setup, all: all) else { return nil }
        let item = NSMenuItem(title: String(localized: "New in SayPill \(version)…"), action: #selector(openNews), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        return item
    }
    @objc private func openNews() { place.page = .general; place.showsNews = true; openSettings() }

    /// The pages have the same icons here as in the settings.
    static func menuItems(hasHistory: Bool, microphones: NSMenu = NSMenu()) -> [NSMenuItem] {
        func item(_ title: String, _ icon: String, _ action: Selector?, _ key: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            return item
        }
        func page(_ page: SettingsView.Page, _ action: Selector) -> NSMenuItem { item(page.label + "…", page.icon, action) }
        let microphone = item(String(localized: "Microphone"), "mic", nil)
        microphone.submenu = microphones
        return [item(String(localized: "Copy Last Dictation"), "doc.on.doc", hasHistory ? #selector(copyLastDictation) : nil), microphone, .separator(),
                item(String(localized: "How to Use SayPill…"), "questionmark.circle", #selector(openDictation)), page(.languages, #selector(openLanguages)), page(.translation, #selector(openTranslation)), page(.reading, #selector(openReading)), .separator(),
                page(.dictionary, #selector(openDictionary)), page(.emojis, #selector(openEmojis)), page(.history, #selector(openHistory)), .separator(),
                item(String(localized: "Settings…"), "gearshape", #selector(openGeneral), ","), item(String(localized: "Quit SayPill"), "power", #selector(NSApplication.terminate(_:)), "q")]
    }

    private func microphoneMenu() -> NSMenu {
        let menu = Self.microphoneItems(MicrophoneInput.all, current: MicrophoneInput.currentName, chosen: controller.settings.microphone)
        for item in menu.items { item.target = self }
        return menu
    }
    static func microphoneItems(_ all: [MicrophoneChoice], current: String?, chosen: MicrophoneChoice?) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ choice: MicrophoneChoice?) {
            let item = NSMenuItem(title: title, action: #selector(chooseMicrophone), keyEquivalent: "")
            item.representedObject = choice; item.state = choice?.id == chosen?.id ? .on : .off
            menu.addItem(item)
        }
        add(MicrophoneChoice.automatic(current), nil)
        menu.addItem(.separator())
        for (choice, title) in MicrophoneChoice.list(all, chosen: chosen) { add(title, choice) }
        return menu
    }
    @objc private func chooseMicrophone(_ item: NSMenuItem) { controller.settings.microphone = item.representedObject as? MicrophoneChoice }

    @objc private func copyLastDictation() { if let last = controller.settings.history.first { copyToClipboard(last.text) } }

    @objc private func openReading() { place.page = .reading; openSettings() }
    @objc private func openDictation() { place.page = .dictation; openSettings() }
    @objc private func openLanguages() { place.page = .languages; openSettings() }
    @objc private func openTranslation() { place.page = .translation; openSettings() }
    @objc private func openGeneral() { openSettings() }
    @objc private func openDictionary() { place.page = .dictionary; openSettings() }
    @objc private func openEmojis() { place.page = .emojis; openSettings() }
    @objc private func openHistory() { place.page = .history; openSettings() }

    @objc private func openSettings() {
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(controller: controller, updates: updates, place: place, showSetup: { [weak self] in self?.openSetup(from: .languages) })))
            new.title = "SayPill"; new.styleMask = [.titled, .closable, .miniaturizable]; new.isReleasedWhenClosed = false
            new.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]  // open where the user is, also over full-screen apps
            new.center()
            window = new
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func openSetup(from step: SetupModel.Step? = nil) {
        if setupWindow == nil {
            let isNew = controller.settings.setup == .new
            if isNew { controller.settings.setup = .started }
            let model = SetupModel(controller: controller, from: step ?? (isNew ? .welcome : SetupModel.goOn(at: controller.settings.setupStep, allowed: controller.allAllowed))) { [weak self] in
                self?.controller.settings.setup = .done
                self?.setupWindow?.close()
            }
            let new = NSWindow(contentViewController: NSHostingController(rootView: SetupView(setup: model)))
            new.title = String(localized: "Set Up SayPill"); new.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]; new.titlebarAppearsTransparent = true; new.titleVisibility = .hidden; new.isMovableByWindowBackground = true; new.isReleasedWhenClosed = false
            new.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            new.delegate = self
            new.center()
            setupWindow = new; setup = model
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    /// Closing the setup must also switch off the microphone test.
    public func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === setupWindow else { return }
        setup?.stopListening()
        setup = nil; setupWindow = nil
        controller.settings.setupStep = nil
    }

    /// Menu bar apps have no menus, but text fields need these for Cmd+V and friends.
    private static func editMenu() -> NSMenu {
        let main = NSMenu(), appItem = NSMenuItem(), editItem = NSMenuItem(), app = NSMenu(), edit = NSMenu()
        // Never seen, because SayPill has no menu bar of its own. It only makes the shortcuts work.
        app.addItem(withTitle: "Quit SayPill", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        appItem.submenu = app; editItem.submenu = edit
        main.addItem(appItem); main.addItem(editItem)
        return main
    }
}
