import ChalkCore
import SwiftData
import SwiftUI

/// What a plan file holds, or why it can't be read.
struct PlanPreview: View {
    private let content: Result<(file: PlanFile, days: [RoutineDraft]), any Error>
    /// Knows the built-in exercises only. The user's own data is out of reach here, and nothing is saved.
    private let library: ExerciseLibrary
    private let settings = AppSettings(defaults: .standard)
    /// Opens the plan in the app.
    private let link: URL?

    @Environment(\.dynamicTypeSize) private var typeSize

    init(file: Result<PlanFile, any Error>, link: URL?) throws {
        let container = try ChalkStore.inMemory()
        let library = try ExerciseLibrary(context: container.mainContext)
        self.library = library
        self.link = link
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
                .listRowBackground(cardColor)
                ForEach(Array(plan.days.enumerated()), id: \.offset) { _, day in
                    PlanDaySection(day: day).listRowBackground(cardColor)
                }
                // At the largest text sizes a bar would cover the plan, so the button ends the list instead.
                if let link, typeSize.isAccessibilitySize {
                    Section { OpenInChalk(link: link) }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            .blendsIntoQuickLook {
                if let link, !typeSize.isAccessibilitySize { OpenInChalk(link: link).padding(8) }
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

/// Stands out from the plain background of `blendsIntoQuickLook`. `nil` is a list's own color.
private var cardColor: Color? {
    if #available(iOS 26, *) { Color(.secondarySystemBackground) } else { nil }
}

private struct OpenInChalk: View {
    let link: URL

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isRefused = false

    var body: some View {
        VStack(spacing: 10) {
            // Whether a preview may open an app is up to the app that shows it.
            if isRefused {
                Text("To add this plan, tap Share, then Chalk. If you don’t see Chalk, tap More.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 20))
            }
            if #available(iOS 26, *) {
                // White or black like the symbols on Quick Look's buttons, not the accent color.
                button.buttonStyle(.glass).tint(.primary)
            } else {
                button.buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var button: some View {
        Button {
            openURL(link) { isRefused = !$0 }
        } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    Text("Open in Chalk")
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                } else {
                    Label("Open in Chalk", systemImage: "arrow.up.forward.app")
                }
            }
            .fontWeight(.semibold)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}

private extension View {
    /// Makes the list look like one with Quick Look around it, with a button like Quick Look's own above theirs.
    ///
    /// A preview gets only the room between Quick Look's bars. Since iOS 26 those have no edge, so the list takes on
    /// their color and fades out towards them, or it would look cut off.
    @ViewBuilder func blendsIntoQuickLook(@ViewBuilder button: () -> some View) -> some View {
        if #available(iOS 26, *) {
            let background = Color(.systemBackground)
            let fade = [background.opacity(0), background]
            safeAreaInset(edge: .bottom, spacing: 0) {
                button()
                    .frame(maxWidth: .infinity, minHeight: 24)
                    .background { LinearGradient(colors: fade, startPoint: .top, endPoint: .bottom) }
            }
            .overlay(alignment: .top) {
                LinearGradient(colors: fade, startPoint: .bottom, endPoint: .top)
                    .frame(height: 24)
                    .allowsHitTesting(false)
            }
            .scrollContentBackground(.hidden)
            .background(background)
            // Messages asks for the blur that belongs under its title bar. The preview starts below that bar, so the
            // blur would cover the plan's name.
            .scrollEdgeEffectHidden()
        } else {
            bottomBar(button)
        }
    }
}
