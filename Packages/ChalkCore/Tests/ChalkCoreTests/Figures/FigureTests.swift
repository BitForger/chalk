import Foundation
import Testing

@testable import ChalkCore

/// Checks every bundled drawing, so that a new file of figures is checked without new tests.
struct FigureTests {
    private static let steps = [0, 0.25, 0.5, 0.75, 1]

    private static func figures(in file: URL) throws -> [String: ExerciseFigure] {
        try JSONDecoder().decode([String: ExerciseFigure].self, from: Data(contentsOf: file))
    }

    private static func all() throws -> [(id: String, figure: ExerciseFigure)] {
        try FigureLibrary.resources.flatMap { try figures(in: $0).map { (id: $0.key, figure: $0.value) } }
            .sorted { $0.id < $1.id }
    }

    /// Decoding also checks that there are two poses and that equipment is attached to known points.
    @Test func everyFileCanBeRead() {
        #expect(!FigureLibrary.resources.isEmpty)
        for file in FigureLibrary.resources {
            #expect(throws: Never.self, "\(file.lastPathComponent)") { try Self.figures(in: file) }
        }
    }

    @Test func everyFigureBelongsToACatalogExerciseAndIsDrawnOnce() throws {
        for (id, _) in try Self.all() {
            #expect(ExerciseCatalog.bundled[id] != nil, "\(id) is not in the catalog")
        }
        #expect(FigureLibrary.load(FigureLibrary.resources).duplicates == [])
    }

