import AppKit

/// One window of a saved arrangement.
struct SavedWindow: Codable, Equatable {
    var bundleID: String
    var title: String
    /// The window's frame and the visible frame of the screen it was on, both in Accessibility coordinates.
    var frame: CGRect
    var screenName: String
    var screenFrame: CGRect
}

/// The positions of all open windows, saved under a name such as "Home" or "Office".
struct WindowArrangement: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var windows: [SavedWindow]
}

enum Arrangements {
    /// Every normal window of every app with a Dock icon, front to back per app.
    static func capture() -> [SavedWindow] {
        var result: [SavedWindow] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            guard let id = app.bundleIdentifier else { continue }
            for w in AX.windows(pid: app.processIdentifier) {
                // Skip tiny or off-screen helper windows that some apps report as normal windows.
                guard let f = AX.frame(w), f.width >= 40, f.height >= 40,
                      let screen = AX.screen(of: w), screen.axFrame.intersects(f) else { continue }
                result.append(SavedWindow(bundleID: id, title: AX.title(w), frame: f,
                                          screenName: screen.localizedName, screenFrame: screen.axVisibleFrame))
            }
        }
        return result
    }

    /// Moves the windows back. Windows are matched by title first, then in front-to-back order;
    /// apps that are not running and windows that no longer exist are skipped.
    /// Returns how many windows were moved.
    @discardableResult
    static func restore(_ arrangement: WindowArrangement) -> Int {
        var moved = 0
        var byApp: [String: [SavedWindow]] = [:]
        var order: [String] = []
        for s in arrangement.windows {
            if byApp[s.bundleID] == nil { order.append(s.bundleID) }
            byApp[s.bundleID, default: []].append(s)
        }
        for id in order {
            let open = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .flatMap { AX.windows(pid: $0.processIdentifier) }
            for (w, saved) in match(saved: byApp[id] ?? [], open: open) {
                AX.setFrame(w, target(for: saved))
                moved += 1
            }
        }
        return moved
    }

    private static func match(saved: [SavedWindow], open: [AXUIElement]) -> [(AXUIElement, SavedWindow)] {
        var pairs: [(AXUIElement, SavedWindow)] = []
        var windows = open.map { (w: $0, title: AX.title($0)) }
        var rest: [SavedWindow] = []
        for s in saved {
            if !s.title.isEmpty, let i = windows.firstIndex(where: { $0.title == s.title }) {
                pairs.append((windows.remove(at: i).w, s))
            } else {
                rest.append(s)
            }
        }
        for (s, w) in zip(rest, windows) { pairs.append((w.w, s)) }
        return pairs
    }

    /// The saved frame, moved and scaled onto the same screen if it is still there,
    /// else onto a screen in the same place, else onto the main screen.
    private static func target(for s: SavedWindow) -> CGRect {
        let screens = NSScreen.screens
        let named = screens.filter { $0.localizedName == s.screenName }
        let screen = named.first { $0.axVisibleFrame == s.screenFrame } ?? named.first
            ?? screens.first { $0.axVisibleFrame == s.screenFrame } ?? screens[0]
        let to = screen.axVisibleFrame, from = s.screenFrame
        guard to != from, from.width > 0, from.height > 0 else { return s.frame }
        let sx = to.width / from.width, sy = to.height / from.height
        return CGRect(x: (to.minX + (s.frame.minX - from.minX) * sx).rounded(),
                      y: (to.minY + (s.frame.minY - from.minY) * sy).rounded(),
                      width: (s.frame.width * sx).rounded(),
                      height: (s.frame.height * sy).rounded())
    }
}
