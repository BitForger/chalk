import Foundation

/// One day of the week before any exercise is chosen.
struct PlanDayTemplate {
    var name: String
    /// What the day may train. The first few are what the day is about and are always filled.
    var menu: [PlanExercise.Pattern]
    var essentials = 2

    static func week(for request: PlanRequest) -> [PlanDayTemplate] {
        switch request.daysPerWeek {
        case 2, 3:
            // A plan about glutes insists on a bridge or thrust where the other days would have a second press.
            let isLower = request.focus == .hourglass || request.focus == .glutesAndLegs
            let second = isLower ? fullB.moving(.hipThrust, to: 2) : fullB
            let third = isLower ? fullC.moving(.hipThrust, to: 2) : fullC
            let full = [
                PlanDayTemplate(name: String(localized: "Full Body A", bundle: .module), menu: fullA, essentials: 3),
                PlanDayTemplate(name: String(localized: "Full Body B", bundle: .module), menu: second, essentials: 3),
                PlanDayTemplate(name: String(localized: "Full Body C", bundle: .module), menu: third, essentials: 3),
            ]
            return Array(full.prefix(request.daysPerWeek))
        case 4, 5:
            let split = [
                PlanDayTemplate(name: String(localized: "Upper A", bundle: .module), menu: upperA),
                PlanDayTemplate(name: String(localized: "Lower A", bundle: .module), menu: lowerA),
                PlanDayTemplate(name: String(localized: "Upper B", bundle: .module), menu: upperB),
                PlanDayTemplate(name: String(localized: "Lower B", bundle: .module), menu: lowerB),
            ]
            // Some upper-body focus work also fits at the end of leg days, or the upper days would have to hold it all.
            let extras: [PlanExercise.Pattern] = switch request.focus {
            case .hourglass: [.lateralRaise, .rearDelt]
            case .upperBody: [.lateralRaise, .rearDelt]
            // Side and rear shoulder raises make good finishers on a leg day; pulldowns would not.
            case .balanced, .glutesAndLegs: []
            }
            let week = split.map { day in
                var day = day
                if day.menu.first == .squat || day.menu.first == .hinge { day.menu += extras }
                return day
            }
            return request.daysPerWeek == 4 ? week : week + [extraDay(for: request.focus)]
        default:
            return [
                PlanDayTemplate(name: String(localized: "Push A", bundle: .module), menu: push, essentials: 3),
                PlanDayTemplate(name: String(localized: "Pull A", bundle: .module), menu: pull, essentials: 3),
                PlanDayTemplate(name: String(localized: "Legs A", bundle: .module), menu: lowerA),
                PlanDayTemplate(name: String(localized: "Push B", bundle: .module), menu: push, essentials: 3),
                PlanDayTemplate(name: String(localized: "Pull B", bundle: .module), menu: pull, essentials: 3),
                PlanDayTemplate(name: String(localized: "Legs B", bundle: .module), menu: lowerB),
            ]
        }
    }

    /// The fifth day, spent on whatever the plan is about.
    private static func extraDay(for focus: PlanFocus) -> PlanDayTemplate {
        switch focus {
        case .balanced:
            PlanDayTemplate(name: String(localized: "Full Body", bundle: .module), menu: fullC)
        case .hourglass:
            PlanDayTemplate(name: String(localized: "Glutes, Back & Shoulders", bundle: .module), menu: [
                .hipThrust, .verticalPull, .lateralRaise, .horizontalPull, .hipAbduction, .hipExtension,
                .rearDelt, .singleLeg, .hinge,
            ])
        case .glutesAndLegs:
            PlanDayTemplate(name: String(localized: "Glutes & Legs", bundle: .module), menu: [
                .hipThrust, .singleLeg, .squat, .hinge, .kneeFlexion, .hipAbduction, .hipExtension,
                .calfRaise, .core,
            ])
        case .upperBody:
            PlanDayTemplate(name: String(localized: "Upper Body", bundle: .module), menu: upperB)
        }
    }

    private static let fullA: [PlanExercise.Pattern] = [
        .squat, .horizontalPush, .horizontalPull, .hinge, .singleLeg, .verticalPush, .verticalPull, .hipThrust,
        .lateralRaise, .elbowExtension, .elbowFlexion, .kneeFlexion, .calfRaise, .hipAbduction, .core,
    ]
    private static let fullB: [PlanExercise.Pattern] = [
        .hinge, .verticalPull, .horizontalPush, .singleLeg, .squat, .verticalPush, .horizontalPull, .hipThrust,
        .kneeFlexion, .rearDelt, .elbowFlexion, .elbowExtension, .lateralRaise, .calfRaise, .hipExtension, .core,
    ]
    private static let fullC: [PlanExercise.Pattern] = [
        .squat, .horizontalPull, .horizontalPush, .hipThrust, .verticalPull, .hinge, .singleLeg, .verticalPush,
        .chestFly, .kneeExtension, .lateralRaise, .elbowFlexion, .elbowExtension, .calfRaise, .hipAbduction, .core,
    ]
    private static let upperA: [PlanExercise.Pattern] = [
        .horizontalPush, .horizontalPull, .verticalPush, .verticalPull, .lateralRaise, .chestFly,
        .elbowFlexion, .elbowExtension, .rearDelt, .core,
    ]
    private static let upperB: [PlanExercise.Pattern] = [
        .verticalPull, .horizontalPush, .horizontalPull, .verticalPush, .rearDelt, .lateralRaise,
        .elbowExtension, .elbowFlexion, .chestFly, .core,
    ]
    private static let lowerA: [PlanExercise.Pattern] = [
        .squat, .hinge, .singleLeg, .hipThrust, .kneeFlexion, .kneeExtension, .hipAbduction, .calfRaise, .core,
    ]
    private static let lowerB: [PlanExercise.Pattern] = [
        .hinge, .squat, .hipThrust, .singleLeg, .kneeExtension, .kneeFlexion, .hipExtension, .hipAbduction,
        .calfRaise, .core,
    ]
    private static let push: [PlanExercise.Pattern] = [
        .horizontalPush, .verticalPush, .elbowExtension, .horizontalPush, .chestFly, .lateralRaise, .core,
    ]
    private static let pull: [PlanExercise.Pattern] = [
        .verticalPull, .horizontalPull, .elbowFlexion, .horizontalPull, .rearDelt, .core,
    ]
}

private extension [PlanExercise.Pattern] {
    func moving(_ pattern: PlanExercise.Pattern, to index: Int) -> Self {
        var menu = filter { $0 != pattern }
        menu.insert(pattern, at: index)
        return menu
    }
}
