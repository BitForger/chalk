import ChalkCore
import SwiftData
import SwiftUI

struct HistoryView: View {
    /// What covers the list.
    private enum Page: Hashable {
        case workout(WorkoutSummary.ID)
        case partners(PartnersPage)
    }

    @Environment(WorkoutSessionStore.self) private var session
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var model = HistoryModel()
    @State private var selection: WorkoutSummary.ID?
    @State private var isWide = false

    var body: some View {
        // Not a split view: inside a tab, iPadOS moves its columns after the first visit.
        HStack(spacing: 0) {
            NavigationStack {
                HistoryContent(model: model, selection: $selection, onDelete: didDelete)
                    // Beside the title, a narrow column cuts the field short.
                    .searchable(
                        text: $model.query,
                        placement: showsDetail ? .navigationBarDrawer(displayMode: .always) : .automatic,
                        prompt: "Titles, notes and exercises")
                    .navigationTitle("History")
                    // In the bar itself, which is otherwise an empty row above the title.
                    .toolbarTitleDisplayMode(.inlineLarge)
                    .navigationDestination(item: page) { page in
                        switch page {
                        case .workout(let id): detail(for: id)
                        case .partners(let partners): content(of: partners)
                        }
                    }
            }
            .frame(width: showsDetail ? 340 : nil)
            if showsDetail {
                Divider().ignoresSafeArea()
                NavigationStack {
                    if let partnerWorkout = router.partnerWorkout {
                        PartnerWorkoutView(id: partnerWorkout).id(partnerWorkout)
                    } else if let selection, router.partners == nil {
                        detail(for: selection)
                    } else {
                        ContentUnavailableView(
                            "No Workout Selected", systemImage: "calendar",
                            description: Text("Choose a workout to see its sets."))
                    }
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .task(id: Refresh(isVisible: router.tab == .history, revision: model.revision)) {
            guard router.tab == .history else { return }
            await model.refresh(from: session.context.container, exercises: library.all)
        }
        .onReceive(
            // Imports may save from a background context.
            NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)
        ) { _ in
            model.storeDidSave()
        }
        .errorAlert($model.error)
    }

    /// Whether there is room for a workout beside the list. A phone on its side is wide too, but not tall enough.
    private var showsDetail: Bool { isWide && sizeClass == .regular }

    /// One value for both, so that partners can take the place of an open workout when an invitation arrives.
    private var page: Binding<Page?> {
        Binding {
            if let partners = router.partners { return .partners(partners) }
            // Without room for two columns, the workout covers the list.
            return showsDetail ? nil : selection.map(Page.workout)
        } set: { page in
            guard page == nil else { return }
            router.closePartners()
            if !showsDetail { selection = nil }
        }
    }

    @ViewBuilder private func content(of partners: PartnersPage) -> some View {
        @Bindable var router = router
        switch partners {
        case .all:
            PartnersView()
                .navigationDestination(item: $router.chosenPartner) { workouts(of: $0) }
        case .partner(let id):
            workouts(of: id)
        }
    }

    private func workouts(of partner: Partner.ID) -> some View {
        @Bindable var router = router
        return PartnerWorkoutsView(
            id: partner, selection: $router.partnerWorkout, showsWorkoutBeside: showsDetail).id(partner)
    }

    @ViewBuilder private func detail(for id: WorkoutSummary.ID) -> some View {
        if let workout = try? session.workout(id) {
            WorkoutDetailView(workout: workout) { didDelete(id) }
                .id(id)
        }
    }

    private func didDelete(_ id: WorkoutSummary.ID) {
        if selection == id { selection = nil }
        model.remove(id)
    }

    /// Restarts loading after a save, but only while the user is looking.
    private struct Refresh: Equatable {
        let isVisible: Bool
        let revision: Int
    }
}

/// The workouts as a timeline or as a month, and what to show when there are none.
private struct HistoryContent: View {
    @Bindable var model: HistoryModel
    @Binding var selection: WorkoutSummary.ID?
    let onDelete: (WorkoutSummary.ID) -> Void

    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            if model.workouts?.isEmpty == false {
                // Results of a search are a list.
                if settings.showsHistoryAsMonth && model.query.isEmpty {
                    HistoryMonthView(days: model.days, streak: model.streak, selection: $selection)
                } else if model.weeks.isEmpty {
                    ContentUnavailableView.search(text: model.query)
                } else {
                    HistoryTimeline(model: model, selection: $selection, onDelete: onDelete)
                }
            } else if model.workouts != nil {
                ContentUnavailableView {
                    Label("No Workouts Yet", systemImage: "calendar")
                } description: {
                    Text("Workouts you finish appear here.")
                } actions: {
                    Button("Go to Home") { router.tab = .home }.buttonStyle(.borderedProminent)
                }
            } else if model.didFail {
                ContentUnavailableView {
                    Label("Couldn’t Load Your History", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try Again", action: model.retry).buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView()
            }
        }
        .toolbar {
            if let partner = app.following.partners.first {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Training Partners", systemImage: "person.2") {
                        router.open(app.following.partners.count == 1 ? .partner(partner.id) : .all)
                    }
                }
            }
            if #available(iOS 26, *) {
                // The picker has a background of its own.
                ToolbarItem(placement: .topBarTrailing) { viewPicker($settings.showsHistoryAsMonth) }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarTrailing) { viewPicker($settings.showsHistoryAsMonth) }
            }
        }
    }

    private func viewPicker(_ showsMonth: Binding<Bool>) -> some View {
        Picker("View", selection: showsMonth) {
            Image(systemName: "list.bullet.indent").accessibilityLabel("Timeline").tag(false)
            Image(systemName: "calendar").accessibilityLabel("Month").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }
}

extension WorkoutSessionStore {
    /// The stored workout, or `nil` if it has been deleted.
    func workout(_ id: PersistentIdentifier) throws -> Workout? {
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.persistentModelID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

#Preview(traits: .sampleData) {
    HistoryView()
}
