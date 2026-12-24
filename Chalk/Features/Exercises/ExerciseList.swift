import ChalkCore
import SwiftData
import SwiftUI

/// The searchable, filterable list shared by the Exercises tab and the picker.
///
/// Filtering happens in `body`, which runs again only when the filter, the recent exercises or the library change.
/// Callers should keep faster-changing state, such as a selection, out of the view that creates this one.
struct ExerciseList<Row: View>: View {
    @Binding var filter: ExerciseFilter
    /// Off in the picker, where hiding an exercise that is already picked would make it impossible to unpick.
    var allowsHiding = true
    /// Called with the search text when nothing was found and the user wants to add it.
    let onCreate: (String) -> Void
    @ViewBuilder let row: (ExerciseDefinition) -> Row

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.modelContext) private var context
    @State private var recentIDs: [String] = []
    @State private var error: (any Error)?

    var body: some View {
        let sections = ExerciseSection.sections(for: filter, in: library, recentIDs: recentIDs)
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.entries) { entry in
                        row(entry.exercise)
                            .modifier(ExerciseRowActions(
                                exerciseID: entry.exercise.id, allowsHiding: allowsHiding, error: $error))
                    }
                } header: {
                    ExerciseSectionHeader(kind: section.id, count: section.entries.count)
                }
                .exerciseIndexLabel(section.id)
            }
        }
        .listStyle(.plain)
        .overlay {
            if sections.isEmpty { ExerciseListEmptyState(filter: $filter, onCreate: onCreate) }
        }
        .exerciseTopBar { ExerciseFilterBar(filter: $filter) }
        // Always visible, because searching is the main way to find one of 900 exercises.
        .searchable(
            text: $filter.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Exercises")
        .autocorrectionDisabled()
        .scrollDismissesKeyboard(.immediately)
        .onAppear(perform: loadRecent)
        .errorAlert($error)
    }

    private func loadRecent() {
        do {
            let ids = try WorkoutHistory(context: context).recentExerciseIDs()
            if ids != recentIDs { recentIDs = ids }
        } catch {
            self.error = error
        }
    }
}

private struct ExerciseSectionHeader: View {
    let kind: ExerciseSection.Kind
    let count: Int

    var body: some View {
        switch kind {
        case .recent: Text("Recently Used")
        case .favorites: Text("Favorites")
        case .results: Text("^[\(count) Result](inflect: true)")
        case .letter(let letter): Text(letter)
        }
    }
}

private struct ExerciseListEmptyState: View {
    @Binding var filter: ExerciseFilter
    let onCreate: (String) -> Void

    var body: some View {
        ContentUnavailableView {
            if filter.isSearching {
                Label("No Results for “\(filter.trimmedQuery)”", systemImage: "magnifyingglass")
            } else if filter.favoritesOnly && filter.muscle == nil && filter.equipment == nil {
                Label("No Favorites", systemImage: "heart")
            } else {
                Label("No Matching Exercises", systemImage: "line.3.horizontal.decrease.circle")
            }
        } description: {
            if filter.isSearching && !filter.hasFilters {
                Text("Check the spelling, or add it as your own exercise.")
            } else if filter.isSearching {
                Text("Your filters may be hiding it.")
            } else if filter.favoritesOnly && filter.muscle == nil && filter.equipment == nil {
                Text("Swipe right on an exercise to add it to your favorites.")
            } else {
                Text("No exercise fits all of these filters.")
            }
        } actions: {
            if filter.hasFilters {
                Button("Clear Filters") { filter.clearFilters() }
            }
            if filter.isSearching {
                Button("Create “\(filter.trimmedQuery)”") { onCreate(filter.trimmedQuery) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
    }
}

/// Favourite and hide, as swipe actions and in the context menu.
private struct ExerciseRowActions: ViewModifier {
    let exerciseID: String
    let allowsHiding: Bool
    @Binding var error: (any Error)?

    @Environment(ExerciseLibrary.self) private var library

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) { favoriteButton.tint(.pink) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if allowsHiding { hideButton.tint(.gray) }
            }
            .contextMenu {
                favoriteButton
                if allowsHiding { hideButton }
            }
    }

    private var favoriteButton: some View {
        let isFavorite = library.isFavorite(exerciseID)
        return Button(
            isFavorite ? "Remove Favorite" : "Favorite", systemImage: isFavorite ? "heart.slash" : "heart"
        ) {
            perform { try library.setFavorite(!isFavorite, for: exerciseID) }
        }
    }

    private var hideButton: some View {
        Button("Hide", systemImage: "eye.slash") {
            perform { try library.setHidden(true, for: exerciseID) }
        }
    }

    private func perform(_ change: () throws -> Void) {
        do { try withAnimation { try change() } } catch { self.error = error }
    }
}

private extension View {
    /// Pins a bar below the navigation bar.
    @ViewBuilder
    func exerciseTopBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top, spacing: 0, content: bar)
        } else {
            // Reaching upwards would cover the title.
            safeAreaInset(edge: .top, spacing: 0) { bar().background(.bar, ignoresSafeAreaEdges: .horizontal) }
        }
    }

    /// Adds the section to the index along the edge of the list, where the system has one.
    @ViewBuilder
    func exerciseIndexLabel(_ kind: ExerciseSection.Kind) -> some View {
        if #available(iOS 26, *) {
            if case .letter(let letter) = kind {
                sectionIndexLabel(Text(letter))
            } else {
                self
            }
        } else {
            self
        }
    }
}
