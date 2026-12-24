import ChalkCore
import Foundation
import Testing
@testable import Chalk

@MainActor @Suite struct SetEntryFormatTests {
    let american = SetEntryFormat(weightUnit: .pounds, locale: Locale(identifier: "en_US"))
    let german = SetEntryFormat(weightUnit: .kilograms, locale: Locale(identifier: "de_DE"))

    @Test func decimalCommaRoundTrips() {
        #expect(german.text(102.5, for: .weight) == "102,5")
        #expect(german.parse("102,5", for: .weight) == .number(102.5))
        #expect(german.parse("102.5", for: .weight) == .number(102.5))
        #expect(german.text(1250, for: .weight) == "1250")
    }

    @Test func pastedGroupingIsNotADecimal() {
        #expect(german.parse("1.000", for: .weight) == .number(1000))
        #expect(american.parse("1,000", for: .reps) == .number(1000))
        #expect(german.parse("0.125", for: .weight) == .number(0.125))
    }

    @Test(arguments: ["-5", "1.2.3", "abc", "-", "999999999999"])
    func rejectsNonsense(text: String) {
        #expect(german.parse(text, for: .weight) == .invalid)
    }

    @Test func readsOtherDigits() {
        #expect(american.parse("١٢", for: .reps) == .number(12))
        #expect(american.parse("", for: .reps) == .empty)
        #expect(american.parse(".", for: .weight) == .empty)
        #expect(german.parse(",5", for: .weight) == .number(0.5))
        #expect(american.parse("5.5", for: .reps) == .invalid)
    }

    @Test func timesFillInFromTheRight() {
        #expect(american.typed("1", for: .duration) == "0:01")
        #expect(american.typed("0:013", for: .duration) == "0:13")
        #expect(american.typed("0:130", for: .duration) == "1:30")
        #expect(american.typed("1:3000", for: .duration) == "1:30:00")
        #expect(american.typed("0:0", for: .duration) == "")
        #expect(american.parse("1:30", for: .duration) == .number(90))
        #expect(american.parse("0:90", for: .duration) == .number(90))
        #expect(american.parse("1:05:00", for: .duration) == .number(3900))
    }

    @Test func distanceFollowsTheRegion() {
        #expect(german.text(5000, for: .distance) == "5")
        #expect(american.parse("1", for: .distance) == .number(1609.344))
    }

    @Test func stepsUseTheUnitAndStopAtZero() {
        #expect(german.stepped(100, for: .weight, up: true) == 102.5)
        let pounds = WeightUnit.pounds
        #expect(american.text(american.stepped(pounds.kilograms(from: 135), for: .weight, up: true), for: .weight) == "140")
        #expect(german.stepped(1, for: .weight, up: false) == 0)
        #expect(german.stepped(nil, for: .reps, up: true) == 1)
    }
}
