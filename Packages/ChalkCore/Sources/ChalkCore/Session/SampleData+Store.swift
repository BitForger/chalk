#if DEBUG
import Foundation
import SwiftData

extension SampleData {
    private struct Lift {
        let id: String
        /// The weight of the next workout and how much is added every second time, both in pounds. `nil` for bodyweight.
        let pounds: Double?
        let step: Double
        let sets: Int
        let reps: Int
    }

    private static let storeRoutines: [(name: String, lifts: [Lift])] = [
        ("Push Day", [
            Lift(id: "Barbell_Bench_Press_-_Medium_Grip", pounds: 165, step: 5, sets: 4, reps: 6),
            Lift(id: "Standing_Military_Press", pounds: 100, step: 5, sets: 3, reps: 8),
            Lift(id: "Incline_Dumbbell_Press", pounds: 55, step: 2.5, sets: 3, reps: 10),
            Lift(id: "Side_Lateral_Raise", pounds: 20, step: 0, sets: 3, reps: 12),
        ]),
        ("Pull Day", [
            Lift(id: "Pullups", pounds: nil, step: 0, sets: 4, reps: 8),
            Lift(id: "Bent_Over_Barbell_Row", pounds: 145, step: 5, sets: 4, reps: 8),
            Lift(id: "Wide-Grip_Lat_Pulldown", pounds: 130, step: 5, sets: 3, reps: 10),
            Lift(id: "Barbell_Curl", pounds: 65, step: 2.5, sets: 3, reps: 10),
        ]),
        ("Leg Day", [
            Lift(id: "Barbell_Squat", pounds: 225, step: 10, sets: 4, reps: 5),
            Lift(id: "Romanian_Deadlift", pounds: 185, step: 5, sets: 3, reps: 8),
            Lift(id: "Leg_Press", pounds: 320, step: 10, sets: 3, reps: 10),
            Lift(id: "Standing_Calf_Raises", pounds: 140, step: 5, sets: 3, reps: 12),
        ]),
        ("Full Body", [
            Lift(id: "Barbell_Deadlift", pounds: 275, step: 10, sets: 3, reps: 5),
            Lift(id: "Dumbbell_Bench_Press", pounds: 60, step: 2.5, sets: 3, reps: 10),
            Lift(id: "One-Arm_Dumbbell_Row", pounds: 65, step: 2.5, sets: 3, reps: 10),
            Lift(id: "Hanging_Leg_Raise", pounds: nil, step: 0, sets: 3, reps: 12),
        ]),
    ]

    /// The data in the App Store and README pictures: four routines and 16 weeks of workouts in round pounds.
    /// Leg Day is always next. Does nothing if any workout exists.
    @MainActor
    public static func fillForStore(
        _ context: ModelContext, catalog: ExerciseCatalog = .bundled, now: Date = .now, calendar: Calendar = .current
    ) throws {
        guard try context.fetchCount(FetchDescriptor<Workout>()) == 0 else { return }
        func kilograms(_ pounds: Double) -> Double { pounds * WeightUnit.kilogramsPerPound }
        /// Goes back in steps the further away the workout is. The steps of neighboring exercises alternate, so that
        /// no workout is all records, and the first exercise is due for one next time.
        func pounds(of lift: Lift, at position: Int, turnsAgo: Int) -> Double? {
            lift.pounds.map { $0 - lift.step * Double((turnsAgo + 2 - position % 2) / 2) }
        }

        var routineIDs: [UUID] = []
        for (index, plan) in storeRoutines.enumerated() {
            let routine = Routine(name: plan.name, sortIndex: index)
            context.insert(routine)
            routineIDs.append(routine.id)
            for (position, lift) in plan.lifts.enumerated() {
                let exercise = RoutineExercise(
                    exerciseID: lift.id, exerciseName: catalog[lift.id]?.name ?? lift.id, sortIndex: position)
                routine.append(exercise)
                for set in 0..<lift.sets {
                    exercise.append(RoutineSet(
                        sortIndex: set, weightKilograms: lift.pounds.map(kilograms),
                        targetRepsLower: lift.reps, targetRepsUpper: lift.reps))
                }
            }
        }

        // Monday, Tuesday, Thursday and Saturday, without a few Tuesdays so that the weeks differ. Newest first.
        let today = calendar.startOfDay(for: now)
        let days = (1...112).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.filter { day in
            let weekday = calendar.component(.weekday, from: day)
            let week = calendar.component(.weekOfYear, from: day)
            return [2, 5, 7].contains(weekday) || weekday == 3 && week % 3 != 0
        }
        let minutes = [58, 47, 63, 52, 44, 66, 55, 49]
        for (age, day) in days.enumerated() {
            // The newest is Pull Day (1), then back through the list.
            let index = ((1 - age) % 4 + 4) % 4
            let plan = storeRoutines[index]
            let startMinute = age % 3 == 0 ? 7 * 60 + 10 : 17 * 60 + 40
            let start = day.addingTimeInterval(TimeInterval(startMinute * 60))
            let length = TimeInterval(minutes[age % minutes.count] * 60)
            let workout = Workout(title: plan.name, startedAt: start, endedAt: start.addingTimeInterval(length))
            workout.routineID = routineIDs[index]
            context.insert(workout)
            let total = plan.lifts.reduce(0) { $0 + $1.sets }
            var done = 0
            for (position, lift) in plan.lifts.enumerated() {
                let exercise = WorkoutExercise(
                    exerciseID: lift.id, exerciseName: catalog[lift.id]?.name ?? lift.id, sortIndex: position)
                workout.append(exercise)
                let weight = pounds(of: lift, at: position, turnsAgo: age / 4).map(kilograms)
                for set in 0..<lift.sets {
                    done += 1
                    // Now and then the last set falls a rep or two short.
                    let isShort = set == lift.sets - 1 && (age + position) % 3 == 0
                    let completedAt = start.addingTimeInterval(length * Double(done) / Double(total + 1))
                    exercise.append(WorkoutSet(
                        sortIndex: set, weightKilograms: weight, reps: isShort ? lift.reps - 1 : lift.reps,
                        completedAt: completedAt))
                }
            }
        }
        try context.save()
    }
}
#endif