    @Test func everyFigureStaysInItsFrameAboveTheFloorAndWithinReach() throws {
        // Half the width of a line.
        let margin = 1.5
        for (id, figure) in try Self.all() {
            for progress in Self.steps {
                let pose = FigurePose(figure, at: progress)
                #expect(pose.miss <= 0.6, "\(id): a hand or foot is \(pose.miss) out of reach at \(progress)")
                for part in FigurePart.allCases {
                    let point = pose[part]
                    let reach = margin + (part == .head ? FigurePose.Length.headRadius : 0)
                    let frame = figure.frame
                    #expect(
                        point.x - reach >= frame.x && point.x + reach <= frame.x + frame.width
                            && point.y - reach >= frame.y && point.y + reach <= frame.y + frame.height,
                        "\(id): \(part) is outside the frame at \(progress): \(point)")
                    if figure.hasFloor {
                        #expect(point.y >= -1, "\(id): \(part) is below the floor at \(progress): \(point.y)")
                    }
                }
            }
        }
    }

    /// A limb only changes length where a pose shortens it on purpose. A straight one (a side of 0) may give a
    /// little, because there its ends decide the length. A swept one points partly at the viewer on the way, so
    /// between the poses only its full length bounds what is seen of it, with some room: a swing is drawn from the
    /// two positions, which can add up to a little more than the limb (6 % for the forearms of the face pull).
    @Test func limbsKeepTheirLength() throws {
        typealias Length = FigurePose.Length
        for (id, figure) in try Self.all() {
            let isFront = figure.view == .front
            let farElbow = figure.elbowFar ?? (isFront ? -figure.elbow : figure.elbow)
            let farKnee = figure.kneeFar ?? (isFront ? -figure.knee : figure.knee)
            for progress in Self.steps {
                let pose = FigurePose(figure, at: progress)
                func factor(_ path: KeyPath<ExerciseFigure.Pose, Double?>) -> Double {
                    let from = figure.start[keyPath: path] ?? 1, to = figure.end[keyPath: path] ?? 1
                    return from + (to - from) * progress
                }
                let upper = Length.upperArm * factor(\.upper), fore = Length.forearm * factor(\.fore)
                let thigh = Length.thigh * factor(\.thigh), shin = Length.shin * factor(\.shin)
                let full = [Length.upperArm, Length.forearm, Length.thigh, Length.shin]
                let bones: [(String, CGPoint, CGPoint, Double, Double, ExerciseFigure.Limb)] = [
                    ("upper arm", pose.shoulder, pose.elbow, upper, figure.elbow, .hand),
                    ("forearm", pose.elbow, pose.hand, fore, figure.elbow, .hand),
                    ("far upper arm", pose.shoulderFar, pose.elbowFar, upper, farElbow, .handFar),
                    ("far forearm", pose.elbowFar, pose.handFar, fore, farElbow, .handFar),
                    ("thigh", pose.hipNear, pose.knee, thigh, figure.knee, .foot),
                    ("shin", pose.knee, pose.foot, shin, figure.knee, .foot),
                    ("far thigh", pose.hipFar, pose.kneeFar, thigh, farKnee, .footFar),
                    ("far shin", pose.kneeFar, pose.footFar, shin, farKnee, .footFar),
                ]
                // Bones go two to a limb, both arms and then both legs, upper bone first.
                for (index, (name, a, b, length, side, limb)) in bones.enumerated() {
                    let drawn = hypot(a.x - b.x, a.y - b.y)
                    let allowed = side == 0 ? length * 0.04 : 0.05
                    if figure.sweep.contains(limb) && progress > 0 && progress < 1 {
                        let longest = full[(index / 4) * 2 + index % 2] * 1.08
                        #expect(drawn <= longest, "\(id): \(name) is \(drawn), longer than a limb, at \(progress)")
                    } else {
                        #expect(
                            abs(drawn - length) <= allowed,
                            "\(id): \(name) is \(drawn), not \(length), at \(progress)")
                    }
                }
            }
        }
    }

    @Test func aSideOfZeroKeepsALimbStraight() throws {
        let pose = #"{"hip":[0,50],"hand":[20,60],"foot":[20,20]}"#
        let figure = try JSONDecoder().decode(
            ExerciseFigure.self,
            from: Data(#"{"frame":[0,0,1,1],"elbow":0,"knee":0,"poses":[\#(pose),\#(pose)]}"#.utf8))
        let solved = FigurePose(figure, at: 0)
        // On the line between the ends, for both sides.
        for (a, joint, b) in [
            (solved.shoulder, solved.elbow, solved.hand), (solved.shoulderFar, solved.elbowFar, solved.handFar),
            (solved.hipNear, solved.knee, solved.foot), (solved.hipFar, solved.kneeFar, solved.footFar),
        ] {
            let cross = (joint.x - a.x) * (b.y - a.y) - (joint.y - a.y) * (b.x - a.x)
            #expect(abs(cross) < 1e-9)
        }
    }

    /// The numbers come from the reference renderer the drawings were made with.
    @Test func jointsAreWhereTheReferenceRendererPutsThem() throws {
        struct Expected: Decodable {
            let hip, waist, neck, head, shoulder, shoulderFar, hipNear, hipFar: CGPoint
            let elbow, hand, elbowFar, handFar, knee, foot, kneeFar, footFar, toe, toeFar: CGPoint
            let miss: Double
        }
        let url = try #require(Bundle.module.url(forResource: "figure-positions", withExtension: "json"))
        let expected = try JSONDecoder().decode([String: [Expected]].self, from: Data(contentsOf: url))
        #expect(expected.count == 8)
        for (id, positions) in expected {
            let figure = try #require(FigureLibrary.figure(for: id), "\(id)")
            for (progress, reference) in zip(Self.steps, positions) {
                let pose = FigurePose(figure, at: progress)
                let pairs: [(String, CGPoint, CGPoint)] = [
                    ("hip", pose.hip, reference.hip), ("waist", pose.waist, reference.waist),
                    ("neck", pose.neck, reference.neck), ("head", pose.head, reference.head),
                    ("shoulder", pose.shoulder, reference.shoulder),
                    ("shoulderFar", pose.shoulderFar, reference.shoulderFar),
                    ("hipNear", pose.hipNear, reference.hipNear), ("hipFar", pose.hipFar, reference.hipFar),
                    ("elbow", pose.elbow, reference.elbow), ("hand", pose.hand, reference.hand),
                    ("elbowFar", pose.elbowFar, reference.elbowFar), ("handFar", pose.handFar, reference.handFar),
                    ("knee", pose.knee, reference.knee), ("foot", pose.foot, reference.foot),
                    ("kneeFar", pose.kneeFar, reference.kneeFar), ("footFar", pose.footFar, reference.footFar),
                    ("toe", pose.toe, reference.toe), ("toeFar", pose.toeFar, reference.toeFar),
                ]
                for (name, drawn, wanted) in pairs {
                    #expect(
                        hypot(drawn.x - wanted.x, drawn.y - wanted.y) < 0.001,
                        "\(id): \(name) at \(progress) is \(drawn), not \(wanted)")
                }
                #expect(abs(pose.miss - reference.miss) < 0.001, "\(id) at \(progress)")
            }
        }
    }

    @Test func aTurningLimbSwingsAroundItsJoints() throws {
        // A straight arm from hanging down to straight ahead: the hand follows an arc, not the line between.
        let start = #"{"hip":[0,50],"hand":[0,47],"foot":[0,3.5]}"#
        let end = #"{"hip":[0,50],"hand":[31,78],"foot":[0,3.5]}"#
        func figure(_ extra: String) throws -> ExerciseFigure {
            try JSONDecoder().decode(
                ExerciseFigure.self,
                from: Data(#"{"frame":[0,0,1,1],"elbow":0,\#(extra)"poses":[\#(start),\#(end)]}"#.utf8))
        }
        let turning = FigurePose(try figure(#""turn":["hand"],"#), at: 0.5)
        let straight = FigurePose(try figure(""), at: 0.5)
        let reach = FigurePose.Length.upperArm + FigurePose.Length.forearm
        #expect(abs(hypot(turning.hand.x - turning.shoulder.x, turning.hand.y - turning.shoulder.y) - reach) < 0.1)
        #expect(hypot(straight.hand.x - straight.shoulder.x, straight.hand.y - straight.shoulder.y) < reach - 5)
    }

    @Test func aSweptLimbKeepsItsBendAndTakesItsToeAlong() throws {
        // Arms out to the side, then towards the viewer: half as long and downwards.
        let start = #"{"hip":[0,50],"hand":[38,80],"foot":[5,3.5]}"#
        let end = #"{"hip":[0,50],"hand":[9,66],"upper":0.5,"fore":0.5,"foot":[20,10]}"#
        let figure = try JSONDecoder().decode(
            ExerciseFigure.self,
            from: Data(
                #"{"view":"front","frame":[0,0,1,1],"sweep":["hand","foot"],"poses":[\#(start),\#(end)]}"#.utf8))
        let first = FigurePose(figure, at: 0), middle = FigurePose(figure, at: 0.5), last = FigurePose(figure, at: 1)
        let half = 0.5.squareRoot()
        let expected = CGPoint(
            x: middle.shoulder.x + (first.hand.x - first.shoulder.x + last.hand.x - last.shoulder.x) * half,
            y: middle.shoulder.y + (first.hand.y - first.shoulder.y + last.hand.y - last.shoulder.y) * half)
        #expect(hypot(middle.hand.x - expected.x, middle.hand.y - expected.y) < 1e-9)
        // The toe stays where it was, as seen from the foot it belongs to.
        #expect(abs((middle.toe.x - middle.foot.x) - (first.toe.x - first.foot.x)) < 1e-9)
        #expect(abs((middle.toe.y - middle.foot.y) - (first.toe.y - first.foot.y)) < 1e-9)
    }

    @Test func missingFieldsFallBack() throws {
        let figure = try JSONDecoder().decode(
            ExerciseFigure.self,
            from: Data(
                #"{"frame":[0,0,1,1],"poses":[{"hip":[0,50],"chest":30,"hand":[1,2],"foot":[0,3.5]},{"hip":[0,50],"hand":[1,2],"foot":[0,3.5]}]}"#
                    .utf8))
        #expect(figure.view == .side && figure.elbow == 1 && figure.knee == 1 && figure.hasFloor)
        #expect(figure.props.isEmpty)
        let pose = FigurePose(figure, at: 0)
        #expect(pose.handFar == pose.hand && pose.footFar == pose.foot && pose.toeFar == pose.toe)
        // The head follows the chest, not the torso.
        #expect(pose.head.x > pose.neck.x)
    }

    @Test func aFigureSurvivesBeingWrittenAndReadAgain() throws {
        for (id, figure) in try Self.all() {
            let copy = try JSONDecoder().decode(ExerciseFigure.self, from: JSONEncoder().encode(figure))
            #expect(copy == figure, "\(id)")
        }
    }

    @Test func theFirstDrawingWinsAndABrokenFileCostsOnlyItself() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func file(_ name: String, _ text: String) throws -> URL {
            let url = folder.appending(path: name)
            try Data(text.utf8).write(to: url)
            return url
        }
        func squat(_ width: Int) -> String {
            let pose = #"{"hip":[0,50],"hand":[1,2],"foot":[0,3.5]}"#
            return #"{"Barbell_Squat":{"frame":[0,0,\#(width),1],"poses":[\#(pose),\#(pose)]}}"#
        }
        let loaded = FigureLibrary.load(try [file("a.json", "{"), file("b.json", squat(1)), file("c.json", squat(2))])
        #expect(loaded.figures["Barbell_Squat"]?.frame.width == 1)
        #expect(loaded.duplicates == ["Barbell_Squat"])
    }

    @Test func theMovementRestsAtBothEnds() {
        #expect(FigureMovement.progress(after: 0) == 0)
        #expect(FigureMovement.progress(after: 0.5) == 0)
        #expect(abs(FigureMovement.progress(after: 1.2) - 0.5) < 1e-9)
        #expect(FigureMovement.progress(after: 1.9) == 1)
        #expect(FigureMovement.progress(after: 2.4) == 1)
        #expect(abs(FigureMovement.progress(after: 3.1) - 0.5) < 1e-9)
        #expect(FigureMovement.progress(after: 3.8 + 0.2) == 0)
    }
}
