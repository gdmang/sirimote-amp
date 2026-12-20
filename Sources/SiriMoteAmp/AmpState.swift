import CoreAudio
import Foundation

/// Tells whether the amplifier is powered on, by whether its USB audio interface is present as
/// a CoreAudio device. The Pro-Ject MaiA S2 shows up as "MaiA S2 USB Audio 2.0" when it is on
/// and disappears when it is off, which lets the power gesture know which way to toggle.
enum AmpState {
    /// Names of all current CoreAudio devices.
    static func audioDeviceNames() -> [String] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.stride
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }

        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var names: [String] = []
        for id in ids {
            var cf: Unmanaged<CFString>?
            var s = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let status = withUnsafeMutablePointer(to: &cf) {
                AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &s, $0)
            }
            if status == noErr, let cf { names.append(cf.takeRetainedValue() as String) }
        }
        return names
    }

    /// Whether any current audio device name contains one of `match` (case-insensitive).
    static func isAmpOn(match: [String]) -> Bool {
        let want = match.map { $0.lowercased() }.filter { !$0.isEmpty }
        guard !want.isEmpty else { return false }
        return audioDeviceNames().contains { name in
            let n = name.lowercased()
            return want.contains { n.contains($0) }
        }
    }

    /// Polls (off the main thread) until the amp's on/off state equals `wantOn`, or `timeout`
    /// seconds pass. Calls `done` on the main thread with whether the state was reached.
    static func waitForState(wantOn: Bool, match: [String], timeout: Double, _ done: @escaping (Bool) -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        func poll() {
            if isAmpOn(match: match) == wantOn { DispatchQueue.main.async { done(true) }; return }
            if Date() >= deadline { DispatchQueue.main.async { done(false) }; return }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { poll() }
        }
        DispatchQueue.global().async { poll() }
    }
}
