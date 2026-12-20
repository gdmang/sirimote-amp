import SwiftUI

/// The live, editable settings model behind the SwiftUI settings window. Every change is saved
/// to config.json and applied to the running app at once (via `onApply`), so nothing needs a
/// restart. Hub lookups and IR test sends run through the shared `AmpTransmitter`.
final class SettingsStore: ObservableObject {
    @Published var config: Config
    /// Wired by the app delegate to push the new config into router / amp / listener.
    var onApply: ((Config) -> Void)?
    let amp: AmpTransmitter

    @Published var selectedTab: Tab = .buttons
    @Published var hubStatus = "Not checked"
    @Published var hubDevices: [HubDevice] = []
    @Published var ampStateText = "—"
    @Published var logText = ""

    enum Tab: Hashable { case buttons, amplifier, voice, apps, log }
    struct HubDevice: Identifiable, Hashable { let id: String; let label: String }

    init(config: Config, amp: AmpTransmitter) {
        self.config = config
        self.amp = amp
        self.logText = Log.shared.lines.joined(separator: "\n")
        Log.shared.onChange = { [weak self] in
            let text = Log.shared.lines.joined(separator: "\n")
            Task { @MainActor in self?.logText = text }
        }
    }

    /// Persist to disk and apply live.
    func commit() {
        Config.save(config)
        onApply?(config)
    }

    // MARK: Bindings

    /// A binding that commits on every change (for pickers, toggles, sliders).
    func bind<T: Equatable>(_ keyPath: WritableKeyPath<Config, T>) -> Binding<T> {
        Binding(get: { self.config[keyPath: keyPath] },
                set: { if self.config[keyPath: keyPath] != $0 { self.config[keyPath: keyPath] = $0; self.commit() } })
    }

    /// A binding for an optional string with a default shown when unset.
    func bindString(_ keyPath: WritableKeyPath<Config, String?>, default def: String) -> Binding<String> {
        Binding(get: { self.config[keyPath: keyPath] ?? def },
                set: { self.config[keyPath: keyPath] = $0; self.commit() })
    }

    func bindBool(_ keyPath: WritableKeyPath<Config, Bool?>, default def: Bool) -> Binding<Bool> {
        Binding(get: { self.config[keyPath: keyPath] ?? def },
                set: { self.config[keyPath: keyPath] = $0; self.commit() })
    }

    func bindDouble(_ keyPath: WritableKeyPath<Config, Double?>, default def: Double) -> Binding<Double> {
        Binding(get: { self.config[keyPath: keyPath] ?? def },
                set: { self.config[keyPath: keyPath] = $0; self.commit() })
    }

    func bindInt(_ keyPath: WritableKeyPath<Config, Int?>, default def: Int) -> Binding<Int> {
        Binding(get: { self.config[keyPath: keyPath] ?? def },
                set: { self.config[keyPath: keyPath] = $0; self.commit() })
    }

    /// The amp-device picker: stores the chosen device's label and, when it's one of the
    /// listed hub devices, its numeric id (used by the Melodious send path).
    func bindAmpDevice() -> Binding<String> {
        Binding(get: { self.config.amp.harmonyDevice ?? "" },
                set: { label in
                    self.config.amp.harmonyDevice = label
                    if let dev = self.hubDevices.first(where: { $0.label == label }) {
                        self.config.amp.melodiousDeviceId = dev.id
                    }
                    self.commit()
                })
    }

    /// Menu label for an action. `openApp` shows the configured app's real name (e.g. "Open Music")
    /// instead of a hard-coded one, so the picker matches what the button actually opens.
    func actionLabel(_ action: Action) -> String {
        if action == .openApp {
            let bid = config.openAppBundleID ?? "com.apple.Music"
            return "Mac: Open \(SystemActions.appDisplayName(bundleID: bid) ?? bid)"
        }
        return action.displayName
    }

    /// Press / hold action of one remote button.
    func buttonAction(_ button: Button, hold: Bool) -> Binding<Action> {
        Binding(get: {
            let m = self.config.buttons[button.rawValue] ?? ButtonMapping(press: .none, hold: .none)
            return hold ? m.hold : m.press
        }, set: {
            var m = self.config.buttons[button.rawValue] ?? ButtonMapping(press: .none, hold: .none)
            if hold { m.hold = $0 } else { m.press = $0 }
            self.config.buttons[button.rawValue] = m
            self.commit()
        })
    }

    // MARK: Hub

