import SwiftUI

/// The settings window: one tab per area. All edits save and apply immediately.
struct SettingsView: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $store.selectedTab) {
                ButtonsTab(store: store)
                    .tabItem { Label("Buttons", systemImage: "appletvremote.gen4") }.tag(SettingsStore.Tab.buttons)
                AmplifierTab(store: store)
                    .tabItem { Label("Amplifier", systemImage: "hifispeaker") }.tag(SettingsStore.Tab.amplifier)
                VoiceTab(store: store)
                    .tabItem { Label("Voice", systemImage: "mic") }.tag(SettingsStore.Tab.voice)
                AppsTab(store: store)
                    .tabItem { Label("Apps & System", systemImage: "macwindow") }.tag(SettingsStore.Tab.apps)
                LogTab(store: store)
                    .tabItem { Label("Log", systemImage: "list.bullet.rectangle") }.tag(SettingsStore.Tab.log)
            }
            Text(AppInfo.nameAndVersion)
                .font(.caption).foregroundColor(.secondary).padding(.vertical, 6)
        }
        .frame(minWidth: 680, minHeight: 660)
        .padding(.top, 6)
    }
}

// MARK: - Buttons

private struct ButtonsTab: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("Button").frame(width: 120, alignment: .leading)
                    Text("Press").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Hold").frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption).foregroundColor(.secondary).padding(.horizontal).padding(.vertical, 5)
                Divider()
                ForEach(Button.displayOrder, id: \.self) { button in
                    HStack {
                        Text(button.displayName).frame(width: 120, alignment: .leading)
                        ActionPicker(store: store, selection: store.buttonAction(button, hold: false))
                        ActionPicker(store: store, selection: store.buttonAction(button, hold: true))
                    }
                    .padding(.horizontal).padding(.vertical, 3)
                    Divider()
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Hold threshold")
                    Slider(value: store.bind(\.holdThreshold), in: 0.2...1.2)
                    Text(String(format: "%.2f s", store.config.holdThreshold)).monospacedDigit().frame(width: 55, alignment: .trailing)
                }
                Toggle("Ring up/down repeat amp volume while held", isOn: store.bindBool(\.amp.volumeRepeat, default: false))
                Text("“Mac default”: the app adds nothing. macOS itself handles Mute, Volume ± and Play / Pause, and holding Power always opens the Shut Down dialog. “Not set” means the button does nothing.")
                    .font(.caption2).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            Spacer(minLength: 0)
        }
    }
}

