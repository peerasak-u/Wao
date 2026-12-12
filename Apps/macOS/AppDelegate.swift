import AppKit
import KeyboardShortcuts
import Sparkle
import SwiftUI
import WaoCore
import WaoInference

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let transcriber: Transcriber
    private let library: ModelLibrary
    private let vocabulary: Vocabulary
    private let dictation: Dictation
    private let polisher: Polisher
    private let microphones = Microphones()
    private let settings = SettingsModel()
    private let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    private var overlay: Overlay?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    override init() {
        let book = VocabularyStore.load()
        transcriber = Transcriber(lexicon: book.lexicon)
        library = ModelLibrary(transcriber: transcriber)
        let vocabulary = Vocabulary(book: book, transcriber: transcriber)
        self.vocabulary = vocabulary
        polisher = Polisher(words: { vocabulary.book.ownWordsFirst })
        dictation = Dictation(transcriber: transcriber, library: library, microphones: microphones, polisher: polisher)
        super.init()
        dictation.openSettings = { [weak self] pane in self?.openSettings(pane) }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(open(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        Paster.followFrontApp()
        overlay = Overlay(dictation: dictation)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        showStatus()
        if !library.hasAnyModel { openSettings(.models) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(nil)
        return false
    }

    /// `waomac://toggle`, for Shortcuts, Raycast and scripts: a tap of the talk key. `waomac://settings/models` or `/microphone` opens
    /// a pane of settings. A Debug build answers to `waomacdev://` instead.
    @objc private func open(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let address = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: address) else { return }
        switch url.host() {
        case "toggle": dictation.handle(.toggle)
        case "settings": openSettings(url.pathComponents.dropFirst().first.flatMap(SettingsPane.init))
        default: break
        }
    }

    // MARK: Menu bar

    private func showStatus() {
        withObservationTracking {
            statusItem?.button?.image = StatusMark(dictation.status).image
        } onChange: { [weak self] in
            Task { @MainActor in self?.showStatus() }
        }
    }

    private var statusLine: String {
        switch dictation.status {
        case .recording: return "กำลังฟัง…"
        case .transcribing: return "กำลังถอดเสียง…"
        case .polishing: return "กำลังเรียบเรียง…"
        case .idle, .pasted, .notice:
            let model = library.chosen
            switch library.state(model) {
            case .ready: return "พร้อมใช้ · \(model.title)"
            case .downloading(let progress): return "กำลังดาวน์โหลด \(model.title) · \(Int(progress.fraction * 100))%"
            case .paused, .missing, .failed: return "ยังไม่มีโมเดล · \(model.title)"
            }
        }
    }

    /// Flat like the rest of the Mac's menu bar apps: no icons, every title on one edge. The talk key starts
    /// dictation, so the menu leads with what is set up and takes you straight to the pane you want.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = NSMenuItem(title: statusLine, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        for pane in SettingsPane.allCases where pane != .about {
            menu.addItem(paneItem(pane, title: pane.title, key: pane == .general ? "," : ""))
        }
        menu.addItem(.separator())
        menu.addItem(paneItem(.about, title: "เกี่ยวกับเว่า", key: ""))
        let update = NSMenuItem(title: "ตรวจหาอัปเดต…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        update.target = updater
        menu.addItem(update)
        // Its own action, not `terminate:`: macOS 26 gives that one an icon, which pushes every other title inward.
        let quit = NSMenuItem(title: "ออก", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func paneItem(_ pane: SettingsPane, title: String, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(openPaneFromMenu(_:)), keyEquivalent: key)
        item.target = self
        item.representedObject = pane.rawValue
        return item
    }

    @objc private func openPaneFromMenu(_ item: NSMenuItem) {
        openSettings((item.representedObject as? String).flatMap(SettingsPane.init))
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Settings

    func openSettings(_ pane: SettingsPane?) {
        if let pane { settings.pane = pane }
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let root = SettingsView()
            .environment(settings)
            .environment(dictation)
            .environment(library)
            .environment(vocabulary)
            .environment(microphones)
            .environment(polisher)
        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.title = "ตั้งค่าเว่า"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        // The canvas runs under the title bar; each pane shows its own title in ink instead.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Palette.Native.canvas
        window.setContentSize(NSSize(width: 900, height: 540))
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("Settings")
        return window
    }

    /// An agent app has no menu bar of its own, but text fields still need ⌘C, ⌘V, ⌘Z and ⌘W.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(NSMenuItem(title: "ปิดหน้าต่าง", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        app.addItem(NSMenuItem(title: "ออก", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let edit = NSMenu(title: "แก้ไข")
        edit.addItem(NSMenuItem(title: "เลิกทำ", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "ทำซ้ำ", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "ตัด", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "คัดลอก", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "วาง", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "เลือกทั้งหมด", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        for submenu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }
}

/// The ไม้เอก in the menu bar: a template the menu bar tints, filled with the live orange while recording, faded
/// while transcribing.
private struct StatusMark {
    private static let height: CGFloat = 17

    let tint: NSColor?
    let opacity: CGFloat

    init(_ status: Dictation.Status) {
        switch status {
        case .idle, .pasted, .notice: (tint, opacity) = (nil, 1)
        case .recording: (tint, opacity) = (NSColor(Palette.live), 1)
        case .transcribing, .polishing: (tint, opacity) = (nil, 0.4)
        }
    }

    var image: NSImage? {
        guard let stroke = NSImage(named: "MaiEk") else { return nil }
        let width = (stroke.size.width / stroke.size.height * Self.height).rounded(.up)
        let image = NSImage(size: NSSize(width: width, height: Self.height), flipped: false) { [tint, opacity] rect in
            stroke.draw(in: rect, from: .zero, operation: .sourceOver, fraction: opacity)
            if let tint {
                tint.set()
                rect.fill(using: .sourceAtop)
            }
            return true
        }
        image.isTemplate = tint == nil
        image.accessibilityDescription = "เว่า"
        return image
    }
}
