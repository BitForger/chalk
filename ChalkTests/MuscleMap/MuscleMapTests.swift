import ChalkCore
import Foundation
import SwiftUI
import Testing
@testable import Chalk

@Suite struct MuscleMapTests {
    private var allData: [String] {
        [BodyArtwork.head, BodyArtwork.silhouette]
            + [BodyArtwork.front, BodyArtwork.back].flatMap { $0.values.flatMap(\.self) }
    }

    @Test func everyMuscleIsDrawn() {
        #expect(Muscle.allCases.count == 17)
        for muscle in Muscle.allCases {
            #expect(BodyShapes.muscles[muscle]?.isEmpty == false, "\(muscle)")
        }
    }

    @Test func everyStringParsesInsideTheBody() throws {
        for data in allData {
            let box = try #require(BodyShapes.parse(data), "\(data)").boundingRect
            // The right half only, so nothing may cross the middle line.
            #expect(box.minX >= 0 && box.maxX <= 78 && box.minY >= 0 && box.maxY <= 392, "\(data)")
        }
        let drawing = CGRect(origin: .zero, size: BodyShapes.size)
        for shape in [BodyShapes.body] + BodyShapes.muscles.values {
            #expect(drawing.contains(shape.boundingRect))
        }
    }

    @Test(arguments: ["M0,0 L1", "M0,0 C1,1 2,2", "M0,0 Q1,1 2,2", "M0,0 L1,x", "0,0", "M0 L1,1", "M0,0 Z1"])
    func brokenDataIsRefused(data: String) {
        #expect(BodyShapes.parse(data) == nil)
    }

    @Test(arguments: [
        (0.0, "0"), (0.5, "½"), (1, "1"), (1.5, "1½"), (7.5, "7½"), (12, "12"), (1234.5, "1,234½"),
    ])
    func writesHalfSets(sets: Double, expected: String) {
        #expect(SetCount.number(sets, locale: Locale(identifier: "en_US")) == expected)
    }

    @Test func largeNumbersFollowTheLocale() {
        #expect(SetCount.number(1234.5, locale: Locale(identifier: "de_DE")) == "1.234½")
    }

    @Test func namesTheUnit() {
        #expect(SetCount.sets(0.5) == "½ set")
        #expect(SetCount.sets(1) == "1 set")
        #expect(SetCount.sets(7.5) == "7½ sets")
        #expect(SetCount.progress(done: 4, planned: 7.5) == "4 of 7½ sets")
        #expect(SetCount.progress(done: 0, planned: 1) == "0 of 1 set")
    }
}
