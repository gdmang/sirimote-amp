import Foundation

/// What the app does when a Siri Remote button is used.
enum Action: String, Codable, CaseIterable {
    case none              // "Not set": the button does nothing at all
    case macDefault        // the app adds nothing; macOS's own behavior applies
    case sleepOptions      // show the Restart / Sleep / Shut Down dialog
    case sleep             // put the Mac to sleep
    case previousTrack
    case nextTrack
    case rewind            // while held
    case fastForward       // while held
    case toggleWindow      // show / hide this app's window
    case openApp           // launch / bring forward the app in Config.openAppBundleID
    case musicNowPlaying   // show / leave Music's full-screen Now Playing view
    case claudeVoice       // bring Claude forward and toggle Dictation, to talk to it
    case playPause
    case ampVolumeUp
    case ampVolumeDown
    case ampMute
    case ampPower          // one-shot: toggle amp power the right way for its current on/off state
    case ampChannelUp      // amplifier input / channel up (IR)
    case ampChannelDown    // amplifier input / channel down (IR)
    case macVolumeUp
    case macVolumeDown
    case macMute
}

/// Logical buttons on the Siri Remote (1st and 2nd generation).
enum Button: String, Codable, CaseIterable {
    case power, up, down, left, right, select, back, tv, playPause, volumeUp, volumeDown, mute, siri
}

struct ButtonMapping: Codable {
    var press: Action
    var hold: Action
}

/// How IR commands reach the amplifier.
///  - "melodious": POST to a rooted hub's Melodious web API (/api/ir-send), one stateless
///                 request per press — no long-lived socket, so it isn't evicted like the
///                 stock engine's WebSocket. Uses `melodiousDeviceId` + the command names.
///  - "harmony":  press a function of a device on a Logitech Harmony Hub's stock engine (WebSocket)
///  - "command":  run a shell command (e.g. the bundled Broadlink helper script)
///  - "http":     request a URL (e.g. an ESP32 / ESPHome IR transmitter)
struct AmpConfig: Codable {
    var mode: String
    var volumeUp: String
    var volumeDown: String
    var mute: String
    /// Harmony function for the amp's input / channel up (empty: disabled).
    var channelUp: String
    /// Harmony function for the amp's input / channel down (empty: disabled).
    var channelDown: String
    /// Command sent to power the amp OFF (a multi-frame Mute burst). Optional; default "PowerOff".
    var powerOff: String?
    /// Command sent to power the amp ON. Optional; default "PowerOn".
    var powerOn: String?
    /// Audio device name fragments that mean the amp is on (its USB interface is present).
    /// Optional; default ["MaiA S2", "Maia"].
    var ampAudioMatch: [String]?
    /// Number of identical Mute frames in the PowerOff code (a ~2 s hold). Optional; default 20.
    var powerOffFrames: Int?
    /// Number of identical Mute frames in the PowerOn code (a short press). Optional; default 1.
    var powerOnFrames: Int?
    /// The amp's numeric device id on the hub's Melodious API (used by "melodious" mode and for
    /// rewriting the power codes). Empty by default — pick the amp in Settings to fill it in.
    var melodiousDeviceId: String?
    /// Seconds between repeated volume commands while a volume button is held.
    var repeatInterval: Double
    /// Whether the ring up/down amp-volume keys auto-repeat while held. Optional; default false
    /// (the Maia's IR volume step is large, so one step per press is safer).
    var volumeRepeat: Bool?
    /// Harmony Hub address. Empty: look for the hub on the local network.
    var harmonyHost: String?
    /// Part of the amp's name in the Harmony app. Empty: look for "Maia" or "Pro-Ject".
    var harmonyDevice: String?
}

struct Config: Codable {
    /// A HID device is treated as the Siri Remote when its product name contains one of these.
    var deviceNameContains: [String]
    /// Seconds a button must be held before its hold action fires.
    var holdThreshold: Double
    var buttons: [String: ButtonMapping]
    var amp: AmpConfig
    /// Bundle id the `openApp` action launches / brings forward (e.g. the TV button).
    /// Optional so an older config.json still decodes; empty or missing falls back to Music.
    var openAppBundleID: String?
    /// Bundle id the `claudeVoice` action talks to (brought forward, then Dictation toggled).
    /// Optional; empty or missing falls back to the Claude desktop app.
    var voiceAppBundleID: String?
    /// How the `claudeVoice` action behaves: "pushToTalk" (dictate only while the button is
    /// held) or "toggle" (press once to start, again to stop). Optional; default pushToTalk.
    var voiceMode: String?
    /// Which voice input `claudeVoice` drives: "claudeMic" (press the app's own mic button,
    /// better recognition) or "macDictation" (toggle macOS Dictation). Optional; default claudeMic.
    var voiceMethod: String?
    /// For "claudeMic": the accessibility name of the app's mic control to press. Optional;
    /// default "Dictate" (Claude's composer mic). "Talk to Claude" selects its voice mode.
    var voiceControlName: String?
    /// Extra raw HID codes, "usagePage:usage" in hex (e.g. "0C:0223") -> Button name.
    var customHIDMap: [String: String]
    var debugLogging: Bool

