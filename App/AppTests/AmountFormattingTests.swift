import BabylogCore
import Foundation
import Testing
@testable import babylog

@MainActor
@Suite("Amount and unit formatting")
struct AmountFormattingTests {
    @Test("AmountCard.stepped keeps hundredths and thousandths and clamps at zero")
    func steppedPrecisionAndClamp() {
        #expect(AmountCard.stepped(from: 2.25, by: 0.5, fractionDigits: 2) == 2.75)
        #expect(AmountCard.stepped(from: 0.001, by: 1, fractionDigits: 3) == 1.001)
        #expect(AmountCard.stepped(from: 0.25, by: -0.5, fractionDigits: 2) == 0)
        #expect(AmountCard.stepped(from: nil, by: 0.5, fractionDigits: 2) == 0.5)
    }

    @Test("AmountCard.format hides zero and avoids grouping separators")
    func formatHidesZero() {
        let us = Locale(identifier: "en_US")
        #expect(AmountCard.format(nil, fractionDigits: 2, locale: us) == "")
        #expect(AmountCard.format(0, fractionDigits: 2, locale: us) == "")
        #expect(AmountCard.format(2.75, fractionDigits: 2, locale: us) == "2.75")
        #expect(AmountCard.format(0.001, fractionDigits: 3, locale: us) == "0.001")
        #expect(AmountCard.format(1250, fractionDigits: 0, locale: us) == "1250")
    }

    @Test("AmountCard.parse reads both decimal point and decimal comma locales")
    func parseLocalizedDecimals() {
        #expect(AmountCard.parse("2.25", locale: Locale(identifier: "en_US")) == 2.25)
        #expect(AmountCard.parse("4,25", locale: Locale(identifier: "de_DE")) == 4.25)
        #expect(AmountCard.parse("", locale: Locale(identifier: "en_US")) == nil)
    }

    @Test("PoundsOunces rolls 16 ounces into an extra pound through kilograms")
    func sixteenOuncesRollOver() {
        let weight = PoundsOunces(kilograms: PoundsOunces(pounds: 13, ounces: 16).kilograms)
        #expect(weight.pounds == 14)
        #expect(weight.ounces == 0)
        #expect(weight.formatted == "14 lb 0 oz")
    }

    @Test("Percentile formatting handles edges and ordinals")
    func percentileFormatting() {
        #expect(Percentile(zScore: -3).formatted == "Below the 1st percentile")
        #expect(Percentile(zScore: 3).formatted == "Above the 99th percentile")
        #expect(Percentile(zScore: 0).formatted == "50th percentile")
    }
}
