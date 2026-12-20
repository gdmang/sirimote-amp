import Foundation

/// Turns button down/up events into press and hold actions, as SiriMote does.
final class ButtonRouter {
    var config: Config
    let amp: AmpTransmitter
    var toggleWindow: (() -> Void)?

    private var holdTimers: [Button: Timer] = [:]
    private var repeatTimers: [Button: Timer] = [:]
    private var holding: Set<Button> = []

    init(config: Config, amp: AmpTransmitter) {
        self.config = config
        self.amp = amp
    }

    private static let continuous: Set<Action> = [.rewind, .fastForward]

    /// Whether an action repeats while its button is held. Mac volume always does; amp volume
    /// only when enabled (its IR step is large), so by default the ring gives one step per press.
    private func repeats(_ action: Action) -> Bool {
        switch action {
        case .macVolumeUp, .macVolumeDown: return true
        case .ampVolumeUp, .ampVolumeDown: return config.amp.volumeRepeat ?? false
        default: return false
        }
    }

    func handle(_ button: Button, down: Bool) {
        let map = config.mapping(for: button)
        // Voice gets both edges with no hold-threshold, so push-to-talk can start on the
        // press and stop on the release.
        if map.press == .claudeVoice {
            handleVoice(down: down)
            return
        }
        if down { buttonDown(button, map) } else { buttonUp(button, map) }
    }

