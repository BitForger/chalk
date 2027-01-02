import Foundation

/// Suggests the weight and reps for next time, from what was done before.
/// Plain values in and out, so every rule can be tested without a database.
public struct ProgressionAdvisor: Sendable {
    public struct Target: Hashable, Sendable {
        public var repsLower: Int
        public var repsUpper: Int
        /// `false` for bodyweight exercises. If sets were logged with weight anyway, the weight is followed.
        public var usesWeight: Bool

        public init(repsLower: Int, repsUpper: Int, usesWeight: Bool) {
            self.repsLower = repsLower
            self.repsUpper = repsUpper
            self.usesWeight = usesWeight
        }
    }

    /// One completed working set. The caller leaves out warm-ups and drop sets.
    public struct CompletedSet: Hashable, Sendable {
        public var weightKilograms: Double?
        public var reps: Int

        public init(weightKilograms: Double?, reps: Int) {
            self.weightKilograms = weightKilograms
            self.reps = reps
        }
    }

    /// One earlier time the exercise was done.
    public struct Session: Hashable, Sendable {
        public var date: Date
        /// Completed working sets only: no warm-ups, drop sets or unfinished sets.
        public var sets: [CompletedSet]
        /// `nil` when not known.
        public var plannedSets: Int?
        /// The answer to "Did that feel steady?". `nil` when it was not asked or not answered.
        public var isSteady: Bool?
        /// A deliberately light day. It says nothing about progress, good or bad.
        public var isLighter: Bool
        /// The rep range aimed for that day, or `nil` when not known. Shows that a plan was edited since.
        public var targetReps: ClosedRange<Int>?

        public init(
            date: Date, sets: [CompletedSet], plannedSets: Int? = nil, isSteady: Bool? = nil,
            isLighter: Bool = false, targetReps: ClosedRange<Int>? = nil
        ) {
            self.date = date
            self.sets = sets
            self.plannedSets = plannedSets
            self.isSteady = isSteady
            self.isLighter = isLighter
            self.targetReps = targetReps
        }
    }

    public struct Suggestion: Hashable, Sendable {
        /// `nil` for bodyweight, or when there is nothing to go on yet.
        public var weightKilograms: Double?
        /// The aim for a set that `setReps` says nothing about.
        public var reps: Int
        /// The aim for each of last time's sets, in order, where they moved on from what each of them reached.
        /// Empty when every set aims for `reps`.
        public var setReps: [Int] = []
        public var reason: Reason

        /// The aim for a working set, counted from 0.
        public func reps(forSet index: Int) -> Int {
            setReps.indices.contains(index) ? setReps[index] : reps
        }
    }

    /// Why, with what the UI needs to say it in one sentence.
    public enum Reason: Hashable, Sendable {
        case findStartingWeight
        case findStartingReps
        /// Never done before, but the routine has a weight to start with.
        case startWithSavedWeight
        /// The user gave the routine's sets these numbers.
        case startsAsTyped
        /// The sets have different weights, so each goes up by itself.
        case eachSetAlone
        /// Every set reached `reached` reps.
        case increaseWeight(reached: Int, addedKilograms: Double)
        case repeatUntilSteady
        /// The next weight is a big jump, so build up to `goal` reps first.
        case addRepsBeforeWeight(goal: Int)
        case addRep
        /// Some sets are at the top of the range already, so only the others go up.
        case addRepBelowTop(top: Int)
        case aimForBottom(reps: Int)
        case finishAllSets
        case reduceWeight
        case welcomeBack(weeks: Int)
        case matchRepRange(lower: Int, upper: Int)
        case tryHarderVariation(reached: Int)
        /// The user chose an easier day.
        case lighterDay
    }

    private let unit: WeightUnit
    /// Smallest weight jump available, in `unit`.
    private let step: Double

    private static let maximumReps = 1000
    private static let maximumKilograms = 2000.0
    /// How far apart two weights may be and still count as the same, in `unit`. Covers pound conversion, and imports rounded in kilograms.
    private static let tolerance = 0.05
    private static let day: TimeInterval = 24 * 60 * 60

    public init(unit: WeightUnit, step: Double) {
        self.unit = unit
        self.step = step.isFinite && step > Self.tolerance && step <= 1000 ? step : unit.barbellStep
    }

