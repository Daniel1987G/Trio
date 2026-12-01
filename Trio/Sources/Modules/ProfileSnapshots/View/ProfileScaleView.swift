import SwiftUI

extension ProfileSnapshots {
    /// Raises or lowers the profile in use by a percentage of insulin, with a preview of every
    /// changed value. Taking it over saves the result as a profile and keeps the old one.
    struct ScaleView: View {
        @ObservedObject var state: StateModel

        @State private var confirmApply = false
        @Environment(\.colorScheme) var colorScheme
        @Environment(AppState.self) var appState

        var body: some View {
            List {
                percentSection
                partsSection
                if let current = state.current {
                    if let scaled = state.scaledProfile {
                        previewSections(current: current, scaled: scaled)
                    } else if state.scalePercent != 0, state.scaleParts.any {
                        Section {
                            Text("At this percentage no value changes after rounding.")
                                .foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color.chart)
                    }
                }
                applySection
                notesSection
            }
            .scrollContentBackground(.hidden)
            .background(appState.trioBackgroundColor(for: colorScheme))
            .navigationTitle("Adjust by Percentage")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                state.refresh()
                state.scalePercent = 0
            }
        }

        // MARK: - Sections

        private var percentSection: some View {
            Section {
                Stepper(
                    value: $state.scalePercent,
                    in: ProfileSnapshot.scalePercentRange,
                    step: ProfileSnapshot.scalePercentStep
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ProfileSnapshot.percentText(state.scalePercent))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(percentColor)
                        Text(percentCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    ForEach([-20, -10, 10, 20], id: \.self) { value in
                        Button(ProfileSnapshot.percentText(value)) {
                            state.scalePercent = value
                        }
                        .buttonStyle(.bordered)
                        .tint(value > 0 ? .orange : .teal)
                        .frame(maxWidth: .infinity)
                    }
                }
            } header: {
                Text("Insulin")
            } footer: {
                Text(
                    "+10 % means 10 % more insulin: basal rates × 1.10, ISF and carb ratios ÷ 1.10. −10 % means less insulin."
                )
            }
            .listRowBackground(Color.chart)
        }

        private var partsSection: some View {
            Section(header: Text("Change")) {
                Toggle("Basal Rates", isOn: $state.scaleParts.basal)
                Toggle("Insulin Sensitivities", isOn: $state.scaleParts.isf)
                Toggle("Carb Ratios", isOn: $state.scaleParts.carbRatio)
            }
            .listRowBackground(Color.chart)
        }

        @ViewBuilder private func previewSections(current: ProfileSnapshot, scaled: ProfileSnapshot) -> some View {
            Section {
                if state.scaleParts.basal {
                    summaryRow(
                        String(localized: "Basal per Day"),
                        Formatting.units(current.dailyBasal) + " → " + Formatting.units(scaled.dailyBasal) + " U"
                    )
                }
                if state.scaleParts.isf {
                    summaryRow(
                        String(localized: "ISF"),
                        Formatting.isfRange(current.isfRange, units: state.units) + " → " +
                            Formatting.isfRange(scaled.isfRange, units: state.units)
                    )
                }
                if state.scaleParts.carbRatio {
                    summaryRow(
                        String(localized: "CR", comment: "Carb ratio short"),
                        Formatting.ratioRange(current.carbRatioRange) + " → " +
                            Formatting.ratioRange(scaled.carbRatioRange) + " g/U"
                    )
                }
                if !state.scaledRatesAboveMax.isEmpty {
                    let max = Formatting.units(state.maxBasal)
                    let rates = state.scaledRatesAboveMax.map { Formatting.units($0) }.joined(separator: ", ")
                    Text(
                        String(
                            localized: "Above the maximum basal rate of \(max) U/h: \(rates) U/h. Lower the percentage or raise Max Basal Rate under Pump Settings first.",
                            comment: "Profile scaling warning"
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(.orange)
                }
            } header: {
                Text("Preview")
            }
            .listRowBackground(Color.chart)

            if state.scaleParts.basal {
                changeSection(
                    title: String(localized: "Basal Rates"),
                    pairs: zip(
                        current.basalProfile.sorted { $0.minutes < $1.minutes },
                        scaled.basalProfile.sorted { $0.minutes < $1.minutes }
                    ).map { ($0.start, Formatting.units($0.rate), Formatting.units($1.rate) + " U/h") }
                )
            }
            if state.scaleParts.isf {
                changeSection(
                    title: String(localized: "Insulin Sensitivities"),
                    pairs: zip(
                        current.insulinSensitivities.sensitivities.sorted { $0.offset < $1.offset },
                        scaled.insulinSensitivities.sensitivities.sorted { $0.offset < $1.offset }
                    ).map {
                        (
                            $0.start,
                            Formatting.isf($0.sensitivity, units: state.units),
                            Formatting.isf($1.sensitivity, units: state.units)
                        )
                    }
                )
            }
            if state.scaleParts.carbRatio {
                changeSection(
                    title: String(localized: "Carb Ratios"),
                    pairs: zip(
                        current.carbRatios.schedule.sorted { $0.offset < $1.offset },
                        scaled.carbRatios.schedule.sorted { $0.offset < $1.offset }
                    ).map {
                        ($0.start, Formatting.number($0.ratio, digits: 1), Formatting.number($1.ratio, digits: 1) + " g/U")
                    }
                )
            }
        }

        private var applySection: some View {
            Section {
                Button {
                    confirmApply = true
                } label: {
                    HStack {
                        Label("Use Adjusted Profile", systemImage: "checkmark.circle")
                        if state.isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(state.scaledProfile == nil || !state.scaledRatesAboveMax.isEmpty || state.isWorking)
            }
            .listRowBackground(Color.chart)
            .confirmationDialog(
                String(
                    localized: "Use the profile with \(ProfileSnapshot.percentText(state.scalePercent)) insulin?",
                    comment: "Profile scaling confirmation"
                ),
                isPresented: $confirmApply,
                titleVisibility: .visible
            ) {
                Button(String(localized: "Use Adjusted Profile")) { state.applyScaled() }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(
                    "The basal rates are sent to the pump, ISF and carb ratios are replaced. The profile in use is saved as \"Before Restore\" first."
                )
            }
        }

        private var notesSection: some View {
            Section {
                Text(
                    "Useful for a lasting change such as illness, more or less exercise over weeks, or hormonal phases. For a few hours an override is the better choice. Start times stay the same; values are rounded to what the pump and Trio can set."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
        }

        // MARK: - Rows

        private func summaryRow(_ title: String, _ value: String) -> some View {
            HStack {
                Text(title)
                Spacer()
                Text(value).monospacedDigit().foregroundStyle(.secondary)
            }
        }

        private func changeSection(title: String, pairs: [(String, String, String)]) -> some View {
            Section(header: Text(title)) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                    HStack {
                        Text(String(pair.0.prefix(5))).monospacedDigit()
                        Spacer()
                        Text(pair.1).monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                        Text(pair.2).monospacedDigit().fontWeight(.semibold)
                    }
                }
            }
            .listRowBackground(Color.chart)
        }

        // MARK: - Texts

        private var percentColor: Color {
            state.scalePercent > 0 ? .orange : state.scalePercent < 0 ? .teal : .primary
        }

        private var percentCaption: String {
            if state.scalePercent > 0 { return String(localized: "more insulin") }
            if state.scalePercent < 0 { return String(localized: "less insulin") }
            return String(localized: "unchanged", comment: "Profile scaling: 0 %")
        }
    }
}
