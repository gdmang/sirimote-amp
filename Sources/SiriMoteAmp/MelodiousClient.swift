import Foundation

/// Writes the amp's power IR codes to the Harmony hub's Melodious web API (port 8080), so the
/// number of Mute frames in PowerOff/PowerOn can be tuned from the app.
///
/// Each power code is one raw RC5 signal made of the Maia's Mute frame repeated back-to-back at
/// the exact frame period (so the whole hold happens on the hub's IR side, with no network gaps).
/// A short press (1 frame) toggles mute / powers the amp on from standby; a ~2 s hold (≈20 frames)
/// powers it off. Storing a command does not emit IR — only testing or a button press does.
enum MelodiousClient {
    /// One full Maia Mute RC5 frame: half/full-bit marks and spaces, ending with the inter-frame
    /// gap, so N of these concatenated play as N identical frames at the standard repeat period.
    static let muteFramePattern =
        "P379S379P6F2S379P379S6F2P6F2S6F2P6F2S379P379S379P379S6F2P379S379P6F2S379P379S16228"

    /// A raw power signal of `frames` identical Mute frames (minimum 1).
    static func powerRaw(frames: Int) -> String {
        "F8CA0" + String(repeating: muteFramePattern, count: max(1, frames))
    }

    /// Fires one IR command through Melodious (`/api/ir-send`) — a single stateless POST, so
    /// there is no long-lived socket for the hub's stock engine to evict. Returns whether the
    /// hub reports it was sent.
    static func send(host: String, deviceId: String, command: String) async -> Bool {
        guard !host.isEmpty, !deviceId.isEmpty, !command.isEmpty else { return false }
        let (status, body) = await postForm(host, "/api/ir-send", ["deviceId": deviceId, "command": command])
        guard (200...299).contains(status) else {
            Log.shared.add("Melodious ir-send: HTTP \(status)")
            return false
        }
        if let body, let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
           let sent = obj["sent"] as? Bool, sent == false {
            let reply = (obj["reply"] as? String) ?? ""
            Log.shared.add("Melodious ir-send: not sent\(reply.isEmpty ? "" : " — \(reply)")")
            return false
        }
        return true
    }

    /// Replaces a raw command on the hub (delete then add). Returns whether the add succeeded.
    static func upsert(host: String, deviceId: String, name: String, raw: String) async -> Bool {
        guard !host.isEmpty, !deviceId.isEmpty, !name.isEmpty else { return false }
        _ = await post(host, "/ir/delete-command", ["deviceId": deviceId, "command": name])
        return await post(host, "/ir/command",
                          ["deviceId": deviceId, "name": name, "mode": "raw", "raw": raw])
    }

    @discardableResult
    private static func post(_ host: String, _ path: String, _ fields: [String: String]) async -> Bool {
        let (code, _) = await postForm(host, path, fields)
        if !(200...299).contains(code) { Log.shared.add("Melodious \(path): HTTP \(code)") }
        return (200...299).contains(code)
    }

    /// Form-POSTs and returns (HTTP status, body). Status 0 means the request itself failed.
    private static func postForm(_ host: String, _ path: String, _ fields: [String: String]) async -> (Int, Data?) {
        guard let url = URL(string: "http://\(host):8080\(path)") else { return (0, nil) }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = fields
            .map { "\($0.key)=\(enc($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch {
            Log.shared.add("Melodious \(path): \(error.localizedDescription)")
            return (0, nil)
        }
    }

    /// The raw values are alphanumeric, so this leaves them intact and encodes anything else.
    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }
}
