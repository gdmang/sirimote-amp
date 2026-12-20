import AppKit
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

    private static func code(_ s: String) -> FourCharCode {
        s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
