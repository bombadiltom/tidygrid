import AppKit

/// Diagnostic: `TidyGrid --self-test <bundle id>` moves that app's focused window through every
/// layout on every screen and writes wanted vs. actual frames to ~/Library/Logs/TidyGrid-selftest.log.
enum SelfTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--self-test"), args.count > i + 1 else { return }
        let bundleID = args[i + 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { run(bundleID: bundleID) }
    }

    private static func run(bundleID: String) {
        var lines = ["TidyGrid self-test \(Date())"]
        for s in NSScreen.screens {
            lines.append("screen \(s.localizedName) ax=\(s.axFrame) visible=\(s.axVisibleFrame)")
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
              let w = AX.focusedWindow(pid: app.processIdentifier) else {
            lines.append("no window for \(bundleID)")
            write(lines)
            return
        }
        let start = AX.frame(w)
        var failures = 0
        for screen in NSScreen.screens {
            for layout in AppSettings.shared.prefs.layouts {
                let target = layout.frame(in: screen.axVisibleFrame)
                AX.setFrame(w, target)
                usleep(250_000)
                let got = AX.frame(w) ?? .null
                let ok = got.isClose(to: target)
                if !ok { failures += 1 }
                lines.append("\(ok ? "OK  " : "FAIL") \(screen.localizedName) / \(layout.name): want \(target) got \(got)")
            }
        }
        if let start { AX.setFrame(w, start) }

        // Arrangements: save every window, move the test window away, restore, compare.
        let saved = Arrangements.capture()
        if let screen = NSScreen.screens.first, let layout = AppSettings.shared.prefs.layouts.first {
            AX.setFrame(w, layout.frame(in: screen.axVisibleFrame))
        }
        let moved = Arrangements.restore(WindowArrangement(name: "self-test", windows: saved))
        usleep(250_000)
        let now = Arrangements.capture()
        lines.append("arrangement: \(saved.count) windows saved, \(moved) restored")
        for (a, b) in zip(saved, now) where a.bundleID != b.bundleID || !a.frame.isClose(to: b.frame) {
            failures += 1
            lines.append("FAIL arrangement \(a.bundleID) \"\(a.title)\": want \(a.frame) got \(b.bundleID) \(b.frame)")
        }
        if saved.count != now.count { failures += 1; lines.append("FAIL arrangement: \(now.count) windows after restore") }
        lines.append("\(failures) failures")
        write(lines)
    }

    private static func write(_ lines: [String]) {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/TidyGrid-selftest.log")
        try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

private extension CGRect {
    func isClose(to r: CGRect) -> Bool {
        abs(minX - r.minX) <= 2 && abs(minY - r.minY) <= 2 && abs(width - r.width) <= 2 && abs(height - r.height) <= 2
    }
}