private struct ActionPicker: View {
    @ObservedObject var store: SettingsStore
    let selection: Binding<Action>
    var body: some View {
        Picker("", selection: selection) {
            ForEach(Action.pickerOrder, id: \.self) { Text(store.actionLabel($0)).tag($0) }
        }
        .labelsHidden()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Amplifier

private struct AmplifierTab: View {
    @ObservedObject var store: SettingsStore
    @State private var host = ""

    private let modes = ["harmony", "command", "http"]

    var body: some View {
        Form {
            Section("Connection") {
                Picker("Mode", selection: store.bind(\.amp.mode)) {
                    Text("Melodious (rooted hub, HTTP)").tag("melodious")
                    Text("Harmony Hub (WebSocket)").tag("harmony")
                    Text("Shell command").tag("command")
                    Text("HTTP").tag("http")
                }
                if store.config.amp.mode == "harmony" || store.config.amp.mode == "melodious" {
                    HStack {
                        TextField("Hub IP (blank = find on the network)", text: $host)
                            .onSubmit { store.config.amp.harmonyHost = host; store.commit(); store.refreshHub() }
                        SwiftUI.Button("Connect") { store.config.amp.harmonyHost = host; store.commit(); store.refreshHub() }
                        SwiftUI.Button("Find Hub") { store.findHub() }
                    }
                    Picker("Amp device", selection: store.bindAmpDevice()) {
                        let current = store.config.amp.harmonyDevice ?? ""
                        if store.hubDevices.isEmpty && !current.isEmpty {
                            Text(current).tag(current)
                        } else if store.hubDevices.isEmpty {
                            Text("— refresh to list —").tag("")
                        }
                        if !current.isEmpty && !store.hubDevices.contains(where: { $0.label == current }) {
                            Text("\(current) (not on hub)").tag(current)
                        }
                        ForEach(store.hubDevices) { Text($0.label).tag($0.label) }
                    }
                    HStack {
                        Text(store.hubStatus).font(.caption).foregroundColor(.secondary)
                        Spacer()
                        SwiftUI.Button("Refresh") { store.refreshHub() }
                    }
                    if store.config.amp.mode == "melodious" {
                        Text("Commands are sent as stateless HTTP requests (no persistent connection), which the hub doesn't drop. “Refresh” briefly reads the device list.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
            }

            Section(store.config.amp.mode == "harmony" ? "Command names (Harmony functions)" : "Commands") {
                TextField("Volume up", text: store.bind(\.amp.volumeUp))
                TextField("Volume down", text: store.bind(\.amp.volumeDown))
                TextField("Mute", text: store.bind(\.amp.mute))
                TextField("Channel / input up", text: store.bind(\.amp.channelUp))
                TextField("Channel / input down", text: store.bind(\.amp.channelDown))
                TextField("Power off", text: store.bindString(\.amp.powerOff, default: "PowerOff"))
                TextField("Power on", text: store.bindString(\.amp.powerOn, default: "PowerOn"))
            }

            Section("Power") {
                HStack {
                    Text("Amp state: \(store.ampStateText)").font(.caption).foregroundColor(.secondary)
                    Spacer()
                    SwiftUI.Button("Refresh") { store.refreshAmpState() }
                }
                Stepper("Power-off: \(store.config.amp.powerOffFrames ?? 9) Mute frames (~\(String(format: "%.1f", Double(store.config.amp.powerOffFrames ?? 9) * 0.1138)) s hold)",
                        value: store.bindInt(\.amp.powerOffFrames, default: 9), in: 1...40)
                Stepper("Power-on: \(store.config.amp.powerOnFrames ?? 1) Mute frame(s)",
                        value: store.bindInt(\.amp.powerOnFrames, default: 1), in: 1...40)
                SwiftUI.Button("Apply power codes to hub") { store.applyPowerCodes() }
                HStack {
                    SwiftUI.Button("Test Power Off") { store.testPower(on: false) }
                    SwiftUI.Button("Test Power On") { store.testPower(on: true) }
                }
                Text("The Power button toggles the amp the right way for its current state, detected from its USB audio device. Change the frame counts, click “Apply power codes to hub”, then test.")
                    .font(.caption).foregroundColor(.secondary)
            }

            Section("Test") {
                HStack {
                    SwiftUI.Button("Volume +") { store.testAmp(.volumeUp) }
                    SwiftUI.Button("Volume −") { store.testAmp(.volumeDown) }
                    SwiftUI.Button("Mute") { store.testAmp(.mute) }
                }
                Text("These send real IR to the amplifier.").font(.caption).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { host = store.config.amp.harmonyHost ?? ""; store.refreshAmpState(); store.refreshHub() }
    }
}

// MARK: - Voice

private struct VoiceTab: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Talk to Claude (Siri / mic button)") {
                Picker("Method", selection: store.bindString(\.voiceMethod, default: "claudeMic")) {
                    Text("Claude's own mic").tag("claudeMic")
                    Text("macOS Dictation").tag("macDictation")
                }
                Picker("Mode", selection: store.bindString(\.voiceMode, default: "pushToTalk")) {
                    Text("Push to talk (hold)").tag("pushToTalk")
                    Text("Toggle (press on / off)").tag("toggle")
                }
                TextField("Target app bundle id", text: store.bindString(\.voiceAppBundleID, default: "com.anthropic.claudefordesktop"))
                if (store.config.voiceMethod ?? "claudeMic") == "claudeMic" {
                    TextField("Mic control name", text: store.bindString(\.voiceControlName, default: "Dictate"))
                    Text("The accessibility name of the app's mic button (e.g. \"Dictate\", or \"Talk to Claude\" for voice mode).")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Section("Test") {
                SwiftUI.Button("Test voice") { store.testVoice() }
                Text("Brings the app forward and toggles its mic once.").font(.caption).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Apps & System

private struct AppsTab: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("App to open") {
                HStack {
                    TextField("App bundle id", text: store.bindString(\.openAppBundleID, default: "com.apple.Music"))
                    SwiftUI.Button("Choose…") { store.chooseTVApp() }
                }
                Text("The app the “Open app” action launches (the Menu button by default). Set each button's action on the Buttons tab. This window opens from the menu-bar icon or ⌘,.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Section {
                HStack {
                    SwiftUI.Button("Open config file") { store.openConfigFile() }
                    Spacer()
                    SwiftUI.Button("Reset to defaults…") { confirmReset() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "Reset all settings to defaults?"
        alert.informativeText = "This replaces your current button mapping and amplifier settings. It cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { store.resetToDefaults() }
    }
}

// MARK: - Log

private struct LogTab: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(store.logText.isEmpty ? "(log is empty)" : store.logText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .id("logEnd")
                }
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: store.logText) { _ in proxy.scrollTo("logEnd", anchor: .bottom) }
            }
            HStack {
                Toggle("Show raw HID codes", isOn: store.bind(\.debugLogging))
                Spacer()
                SwiftUI.Button("Copy") { store.copyLog() }
                SwiftUI.Button("Clear") { store.clearLog() }
            }
        }
        .padding()
    }
}
