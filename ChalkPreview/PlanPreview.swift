import ChalkCore
import SwiftData
import SwiftUI

/// What a plan file holds, or why it can't be read.
struct PlanPreview: View {
    private let content: Result<(file: PlanFile, days: [RoutineDraft]), any Error>
    /// Knows the built-in exercises only. The user's own data is out of reach here, and nothing is saved.
    private let library: ExerciseLibrary
    private let settings = AppSettings(defaults: .standard)

    init(file: Result<PlanFile, any Error>) throws {
        let container = try ChalkStore.inMemory()
        let library = try ExerciseLibrary(context: container.mainContext)
        self.library = library
        content = file.map { ($0, PlanImporter(context: container.mainContext, library: library).days(of: $0)) }
    }

    var body: some View {
        switch content {
        case .success(let plan):
            List {
                Section {
                    PlanHeading(file: plan.file, dayCount: plan.days.count)
                } footer: {
                    PlanWeightsNote()
                }
                ForEach(Array(plan.days.enumerated()), id: \.offset) { _, day in PlanDaySection(day: day) }
            }
            .environment(library)
            .environment(settings)
            // The app's accent color.
            .tint(Color(light: 0x1B3BD1, dark: 0x5F78FF))
        case .failure(let error):
            ContentUnavailableView(
                "Can’t Open This Plan", systemImage: "doc.badge.ellipsis", description: Text(error.localizedDescription))
        }
    }
}
