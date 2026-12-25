import Foundation

/// The bundled drawings, read once, when the first one is asked for.
public enum FigureLibrary {
    private static let bundled = load(resources).figures

    public static func figure(for exerciseID: String) -> ExerciseFigure? { bundled[exerciseID] }

    /// The IDs of all exercises that have a drawing.
    public static var exerciseIDs: [String] { bundled.keys.sorted() }

    /// Every `figures-*.json`, in a fixed order.
    static var resources: [URL] {
        (Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .map { $0 as URL }
            .filter { $0.lastPathComponent.hasPrefix("figures-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The first drawing of an ID wins. A file that can't be read costs only its own drawings.
    static func load(_ files: [URL]) -> (figures: [String: ExerciseFigure], duplicates: [String]) {
        var figures: [String: ExerciseFigure] = [:]
        var duplicates: [String] = []
        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let entries = try? JSONDecoder().decode([String: ExerciseFigure].self, from: data)
            else { continue }
            for (id, figure) in entries {
                if figures[id] == nil { figures[id] = figure } else { duplicates.append(id) }
            }
        }
        return (figures, duplicates.sorted())
    }
}
