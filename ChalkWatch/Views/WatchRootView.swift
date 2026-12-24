import SwiftUI

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Group {
            if model.workout == nil {
                ContentUnavailableView(
                    "No Workout", systemImage: "dumbbell",
                    description: Text("Start a workout on your iPhone."))
            } else if let ending = model.ending {
                EndingView(isDiscarding: ending.action == .discard, isWaitingForPhone: model.isWaitingForPhone)
            } else {
                WorkoutView()
            }
        }
        .alert(
            "Check Your iPhone",
            isPresented: Binding(get: { model.failureMessage != nil }, set: { if !$0 { model.failureMessage = nil } }),
            presenting: model.failureMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}

/// Shown until the phone confirms that the workout is over.
struct EndingView: View {
    let isDiscarding: Bool
    let isWaitingForPhone: Bool

    var body: some View {
        if isWaitingForPhone {
            ContentUnavailableView(
                isDiscarding ? "Discarding" : "Finishing", systemImage: "iphone.slash",
                description: Text("Waiting for your iPhone. This is saved and will be sent when it is nearby."))
        } else {
            ProgressView(isDiscarding ? "Discarding" : "Finishing")
        }
    }
}
