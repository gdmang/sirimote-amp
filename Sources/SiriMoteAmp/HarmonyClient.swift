import Foundation

/// Talks to a Logitech Harmony Hub over its local WebSocket API (port 8088).
/// The connection stays open so that a button press reaches the amp quickly.
actor HarmonyClient {
    struct Device {
        let id: String
        let label: String
        let description: String              // label, manufacturer and model, lowercased
        let functions: [(name: String, action: String)]
    }

    struct HubError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static let port = 8088
    private static let engine = "vnd.logitech.harmony/vnd.logitech.harmony.engine"

    private var host = ""
    private var deviceFilter = ""
    private var started = false
    private var generation = 0              // bumped whenever the connection is replaced
    private var hubId = ""
    private var socket: URLSessionWebSocketTask?
    private var devices: [Device] = []
    private var connecting: Task<Void, Error>?
    private var keepAlive: Task<Void, Never>?
    private var waiting: [String: CheckedContinuation<Data, Error>] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 5
        return URLSession(configuration: c)
    }()

    // MARK: Public

    /// Applies the settings and keeps a connection open from now on.
    func start(host: String, device: String) {
        let host = host.trimmingCharacters(in: .whitespaces)
        deviceFilter = device.trimmingCharacters(in: .whitespaces).lowercased()
        if started && host == self.host { return }
        stop()
        self.host = host
        started = true
        keepAlive = Task { [weak self] in await self?.maintain() }
    }

    func stop() {
        started = false
        keepAlive?.cancel()
        keepAlive = nil
        connecting?.cancel()
        connecting = nil
        drop(HubError("stopped"))
    }

    /// Presses and releases one function (e.g. "VolumeUp") of the chosen device.
    func send(_ function: String) async throws {
        try await connect()
        let action = try self.action(for: function)
        do {
            try await hold(action)
        } catch {
            // The hub closed an idle connection: reconnect once.
            drop(error)
            try await connect()
            try await hold(action)
        }
    }

    /// Reads the hub's configuration and returns its devices. Sends no IR. When no persistent
    /// connection is running (e.g. "melodious" mode), this is a one-shot: the socket is closed
    /// again afterwards so it doesn't occupy one of the stock engine's few connection slots.
    func listDevices() async throws -> [Device] {
        try await connect()
        try await loadDevices()
        let result = devices
        if !started { drop(HubError("device read complete")) }
        return result
    }

    // MARK: Connection

    private func maintain() async {
        var delay: UInt64 = 2
        var reported = false
        while !Task.isCancelled {
            do {
                try await connect()
                delay = 2
                reported = false
                try await Task.sleep(nanoseconds: 30_000_000_000)
                try await ping()
            } catch {
                if Task.isCancelled { return }
                drop(error)
                if !reported { Log.shared.add("Harmony Hub: \(error.localizedDescription). Retrying in the background.") }
                reported = true
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                delay = min(delay * 2, 60)
            }
        }
    }

    private func connect() async throws {
        if socket != nil && !devices.isEmpty { return }
        if let connecting { return try await connecting.value }
        let task = Task { try await self.open() }
        connecting = task
        defer { if connecting == task { connecting = nil } }
        try await task.value
    }

    private func open() async throws {
        drop(HubError("reconnecting"))
        var address = host
        if address.isEmpty {
            guard let found = await HarmonyDiscovery.find() else {
                throw HubError("no hub found on the network. Allow SiriMote Amp under Privacy & Security > Local Network, or set amp.harmonyHost to the hub's IP address")
            }
            address = found
            Log.shared.add("Found Harmony Hub at \(found)")
        }
        try Task.checkCancellation()
        guard let infoURL = URL(string: "http://\(address):\(Self.port)/") else { throw HubError("invalid harmonyHost \"\(address)\"") }
        var req = URLRequest(url: infoURL)
        req.httpMethod = "POST"
        req.setValue("http://sl.dhg.myharmony.com", forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("utf-8", forHTTPHeaderField: "Accept")
        req.httpBody = Data(#"{"id":1,"cmd":"setup.account?getProvisionInfo","params":{}}"#.utf8)
        let (body, _) = try await session.data(for: req)
        guard let info = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let data = info["data"] as? [String: Any],
              let id = Self.text(data["activeRemoteId"]) else { throw HubError("\(address) did not answer like a Harmony Hub") }
        try Task.checkCancellation()

        guard let wsURL = URL(string: "ws://\(address):\(Self.port)/?domain=svcs.myharmony.com&hubId=\(id)") else {
            throw HubError("unexpected hub id")
        }
        hubId = id
        let ws = session.webSocketTask(with: wsURL)
        ws.maximumMessageSize = 16 * 1024 * 1024 // the configuration can be large
        socket = ws
        let current = generation
        ws.resume()
        Task { await self.receive(from: ws, generation: current) }
        do { try await loadDevices() } catch { drop(error); throw error }
        Log.shared.add("Harmony Hub connected (\(devices.count) devices)")
    }

    private func drop(_ error: Error) {
        generation += 1
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        devices = []
        let pending = waiting
        waiting = [:]
        pending.values.forEach { $0.resume(throwing: error) }
    }

    private func receive(from ws: URLSessionWebSocketTask, generation current: Int) async {
        while generation == current {
            do {
                let data: Data
                switch try await ws.receive() {
                case .string(let s): data = Data(s.utf8)
                case .data(let d): data = d
                @unknown default: continue
                }
                guard generation == current,
                      let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
                if let id = Self.text(msg["id"]), let waiter = waiting.removeValue(forKey: id) {
                    waiter.resume(returning: data)
                } else if let code = Self.text(msg["code"]), let n = Int(code), n >= 300 {
                    Log.shared.add("Harmony Hub error \(n): \(Self.text(msg["msg"]) ?? "")")
                }
            } catch {
                if generation == current { drop(error) }
                return
            }
        }
    }

    private func ping() async throws {
        guard let ws = socket else { throw HubError("connection lost") }
        let current = generation
        // Closing the socket makes an unanswered ping fail.
        let timeout = Task { [weak self] in
            try await Task.sleep(nanoseconds: 10_000_000_000)
            await self?.expire(current)
        }
        defer { timeout.cancel() }
        // Waits in the same list as requests: the system may never call the ping handler
        // once a socket is cancelled, and drop() then ends the wait.
        let id = "ping-\(UUID().uuidString)"
        _ = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data, Error>) in
            waiting[id] = c
            ws.sendPing { error in
                Task { await self.pong(id, error) }
            }
        }
    }

    private func pong(_ id: String, _ error: Error?) {
        guard let waiter = waiting.removeValue(forKey: id) else { return }
        if let error { waiter.resume(throwing: error) } else { waiter.resume(returning: Data()) }
    }

    private func expire(_ old: Int) {
        if generation == old { drop(HubError("the hub stopped answering")) }
    }

    // MARK: Messages

    private func transmit(_ cmd: String, id: String, params: [String: Any]) async throws {
        guard let ws = socket else { throw HubError("not connected") }
        let payload: [String: Any] = ["hubId": hubId, "timeout": 30, "hbus": ["cmd": cmd, "id": id, "params": params] as [String: Any]]
        let data = try JSONSerialization.data(withJSONObject: payload)
        try await ws.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func loadDevices() async throws {
        let id = UUID().uuidString
        let timeout = Task { [weak self] in
            try await Task.sleep(nanoseconds: 15_000_000_000)
            await self?.fail(id, HubError("the hub did not send its configuration"))
        }
        defer { timeout.cancel() }
        let reply: Data = try await withCheckedThrowingContinuation { c in
            waiting[id] = c
            Task {
                do { try await self.transmit("\(Self.engine)?config", id: id, params: ["verb": "get", "format": "json"]) }
                catch { self.fail(id, error) }
            }
        }
        guard let msg = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any],
              let data = msg["data"] as? [String: Any],
              let list = data["device"] as? [[String: Any]] else { throw HubError("unexpected configuration from the hub") }
        devices = list.map { d in
            let groups = d["controlGroup"] as? [[String: Any]] ?? []
            let functions = groups.flatMap { $0["function"] as? [[String: Any]] ?? [] }.compactMap { f -> (name: String, action: String)? in
                guard let name = f["name"] as? String, let action = f["action"] as? String else { return nil }
                return (name, action)
            }
            let label = Self.text(d["label"]) ?? "?"
            let description = [label, Self.text(d["manufacturer"]) ?? "", Self.text(d["model"]) ?? ""].joined(separator: " ").lowercased()
            return Device(id: Self.text(d["id"]) ?? "?", label: label, description: description, functions: functions)
        }
    }

    private func fail(_ id: String, _ error: Error) {
        waiting.removeValue(forKey: id)?.resume(throwing: error)
    }

    private func action(for function: String) throws -> String {
        // Without a configured name, look for the amp itself.
        let names = deviceFilter.isEmpty ? ["maia", "pro-ject", "project"] : [deviceFilter]
        guard let device = names.lazy.compactMap({ n in self.devices.first { $0.description.contains(n) } }).first else {
            throw HubError("no hub device matches \"\(names.joined(separator: "\" or \""))\". Choose List Harmony Devices, then set amp.harmonyDevice")
        }
        let wanted = Self.simplified(function)
        if let match = device.functions.first(where: { Self.simplified($0.name) == wanted }) {
            return match.action
        }
        // Commands taught locally (e.g. in Melodious on a rooted hub) are not in the
        // stock config's controlGroup, but the engine still fires them from an IRCommand
        // action built from the device id and the command name.
        let ir: [String: String] = ["type": "IRCommand", "deviceId": device.id, "command": function]
        guard let data = try? JSONSerialization.data(withJSONObject: ir),
              let json = String(data: data, encoding: .utf8) else {
            throw HubError("\(device.label) has no function \"\(function)\"")
        }
        return json
    }

    private func hold(_ action: String) async throws {
        // A single tap: one "pressrelease" with count 1, the same shape the hub's own
        // offline UI sends. Two separate press/release messages make the engine emit
        // the IR code twice (one button press moved the amp two steps).
        try await transmit("\(Self.engine)?holdAction", id: UUID().uuidString,
                           params: ["status": "pressrelease", "count": 1, "action": action])
    }

    private static func simplified(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// The hub sends some ids as numbers and some as strings.
    private static func text(_ value: Any?) -> String? {
        if let s = value as? String { return s.isEmpty ? nil : s }
        return (value as? NSNumber)?.stringValue
    }
}

