import Foundation
import SwiftUI
import Swinject

extension ProfileSnapshots {
    final class StateModel: BaseStateModel<Provider> {
        @Injected() private var backupManager: BackupManager!

        @Published private(set) var snapshots: [ProfileSnapshot] = []
        @Published private(set) var current: ProfileSnapshot?
        @Published private(set) var isWorking = false
        @Published var message: (title: String, text: String)?

        /// Raising or lowering the profile in use by a percentage of insulin.
        @Published var scalePercent = 0
        @Published var scaleParts = ProfileSnapshot.ScaleParts()
        @Published private(set) var basalStep: Decimal = 0.05
        @Published private(set) var maxBasal: Decimal = 0

        var units: GlucoseUnits = .mgdL

        override func subscribe() {
            units = settingsManager.settings.units
            refresh()
        }

        func refresh() {
            guard let backupManager else { return }
            snapshots = backupManager.profileSnapshots()
            current = backupManager.currentProfile()
            basalStep = backupManager.basalRateStep()
            maxBasal = backupManager.maxBasalRate()
        }

        // MARK: - Scaling

        var scaledName: String {
            String(
                localized: "Profile \(ProfileSnapshot.percentText(scalePercent))",
                comment: "Name of a profile raised or lowered by a percentage, e.g. Profile +10 %"
            ) + " " + Date().formatted(date: .abbreviated, time: .omitted)
        }

        /// The profile in use scaled by `scalePercent`; nil when nothing would change.
        var scaledProfile: ProfileSnapshot? {
            guard let current, scalePercent != 0, scaleParts.any else { return nil }
            let scaled = current.scaled(percent: scalePercent, parts: scaleParts, basalStep: basalStep, name: scaledName)
            return scaled.hasSameValues(as: current) ? nil : scaled
        }

        /// Scaled basal rates above the maximum basal rate (the pump would refuse them).
        var scaledRatesAboveMax: [Decimal] {
            guard let scaledProfile, maxBasal > 0 else { return [] }
            return scaledProfile.basalRates(above: maxBasal)
        }

        /// Saves the scaled profile and activates it; the profile in use is kept as "Before Restore".
        func applyScaled() {
            guard !isWorking, let scaled = scaledProfile, scaledRatesAboveMax.isEmpty else { return }
            isWorking = true
            let manager = backupManager!
            manager.saveProfileSnapshot(scaled)
            Task {
                do {
                    _ = try await manager.restoreProfile(id: scaled.id)
                    await MainActor.run {
                        self.isWorking = false
                        self.scalePercent = 0
                        self.refresh()
                        self.message = (
                            String(localized: "Profile Adjusted", comment: "Profile scaling alert title"),
                            String(
                                localized: "\"\(scaled.name)\" is active and saved. The basal rates were sent to the pump. The previous profile is listed as \"Before Restore\".",
                                comment: "Profile scaling alert"
                            )
                        )
                    }
                } catch {
                    // keep the list clean: a profile that never became active is not kept
                    manager.deleteProfileSnapshot(id: scaled.id)
                    await MainActor.run {
                        self.isWorking = false
                        self.refresh()
                        self.message = (
                            String(localized: "Restore Failed", comment: "Backup alert title"),
                            error.localizedDescription
                        )
                    }
                }
            }
        }

        /// The saved profile with the same values as the one in use, if any.
        var savedCurrent: ProfileSnapshot? {
            guard let current else { return nil }
            return snapshots.first { $0.hasSameValues(as: current) }
        }

        func saveCurrent(name: String) {
            do {
                let saved = try backupManager.saveCurrentProfile(name: name)
                refresh()
                message = (
                    String(localized: "Profile Saved", comment: "Profile snapshot alert title"),
                    String(localized: "\"\(saved.name)\" was saved.", comment: "Profile snapshot alert")
                )
            } catch {
                message = (
                    String(localized: "Profile Not Saved", comment: "Profile snapshot alert title"),
                    error.localizedDescription
                )
            }
        }

        func rename(_ snapshot: ProfileSnapshot, to name: String) {
            try? backupManager.renameProfileSnapshot(id: snapshot.id, to: name)
            refresh()
        }

        func delete(_ snapshot: ProfileSnapshot) {
            backupManager.deleteProfileSnapshot(id: snapshot.id)
            refresh()
        }

        func restore(_ snapshot: ProfileSnapshot) {
            guard !isWorking else { return }
            isWorking = true
            let manager = backupManager!
            Task {
                do {
                    _ = try await manager.restoreProfile(id: snapshot.id)
                    await MainActor.run {
                        self.isWorking = false
                        self.refresh()
                        self.message = (
                            String(localized: "Profile Restored", comment: "Profile snapshot alert title"),
                            String(
                                localized: "Basal rates, ISF and carb ratios of \"\(snapshot.name)\" are active again. The basal rates were sent to the pump. The previous profile is listed as \"Before Restore\".",
                                comment: "Profile snapshot alert"
                            )
                        )
                    }
                } catch {
                    await MainActor.run {
                        self.isWorking = false
                        self.refresh()
                        self.message = (
                            String(localized: "Restore Failed", comment: "Backup alert title"),
                            error.localizedDescription
                        )
                    }
                }
            }
        }
    }
}
