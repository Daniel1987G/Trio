import Foundation
import Testing
@testable import Trio

@Suite("Profile raised or lowered by a percentage") struct ProfileSnapshotScalingTests {
    private let profile = ProfileSnapshot(
        id: UUID(),
        name: "A",
        created: Date(),
        origin: .manual,
        basalProfile: [
            BasalProfileEntry(start: "00:00:00", minutes: 0, rate: 0.85),
            BasalProfileEntry(start: "06:00:00", minutes: 360, rate: 1.15),
            BasalProfileEntry(start: "22:00:00", minutes: 1320, rate: 0)
        ],
        insulinSensitivities: InsulinSensitivities(
            units: .mgdL,
            userPreferredUnits: .mgdL,
            sensitivities: [InsulinSensitivityEntry(sensitivity: 50, offset: 0, start: "00:00:00")]
        ),
        carbRatios: CarbRatios(units: .grams, schedule: [CarbRatioEntry(start: "00:00:00", offset: 0, ratio: 10)])
    )

    @Test("+10 %: basal × 1.1, ISF and carb ratio ÷ 1.1, rounded") func raise() {
        let up = profile.scaled(percent: 10, parts: .init(), basalStep: 0.1, name: "B")
        #expect(up.basalProfile.map(\.rate) == [0.9, 1.3, 0])
        #expect(up.basalProfile.map(\.start) == profile.basalProfile.map(\.start))
        #expect(up.insulinSensitivities.sensitivities[0].sensitivity == 45)
        #expect(up.carbRatios.schedule[0].ratio == 9.1)
        #expect(up.id != profile.id)
        #expect(up.name == "B")
    }

    @Test("−20 % on the basal rates only") func lowerBasalOnly() {
        let down = profile.scaled(percent: -20, parts: .init(basal: true, isf: false, carbRatio: false), basalStep: 0.05, name: "C")
        #expect(down.basalProfile.map(\.rate) == [0.7, 0.9, 0])
        #expect(down.insulinSensitivities.sensitivities[0].sensitivity == 50)
        #expect(down.carbRatios.schedule[0].ratio == 10)
    }

    @Test("rounding keeps at least one step, 0 % changes nothing") func edges() {
        #expect(ProfileSnapshot.rounded(0.01, step: 0.05) == 0.05)
        #expect(ProfileSnapshot.rounded(0, step: 0.05) == 0)
        #expect(profile.scaled(percent: 0, parts: .init(), basalStep: 0.05, name: "D").hasSameValues(as: profile))
    }

    @Test("rates above the maximum basal rate are found") func aboveMax() {
        let up = profile.scaled(percent: 10, parts: .init(), basalStep: 0.1, name: "B")
        #expect(up.basalRates(above: 1.2) == [1.3])
        #expect(up.basalRates(above: 2).isEmpty)
    }

    @Test("mmol/L ISF is rounded to 0.1") func mmol() {
        var mmol = profile
        mmol.insulinSensitivities = InsulinSensitivities(
            units: .mmolL,
            userPreferredUnits: .mmolL,
            sensitivities: [InsulinSensitivityEntry(sensitivity: 2.8, offset: 0, start: "00:00:00")]
        )
        let up = mmol.scaled(percent: 10, parts: .init(), basalStep: 0.05, name: "x")
        #expect(up.insulinSensitivities.sensitivities[0].sensitivity == 2.5)
    }

    @Test("percent text") func text() {
        #expect(ProfileSnapshot.percentText(-15) == "−15 %")
        #expect(ProfileSnapshot.percentText(10) == "+10 %")
        #expect(ProfileSnapshot.percentText(0) == "0 %")
    }
}
