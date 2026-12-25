import Foundation

/// Sets as the muscle map counts them, in whole and half sets.
enum SetCount {
    /// `7½`, `½`, `12`.
    static func number(_ sets: Double, locale: Locale = .current) -> String {
        let halves = Int((sets * 2).rounded())
        let whole = (halves / 2).formatted(.number.locale(locale))
        if halves.isMultiple(of: 2) { return whole }
        return halves == 1 ? "½" : "\(whole)½"
    }

    /// `7½ sets`, `1 set`.
    static func sets(_ sets: Double) -> String {
        let count = number(sets)
        return sets > 1 ? String(localized: "\(count) sets") : String(localized: "\(count) set")
    }

    /// `4 of 7½ sets`.
    static func progress(done: Double, planned: Double) -> String {
        let (done, total) = (number(done), number(planned))
        return planned > 1
            ? String(localized: "\(done) of \(total) sets") : String(localized: "\(done) of \(total) set")
    }
}
