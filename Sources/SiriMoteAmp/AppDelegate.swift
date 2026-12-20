import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = Config.load()
    private var statusItem: NSStatusItem!
    private var statusLine: NSMenuItem!
    private var window: NSWindow!
    private var listener: RemoteListener!
    private var router: ButtonRouter!
    private var amp: AmpTransmitter!
    private var store: SettingsStore!
    private let suppressor = KeySuppressor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Screenshot mode: a windowed, non-seizing instance for capturing the UI.
        let shotMode = ProcessInfo.processInfo.environment["SIRIMOTE_SHOT"] != nil

        suppressor.config = config
        if !shotMode { suppressor.start() }
        SystemActions.ensureAccessibility()

        amp = AmpTransmitter(config: config.amp)
        router = ButtonRouter(config: config, amp: amp)
        router.toggleWindow = { [weak self] in self?.toggleWindow() }

        store = SettingsStore(config: config, amp: amp)
        store.onApply = { [weak self] newConfig in self?.apply(newConfig) }

        buildMenu()
        buildWindow()

        if shotMode {
            NSApp.setActivationPolicy(.regular)
            showWindow()
            Log.shared.add("Screenshot mode: remote listener disabled.")
            return
        }

        listener = RemoteListener(config: config)
        listener.onButton = { [weak self] button, down in
            self?.suppressor.noteRemoteActivity()
            self?.router.handle(button, down: down)
        }
        listener.onConnectionChange = { [weak self] names, _ in
            guard let self else { return }
            // Seizing the remote's HID device does not stop macOS from acting on the Siri
            // Remote's volume/mute keys, so suppress them whenever a remote is connected.
            self.suppressor.enabled = !names.isEmpty
            self.statusLine.title = names.isEmpty ? "No Siri Remote connected" : "Connected: \(names.joined(separator: ", "))"
        }
        listener.start()
        Log.shared.add("\(AppInfo.nameAndVersion) started. Config: \(Config.fileURL.path)")
    }

    /// Pushes edited settings into the running app with no restart.
    private func apply(_ newConfig: Config) {
        config = newConfig
        router.config = newConfig
        suppressor.config = newConfig
        amp.update(config: newConfig.amp)
        listener.update(config: newConfig)
    }

    // MARK: Menu bar

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "appletvremote.gen4", accessibilityDescription: "SiriMote Amp")
            ?? NSImage(systemSymbolName: "av.remote", accessibilityDescription: "SiriMote Amp")
        let menu = NSMenu()
        let versionLine = NSMenuItem(title: AppInfo.nameAndVersion, action: nil, keyEquivalent: "")
        versionLine.isEnabled = false
        menu.addItem(versionLine)
        statusLine = NSMenuItem(title: "No Siri Remote connected", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(item("Show Log", #selector(showLog)))
        menu.addItem(.separator())
        menu.addItem(item("Quit", #selector(NSApplication.terminate(_:)), key: "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return i
    }

    @objc private func openSettings() { store.selectedTab = .buttons; showWindow() }
    @objc private func showLog() { store.selectedTab = .log; showWindow() }

    // MARK: Window

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "SiriMote Amp Settings"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView(store: store))
    }

    private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func toggleWindow() {
        if window.isVisible && NSApp.isActive {
            window.orderOut(nil)
        } else {
            showWindow()
        }
    }
}
