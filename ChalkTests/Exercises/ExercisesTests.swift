import ChalkCore
import Foundation
import SwiftData
import Testing
import UIKit
@testable import Chalk

@MainActor @Suite struct ExercisesTests {
    let container: ModelContainer
    let library: ExerciseLibrary
    let bench = "Barbell_Bench_Press_-_Medium_Grip"

    init() throws {
        container = try ChalkStore.inMemory()
        library = try ExerciseLibrary(context: container.mainContext)
    }

    private func sections(_ filter: ExerciseFilter = .init(), recent: [String] = []) -> [ExerciseSection] {
        ExerciseSection.sections(for: filter, in: library, recentIDs: recent)
    }

    @Test func recentAndFavoritesComeBeforeLetters() throws {
        try library.setFavorite(true, for: "Pullups")
        let result = sections(recent: ["Barbell_Squat", "deleted", bench])
        #expect(result.prefix(4).map(\.id) == [.recent, .favorites, .letter("#"), .letter("A")])
        #expect(result[0].entries.map(\.exercise.id) == ["Barbell_Squat", bench])
        #expect(result[1].entries.map(\.exercise.id) == ["Pullups"])
        #expect(result.dropFirst(2).reduce(0) { $0 + $1.entries.count } == ExerciseCatalog.bundled.exercises.count)
        let ids = result.flatMap(\.entries).map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func filtersCombineAndClearKeepsTheSearch() throws {
        var filter = ExerciseFilter(query: "press", muscle: .chest, equipment: .dumbbell)
        let found = sections(filter).flatMap(\.entries).map(\.exercise)
        #expect(!found.isEmpty)
        #expect(found.allSatisfy { $0.primaryMuscles.contains(.chest) && $0.equipment == .dumbbell })
        filter.favoritesOnly = true
        #expect(sections(filter).isEmpty)
        filter.clearFilters()
        #expect(filter == ExerciseFilter(query: "press"))
    }

    @Test func searchRanksKnownThenLeadingMatches() throws {
        try library.setFavorite(true, for: "Front_Barbell_Squat")
        let found = try #require(sections(.init(query: "barbell squat"), recent: ["Barbell_Squat"]).first)
        #expect(found.id == .results)
        #expect(Set(found.entries.prefix(2).map(\.exercise.id)) == ["Barbell_Squat", "Front_Barbell_Squat"])
        #expect(found.entries[2].exercise.name.lowercased().hasPrefix("barbell squat"))
    }

    @Test(arguments: ["pull-up", "pullup", "pull up", "PULL  UP"])
    func hyphensAndSpacesAreInterchangeable(query: String) {
        let names = Set(sections(.init(query: query)).flatMap(\.entries).map(\.exercise.name))
        #expect(names.isSuperset(of: ["Pullups", "Scapular Pull-Up"]))
    }

    @Test func hyphenatedWordStaysTogether() {
        let found = sections(.init(query: "t-bar")).flatMap(\.entries).map(\.exercise)
        #expect(found.contains { $0.name == "Lying T-Bar Row" })
        #expect(found.allSatisfy { $0.allNames.contains { $0.localizedStandardContains("t-bar") } })
    }

    @Test func leadingMatchesIgnoreHyphens() throws {
        let names = try #require(sections(.init(query: "push up")).first).entries.map(\.exercise.name)
        let leading = try #require(names.firstIndex(of: "Push-Up Wide"))
        #expect(leading < (try #require(names.firstIndex(of: "Clock Push-Up"))))
    }

    @Test(arguments: ["nordic curl", "nordic hamstring"])
    func alternateNamesAreFound(query: String) {
        #expect(sections(.init(query: query)).flatMap(\.entries).contains { $0.exercise.id == "Floor_Glute-Ham_Raise" })
    }

    @Test func namesAreNotMixed() {
        let found = sections(.init(query: "nordic raise")).flatMap(\.entries)
        #expect(!found.contains { $0.exercise.id == "Floor_Glute-Ham_Raise" })
    }

    @Test(arguments: ["side plank", "side-plank"])
    func alternateNamesCanLead(query: String) throws {
        let names = try #require(sections(.init(query: query)).first).entries.map(\.exercise.name)
        let leading = try #require(names.firstIndex(of: "Side Bridge"))
        #expect(leading < (try #require(names.firstIndex(of: "Push Up to Side Plank"))))
    }

    @Test func loneHyphenIsNotASearch() {
        #expect(!ExerciseFilter(query: " - ").isSearching)
        #expect(sections(.init(query: "-")).first?.id == .letter("#"))
    }

    @Test func hiddenExercisesLeaveEverySection() throws {
        try library.setFavorite(true, for: bench)
        try library.setHidden(true, for: bench)
        #expect(!sections(recent: [bench]).flatMap(\.entries).contains { $0.exercise.id == bench })
    }

    @Test(arguments: [("Ätest", "A"), ("squat", "S"), ("90/90", "#"), ("", "#")])
    func indexLetter(name: String, expected: String) {
        #expect(ExerciseSection.indexLetter(of: name) == expected)
    }

    @Test func recentExercisesHaveNoRepeats() throws {
        try SampleData.fill(container.mainContext)
        let history = WorkoutHistory(context: container.mainContext)
        #expect(try history.recentExerciseIDs() == [
            "Barbell_Squat", "Standing_Military_Press", "Barbell_Deadlift", bench, "Bent_Over_Barbell_Row",
        ])
        #expect(try history.recentExerciseIDs(limit: 2).count == 2)
    }

    @Test func draftValidatesAndFindsDuplicates() throws {
        #expect(!ExerciseDraft(name: "  \n").isValid)
        #expect(ExerciseDraft(name: "  ").duplicate(in: library) == nil)
        #expect(ExerciseDraft(name: " barbell SQUAT ").duplicate(in: library)?.id == "Barbell_Squat")
        let saved = try library.saveCustom(ExerciseDraft(name: "Chalk Test Lift").definition)
        #expect(ExerciseDraft(editing: saved).duplicate(in: library) == nil)
        #expect(ExerciseDraft(name: "chalk test lift").duplicate(in: library)?.id == saved.id)
    }

    @Test func draftRoundTripsThroughTheLibrary() throws {
        var draft = ExerciseDraft(name: "Sled Push")
        draft.primaryMuscles = [.quadriceps, .glutes]
        draft.secondaryMuscles = [.glutes, .calves]
        draft.tracking = .distanceAndDuration
        draft.equipment = .other
        draft.instructions = "Load it.\n\nPush it.\n"
        let saved = try library.saveCustom(draft.definition)
        #expect(saved.primaryMuscles == [.quadriceps, .glutes])
        #expect(saved.secondaryMuscles == [.calves])
        #expect(saved.tracking == .distanceAndDuration)
        #expect(saved.steps == ["Load it.", "Push it."])
        var edit = ExerciseDraft(editing: saved)
        edit.name = "Heavy Sled Push"
        #expect(try library.saveCustom(edit.definition).id == saved.id)
    }

    @Test func pickOrderIsKept() {
        let picks = ExercisePickOrder()
        ["a", "b", "c"].forEach(picks.toggle)
        picks.toggle("a")
        #expect(picks.ids == ["b", "c"])
        #expect(picks.position(of: "c") == 2)
        picks.toggle("a")
        picks.keep { $0 != "b" }
        #expect(picks.ids == ["c", "a"])
    }

    @Test(arguments: Equipment.allCases)
    func equipmentSymbolExists(equipment: Equipment) {
        #expect(UIImage(systemName: equipment.exerciseSymbol) != nil)
    }
}
