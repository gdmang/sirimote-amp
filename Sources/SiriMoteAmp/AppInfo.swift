import Foundation

enum AppInfo {
    /// "SiriMote Amp 1.1.0"; just the name when run outside the app bundle.
    static let nameAndVersion: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return ["SiriMote Amp", version].compactMap { $0 }.joined(separator: " ")
    }()
}