    func findHub() {
        hubStatus = "Searching for a hub…"
        Task {
            let ip = await HarmonyDiscovery.find()
            await MainActor.run {
                if let ip {
                    self.config.amp.harmonyHost = ip
                    self.commit()
                    self.hubStatus = "Found hub at \(ip)"
                } else {
                    self.hubStatus = "No hub found — enter its IP address"
                }
            }
            if ip != nil { self.refreshHub() }
        }
    }

    /// Reads the hub's device list (no IR) and reports connection status.
    func refreshHub() {
        hubStatus = "Connecting…"
        Task {
            do {
                let devices = try await amp.harmony.listDevices()
                await MainActor.run {
                    self.hubDevices = devices.map { HubDevice(id: $0.id, label: $0.label) }
                    self.hubStatus = "Connected — \(devices.count) device(s)"
                }
            } catch {
                await MainActor.run { self.hubStatus = "Not connected: \(error.localizedDescription)" }
            }
        }
    }

    // MARK: Tests (user-initiated IR / voice)

    func testAmp(_ command: AmpTransmitter.Command) { amp.send(command) }

    private var ampMatch: [String] { config.amp.ampAudioMatch ?? ["MaiA S2", "Maia"] }

    /// Updates the amp on/off readout from its USB audio device.
    func refreshAmpState() {
        ampStateText = AmpState.isAmpOn(match: ampMatch) ? "On (USB audio present)" : "Off (no USB audio)"
    }

    /// Sends the power-off / power-on command and reports whether the amp's USB state flips.
    func testPower(on wantOn: Bool) {
        Log.shared.add("Test: amp \(wantOn ? "PowerOn" : "PowerOff")")
        amp.send(wantOn ? .powerOn : .powerOff)
        AmpState.waitForState(wantOn: wantOn, match: ampMatch, timeout: 10) { [weak self] changed in
            self?.refreshAmpState()
            Log.shared.add("Test power: amp is now \(AmpState.isAmpOn(match: self?.ampMatch ?? []) ? "ON" : "OFF") — \(changed ? "changed as expected" : "NO change within 10 s")")
        }
    }

    /// Rewrites the PowerOff / PowerOn raw codes on the hub from the current frame counts, so the
    /// hold length can be tuned without touching the command tooling. Does not emit IR.
    func applyPowerCodes() {
        let host = config.amp.harmonyHost ?? ""
        guard !host.isEmpty else { Log.shared.add("Apply power codes: no hub host set"); return }
        let dev = config.amp.melodiousDeviceId ?? ""
        guard !dev.isEmpty else { Log.shared.add("Apply power codes: no amp device selected"); return }
        let offName = config.amp.powerOff ?? "PowerOff"
        let onName = config.amp.powerOn ?? "PowerOn"
        let offN = config.amp.powerOffFrames ?? 9
        let onN = config.amp.powerOnFrames ?? 1
        Log.shared.add("Applying power codes to hub: \(offName)=\(offN) frames, \(onName)=\(onN) frame(s)…")
        let off = MelodiousClient.powerRaw(frames: offN)
        let on = MelodiousClient.powerRaw(frames: onN)
        Task {
            let a = await MelodiousClient.upsert(host: host, deviceId: dev, name: offName, raw: off)
            let b = await MelodiousClient.upsert(host: host, deviceId: dev, name: onName, raw: on)
            Log.shared.add("Power codes applied: \(offName) \(a ? "ok" : "FAILED"), \(onName) \(b ? "ok" : "FAILED")")
        }
    }

    func testVoice() {
        let bundle = config.voiceAppBundleID ?? "com.anthropic.claudefordesktop"
        if (config.voiceMethod ?? "claudeMic") == "claudeMic" {
            SystemActions.pressAppControl(bundleID: bundle, controlName: config.voiceControlName ?? "Dictate", activate: true)
        } else {
            SystemActions.claudeVoice(bundleID: bundle)
        }
    }

    // MARK: Misc

    func resetToDefaults() {
        config = .default
        commit()
        Log.shared.add("Settings reset to defaults")
    }

    func openConfigFile() { NSWorkspace.shared.open(Config.fileURL) }

    func copyLog() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(logText, forType: .string)
    }

    func clearLog() { Log.shared.clear() }

    /// Opens a picker for an .app in /Applications and stores its bundle id.
    func chooseTVApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.application]
        if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier {
            config.openAppBundleID = id
            commit()
        }
    }
}
