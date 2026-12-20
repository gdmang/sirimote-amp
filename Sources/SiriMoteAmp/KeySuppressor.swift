import AppKit
import CoreGraphics

/// Fallback for when macOS won't let the app open the remote exclusively:
/// swallows the media keys macOS generates from the remote's own buttons, so that
/// e.g. the Mac's volume doesn't change while the amp's volume does.
///
/// A media-key event is held for a short moment. If the remote reported a button in
/// that window it came from the remote and is dropped; otherwise (a keyboard press)
/// it is sent on unchanged.
final class KeySuppressor {
    var enabled = false
    /// The live config, so suppression can respect each button's mapping.
    var config: Config = .default
    private var tap: CFMachPort?
    private var lastRemoteActivity = Date.distantPast
    private var held: [CGEvent] = []
    private let window: TimeInterval = 0.12

    // 6 = NX_POWER_KEY: the remote's Power button. macOS otherwise sleeps the Mac on it, which
    // would fire on a long press just as the app sends the amp's power command. We drop it here
    // (only within the remote-activity window) so the Power button is the app's to map; a real
    // keyboard power key, pressed while the remote is quiet, still passes through.
    // Mute (key 7) is deliberately NOT here: the remote's own Mute button is left to macOS so
    // it toggles the Mac mute exactly once. Suppressing it and re-posting our own raced and
    // produced a double toggle (mute then immediately unmute).
    private static let mediaKeys: Set<Int> = [0, 1, 6, 16, 17, 18, 19, 20]

    /// Which remote button a native NX media key corresponds to, so suppression can
    /// honour that button's mapping. Transport keys (17–20) are the app's own domain.
    private static func button(forMediaKey key: Int) -> Button? {
        switch key {
        case 0: return .volumeUp
        case 1: return .volumeDown
        case 16: return .playPause
        case 6: return .power
        default: return nil
        }
    }

    func noteRemoteActivity() {
        lastRemoteActivity = Date()
        if !held.isEmpty {
            held.removeAll() // these came from the remote
        }
    }

    func start() {
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, ctx in
                guard let ctx else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<KeySuppressor>.fromOpaque(ctx).takeUnretainedValue()
                return me.handle(type: type, event: event)
            }, userInfo: ctx) else {
            Log.shared.add("Key suppressor unavailable (needs Accessibility permission)")
            return
        }
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard enabled,
              event.getIntegerValueField(.eventSourceUserData) != SystemActions.eventMarker,
              let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let key = (ns.data1 & 0xFFFF0000) >> 16
        guard Self.mediaKeys.contains(key) else { return Unmanaged.passUnretained(event) }

        // Mapping-aware: if the button this key belongs to is set to "Mac default",
        // let macOS handle it natively (volume, play/pause) — don't drop it. Buttons
        // mapped to an app action still get the native key dropped, so there's no
        // double action.
        if let button = Self.button(forMediaKey: key),
           config.mapping(for: button).press == .macDefault {
            return Unmanaged.passUnretained(event)
        }

        let fromRemote = Date().timeIntervalSince(lastRemoteActivity) < window
        if key == 6 {
            Log.shared.add("Native power key (NX_POWER_KEY) seen — \(fromRemote ? "dropped (remote)" : "passed (not remote)")")
        }
        if fromRemote {
            return nil // from the remote
        }
        // Unknown origin: hold it briefly, then pass it on if the remote stayed quiet.
        guard let copy = event.copy() else { return Unmanaged.passUnretained(event) }
        held.append(copy)
        DispatchQueue.main.asyncAfter(deadline: .now() + window) { [weak self] in
            guard let self, let idx = self.held.firstIndex(where: { $0 === copy }) else { return }
            self.held.remove(at: idx)
            copy.setIntegerValueField(.eventSourceUserData, value: SystemActions.eventMarker)
            copy.post(tap: .cgSessionEventTap)
        }
        return nil
    }
}
