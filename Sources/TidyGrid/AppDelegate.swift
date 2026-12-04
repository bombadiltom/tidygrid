import AppKit
import Carbon
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let watcher = DragWatcher()
    private let quickLayout = QuickLayoutController()
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.split.2x2", accessibilityDescription: "TidyGrid")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        watcher.start()

        AppSettings.shared.$prefs
            .map { [$0.layouts.map(\.id).description, $0.layoutShortcuts.description] }
            .removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.registerHotKeys() } }
            .store(in: &cancellables)

        if !AX.isTrusted {
            AX.promptForTrust()
            showSettings()
        }

        SelfTest.runIfRequested()
    }

    // MARK: Hot keys

    private func registerHotKeys() {
        let hk = HotKeys.shared
        hk.removeAll()
        hk.register(keyCode: kVK_Space, modifiers: controlKey | optionKey) { [weak self] in
            self?.quickLayout.show()
        }
        let prefs = AppSettings.shared.prefs
        guard prefs.layoutShortcuts else { return }
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                      kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, layout) in prefs.layouts.prefix(9).enumerated() {
            let id = layout.id
            hk.register(keyCode: digits[i], modifiers: controlKey | optionKey | cmdKey) {
                // Look the layout up again so edits made since registering are used.
                guard let layout = AppSettings.shared.prefs.layouts.first(where: { $0.id == id }),
                      let w = AX.focusedWindow(), let screen = AX.screen(of: w) else { return }
                AX.setFrame(w, layout.frame(in: screen.axVisibleFrame))
            }
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !AX.isTrusted {
            menu.addItem(item("Grant Accessibility Access…", #selector(grantAccess)))
            menu.addItem(.separator())
        }
        let quick = item("Quick Layout", #selector(showQuickLayout))
        quick.keyEquivalent = " "
        quick.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(quick)
        menu.addItem(item("Move Active Window to This Screen", #selector(moveToMouseScreen)))
        menu.addItem(.separator())
        let saved = AppSettings.shared.prefs.arrangements
        if !saved.isEmpty {
            menu.addItem(submenu("Restore Arrangement", saved, #selector(restoreArrangement(_:))))
        }
        menu.addItem(item("Save Arrangement…", #selector(saveArrangement)))
        if !saved.isEmpty {
            menu.addItem(submenu("Delete Arrangement", saved, #selector(deleteArrangement(_:))))
        }
        menu.addItem(.separator())
        let settings = item("Settings…", #selector(showSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(item("Quit TidyGrid", #selector(quit)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    private func submenu(_ title: String, _ arrangements: [WindowArrangement], _ action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for a in arrangements {
            let i = item(a.name, action)
            i.representedObject = a.id
            sub.addItem(i)
        }
        parent.submenu = sub
        return parent
    }

    @objc private func grantAccess() {
        AX.promptForTrust()
        AX.openAccessibilitySettings()
    }

    @objc private func showQuickLayout() {
        // The menu does not take focus from the active app, so its window is still the target.
        quickLayout.show()
    }

    /// Brings the active window onto the screen with the mouse, for example after
    /// a display was unplugged or switched off.
    @objc private func moveToMouseScreen() {
        guard let w = AX.focusedWindow(), let frame = AX.frame(w) else { NSSound.beep(); return }
        let vis = NSScreen.withMouse.axVisibleFrame
        let size = CGSize(width: min(frame.width, vis.width), height: min(frame.height, vis.height))
        let origin = CGPoint(x: (vis.midX - size.width / 2).rounded(), y: (vis.midY - size.height / 2).rounded())
        AX.setFrame(w, CGRect(origin: origin, size: size))
    }

    // MARK: Arrangements

    private func arrangement(for sender: NSMenuItem) -> WindowArrangement? {
        guard let id = sender.representedObject as? UUID else { return nil }
        return AppSettings.shared.prefs.arrangements.first { $0.id == id }
    }

    @objc private func restoreArrangement(_ sender: NSMenuItem) {
        guard AX.isTrusted, let a = arrangement(for: sender), Arrangements.restore(a) > 0 else {
            NSSound.beep()
            return
        }
    }

    /// Saves all window positions under a new name, or replaces the arrangement with that name.
    @objc private func saveArrangement() {
        let windows = AX.isTrusted ? Arrangements.capture() : []
        guard !windows.isEmpty else { NSSound.beep(); return }
        let previous = NSWorkspace.shared.frontmostApplication
        defer { previous?.activate(options: []) }

        let names = AppSettings.shared.prefs.arrangements.map(\.name)
        let field = NSComboBox(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        field.addItems(withObjectValues: names)
        field.completes = true
        field.placeholderString = "Home, Office, …"
        let alert = NSAlert()
        alert.messageText = "Save Arrangement"
        alert.informativeText = "Saves the position of all \(windows.count) open windows under a name. "
            + "Choose an existing name to replace it."
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { NSSound.beep(); return }

        var list = AppSettings.shared.prefs.arrangements
        if let i = list.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            list[i].name = name
            list[i].windows = windows
        } else {
            list.append(WindowArrangement(name: name, windows: windows))
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        AppSettings.shared.prefs.arrangements = list
    }

    @objc private func deleteArrangement(_ sender: NSMenuItem) {
        guard let a = arrangement(for: sender) else { return }
        let previous = NSWorkspace.shared.frontmostApplication
        defer { previous?.activate(options: []) }
        let alert = NSAlert()
        alert.messageText = "Delete “\(a.name)”?"
        alert.informativeText = "The saved window positions are removed. Your windows stay where they are."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        AppSettings.shared.prefs.arrangements.removeAll { $0.id == a.id }
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "TidyGrid Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