    static let `default` = Config(
        deviceNameContains: ["Siri Remote", "Apple TV Remote", "Remote"],
        holdThreshold: 0.5,
        buttons: [
            Button.power.rawValue:      ButtonMapping(press: .ampPower, hold: .macDefault),
            Button.left.rawValue:       ButtonMapping(press: .previousTrack, hold: .rewind),
            Button.right.rawValue:      ButtonMapping(press: .nextTrack, hold: .fastForward),
            Button.back.rawValue:       ButtonMapping(press: .openApp, hold: .musicNowPlaying),
            Button.tv.rawValue:         ButtonMapping(press: .sleep, hold: .none),
            Button.select.rawValue:     ButtonMapping(press: .playPause, hold: .none),
            Button.playPause.rawValue:  ButtonMapping(press: .macDefault, hold: .none),
            Button.up.rawValue:         ButtonMapping(press: .ampVolumeUp, hold: .none),
            Button.down.rawValue:       ButtonMapping(press: .ampVolumeDown, hold: .none),
            Button.volumeUp.rawValue:   ButtonMapping(press: .macDefault, hold: .none),
            Button.volumeDown.rawValue: ButtonMapping(press: .macDefault, hold: .none),
            Button.mute.rawValue:       ButtonMapping(press: .macDefault, hold: .none),
            Button.siri.rawValue:       ButtonMapping(press: .claudeVoice, hold: .none),
        ],
        amp: AmpConfig(
            mode: "melodious",
            volumeUp: "VolumeUp",
            volumeDown: "VolumeDown",
            mute: "Mute",
            channelUp: "ChannelUp",
            channelDown: "ChannelDown",
            powerOff: "PowerOff",
            powerOn: "PowerOn",
            ampAudioMatch: ["MaiA S2", "Maia"],
            powerOffFrames: 9,
            powerOnFrames: 1,
            melodiousDeviceId: "",
            repeatInterval: 0.18,
            volumeRepeat: false,
            harmonyHost: "",
            harmonyDevice: "Pro-Ject Maia"
        ),
        openAppBundleID: "com.apple.Music",
        voiceAppBundleID: "com.anthropic.claudefordesktop",
        voiceMode: "pushToTalk",
        voiceMethod: "claudeMic",
        voiceControlName: "Dictate",
        customHIDMap: [:],
        debugLogging: true
    )

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SiriMoteAmp", isDirectory: true)
    }
    static var fileURL: URL { directory.appendingPathComponent("config.json") }

    /// Loads the config, writing the defaults on first launch.
    static func load() -> Config {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: fileURL) {
            do {
                return try JSONDecoder().decode(Config.self, from: data)
            } catch {
                Log.shared.add("config.json could not be read (\(error.localizedDescription)); using defaults")
                return .default
            }
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(Config.default) {
            try? data.write(to: fileURL)
        }
        return .default
    }

    /// Writes the config back to disk (pretty-printed, stable key order).
    static func save(_ config: Config) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try enc.encode(config).write(to: fileURL)
        } catch {
            Log.shared.add("config.json could not be saved: \(error.localizedDescription)")
        }
    }

    func mapping(for button: Button) -> ButtonMapping {
        buttons[button.rawValue] ?? ButtonMapping(press: .none, hold: .none)
    }
}

extension Action {
    /// True for the two "the app does nothing" actions. They behave identically in
    /// the router; only their label differs ("Not set" vs "Mac default").
    var isNoAction: Bool { self == .none || self == .macDefault }

    /// Human-readable name for the settings UI. Every real action is prefixed with
    /// its domain ("Mac:" or "Amp:") so the list reads consistently.
    var displayName: String {
        switch self {
        case .none: return "Not set"
        case .macDefault: return "Mac default"
        case .sleep: return "Mac: Sleep"
        case .sleepOptions: return "Mac: Sleep / Restart dialog"
        case .previousTrack: return "Mac: Previous track"
        case .nextTrack: return "Mac: Next track"
        case .rewind: return "Mac: Rewind (while held)"
        case .fastForward: return "Mac: Fast-forward (while held)"
        case .playPause: return "Mac: Play / Pause"
        case .macVolumeUp: return "Mac: Volume up"
        case .macVolumeDown: return "Mac: Volume down"
        case .macMute: return "Mac: Mute"
        case .openApp: return "Mac: Open app"
        case .musicNowPlaying: return "Mac: Music Now Playing (toggle)"
        case .claudeVoice: return "Mac: Hold to talk"
        case .toggleWindow: return "Mac: Show / hide settings"
        case .ampVolumeUp: return "Amp: Volume up"
        case .ampVolumeDown: return "Amp: Volume down"
        case .ampMute: return "Amp: Mute"
        case .ampPower: return "Amp: Power on/off"
        case .ampChannelUp: return "Amp: Channel up"
        case .ampChannelDown: return "Amp: Channel down"
        }
    }

    /// The order actions appear in the Buttons-tab dropdowns:
    /// the two "does nothing" entries first, then all Mac actions, then all Amp actions.
    static let pickerOrder: [Action] = [
        .none, .macDefault,
        .sleep, .sleepOptions, .previousTrack, .nextTrack, .rewind, .fastForward,
        .playPause, .macVolumeUp, .macVolumeDown, .macMute, .openApp, .musicNowPlaying, .claudeVoice, .toggleWindow,
        .ampVolumeUp, .ampVolumeDown, .ampMute, .ampPower, .ampChannelUp, .ampChannelDown,
    ]
}

extension Button {
    /// Human-readable name for the settings UI.
    var displayName: String {
        switch self {
        case .power: return "Power"
        case .up: return "Ring up"
        case .down: return "Ring down"
        case .left: return "Ring left"
        case .right: return "Ring right"
        case .select: return "Ring center"
        case .back: return "Back / Menu"
        case .tv: return "TV"
        case .playPause: return "Play / Pause"
        case .volumeUp: return "Volume +"
        case .volumeDown: return "Volume −"
        case .mute: return "Mute"
        case .siri: return "Siri / mic"
        }
    }

    /// Order the buttons are shown in the settings UI.
    static let displayOrder: [Button] = [
        .power, .up, .down, .left, .right, .select, .tv, .back, .playPause, .volumeUp, .volumeDown, .mute, .siri,
    ]
}