    /// `sessions` are newest first. Returns `nil` when the rep range makes no sense.
    public func suggestion(for target: Target, sessions: [Session], now: Date) -> Suggestion? {
        guard isValid(target) else { return nil }
        let done = sessions.map(cleaned).filter { !$0.sets.isEmpty }.sorted { $0.date > $1.date }
        let judged = done.filter { !$0.isLighter }
        guard let last = judged.first, let latest = done.first else { return start(target) }

        let weighted = target.usesWeight || last.sets.count(where: { $0.weightKilograms != nil }) * 2 > last.sets.count
        // A light day still counts as training, so the break is measured from any session.
        let idle = now.timeIntervalSince(latest.date)
        let isBack = idle > 21 * Self.day
        let weeks = isBack ? Int(min(idle / (7 * Self.day), 10_000)) : 0
        let factor = idle > 56 * Self.day ? 0.8 : 0.9

        guard weighted else {
            if isBack { return Suggestion(reps: target.repsLower, reason: .welcomeBack(weeks: weeks)) }
            return bodyweight(target, last)
        }
        guard let (weight, sets) = reference(last.sets) else { return start(target) }
        let matched = matchedWeight(target, last, weight: weight, reps: sets.map(\.reps))

        if isBack {
            let base = matched ?? weight
            return Suggestion(
                weightKilograms: lighter(base, by: factor) ?? base, reps: target.repsLower,
                reason: .welcomeBack(weeks: weeks))
        }
        if let matched {
            return Suggestion(
                weightKilograms: matched, reps: target.repsLower,
                reason: .matchRepRange(lower: target.repsLower, upper: target.repsUpper))
        }

        let weakest = sets.map(\.reps).min() ?? target.repsLower
        let isIncomplete = isMissingSets(last)

        if !isIncomplete && weakest >= target.repsUpper {
            return atTop(target, last, weight: weight, weakest: weakest)
        }
        if isBelow(target, last) {
            // A second miss only counts against this weight if it was not already lowered in between, and if there
            // was no progress: someone may be on the way up to a range they have just chosen.
            if let earlier = judged.dropFirst().first, isBelow(target, earlier),
               let previous = reference(earlier.sets)?.weight, !(isSame(weight, previous) && isMore(last, than: earlier)),
               value(weight) >= value(previous) - Self.tolerance,
               let reduced = reduced(weight) {
                // Without a known aim, such as in imported workouts, fewer reps may be just what was wanted.
                let isMiss = last.targetReps != nil || earlier.targetReps != nil
                return Suggestion(
                    weightKilograms: reduced, reps: target.repsLower,
                    reason: isMiss ? .reduceWeight : .matchRepRange(lower: target.repsLower, upper: target.repsUpper))
            }
        }

        // A fixed count is asked for as it is. A range is reached one rep at a time, also from below.
        let isFixed = target.repsLower == target.repsUpper
        func next(_ reps: Int) -> Int { isFixed ? target.repsUpper : min(reps + 1, target.repsUpper) }
        let aim = next(weakest)
        let reason: Reason = if isIncomplete || weakest >= target.repsUpper {
            .finishAllSets
        } else if weakest < target.repsLower, aim == target.repsLower {
            .aimForBottom(reps: aim)
        } else {
            addingReps(target, sets.map(\.reps))
        }
        // A set done with another weight says nothing about how many reps this one allows.
        let setReps = last.sets.map { set in
            set.weightKilograms.map { isSame($0, weight) } ?? false ? next(set.reps) : aim
        }
        return Suggestion(weightKilograms: weight, reps: aim, setReps: setReps, reason: reason)
    }

    /// One more rep for every set, or only for those that are not at the top yet.
    private func addingReps(_ target: Target, _ reps: [Int]) -> Reason {
        reps.contains { $0 >= target.repsUpper } ? .addRepBelowTop(top: target.repsUpper) : .addRep
    }

