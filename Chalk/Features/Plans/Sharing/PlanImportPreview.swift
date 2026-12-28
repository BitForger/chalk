import ChalkCore
import SwiftUI

/// What a received plan holds, and the choice of how to add it.
struct PlanImportPreview: View {
    let file: PlanFile
    let days: [RoutineDraft]
    /// The name of the plan here that came from the same one.
    let existing: String?
    let onAdd: () -> Void
    let onReplace: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.confirm) private var confirm
    @Environment(\.dynamicTypeSize) private var typeSize

    private var avoided: Int {
        Set(days.flatMap(\.exercises).map(\.exerciseID)).filter(library.isAvoided).count
    }

    var body: some View {
        List {
            summary
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                PlanDaySection(day: day)
            }
            // At the largest text sizes a bar would cover the plan, so the buttons end the list instead.
            if typeSize.isAccessibilitySize {
                Section { buttons }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
        .bottomBar {
            if !typeSize.isAccessibilitySize { buttons.padding() }
        }
    }

    private var summary: some View {
        Section {
            PlanHeading(file: file, dayCount: days.count)
            if avoided > 0 {
                Label(
                    "This plan has ^[\(avoided) exercise](inflect: true) you avoid. You can swap after adding it.",
                    systemImage: "hand.raised.fill")
                    .font(.subheadline)
            }
            if let existing {
                Label(
                    "You already have this plan as “\(existing)”. Replace it, or keep both.",
                    systemImage: "doc.on.doc")
                    .font(.subheadline)
            }
        } footer: {
            PlanWeightsNote()
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if existing == nil {
                Button(action: onAdd) { title("Add Plan") }
                    .buttonStyle(.borderedProminent)
            } else {
                Button(action: requestReplace) { title("Replace") }
                    .buttonStyle(.borderedProminent)
                Button(action: onAdd) { title("Keep Both") }
                    .buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity)
    }

    private func requestReplace() {
        confirm(
            Text("Replace “\(existing ?? "")”?"),
            message: Text("Changes you made to this plan are lost, including weights set in its routines. Your workout history is kept."),
            button: "Replace Plan", action: onReplace)
    }
}
