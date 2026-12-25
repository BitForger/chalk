import ChalkCore
import Foundation

/// A plan as an OpenSet 1.4 program written in YAML, the file Chalk shares.
/// The rules are at https://github.com/BitForger/openset-yaml
///
/// Like `PlanFile`, which it turns into and from, it has no place for weights, history, dates or anything
/// about the sender. A file read here is untrusted.
public enum OpenSetPlan {
    public static let fileExtension = "workoutplan"

    /// A name for the file, made from the plan's. Safe on any file system.
    public static func fileName(for planName: String) -> String {
        PlanFile.fileName(for: planName, extension: fileExtension)
    }

    /// Whether the data says it is an OpenSet plan, whatever the file is called. It may still be damaged or newer.
    public static func isPlan(_ data: Data) -> Bool {
        // Most other files are ruled out here, without being parsed.
        guard data.count <= PlanFile.Limit.bytes, data.range(of: Data("openset_version".utf8)) != nil,
              let text = String(data: data, encoding: .utf8)
        else { return false }
        do {
            let root = try YAMLDocument.read(text).mapping
            return root?["openset_version"] != nil && planTypes.contains(root?["type"]?.text ?? "")
        } catch {
            // A plan with a mistake in it is still a plan, so that the mistake can be named.
            let start = text.hasPrefix("\u{FEFF}") ? String(text.unicodeScalars.dropFirst()) : text
            let lines = start.split(whereSeparator: \.isNewline).map { $0.filter { $0 != "\"" && $0 != "'" } }
            return lines.contains { $0.hasPrefix("openset_version:") }
                && lines.contains { line in planTypes.contains { line.hasPrefix("type: \($0)") } }
        }
    }

    static let planTypes: Set = ["program", "workout"]

    /// The names the file uses for how a set counts, apart from the normal way.
    static let setKinds: [(kind: SetKind, name: String)] = [(.warmUp, "warm_up"), (.drop, "drop"), (.failure, "failure")]
}