    /// The advice for a day the user chose to take easier: about 10% less weight, at the bottom of the
    /// range, or fewer reps without weight. With nothing to go on, the same as any day.
    public func lighterSuggestion(for target: Target, sessions: [Session], now: Date) -> Suggestion? {
        guard let usual = suggestion(for: target, sessions: sessions, now: now) else { return nil }
        if usual.reason == .findStartingWeight || usual.reason == .findStartingReps { return usual }
        guard var weight = usual.weightKilograms else {
            let last = sessions.map(cleaned).filter { !$0.isLighter && !$0.sets.isEmpty }.max { $0.date < $1.date }
            let weakest = last?.sets.map(\.reps).min() ?? target.repsLower
            return Suggestion(reps: max(1, min(target.repsLower, weakest * 4 / 5)), reason: .lighterDay)
        }
        // Taken from what was last lifted, not from the step up that would be due.
        if case .increaseWeight(_, let added) = usual.reason { weight -= added }
        let current = snapped(value(weight))
        let rounded = roundedDown(current * 0.9)
        let easier = stored(current - rounded >= step - Self.tolerance ? rounded : current - step)
        return Suggestion(weightKilograms: easier ?? weight, reps: target.repsLower, reason: .lighterDay)
    }

    /// Whether "Did that feel steady?" is worth asking: the answer only matters once every set reached the top.
    public func shouldAskIfSteady(target: Target, sets: [CompletedSet], plannedSets: Int? = nil) -> Bool {
        guard isValid(target) else { return false }
        let clean = sets.compactMap(cleaned)
        guard let first = clean.first, clean.count >= plannedSets ?? 1,
              clean.allSatisfy({ $0.reps >= target.repsUpper }) else { return false }
        guard let weight = first.weightKilograms else {
            return !target.usesWeight && clean.allSatisfy { $0.weightKilograms == nil }
        }
        return clean.allSatisfy { $0.weightKilograms.map { isSame($0, weight) } ?? false }
    }

    // MARK: - Rules

    private func start(_ target: Target) -> Suggestion {
        Suggestion(reps: target.repsLower, reason: target.usesWeight ? .findStartingWeight : .findStartingReps)
    }

    /// With no weight to change, progress is reps only, also from below the range.
    private func bodyweight(_ target: Target, _ last: Session) -> Suggestion {
        let reps = last.sets.map(\.reps)
        let weakest = reps.min() ?? target.repsLower
        let next = Suggestion(
            weightKilograms: nil, reps: min(weakest + 1, target.repsUpper),
            setReps: reps.map { min($0 + 1, target.repsUpper) }, reason: .finishAllSets)
        if isMissingSets(last) { return next }
        if weakest >= target.repsUpper {
            return last.isSteady == false
                ? Suggestion(reps: min(weakest, stretchGoal(target)), reason: .repeatUntilSteady)
                : Suggestion(reps: target.repsUpper, reason: .tryHarderVariation(reached: target.repsUpper))
        }
        return Suggestion(
            weightKilograms: nil, reps: next.reps, setReps: next.setReps, reason: addingReps(target, reps))
    }

    private func atTop(_ target: Target, _ last: Session, weight: Double, weakest: Int) -> Suggestion {
        let goal = stretchGoal(target)
        let repeated = min(weakest, goal)
        if last.isSteady == false {
            return Suggestion(weightKilograms: weight, reps: repeated, reason: .repeatUntilSteady)
        }
        // On a light weight one step is a large share of it (5 to 10 lb doubles it), so earn it with more reps.
        let isBigJump = step > value(weight) * 0.1 + Self.tolerance
        if isBigJump && weakest < goal {
            let setReps = last.sets.map { set in
                set.weightKilograms.map { isSame($0, weight) } ?? false ? min(set.reps + 1, goal) : weakest + 1
            }
            return Suggestion(
                weightKilograms: weight, reps: weakest + 1, setReps: setReps, reason: .addRepsBeforeWeight(goal: goal))
        }
        guard let next = stored(snapped(value(weight)) + step) else {
            return Suggestion(weightKilograms: weight, reps: repeated, reason: .addRep)
        }
        return Suggestion(
            weightKilograms: next, reps: target.repsLower,
            reason: .increaseWeight(reached: target.repsUpper, addedKilograms: next - weight))
    }

    /// The most reps to build up to before taking a big jump: about 3 past the top, or 20% on high ranges.
    private func stretchGoal(_ target: Target) -> Int {
        target.repsUpper + max(3, Int((Double(target.repsUpper) * 0.2).rounded()))
    }

