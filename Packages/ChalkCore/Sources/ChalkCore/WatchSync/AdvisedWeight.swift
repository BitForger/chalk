/// The one rule of the plan's advice that depends on the workout in progress. The phone applies it to the
/// stored sets and the watch to its copy, so that they suggest the same weight.
enum AdvisedWeight {
    struct Set {
        var kind: SetKind
        var isCompleted: Bool
        var weightKilograms: Double?
    }

    /// Warm-ups and drop sets say nothing about progress and get no advice.
    static func isWorking(_ kind: SetKind) -> Bool { kind == .working || kind == .failure }

    /// A weight already logged in a working set above wins over the advice, as the user's choice. Except a
    /// heavier one on a lighter day: it may be from before the user asked for less.
    static func value(above: [Set], advice: Double?, isLighter: Bool) -> Double? {
        let logged = above.last { $0.isCompleted && isWorking($0.kind) && $0.weightKilograms != nil }?.weightKilograms
        guard let logged, let advice else { return logged ?? advice }
        return isLighter ? min(logged, advice) : logged
    }
}
