import Foundation
import SwiftUI

extension InsulinConcentrationSettings {
    final class StateModel: BaseStateModel<Provider> {
        /// What is currently in effect (persisted).
        @Published private(set) var current: InsulinConcentration = .u100
        /// The option the user tapped and still has to confirm.
        @Published var pending: InsulinConcentration?
        @Published var isApplying = false
        @Published var errorMessage: String?
        /// Basal rates the pump cannot deliver at `basalProposalTarget`, offered for rounding.
        @Published var basalProposal: [InsulinConcentrationSettings.BasalAdjustment] = []
        @Published var basalProposalTarget: InsulinConcentration?
        @Published private(set) var isPumpPaired = false
        /// The pump still holds basal schedule / limits for a previous concentration.
        @Published private(set) var isPumpSyncPending = false
        /// Smallest bolus step per option, in actual units (empty without a pump).
        @Published private(set) var bolusIncrements: [InsulinConcentration: Decimal] = [:]
        /// A Medtrum patch's hourly and daily maximum in pump units (nil for other pumps).
        @Published private(set) var medtrumPatchLimits: (hourly: Double, daily: Double)?

        override func subscribe() {
            refresh()
        }

        func refresh() {
            current = provider.currentConcentration
            isPumpPaired = provider.isPumpPaired
            isPumpSyncPending = provider.isPumpSyncPending
            var increments: [InsulinConcentration: Decimal] = [:]
            for option in InsulinConcentration.allCases {
                increments[option] = provider.bolusIncrement(for: option)
            }
            bolusIncrements = increments
            medtrumPatchLimits = provider.medtrumPatchLimits
        }

        func request(_ concentration: InsulinConcentration) {
            guard concentration != current, !isApplying else { return }
            pending = concentration
        }

        func bolusIncrementText(for concentration: InsulinConcentration) -> String? {
            // read from published state: the view renders before the provider exists
            guard let increment = bolusIncrements[concentration] else { return nil }
            return increment.formatted() + String(localized: " U", comment: "Insulin unit")
        }

        func confirmPending() {
            guard let target = pending else { return }
            pending = nil
            isApplying = true

            // rates the pump cannot deliver: offer to round them instead of refusing
            let adjustments = provider.basalAdjustments(for: target)
            guard adjustments.isEmpty else {
                isApplying = false
                basalProposal = adjustments
                basalProposalTarget = target
                return
            }
            run { try await $0.apply(target) }
        }

        func confirmBasalProposal() {
            guard let target = basalProposalTarget else { return }
            basalProposal = []
            basalProposalTarget = nil
            isApplying = true
            run { try await $0.applyAdjustingBasalRates(target) }
        }

        func cancelBasalProposal() {
            basalProposal = []
            basalProposalTarget = nil
        }

        /// "1.15 → 1.1 U/hr" per line.
        var basalProposalText: String {
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.minimumFractionDigits = 1
            formatter.maximumFractionDigits = 3
            let unit = String(localized: " U/hr", comment: "Basal rate unit")
            return basalProposal.map {
                (formatter.string(from: $0.from as NSNumber) ?? "\($0.from)") + " → " +
                    (formatter.string(from: $0.to as NSNumber) ?? "\($0.to)") + unit
            }
            .joined(separator: "\n")
        }

        func retryPumpSync() {
            guard !isApplying else { return }
            isApplying = true
            run { try await $0.retryPumpSync() }
        }

        private func run(_ operation: @escaping (Provider) async throws -> Void) {
            let provider = self.provider!
            Task {
                do {
                    try await operation(provider)
                    await MainActor.run {
                        self.isApplying = false
                        self.refresh()
                    }
                } catch {
                    await MainActor.run {
                        self.isApplying = false
                        self.errorMessage = error.localizedDescription
                        self.refresh()
                    }
                }
            }
        }
    }
}
