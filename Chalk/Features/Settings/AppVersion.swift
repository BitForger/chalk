import Foundation

struct AppVersion {
    let version: String
    let build: String

    init(info: [String: Any]) {
        version = info["CFBundleShortVersionString"] as? String ?? "–"
        build = info["CFBundleVersion"] as? String ?? "–"
    }

    static let current = AppVersion(info: Bundle.main.infoDictionary ?? [:])
}