    /// A weight from estimated strength, for when the last one says little about this rep range:
    /// the plan was edited, or the reps were far outside it. `nil` keeps the usual rules.
    private func matchedWeight(_ target: Target, _ last: Session, weight: Double, reps: [Int]) -> Double? {
        let typical = reps.sorted()[(reps.count - 1) / 2]
        let range = target.repsLower...target.repsUpper
        let isEdited = last.targetReps.map { $0 != range && !reps.allSatisfy(range.contains) } ?? false
        let isFarAbove = typical > stretchGoal(target) + 2
        // With a known, unchanged range, falling far short is a miss rather than a different kind of set.
        let isFarBelow = last.targetReps == nil && typical < target.repsLower - max(3, target.repsLower / 3)
        guard isEdited || isFarAbove || isFarBelow,
              let strength = OneRepMax.estimate(weightKilograms: weight, reps: typical) else { return nil }

        // Leave 2 reps in reserve at the bottom of the range.
        let effort = target.repsLower + 2
        let estimate = strength / (1 + Double(effort) / 30)
        let isHeavier = estimate > weight
        // The formula loses accuracy with reps. Guessing too light is harmless, so only that goes further.
        guard effort <= (isHeavier ? 12 : 20), (0.5...1.5).contains(estimate / weight),
              !(isHeavier && last.isSteady == false) else { return nil }
        let rounded = roundedDown(value(estimate))
        if isHeavier && rounded <= value(weight) + Self.tolerance { return nil }
        return stored(rounded)
    }

    /// Most sets short of the range. A session with sets missing, or planned for another range, is not a miss.
    private func isBelow(_ target: Target, _ session: Session) -> Bool {
        if isMissingSets(session) { return false }
        if let planned = session.targetReps, planned != target.repsLower...target.repsUpper { return false }
        guard let sets = reference(session.sets)?.sets else { return false }
        return sets.count(where: { $0.reps < target.repsLower }) * 2 > sets.count
    }

    private func isMore(_ session: Session, than earlier: Session) -> Bool {
        session.sets.reduce(0) { $0 + $1.reps } > earlier.sets.reduce(0) { $0 + $1.reps }
    }

    private func isMissingSets(_ session: Session) -> Bool {
        session.plannedSets.map { session.sets.count < $0 } ?? false
    }

    /// The weight to judge a session by, and the sets that count for it.
    ///
    /// Normally that is the heaviest weight used for at least half the sets, judged by those sets alone,
    /// so one heavy single or a lighter last set changes nothing. When every set differs (a ramp up),
    /// it is the heaviest weight that at least half the sets reached, and the heavier sets count too,
    /// so one easy set at that weight cannot pass for the whole session.
    private func reference(_ sets: [CompletedSet]) -> (weight: Double, sets: [CompletedSet])? {
        let weights = sets.compactMap(\.weightKilograms).sorted(by: >)
        guard !weights.isEmpty else { return nil }
        let common = weights.first { weight in
            weights.count(where: { isSame($0, weight) }) * 2 >= weights.count
        }
        if let common {
            return (common, sets.filter { $0.weightKilograms.map { isSame($0, common) } ?? false })
        }
        let middle = weights[(weights.count - 1) / 2]
        return (middle, sets.filter { ($0.weightKilograms ?? 0) >= middle })
    }

    // MARK: - Weights

    private func value(_ kilograms: Double) -> Double { unit.value(fromKilograms: kilograms) }

    private func isSame(_ a: Double, _ b: Double) -> Bool { abs(value(a) - value(b)) <= Self.tolerance }

    /// Removes conversion noise from a value on the grid. Others, such as 47.5 with a step of 5, are kept.
    private func snapped(_ value: Double) -> Double {
        let nearest = (value / step).rounded() * step
        return abs(value - nearest) <= Self.tolerance ? nearest : value
    }

    private func roundedDown(_ value: Double) -> Double {
        ((value + Self.tolerance) / step).rounded(.down) * step
    }

    /// Kilograms for a new weight in `unit`, or `nil` if it is not a weight anyone could load.
    private func stored(_ value: Double) -> Double? {
        let kilograms = unit.kilograms(from: value)
        return value > Self.tolerance && kilograms <= Self.maximumKilograms ? kilograms : nil
    }

