import AppKit
import ApplicationServices
import Foundation

/// Controls Apple Music directly with Apple events. macOS 27.3 rejects the media keys this
/// app posts (WindowServer logs "EventQuarantine: reject a post…") even when the app has
/// permission to post events, and gives the app no error. Music has to be allowed for this
/// app in System Settings; macOS asks on first use.
enum MusicControl {
    /// Whether transport actions go to Music instead of being posted as media keys.
    static let isNeeded = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))

    /// Event codes (class "hook") from Music's scripting dictionary.
    enum Command: String {
        case playPause = "PlPs"
        case nextTrack = "Next"
        case backTrack = "Back"     // start of the track, or the previous one if already there
        case fastForward = "Fast"
        case rewind = "Rwnd"
        case resume = "Resu"        // ends fast forward / rewind
    }

    private static let bundleID = "com.apple.Music"
    /// Serial, so a "resume" never overtakes the "rewind" it ends.
    private static let queue = DispatchQueue(label: "sirimote-amp.music")

    static func send(_ command: Command) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            // Like the Play key: opens Music. The other commands have nothing to act on.
            if command == .playPause { SystemActions.openApp(bundleID) }
            else { Log.shared.add("Music is not running; \(command) ignored") }
            return
        }
        queue.async {
            let event = NSAppleEventDescriptor(
                eventClass: code("hook"), eventID: code(command.rawValue),
                targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: bundleID),
                returnID: AEReturnID(kAutoGenerateReturnID),
                transactionID: AETransactionID(kAnyTransactionID))
            do {
                let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 5)
                if let error = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, error != 0 {
                    Log.shared.add("Music \(command) failed (error \(error))")
                }
            } catch {
                let status = (error as NSError).code
                Log.shared.add(status == Int(errAEEventNotPermitted)
                    ? "Music \(command) was not allowed. Allow SiriMote Amp to control Music in System Settings → Privacy & Security."
                    : "Music \(command) failed: \(error.localizedDescription) (\(status))")
            }
        }
    }

    /// A short skip, for rewind / fast forward mapped to a press instead of a hold.
    static func skip(_ command: Command) {
        send(command)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { send(.resume) }
    }

    /// Shows or leaves the full-screen Now Playing view by pressing its menu item (⇧⌘F) through
    /// the Accessibility API. The item is found by its shortcut, so any system language works.
    static func toggleNowPlaying() {
        SystemActions.openApp(bundleID) // the view opens in front, so Music has to be active
        pressNowPlaying(attemptsLeft: 8)
    }

    private static func pressNowPlaying(attemptsLeft: Int) {
        // Retried, because Music may still be launching or coming to the front.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            var problem = "Music is not running"
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                let axApp = AXUIElementCreateApplication(app.processIdentifier)
                if !app.isActive {
                    problem = "Music did not come to the front"
                } else if let bar = attribute(axApp, kAXMenuBarAttribute), let item = nowPlayingItem(in: bar as! AXUIElement) {
                    if attribute(item, kAXEnabledAttribute) as? Bool == false {
                        problem = "the menu item is disabled"
                    } else {
                        let error = AXUIElementPerformAction(item, kAXPressAction as CFString)
                        // Not retried: a press that did land would be undone by a second one.
                        if error != .success { Log.shared.add("Now Playing: menu press returned AX error \(error.rawValue)") }
                        return
                    }
                } else {
                    problem = AXIsProcessTrusted() ? "no ⇧⌘F menu item found" : "needs Accessibility permission"
                }
            }
            if attemptsLeft > 1 { pressNowPlaying(attemptsLeft: attemptsLeft - 1) }
            else { Log.shared.add("Now Playing: \(problem)") }
        }
    }

    /// The item with the shortcut ⇧⌘F in the top-level menus.
    private static func nowPlayingItem(in bar: AXUIElement) -> AXUIElement? {
        for title in children(bar) {
            for menu in children(title) {
                if let item = children(menu).first(where: {
                    (attribute($0, kAXMenuItemCmdCharAttribute) as? String)?.uppercased() == "F"
                        && attribute($0, kAXMenuItemCmdModifiersAttribute) as? Int == 1 // Shift; ⌘ is implied
                }) { return item }
            }
        }
        return nil
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func code(_ s: String) -> FourCharCode {
        s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
