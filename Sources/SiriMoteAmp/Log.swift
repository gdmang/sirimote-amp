import Foundation

/// Small in-memory log shown in the app window (and printed to stdout).
final class Log {
    static let shared = Log()
    private(set) var lines: [String] = []
    var onChange: (() -> Void)?
    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    func clear() {
        DispatchQueue.main.async {
            self.lines.removeAll()
            self.onChange?()
        }
    }

    func add(_ message: String) {
        let line = "\(fmt.string(from: Date()))  \(message)"
        print(line)
        fflush(stdout)   // so the last lines survive if the Mac sleeps right after (power key)
        DispatchQueue.main.async {
            self.lines.append(line)
            if self.lines.count > 300 { self.lines.removeFirst(self.lines.count - 300) }
            self.onChange?()
        }
    }
}
