import ChalkCore
import SwiftData
import SwiftUI

/// Takes the place of the workout once it is finished.
struct WorkoutSummaryView: View {
    let summary: FinishedWorkoutSummary
    let onView: () -> Void
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.workoutCovers) private var covers
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false
    @State private var isShowingMuscles = false

    var body: some View {
        let shows = isRevealed || reduceMotion
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                SummaryHeader(summary: summary, shows: shows, onView: onView)
                Group {
                    if !summary.records.isEmpty { records(shows) }
                    if !summary.muscles.loads.isEmpty {
                        MuscleSummaryCard(summary: summary.muscles, showsProgress: false) { isShowingMuscles = true }
                            .padding(16)
                            .background(.fill.quaternary, in: .rect(cornerRadius: 24))
                    }
                    next
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 20)
        }
        .ignoresSafeArea(edges: .top)
        .plainTopEdge()
        // Stays behind the status bar, whose text is white, when the header has scrolled away.
        .overlay(alignment: .top) {
            (summary.saveError == nil ? Brand.cobalt : Brand.night).frame(height: 0).ignoresSafeArea(edges: .top)
        }
        .bottomBar {
            Button(action: onDone) {
                Text("Done").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isShowingMuscles) { MuscleSheet(summary: summary.muscles, showsProgress: false) }
        // Never celebrates a workout that is not stored.
        .sensoryFeedback(.success, trigger: isRevealed) { _, new in new && summary.saveError == nil }
        .task {
            // The first layout has to be on screen before anything can animate from it.
            try? await Task.sleep(for: .milliseconds(120))
            isRevealed = true
        }
    }

    private func records(_ shows: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("New Records").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Array(summary.records.enumerated()), id: \.element.id) { index, record in
                if index > 0 { Divider().padding(.leading, 64) }
                RecordRow(record: record, shows: shows, delay: 0.45 + 0.08 * Double(min(index, 5)))
            }
        }
    }

    /// What the routine or plan has for next time.
    @ViewBuilder private var next: some View {
        if let routine = try? PlanStore(context: context).upNext(), !routine.wasDeleted {
            let exercises = routine.orderedExercises
            HStack(spacing: 12) {
                CoverView(cover: covers.cover(routineID: routine.id, exerciseIDs: exercises.map(\.exerciseID)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Next: \(routine.name)").font(.headline)
                    Text(exercises.map { library.definition(for: $0.exerciseID)?.name ?? $0.exerciseName }
                        .formatted(.list(type: .and, width: .narrow)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The totals, on cobalt up to the top of the screen.
private struct SummaryHeader: View {
    let summary: FinishedWorkoutSummary
    let shows: Bool
    let onView: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                if summary.saveError == nil {
                    CompletionMark(isDrawn: shows, fill: .white, check: Brand.cobalt)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 44)).accessibilityHidden(true)
                }
                Spacer()
                if summary.saveError == nil {
                    Button(action: onView) {
                        Text("View Workout")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(.white.opacity(0.18), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                if let saveError = summary.saveError {
                    Text(saveError.localizedDescription).font(.headline)
                } else {
                    Text("Workout Saved").font(.headline).foregroundStyle(Brand.paleLilac)
                }
                Text(summary.title.isEmpty ? String(localized: "Workout") : summary.title)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            layout {
                SummaryFigure(
                    name: "time", value: summary.duration.workoutLength, start: TimeInterval(0).workoutLength,
                    shows: shows)
                SummaryFigure(
                    name: summary.setCount == 1 ? "set" : "sets", value: summary.setCount.formatted(),
                    start: 0.formatted(), shows: shows)
                if summary.volumeKilograms > 0 {
                    SummaryFigure(
                        name: "\(settings.weightUnit.symbol) lifted",
                        value: settings.weightUnit.value(fromKilograms: summary.volumeKilograms)
                            .formatted(.number.precision(.fractionLength(0))),
                        start: 0.formatted(), shows: shows)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.bottom, 30)
        .safeAreaPadding(.top)
        .padding(.top, 64)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(
            summary.saveError == nil ? Brand.cobalt : Brand.night,
            in: .rect(bottomLeadingRadius: 40, bottomTrailingRadius: 40))
    }
}

/// One total, which rolls up from zero.
private struct SummaryFigure: View {
    let name: LocalizedStringKey
    let value: String
    let start: String
    let shows: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(shows ? value : start)
                .font(.title.bold())
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .animation(Motion.number.delay(0.1), value: shows)
                // VoiceOver reads the total, even while zero is showing.
                .accessibilityLabel(value)
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Brand.paleLilac)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct RecordRow: View {
    let record: FinishedWorkoutSummary.ExerciseRecord
    let shows: Bool
    let delay: Double

    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 12) {
            ExerciseTile(exerciseID: record.exerciseID)
            VStack(alignment: .leading, spacing: 1) {
                Text(record.exerciseName).font(.headline)
                Text(WorkoutRecordBook.names(of: record.kinds)).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "trophy.fill")
                .foregroundStyle(.orange)
                .scaleEffect(shows ? 1 : 0.4)
                .opacity(shows ? 1 : 0)
                .animation(.spring(duration: 0.4, bounce: 0.4).delay(delay), value: shows)
                .accessibilityHidden(true)
            if let kind = record.kinds.first {
                Text(Quantity(kind: kind.quantity, weightUnit: settings.weightUnit).string(record.value))
                    .font(.headline)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    /// Without the shade the system draws below the status bar, which would dim the header.
    @ViewBuilder
    func plainTopEdge() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
    }
}
