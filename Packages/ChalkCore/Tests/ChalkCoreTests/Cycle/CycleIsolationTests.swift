import Foundation
import Testing

/// Reads the sources, so cycle data cannot quietly reach something that leaves the app or the phone.
/// Xcode Cloud tests on a machine without the sources, so these are skipped there.
/// `ci_scripts/ci_pre_xcodebuild.sh` runs them before the build instead.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: #filePath), "The sources are not on this machine"))
struct CycleIsolationTests {
    static let root = (0..<6).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    static func sources(in folder: String) throws -> [(name: String, text: String)] {
        let url = root.appending(path: folder)
        let files = try #require(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
        // Comments may explain why something is left out.
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { file in
                let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                let code = lines.filter { !$0.drop(while: \.isWhitespace).hasPrefix("//") }
                return (file.lastPathComponent, code.joined(separator: "\n"))
            }
    }

    @Test(arguments: [
        "ChalkWidgets", "ChalkWatch", "Packages/ChalkCore/Sources/ChalkCore/Import",
        "Packages/ChalkCore/Sources/ChalkCore/Plans", "Packages/ChalkCore/Sources/ChalkCore/LiveActivity",
        "Packages/ChalkCore/Sources/ChalkCore/WatchSync", "Packages/ChalkCore/Sources/ChalkCore/Models",
        "Packages/ChalkCore/Sources/ChalkCore/Sharing", "Packages/ChalkCore/Sources/ChalkCore/Sync",
        "Chalk/Services/Watch", "Chalk/Services/LiveActivity", "Chalk/Services/RestTimer", "Chalk/Services/Sharing",
        "Chalk/Services/Sync",
    ])
    func outgoingCodeKnowsNothingOfCycles(folder: String) throws {
        let files = try Self.sources(in: folder)
        #expect(!files.isEmpty)
        for file in files {
            #expect(file.text.firstMatch(of: /Cycle(Data|Estimat|Service|Prompt|Reading)|usesCycleData|menstrual/) == nil,
                "\(file.name)")
        }
    }

    @Test func workoutSavingNeverAsksForOrWritesCycleData() throws {
        let health = try Self.sources(in: "Chalk/Services/Health")
        let store = try #require(health.first { $0.name == "HealthKitStore.swift" })
        #expect(store.text.firstMatch(of: /categor|menstrual|Cycle/) == nil)
        let reader = try #require(health.first { $0.name == "CycleReading.swift" })
        #expect(reader.text.contains("requestAuthorization(toShare: [], read: Self.types)"))
    }

    @Test func cycleCodeNeverLogs() throws {
        let files = try Self.sources(in: "Packages/ChalkCore/Sources/ChalkCore/Cycle")
            + Self.sources(in: "Chalk/Services/Health").filter { $0.name.hasPrefix("Cycle") }
        #expect(files.count >= 5)
        for file in files {
            #expect(file.text.firstMatch(of: /print\(|Logger|os_log|NSLog|\bdump\(|assert/) == nil, "\(file.name)")
        }
    }
}
