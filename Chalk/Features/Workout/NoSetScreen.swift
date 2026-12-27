import ChalkCore
import SwiftUI

/// Shown when there is no set to do: nothing has been added yet, or everything is done.
struct NoSetScreen: View {
    let editor: WorkoutEditor
    let actions: WorkoutActions

    @Environment(RestTimer.self) private var restTimer
    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        let last = editor.lastCompletedSet?.exercise
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 16) {
                    if restTimer.interval != nil { RestTimerBar() }
                    Spacer(minLength: 0)
                    if editor.canFinish {
                        CompletionMark(isDrawn: true)
                        Text("All Sets Done").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Text("^[\(editor.workout.completedSets.count) set](inflect: true) in this workout.")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Add your first exercise to start logging sets.")
                            .font(.title2.bold())
                            .padding(.horizontal, 24)
                    }
                    if let last, editor.asksIfSteady(last) {
                        SteadyQuestion(answer: editor.steady[last.id]) { editor.setSteady($0, for: last) }
                            .padding(14)
                            .background(.fill.quaternary, in: .rect(cornerRadius: 18))
                    }
                    Spacer(minLength: 0)
                    VStack(spacing: 10) {
                        if editor.canFinish {
                            wide("Finish Workout", isProminent: true, action: actions.finish)
                            if let last {
                                let name = library.definition(for: last).name
                                wide("Add Set to \(name)", systemImage: "plus") { editor.addSet(to: last) }
                            }
                        }
                        wide("Add Exercises", systemImage: "plus", isProminent: !editor.canFinish) {
                            actions.show(.addExercises)
                        }
                        if !editor.canFinish && editor.workout.orderedExercises.isEmpty {
                            Button("Discard Workout", role: .destructive, action: actions.discard)
                                .frame(minHeight: 44)
                        }
                    }
                    HStack {
                        Spacer()
                        UpNextButton { actions.show(.upNext) }
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: 600, minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder
    private func wide(
        _ title: LocalizedStringKey, systemImage: String? = nil, isProminent: Bool = false, action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        if isProminent { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }
}
