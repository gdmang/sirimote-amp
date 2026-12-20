import AppKit
import ApplicationServices
import Foundation

/// Media keys, sleep and the shut-down dialog: the Mac-side things SiriMote does.
enum SystemActions {
    /// Marks events this app posts, so the key suppressor lets them through.
    static let eventMarker: Int64 = 0x5349_524D // "SIRM"

    /// The human display name of an installed app from its bundle id (e.g. "Music"), or nil.
    static func appDisplayName(bundleID: String) -> String? {
        guard !bundleID.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        let trimmed = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        return trimmed.isEmpty ? nil : trimmed
    }

    // NX_KEYTYPE_* values from IOKit/hidsystem/ev_keymap.h
    enum MediaKey: Int {
        case soundUp = 0, soundDown = 1, mute = 7, play = 16, next = 17, previous = 18, fast = 19, rewind = 20
    }

    static func post(_ key: MediaKey, down: Bool, isRepeat: Bool = false) {
        let flags = (down ? 0xA : 0xB) << 8 | (isRepeat ? 0x1 : 0x0)
        let data1 = (key.rawValue << 16) | flags
        guard let event = NSEvent.otherEvent(
            with: .systemDefined, location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(down ? 0xA00 : 0xB00)),
            timestamp: 0, windowNumber: 0, context: nil,
            subtype: 8, data1: data1, data2: -1),
              let cg = event.cgEvent else { return }
        cg.setIntegerValueField(.eventSourceUserData, value: eventMarker)
        cg.post(tap: .cghidEventTap)
    }

    static func tap(_ key: MediaKey) {
        post(key, down: true)
        post(key, down: false)
    }

    /// Shows the standard "Restart / Sleep / Shut Down" dialog.
    static func showSleepOptions() {
        runAppleScript("tell application \"loginwindow\" to «event aevtrsdn»")
    }

    static func sleepNow() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["sleepnow"]
        do { try p.run() } catch { Log.shared.add("Sleep failed: \(error.localizedDescription)") }
    }

    /// Launches the app with this bundle id, or brings it to the front if it is already running.
    static func openApp(_ bundleID: String) {
        let id = bundleID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            Log.shared.add("Cannot open \"\(id)\": no app with that bundle id is installed")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error { Log.shared.add("Open \(id) failed: \(error.localizedDescription)") }
        }
    }

    /// Talk to an app (e.g. Claude) with macOS Dictation, which types into its focused text
    /// field using the system default input device. The Edit menu's Start/Stop Dictation item
    /// drives listening. Needs Accessibility (held) and, on first use, permission to control
    /// System Events.
    ///
    /// `claudeVoice` toggles (press once to start, again to stop). For push-to-talk, call
    /// `startDictation` on the button's press and `stopDictation` on its release.
    static func claudeVoice(bundleID: String) { dictation(bundleID: bundleID, match: "Dictation", activate: true) }
    static func startDictation(bundleID: String) { dictation(bundleID: bundleID, match: "Start Dictation", activate: true) }
    static func stopDictation(bundleID: String) { dictation(bundleID: bundleID, match: "Stop Dictation", activate: false) }

    /// Brings the app forward (when `activate`) and clicks the Edit-menu item whose name
    /// contains `match` — "Start Dictation" to begin, "Stop Dictation" to end (keeping the
    /// text), or "Dictation" to toggle whichever is shown.
    private static func dictation(bundleID: String, match: String, activate: Bool) {
        let id = bundleID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { return }
        if activate { openApp(id) }
        // Let the app reach the front before its menu bar is driven.
        DispatchQueue.main.asyncAfter(deadline: .now() + (activate ? 0.4 : 0.0)) {
            runAppleScript("""
            tell application "System Events"
              set procs to (every process whose bundle identifier is "\(id)")
              if procs is {} then return
              tell item 1 of procs
                set frontmost to true
                try
                  set editMenu to (first menu bar item of menu bar 1 whose name is "Edit")
                  click (first menu item of menu 1 of editMenu whose name contains "\(match)")
                end try
              end tell
            end tell
            """)
        }
    }

    /// The exact control pressed on the last "start", so "stop" can re-press that one.
    private static var lastVoiceControl: AXUIElement?

    /// Presses a control inside the app's own window by its accessibility name (e.g. Claude's
    /// "Dictate" mic button), using the Accessibility API. The app is always brought forward
    /// first, because a backgrounded Chromium view may ignore a synthetic press. Pressing a
    /// toggle control once turns it on and again turns it off, which gives push-to-talk when
    /// called on a button's press and release.
    ///
    /// `reuseLast` (for the release) re-presses the very element pressed at start, so a second
    /// matching control in another composer can't be toggled by mistake; it falls back to a
    /// fresh search if that element is gone. `activate` only lengthens the settle delay (the
    /// start also waits for an app switch and the web tree to build).
    static func pressAppControl(bundleID: String, controlName: String, activate: Bool, reuseLast: Bool = false) {
        let id = bundleID.trimmingCharacters(in: .whitespaces)
        let name = controlName.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, !name.isEmpty else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else {
            Log.shared.add("Voice: \(id) is not running"); return
        }
        app.activate(options: [.activateIgnoringOtherApps])
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        // Electron/Chromium only exposes its web UI to accessibility once asked.
        AXUIElementSetAttributeValue(axApp, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        func press(_ attempt: Int) {
            // Release: re-press the exact element from start first.
            if reuseLast, let el = lastVoiceControl {
                lastVoiceControl = nil
                if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success { return }
                // stale element — fall through to a fresh search
            }
            if let el = findComposerControl(in: axApp, named: name) {
                let err = AXUIElementPerformAction(el, kAXPressAction as CFString)
                if err == .success { if !reuseLast { lastVoiceControl = el } }
                else { Log.shared.add("Voice: pressing \"\(name)\" failed (AX \(err.rawValue))") }
            } else if attempt < 1 {
                // First use after launch: the web tree may still be building.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { press(attempt + 1) }
            } else {
                Log.shared.add("Voice: no \"\(name)\" control found in \(id)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (activate ? 0.35 : 0.18)) { press(0) }
    }

    /// Finds the control named `named` in the active composer: the one whose vertical position
    /// is nearest the lowest "Send" button (there can be several composers, each with its own
    /// mic). Falls back to the bottom-most match when no "Send" is found.
    private static func findComposerControl(in root: AXUIElement, named: String) -> AXUIElement? {
        var matches: [(el: AXUIElement, y: Double)] = []
        var sendYs: [Double] = []
        var count = 0
        func value(_ el: AXUIElement, _ attr: String) -> AnyObject? {
            var v: AnyObject?
            return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
        }
        func yOf(_ el: AXUIElement) -> Double {
            if let posVal = value(el, kAXPositionAttribute as String) {
                var pt = CGPoint.zero
                if AXValueGetValue(posVal as! AXValue, .cgPoint, &pt) { return Double(pt.y) }
            }
            return -Double.greatestFiniteMagnitude
        }
        func walk(_ el: AXUIElement, _ depth: Int) {
            if depth > 60 || count > 9000 { return }
            count += 1
            let title = (value(el, kAXTitleAttribute as String) as? String) ?? ""
            let desc = (value(el, kAXDescriptionAttribute as String) as? String) ?? ""
            if title == named || desc == named { matches.append((el, yOf(el))) }
            if title == "Send" || desc == "Send" { sendYs.append(yOf(el)) }
            if let children = value(el, kAXChildrenAttribute as String) as? [AXUIElement] {
                for c in children { walk(c, depth + 1) }
            }
        }
        walk(root, 0)
        guard !matches.isEmpty else { return nil }
        if let anchor = sendYs.max() {
            return matches.min(by: { abs($0.y - anchor) < abs($1.y - anchor) })?.el
        }
        return matches.max(by: { $0.y < $1.y })?.el
    }

    private static func runAppleScript(_ source: String) {
        DispatchQueue.global().async {
            var err: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&err)
            if let err { Log.shared.add("AppleScript error: \(err)") }
        }
    }

    /// Asks for Accessibility permission, which posting key events needs.
    /// Logs the current permission state so it's visible in the Log tab, then — if we
    /// can't post events — asks for access (which also lists the app under Accessibility)
    /// and opens the exact Settings pane. Takes effect immediately, no restart.
    static func ensureAccessibility() {
        let trusted = AXIsProcessTrusted()
        let canPost = CGPreflightPostEventAccess()
        let canListen = CGPreflightListenEventAccess()
        Log.shared.add("Permissions — Accessibility: \(trusted ? "yes" : "no"), post media keys: \(canPost ? "yes" : "no"), read remote: \(canListen ? "yes" : "no")")
        if canPost { return }
        Log.shared.add("Media keys (play/pause, next, previous) need Accessibility. Enable “SiriMote Amp” under System Settings → Privacy & Security → Accessibility — it works right away, no restart.")
        // Registers this app in the Accessibility list and prompts the user.
        CGRequestPostEventAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