    /// Drives the voice input chosen by the config. Method: "claudeMic" presses the app's own
    /// mic button (better recognition); "macDictation" toggles macOS Dictation. Mode:
    /// "pushToTalk" talks only while held (start on down, stop ~0.3 s after release so the last
    /// word isn't clipped); "toggle" starts on one press and stops on the next.
    private func handleVoice(down: Bool) {
        let claudeMic = (config.voiceMethod ?? "claudeMic") == "claudeMic"
        let pushToTalk = (config.voiceMode ?? "pushToTalk") == "pushToTalk"
        let bundle = config.voiceAppBundleID ?? "com.anthropic.claudefordesktop"
        let control = config.voiceControlName ?? "Dictate"

        func start() {
            if claudeMic { SystemActions.pressAppControl(bundleID: bundle, controlName: control, activate: true) }
            else { SystemActions.startDictation(bundleID: bundle) }
        }
        func stop() {
            // reuseLast re-presses the exact control pressed at start, so a second "Dictate"
            // checkbox in another composer can't be toggled by mistake.
            if claudeMic { SystemActions.pressAppControl(bundleID: bundle, controlName: control, activate: false, reuseLast: true) }
            else { SystemActions.stopDictation(bundleID: bundle) }
        }

        if pushToTalk {
            if down {
                if config.debugLogging { Log.shared.add("Voice: start (push-to-talk, \(claudeMic ? "claudeMic" : "macDictation"))") }
                start()
            } else {
                if config.debugLogging { Log.shared.add("Voice: stop (push-to-talk)") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { stop() }
            }
        } else if down { // toggle: one press flips it
            if config.debugLogging { Log.shared.add("Voice: toggle (\(claudeMic ? "claudeMic" : "macDictation"))") }
            if claudeMic { SystemActions.pressAppControl(bundleID: bundle, controlName: control, activate: true) }
            else { SystemActions.claudeVoice(bundleID: bundle) }
        }
    }

    private func buttonDown(_ button: Button, _ map: ButtonMapping) {
        cancelTimers(button)
        // Volume-style buttons: act immediately, then repeat while held.
        if repeats(map.press) {
            perform(map.press)
            let interval = max(0.05, config.amp.repeatInterval)
            let delay = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                guard let self else { return }
                let action = map.hold.isNoAction ? map.press : map.hold
                self.repeatTimers[button] = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
                    self.perform(action)
                }
            }
            holdTimers[button] = delay
            return
        }
        // No hold action: act on press right away.
        if map.hold.isNoAction {
            perform(map.press)
            return
        }
        // Press vs. hold is decided by how long the button stays down.
        holdTimers[button] = Timer.scheduledTimer(withTimeInterval: config.holdThreshold, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.holding.insert(button)
            self.startHold(button, map.hold)
        }
    }

    private func buttonUp(_ button: Button, _ map: ButtonMapping) {
        let wasHolding = holding.remove(button) != nil
        cancelTimers(button)
        if repeats(map.press) || map.hold.isNoAction { return }
        if wasHolding {
            endHold(map.hold)
        } else {
            perform(map.press)
        }
    }

    private func cancelTimers(_ button: Button) {
        holdTimers.removeValue(forKey: button)?.invalidate()
        repeatTimers.removeValue(forKey: button)?.invalidate()
    }

    private func startHold(_ button: Button, _ action: Action) {
        guard Self.continuous.contains(action) else {
            perform(action)
            return
        }
        let key: SystemActions.MediaKey = action == .rewind ? .rewind : .fast
        Log.shared.add("Start \(action.rawValue)")
        if MusicControl.isNeeded {
            MusicControl.send(action == .rewind ? .rewind : .fastForward)
            return
        }
        SystemActions.post(key, down: true)
        // Like a held keyboard media key: repeated key-downs until release.
        repeatTimers[button] = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            SystemActions.post(key, down: true, isRepeat: true)
        }
    }

    private func endHold(_ action: Action) {
        guard Self.continuous.contains(action) else { return }
        Log.shared.add("Stop \(action.rawValue)")
        if MusicControl.isNeeded {
            MusicControl.send(.resume)
            return
        }
        SystemActions.post(action == .rewind ? .rewind : .fast, down: false)
    }

    func perform(_ action: Action) {
        if config.debugLogging && !repeats(action) { Log.shared.add("Action: \(action.rawValue)") }
        if MusicControl.isNeeded && performInMusic(action) { return }
        switch action {
        case .none, .macDefault: break
        case .sleepOptions: SystemActions.showSleepOptions()
        case .sleep: SystemActions.sleepNow()
        case .previousTrack: SystemActions.tap(.previous)
        case .nextTrack: SystemActions.tap(.next)
        case .rewind: SystemActions.tap(.rewind)
        case .fastForward: SystemActions.tap(.fast)
        case .toggleWindow: toggleWindow?()
        case .openApp: SystemActions.openApp(config.openAppBundleID ?? "com.apple.Music")
        case .musicNowPlaying: MusicControl.toggleNowPlaying()
        case .claudeVoice: SystemActions.claudeVoice(bundleID: config.voiceAppBundleID ?? "com.anthropic.claudefordesktop")
        case .playPause: SystemActions.tap(.play)
        case .ampVolumeUp: amp.send(.volumeUp)
        case .ampVolumeDown: amp.send(.volumeDown)
        case .ampMute: amp.send(.mute)
        case .ampPower: doAmpPower()
        case .ampChannelUp: amp.send(.channelUp)
        case .ampChannelDown: amp.send(.channelDown)
        case .macVolumeUp: SystemActions.tap(.soundUp)
        case .macVolumeDown: SystemActions.tap(.soundDown)
        case .macMute: SystemActions.tap(.mute)
        }
    }

    /// Sends a transport action to Music; false if the action is not a transport action.
    private func performInMusic(_ action: Action) -> Bool {
        switch action {
        case .playPause: MusicControl.send(.playPause)
        case .previousTrack: MusicControl.send(.backTrack)
        case .nextTrack: MusicControl.send(.nextTrack)
        case .rewind: MusicControl.skip(.rewind)
        case .fastForward: MusicControl.skip(.fastForward)
        default: return false
        }
        return true
    }

    /// One-shot amp power: picks the right direction from the amp's current on/off state (its
    /// USB audio device present = on), sends the matching command once, then logs whether the
    /// state actually flipped. Fired once when the Power button passes the hold threshold, so
    /// holding longer or releasing does nothing more.
    private func doAmpPower() {
        let match = config.amp.ampAudioMatch ?? ["MaiA S2", "Maia"]
        let wasOn = AmpState.isAmpOn(match: match)
        Log.shared.add("Amp power: amp is \(wasOn ? "ON" : "OFF") → sending \(wasOn ? "PowerOff" : "PowerOn")")
        amp.send(wasOn ? .powerOff : .powerOn)
        AmpState.waitForState(wantOn: !wasOn, match: match, timeout: 10) { changed in
            let now = AmpState.isAmpOn(match: match)
            Log.shared.add("Amp power: amp is now \(now ? "ON" : "OFF") — \(changed ? "changed as expected" : "NO change within 10 s")")
        }
    }
}
