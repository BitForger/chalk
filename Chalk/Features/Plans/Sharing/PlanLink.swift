import Foundation

/// A link that holds a whole plan file, such as `chalk://plan?file=b3BlbnNl…`.
///
/// The Quick Look preview (`ChalkPreview`) opens the app with it. Only the preview may read a file in Messages, so the
/// link has to bring the contents along.
nonisolated enum PlanLink {
    static func url(for file: Data) -> URL? {
        var parts = URLComponents()
        parts.scheme = "chalk"
        parts.host = "plan"
        parts.queryItems = [URLQueryItem(name: "file", value: file.base64EncodedString())]
        return parts.url
    }

    /// The file in the link, empty if it is damaged. `nil` for a link to something else.
    static func file(in url: URL) -> Data? {
        guard url.scheme == "chalk", url.host() == "plan" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.first { $0.name == "file" }?.value.flatMap { Data(base64Encoded: $0) } ?? Data()
    }
}
