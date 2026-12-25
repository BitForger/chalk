#if DEBUG
import ChalkCore
import ChalkPlanFormat
import Foundation

/// For UI tests, which cannot pick a file. `-open-plan-sample` opens a received plan the way Files would,
/// and `-have-plan-sample` adds it first. Both only work with `-in-memory`.
enum PlanSample {
    private static var isOpened = false

    static func open(in model: AppModel, with presenter: TransferPresenter) {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-open-plan-sample"), arguments.contains("-in-memory"), !isOpened else { return }
        isOpened = true
        do {
            let file = file()
            try model.library.setAvoided(true, for: "Plank")
            if arguments.contains("-have-plan-sample") {
                try PlanImporter(context: model.container.mainContext, library: model.library).add(file)
            }
            let url = URL.temporaryDirectory.appending(path: OpenSetPlan.fileName(for: file.name))
            try OpenSetPlan.encode(file).write(to: url)
            presenter.file = ChosenFile(url: url)
        } catch {
            assertionFailure("\(error)")
        }
    }

    private static func file() -> PlanFile {
        func sets(_ count: Int, _ lower: Int, _ upper: Int) -> [PlanFile.PlanSet] {
            Array(repeating: PlanFile.PlanSet(kind: SetKind.working.rawValue, repsLower: lower, repsUpper: upper), count: count)
        }
        func exercise(
            _ id: String, _ sets: [PlanFile.PlanSet], superset: Int? = nil, notes: String = ""
        ) -> PlanFile.Exercise {
            PlanFile.Exercise(
                exerciseID: id, name: ExerciseCatalog.bundled[id]?.name ?? "Sled Push", superset: superset,
                notes: notes, sets: sets)
        }
        let sled = "custom.00000000-0000-0000-0000-000000000001"
        return PlanFile(
            sharedID: UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID(),
            name: "Strong Start", request: PlanRequest(),
            days: [
                .init(name: "Lower Body", notes: "Warm up for five minutes first.", exercises: [
                    exercise("Barbell_Squat", sets(3, 6, 10), notes: "Go as low as is comfortable."),
                    exercise("Plank", [.init(kind: SetKind.working.rawValue, durationSeconds: 45)]),
                ]),
                .init(name: "Upper Body", notes: "", exercises: [
                    exercise("Barbell_Bench_Press_-_Medium_Grip", sets(3, 8, 8), superset: 1),
                    exercise("Bent_Over_Barbell_Row", sets(3, 8, 12), superset: 1),
                ]),
                .init(name: "Conditioning", notes: "", exercises: [
                    exercise(sled, [.init(kind: SetKind.working.rawValue, distanceMeters: 400)]),
                ]),
            ],
            customExercises: [
                .init(
                    exerciseID: sled, name: "Sled Push", instructions: "", primaryMuscles: [Muscle.quadriceps.rawValue],
                    secondaryMuscles: [], equipment: Equipment.other.rawValue,
                    tracking: TrackingStyle.distanceAndDuration.rawValue),
            ])
    }
}
#endif