    /// Rounded down to a step. `nil` when that would leave nothing.
    private func lighter(_ kilograms: Double, by factor: Double) -> Double? {
        stored(roundedDown(value(kilograms) * factor))
    }

    /// About 5 to 10% lighter and at least one step. `nil` when there is nothing lighter.
    private func reduced(_ kilograms: Double) -> Double? {
        let current = snapped(value(kilograms))
        let rounded = roundedDown(current * 0.95)
        return stored(current - rounded >= step - Self.tolerance ? rounded : current - step)
    }

    // MARK: - Input

    private func isValid(_ target: Target) -> Bool {
        target.repsLower >= 1 && target.repsUpper >= target.repsLower && target.repsUpper <= Self.maximumReps
    }

    /// Drops sets without believable reps, and weights that are not believable.
    private func cleaned(_ set: CompletedSet) -> CompletedSet? {
        guard (1...Self.maximumReps).contains(set.reps) else { return nil }
        let weight = set.weightKilograms.flatMap {
            $0.isFinite && $0 > 0 && $0 <= Self.maximumKilograms ? $0 : nil
        }
        return CompletedSet(weightKilograms: weight, reps: set.reps)
    }

    private func cleaned(_ session: Session) -> Session {
        var session = session
        session.sets = session.sets.compactMap(cleaned)
        return session
    }
}

extension ProgressionAdvisor.Suggestion {
    init(reps: Int, reason: ProgressionAdvisor.Reason) {
        self.init(weightKilograms: nil, reps: reps, reason: reason)
    }

    /// One short sentence or two saying why.
    public func message(unit: WeightUnit) -> String {
        switch reason {
        case .lighterDay:
            String(localized: "Lighter today. This won’t count against your progress.", bundle: .module)
        case .findStartingWeight:
            String(localized: "Pick a weight you could lift about 2 more times after your last rep.", bundle: .module)
        case .startWithSavedWeight:
            String(localized: "Starts with the weight saved in your routine. Change it if it feels wrong.", bundle: .module)
        case .startsAsTyped:
            String(localized: "Starts with the numbers you set in the routine.", bundle: .module)
        case .eachSetAlone:
            String(localized: "Each set has its own weight, so each goes up by itself.", bundle: .module)
        case .findStartingReps:
            String(localized: "Stop each set when you could still do about 2 more reps.", bundle: .module)
        case .increaseWeight(let reached, let added):
            reached == 1
                ? String(localized: "You completed every set. Try \(unit.string(fromKilograms: added)) more.", bundle: .module)
                : String(localized: "You hit \(reached) reps on every set. Try \(unit.string(fromKilograms: added)) more.", bundle: .module)
        case .repeatUntilSteady:
            String(localized: "Same again. Get it steady before adding more.", bundle: .module)
        case .addRepsBeforeWeight(let goal):
            String(localized: "The next weight is a big jump. Build up to \(goal) reps first.", bundle: .module)
        case .addRep:
            String(localized: "Try one more rep than last time.", bundle: .module)
        case .addRepBelowTop(let top):
            String(localized: "You reached \(top) reps on some sets. Add a rep to the others.", bundle: .module)
        case .aimForBottom(let reps):
            reps == 1
                ? String(localized: "Aim for at least 1 rep on each set.", bundle: .module)
                : String(localized: "Aim for at least \(reps) reps on each set.", bundle: .module)
        case .finishAllSets:
            String(localized: "Try to finish every set before adding more.", bundle: .module)
        case .reduceWeight:
            String(localized: "The last two times were tough. Go a bit lighter and build back up.", bundle: .module)
        case .welcomeBack(let weeks):
            String(localized: "It’s been \(weeks) weeks. Ease back in.", bundle: .module)
        case .matchRepRange(let lower, let upper):
            lower == upper
                ? String(localized: "This weight should suit sets of \(lower) better.", bundle: .module)
                : String(localized: "This weight should suit \(lower) to \(upper) reps better.", bundle: .module)
        case .tryHarderVariation(let reached):
            reached == 1
                ? String(localized: "You completed every set. Try a harder version or add weight.", bundle: .module)
                : String(localized: "You hit \(reached) reps on every set. Try a harder version or add weight.", bundle: .module)
        }
    }
}