/// Finds a hub: it answers a UDP broadcast on port 5224 by connecting back over TCP
/// with "key:value;" text that includes its IP address.
enum HarmonyDiscovery {
    static func find(seconds: Double = 6) async -> String? {
        await withCheckedContinuation { c in
            DispatchQueue.global().async { c.resume(returning: search(seconds: seconds)) }
        }
    }

    private static func search(seconds: Double) -> String? {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        let sender = socket(AF_INET, SOCK_DGRAM, 0)
        defer { close(listener); close(sender) }
        guard listener >= 0, sender >= 0 else { return nil }

        var any = address("0.0.0.0", port: 0)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &any) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(listener, sa, length) == 0 && listen(listener, 4) == 0 && getsockname(listener, sa, &length) == 0
            }
        }
        guard bound else { return nil }
        var on: Int32 = 1
        setsockopt(sender, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))
        let message = Array("_logitech-reverse-bonjour._tcp.local.\n\(UInt16(bigEndian: any.sin_port))".utf8)

        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            var to = address("255.255.255.255", port: 5224)
            withUnsafePointer(to: &to) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    _ = sendto(sender, message, message.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            var ready = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 1000) > 0 else { continue }
            let client = accept(listener, nil, nil)
            guard client >= 0 else { continue }
            defer { close(client) }
            var limit = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            var buffer = [UInt8](repeating: 0, count: 4096)
            let n = recv(client, &buffer, buffer.count, 0)
            guard n > 0 else { continue }
            let reply = String(decoding: buffer[0..<n], as: UTF8.self)
            if let ip = reply.split(separator: ";").first(where: { $0.hasPrefix("ip:") })?.dropFirst(3),
               inet_addr(String(ip)) != INADDR_NONE { return String(ip) }
        }
        return nil
    }

    private static func address(_ ip: String, port: UInt16) -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr.s_addr = inet_addr(ip)
        return a
    }
}
