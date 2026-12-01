import Foundation

/// Raises or lowers a whole profile by a percentage of insulin.
///
/// +10 % means 10 % more insulin, like an override: basal rates × 1.10, ISF and carb ratios ÷ 1.10
/// (a lower ISF or carb ratio gives more insulin for the same glucose or carbs). Start times stay as
/// they are; each value is rounded to what can be set (basal to the pump's step, ISF to 1 mg/dL or
/// 0.1 mmol/L, carb ratios to 0.1 g/U) and never rounded to zero unless it was zero.
extension ProfileSnapshot {
    /// Which schedules to change.
    struct ScaleParts: Equatable {
        var basal = true
        var isf = true
        var carbRatio = true

        var any: Bool { basal || isf || carbRatio }
    }

    static let scalePercentRange = -50 ... 50
    static let scalePercentStep = 5

    /// Insulin factor for a percentage: +10 → 1.10, -20 → 0.80.
    static func insulinFactor(percent: Int) -> Decimal {
        1 + Decimal(percent) / 100
    }

    func scaled(
        percent: Int,
        parts: ScaleParts,
        basalStep: Decimal,
        name: String,
        now: Date = Date()
    ) -> ProfileSnapshot {
        let factor = Self.insulinFactor(percent: percent)
        var result = self
        result.id = UUID()
        result.name = name
        result.created = now
        result.origin = .manual
        guard factor > 0, percent != 0 else { return result }

        if parts.basal {
            let step = basalStep > 0 ? basalStep : Decimal(string: "0.05")!
            result.basalProfile = basalProfile.map {
                BasalProfileEntry(start: $0.start, minutes: $0.minutes, rate: Self.rounded($0.rate * factor, step: step))
            }
        }
        if parts.isf {
            let step: Decimal = insulinSensitivities.units == .mmolL ? Decimal(string: "0.1")! : 1
            result.insulinSensitivities.sensitivities = insulinSensitivities.sensitivities.map {
                InsulinSensitivityEntry(
                    sensitivity: Self.rounded($0.sensitivity / factor, step: step),
                    offset: $0.offset,
                    start: $0.start
                )
            }
        }
        if parts.carbRatio {
            result.carbRatios = CarbRatios(
                units: carbRatios.units,
                schedule: carbRatios.schedule.map {
                    CarbRatioEntry(
                        start: $0.start,
                        offset: $0.offset,
                        ratio: Self.rounded($0.ratio / factor, step: Decimal(string: "0.1")!)
                    )
                }
            )
        }
        return result
    }

    /// Rounded to the nearest step; a value above zero stays at least one step.
    static func rounded(_ value: Decimal, step: Decimal) -> Decimal {
        guard value > 0 else { return 0 }
        var scaled = value / step
        var steps = Decimal()
        NSDecimalRound(&steps, &scaled, 0, .plain)
        return max(steps, 1) * step
    }

    /// Basal rates above `maxBasal` (U/h), which the pump would refuse.
    func basalRates(above maxBasal: Decimal) -> [Decimal] {
        Array(Set(basalProfile.map(\.rate).filter { $0 > maxBasal })).sorted()
    }

    /// "+10 %", "−15 %", "0 %"
    static func percentText(_ percent: Int) -> String {
        percent > 0 ? "+\(percent) %" : percent < 0 ? "−\(-percent) %" : "0 %"
    }
}
