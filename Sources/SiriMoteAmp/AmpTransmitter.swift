import Foundation

/// Sends volume / mute commands to the amplifier through an IR blaster.
final class AmpTransmitter {
    enum Command: String { case volumeUp, volumeDown, mute, channelUp, channelDown, powerOff, powerOn }

    private var config: AmpConfig
    private let queue = DispatchQueue(label: "amp.transmitter")
    private var pending = 0
    private let lock = NSLock()

    let harmony = HarmonyClient()

    init(config: AmpConfig) {
        self.config = config
        startHarmony()
    }

    func update(config: AmpConfig) {
        self.config = config
        startHarmony()
    }

    private func startHarmony() {
        let config = self.config
        Task { [harmony] in
            // Only "harmony" mode holds a persistent WebSocket. "melodious" sends over stateless
            // HTTP, so no long-lived socket is kept (the stock engine evicts those).
            if config.mode == "harmony" {
                await harmony.start(host: config.harmonyHost ?? "", device: config.harmonyDevice ?? "")
            } else {
                await harmony.stop()
            }
        }
    }

    func send(_ command: Command) {
        let target: String
        switch command {
        case .volumeUp: target = config.volumeUp
        case .volumeDown: target = config.volumeDown
        case .mute: target = config.mute
        case .channelUp: target = config.channelUp
        case .channelDown: target = config.channelDown
        case .powerOff: target = config.powerOff ?? ""
        case .powerOn: target = config.powerOn ?? ""
        }
        guard !target.isEmpty else {
            Log.shared.add("No amp command configured for \(command.rawValue)")
            return
        }
        // Don't let a held button pile up commands faster than the blaster sends them.
        lock.lock()
        if pending >= 2 { lock.unlock(); return }
        pending += 1
        lock.unlock()

        let mode = config.mode
        if mode == "melodious" {
            let host = config.harmonyHost ?? ""
            let device = config.melodiousDeviceId ?? ""
            Task {
                let start = Date()
                let ok = await MelodiousClient.send(host: host, deviceId: device, command: target)
                Log.shared.add("Amp \(command.rawValue): \(ok ? "sent" : "FAILED") via Melodious in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
                self.finished()
            }
            return
        }
        if mode == "harmony" {
            Task { [harmony] in
                let start = Date()
                do {
                    try await harmony.send(target)
                    Log.shared.add("Amp \(command.rawValue): sent in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
                } catch {
                    Log.shared.add("Amp \(command.rawValue): FAILED, \(error.localizedDescription)")
                }
                self.finished()
            }
            return
        }
        queue.async {
            defer { self.finished() }
            let start = Date()
            let ok = mode == "http" ? Self.request(target) : Self.run(target)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            Log.shared.add("Amp \(command.rawValue): \(ok ? "sent" : "FAILED") in \(ms) ms")
        }
    }

    private func finished() {
        lock.lock()
        pending -= 1
        lock.unlock()
    }

    private static func run(_ shell: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", shell]
        let errPipe = Pipe()
        p.standardError = errPipe
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch {
            Log.shared.add("Amp command could not start: \(error.localizedDescription)")
            return false
        }
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            Log.shared.add("Amp command exited \(p.terminationStatus): \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
            return false
        }
        return true
    }

    private static func request(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString) else {
            Log.shared.add("Invalid amp URL: \(urlString)")
            return false
        }
        var req = URLRequest(url: url, timeoutInterval: 2)
        req.httpMethod = "POST"
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        URLSession.shared.dataTask(with: req) { _, resp, err in
            if let err { Log.shared.add("Amp request failed: \(err.localizedDescription)") }
            ok = ((resp as? HTTPURLResponse)?.statusCode ?? 0) / 100 == 2
            sem.signal()
        }.resume()
        sem.wait()
        return ok
    }
}
