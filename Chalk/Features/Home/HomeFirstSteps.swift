import ChalkCore
import SwiftUI

/// The ways to begin, for someone without a routine or plan.
struct HomeFirstSteps: View {
    /// Workouts can be there before the first routine, for example after an import.
    let hasWorkouts: Bool
    @Binding var sheet: HomeSheet?
    let onStartEmpty: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { sheet = .newPlan } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if !typeSize.isAccessibilitySize {
                        ExercisePicture(exerciseID: "Barbell_Squat", style: .cobalt)
                            .frame(maxWidth: .infinity)
                            .frame(height: 168)
                            .padding(.bottom, 10)
                    }
                    Text("Build a Plan").font(.title2.bold())
                    Text("Answer a few questions and get workouts that fit your week.")
                        .foregroundStyle(CoverStyle.cobalt.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(CoverStyle.cobalt.ink)
                .padding(22)
                .background(CoverStyle.cobalt.background, in: .rect(cornerRadius: 28))
                .contentShape(.rect(cornerRadius: 28))
            }
            .accessibilityLabel("Build a Plan")
            .accessibilityHint("Answer a few questions and get workouts that fit your week.")
            VStack(spacing: 0) {
                step("Start Empty Workout", "Add exercises as you go", "plus", action: onStartEmpty)
                Divider().padding(.leading, 64)
                step("New Routine", "Make your own workout and start it with one tap", "square.and.pencil") {
                    sheet = .newRoutine
                }
                Divider().padding(.leading, 64)
                step("Import & Backup", "Bring your history from another app", "square.and.arrow.down") {
                    router.openImport()
                }
            }
            if !hasWorkouts {
                Text("Finish your first workout and it will show up here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
        }
        .buttonStyle(.plain)
    }

    private func step(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ systemImage: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 52, height: 52)
                    .background(Brand.wash, in: .rect(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(detail))
    }
}
