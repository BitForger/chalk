import Foundation
import QuickLook
import Testing
@testable import Chalk

/// Messages opens a file only if Quick Look can preview it, so without `ChalkPreview` tapping a plan there does nothing.
@MainActor @Suite struct PlanQuickLookTests {
    @Test(arguments: ["Plan.workoutplan", "Old.chalkplan"])
    func plansCanBePreviewed(name: String) throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: name)
        try Data("openset_version: \"1.4\"".utf8).write(to: url)
        #expect(QLPreviewController.canPreview(url as NSURL))
    }

    /// The code names only a protocol of QuickLook, so the linker leaves the framework out unless the project lists it.
    /// iOS 18 then ends the preview as it starts.
    @Test func previewLinksQuickLook() throws {
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)
        let preview = plugIns.appending(path: "ChalkPreview.appex", directoryHint: .isDirectory)
        // Debug builds keep the code in a library next to the executable.
        let code = try FileManager.default.contentsOfDirectory(at: preview, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent == "ChalkPreview" || $0.pathExtension == "dylib" }
        let framework = Data("/QuickLook.framework/QuickLook".utf8)
        #expect(try code.contains { try Data(contentsOf: $0).range(of: framework) != nil })
    }
}
