import ChalkCore
import ChalkPlanFormat
import Foundation
import Testing

@Suite struct HostileTests {
    private let start = "openset_version: \"1.4\"\ntype: workout\n"

    /// A thread of the size the system gives secondary threads, so recursion has nowhere to hide.
    private func onSmallThread(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { continuation in
            let thread = Thread {
                work()
                continuation.resume()
            }
            thread.stackSize = 512 * 1024
            thread.start()
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["[", "- ", "{a:", "? ", "[[]", "a:\n "])
    func deepNesting(_ piece: String) async {
        let count = min(100_000, (PlanFile.Limit.bytes - 100) / piece.utf8.count)
        let data = Data((start + "x:\n  " + String(repeating: piece, count: count)).utf8)
        await onSmallThread {
            #expect(throws: (any Error).self) { try OpenSetPlan.decode(data, languages: []) }
            _ = OpenSetPlan.isPlan(data)
        }
    }

    @Test func steppedIndentationIsCapped() {
        let text = start + (0..<200).map { String(repeating: " ", count: $0) + "a:\n" }.joined()
        #expect(throws: TransferError.damaged) { try read(text) }
    }

    @Test(.timeLimit(.minutes(1))) func aliasBombs() {
        var bomb = "a0: &a0 [x,x,x,x,x,x,x,x,x]\n"
        for level in 1...12 {
            bomb += "a\(level): &a\(level) [" + Array(repeating: "*a\(level - 1)", count: 9).joined(separator: ",") + "]\n"
        }
        bomb += "? *a12\n: 1\n? *a11\n: 2\n"
        for text in [
            start + bomb, start + "x: &a 1\ny: *a", start + "- &a [*a]", start + "x:\n  <<: *a",
            start + "x: [ &a 1 ]", start + "x: {k: !!str 1}", start + "x: !custom 1", start + "%TAG ! x\n",
            start + "x: |\n  text\n &a y: 1", start + "x: 'a\n  b' \ny: &a 1", start + "x: a\n  b\ny: &a 1",
            start + "x: |2\n    a\n  b\ny: &a 1", start + "- |\n a\n- &a 1", start + "x: >-\n\n\n   a\ny: &a 1",
            start + "x: #c\u{2028}y: &a 1", start + "x: 1\r\ny: &a 1", start + "[a, b]: &a 1",
        ] {
            #expect(throws: (any Error).self, "\(text.prefix(200))") { try read(text) }
        }
    }

    /// The same marks inside quotes, comments and text are only text.
    @Test func marksThatAreOnlyText() throws {
        let text = start + """
            # &a *a !x [[[[
            name: Q&A *really* !
            note: |
              &a *b !c
              - [ { "
            x_one: 'it''s &a
              *b'
            x_two: "\\" &a \\
              *b"
            x_three: plain text
              &a *b !c
            blocks: [{series: [{exercises: [{name: Plank, note: "&x", sets: []}]}]}]
            """
        #expect(try read(text).name == "Q&A *really* !")
    }

    @Test func severalDocuments() {
        let one = start + "blocks: [{series: [{exercises: [{name: Plank, sets: []}]}]}]\n"
        #expect(throws: Never.self) { try read("---\n" + one + "...\n# end\n") }
        for text in [one + "---\n" + one, one + "---\n", "---\n---\n" + one, one + "...\nx: 1"] {
            #expect(throws: (any Error).self) { try read(text) }
        }
    }

    @Test func badBytes() {
        #expect(throws: TransferError.damaged) { try OpenSetPlan.decode(Data([0xFF, 0xFE, 0x41]), languages: []) }
        #expect(throws: TransferError.empty) { try OpenSetPlan.decode(Data(), languages: []) }
        #expect(throws: TransferError.planTooLarge) {
            try OpenSetPlan.decode(Data(repeating: 0x20, count: PlanFile.Limit.bytes + 1), languages: [])
        }
        #expect(throws: (any Error).self) { try read("   \n# nothing\n") }
        #expect(throws: TransferError.unknownFile) { try read("[1, 2]") }
    }

    @Test func badNumbers() {
        func reps(_ value: String) throws -> PlanFile {
            try program("{exercises: [{name: Plank, sets: [{dimensions: [reps], reps: {type: fixed, value: \(value)}}]}]}")
        }
        for value in [".nan", ".inf", "-.inf"] {
            #expect(throws: TransferError.unreadablePlanLine(4), "\(value)") { try reps(value) }
        }
        for value in ["NaN", "inf", "1e999", "8.5", "many", "[1]"] {
            #expect(throws: TransferError.damaged, "\(value)") { try reps(value) }
        }
        for value in ["1e30", "-1e30", "-1", "10000"] {
            #expect(throws: TransferError.planTooLarge, "\(value)") { try reps(value) }
        }
        #expect(throws: TransferError.planTooLarge) {
            try program("{exercises: [{name: Plank, sets: [{dimensions: [distance], distance: {type: fixed, value: 1e300, unit: km}}]}]}")
        }
    }

    @Test(arguments: [
        "1: one", "true: x", "null: x", "~: x", "2.5: x", "? [a]\n: x", "? {a: 1}\n: x", ".inf: x", "x: .nan",
        "x: -.Inf", "x: [.INF]", "a: 1\na: 2", "a: 1\n\"a\": 2",
    ])
    func keysAndNumbersTheGuideRefuses(line: String) {
        let text = start + "blocks: [{series: [{exercises: [{name: Plank, sets: []}]}]}]\n" + line
        #expect(throws: (any Error).self) { try read(text) }
    }

    @Test(arguments: ["reps: {type: fixed, value: -1}", "reps: {type: range, min: -1, max: 5}",
        "duration: {type: fixed, value: -5, unit: s}", "distance: {type: min, value: -5, unit: m}"])
    func negativeTargets(target: String) {
        #expect(throws: (any Error).self) {
            try program("{exercises: [{name: Plank, sets: [{dimensions: [reps], \(target)}]}]}")
        }
    }

    @Test func limits() {
        func many(_ count: Int, _ item: String) -> String { Array(repeating: item, count: count).joined(separator: ",") }
        #expect(throws: TransferError.planTooLarge) { try program("{exercises: [\(many(51, "{name: Plank, sets: []}"))]}") }
        #expect(throws: TransferError.planTooLarge) {
            try program("{exercises: [{name: Plank, sets: [\(many(51, "{dimensions: [reps]}"))]}]}")
        }
        #expect(throws: TransferError.planTooLarge) {
            try program("{exercises: [{name: \(String(repeating: "a", count: 201)), sets: []}]}")
        }
    }

    @Test(.timeLimit(.minutes(1))) func randomBytesNeverCrash() throws {
        let valid = try OpenSetPlan.encode(strongLegs)
        let marks = Array(" \n\t:-[]{}&*!|>'\"#%?.,".utf8)
        for round in 0..<3_000 {
            var bytes = valid
            for _ in 0..<3 {
                bytes[Int.random(in: 0..<bytes.count)] = round % 10 == 0 ? .random(in: 0...255) : marks.randomElement()!
            }
            _ = try? OpenSetPlan.decode(bytes, languages: ["en"])
            _ = OpenSetPlan.isPlan(bytes)
        }
    }

    /// Large but shallow files are read in reasonable time.
    @Test(.timeLimit(.minutes(1))) func longFlatFiles() {
        for piece in ["a,", "[],", "? ", "\n- a"] {
            let open = piece == "\n- a" ? "x:" : "x: " + String(repeating: "[", count: 31)
            let text = start + open + String(repeating: piece, count: 900_000 / piece.utf8.count)
            _ = try? read(text)
        }
    }
}
