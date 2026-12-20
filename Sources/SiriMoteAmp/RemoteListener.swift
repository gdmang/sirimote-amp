import Foundation
import IOKit
import IOKit.hid

/// Finds the Siri Remote among HID devices, opens it (exclusively when macOS allows it)
/// and reports button presses and releases.
final class RemoteListener {
    /// Called on the main queue: (button, isDown).
    var onButton: ((Button, Bool) -> Void)?
    /// Called on the main queue whenever the set of connected remotes changes.
    var onConnectionChange: ((_ connectedNames: [String], _ seized: Bool) -> Void)?

    private var config: Config
    private let manager: IOHIDManager
    private var devices: [IOHIDDevice: Bool] = [:]   // device -> opened with seize
    private var lastDown: [Button: Bool] = [:]

    init(config: Config) {
        self.config = config
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func update(config: Config) { self.config = config }

    /// True when every connected remote is opened exclusively, so macOS itself never sees its buttons.
    var allSeized: Bool { !devices.isEmpty && devices.values.allSatisfy { $0 } }

    func start() {
        if #available(macOS 10.15, *) {
            let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
            if access != kIOHIDAccessTypeGranted {
                Log.shared.add("Asking for Input Monitoring permission")
                IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            }
        }
        // Apple-made devices only; the name filter below narrows it to the remote.
        let matching: [String: Any] = [kIOHIDVendorIDKey as String: 0x004C]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<RemoteListener>.fromOpaque(ctx).takeUnretainedValue().deviceAdded(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<RemoteListener>.fromOpaque(ctx).takeUnretainedValue().deviceRemoved(device)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        // Open the manager without seizing: individual remote devices are opened below.
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func name(of device: IOHIDDevice) -> String {
        (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "Unknown"
    }

    /// Bluetooth product IDs of the Siri Remote generations. Needed because a paired remote
    /// may report only its serial number as its name.
    private static let remoteProductIDs: Set<Int> = [0x0266, 0x026D, 0x0314, 0x0315]

    private func isRemote(_ device: IOHIDDevice) -> Bool {
        if let id = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
           Self.remoteProductIDs.contains(id) { return true }
        let n = name(of: device).lowercased()
        if n.contains("keyboard") || n.contains("mouse") || n.contains("trackpad") { return false }
        return config.deviceNameContains.contains { n.contains($0.lowercased()) }
    }

    private func deviceAdded(_ device: IOHIDDevice) {
        guard isRemote(device), devices[device] == nil else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        var seized = true
        var result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        if result != kIOReturnSuccess {
            seized = false
            result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        guard result == kIOReturnSuccess else {
            Log.shared.add("Could not open \(name(of: device)) (error \(String(format: "0x%08x", result))). Check Input Monitoring permission.")
            return
        }
        IOHIDDeviceRegisterInputValueCallback(device, { ctx, _, _, value in
            guard let ctx else { return }
            Unmanaged<RemoteListener>.fromOpaque(ctx).takeUnretainedValue().handle(value)
        }, ctx)
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        devices[device] = seized
        Log.shared.add("Connected: \(name(of: device))\(seized ? " (exclusive)" : " (shared, macOS also sees its keys)")")
        notifyConnection()
    }

    private func deviceRemoved(_ device: IOHIDDevice) {
        guard devices.removeValue(forKey: device) != nil else { return }
        Log.shared.add("Disconnected: \(name(of: device))")
        notifyConnection()
    }

    private func notifyConnection() {
        let names = Array(Set(devices.keys.map { name(of: $0) })).sorted()
        let seized = allSeized
        DispatchQueue.main.async { self.onConnectionChange?(names, seized) }
    }

    /// Standard HID usages sent by the 1st and 2nd generation Siri Remote.
    private static let builtInMap: [UInt32: [UInt32: Button]] = [
        0x0C: [ // Consumer page
            0x30: .power, 0x40: .back, 0x41: .select, 0x80: .select,
            0x42: .up, 0x43: .down, 0x44: .left, 0x45: .right,
            0xB5: .right, 0xB6: .left,        // some firmware reports scan next/prev for the ring
            0xCD: .playPause, 0xE2: .mute, 0xE9: .volumeUp, 0xEA: .volumeDown,
            0xCF: .siri, 0x04: .siri,
            0x223: .tv, 0x60: .tv, 0x224: .back,
        ],
        0x07: [ // Keyboard page (1st gen ring / older firmware)
            0x4F: .right, 0x50: .left, 0x51: .down, 0x52: .up, 0x28: .select, 0x29: .back,
        ],
        0x01: [ // Generic desktop
            0x81: .power, 0x82: .power, 0x8C: .up, 0x8D: .down, 0x8B: .left, 0x8A: .right,
            0x86: .back,   // System Main Menu — the Menu button on this remote
        ],
    ]

    private func lookup(page: UInt32, usage: UInt32) -> Button? {
        let key = String(format: "%02X:%04X", page, usage)
        if let custom = config.customHIDMap[key] ?? config.customHIDMap[key.lowercased()] {
            return Button(rawValue: custom)
        }
        return Self.builtInMap[page]?[usage]
    }

    private func handle(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let int = IOHIDValueGetIntegerValue(value)
        // Ignore touch surface / motion data and array placeholders.
        guard page == 0x0C || page == 0x07 || page == 0x01, usage != 0, usage != 0xFFFFFFFF else { return }
        if page == 0x01 && (0x30...0x38).contains(usage) { return } // touch-surface axes

        let button = lookup(page: page, usage: usage)
        if config.debugLogging {
            Log.shared.add(String(format: "HID page 0x%02X usage 0x%04X value %ld -> %@",
                                  page, usage, int, button?.rawValue ?? "unmapped"))
        }
        guard let button else { return }
        let down = int != 0
        // Some buttons are reported twice (two usages); only pass on state changes.
        if lastDown[button] == down { return }
        lastDown[button] = down
        DispatchQueue.main.async { self.onButton?(button, down) }
    }
}
