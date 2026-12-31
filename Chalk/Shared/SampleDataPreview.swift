#if DEBUG
import ChalkCore
import SwiftData
import SwiftUI

/// Gives a preview the full environment with sample workouts: `#Preview(traits: .sampleData)`.
struct SampleDataPreview: PreviewModifier {
    static func makeSharedContext() async throws -> AppModel {
        let container = try ChalkStore.inMemory()
        try SampleData.fill(container.mainContext)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.preview"))
        settings.hasFinishedOnboarding = true
        let model = try AppModel(container: container, settings: settings, sharingCloud: SampleSharingCloud())
        await model.following.refresh()
        return model
    }

    func body(content: Content, context: AppModel) -> some View {
        content
            .environment(context)
            .environment(context.session)
            .environment(context.library)
            .environment(context.settings)
            .environment(context.plates)
            .environment(context.restTimer)
            .environment(context.router)
            .modelContainer(context.container)
    }
}

extension PreviewTrait where T == Preview.ViewTraits {
    static var sampleData: Self { .modifier(SampleDataPreview()) }
}
#else
import SwiftUI

extension PreviewTrait where T == Preview.ViewTraits {
    /// Previews never run in Release, but they still have to compile there.
    static var sampleData: Self { .defaultLayout }
}
#endif
