import SwiftUI
import WatchKit

/// The active workout: controls on the left, the current set in the middle, measurements on the right.
struct WorkoutView: View {
    enum Page: String { case controls, set, metrics }

    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var page = Page.initial

    var body: some View {
        Group {
            if isLuminanceReduced {
                AlwaysOnView()
            } else {
                TabView(selection: $page) {
                    ControlsView { page = .set }.tag(Page.controls)
                    SetView().tag(Page.set)
                    MetricsView().tag(Page.metrics)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        // Next to the clock. A navigation bar would take a quarter of a small screen.
        .overlay(alignment: .topLeading) {
            GeometryReader { proxy in
                // The other pages scroll underneath and show the same themselves.
                StatusLabel()
                    .opacity(page == .set || isLuminanceReduced ? 1 : 0)
                    .accessibilityHidden(page != .set)
                    .font(.callout)
                    .padding(.leading, 24)
                    .frame(height: 20)
                    .offset(y: -proxy.safeAreaInsets.top / 2 - 10)
            }
        }
    }
}

extension WorkoutView.Page {
    fileprivate static var initial: Self {
        #if DEBUG
        UserDefaults.standard.string(forKey: "page").flatMap(Self.init) ?? .set
        #else
        .set
        #endif
    }
}

/// Elapsed time, or the number of changes the phone has not received.
private struct StatusLabel: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let waiting = model.waitingChangeCount
        if waiting > 0, model.isWaitingForPhone {
            Label("\(waiting)", systemImage: "iphone.slash")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
                .accessibilityLabel("^[\(waiting) change](inflect: true) waiting for iPhone")
        } else if let workout = model.workout {
            Text(timerInterval: workout.startedAt...Date.distantFuture, countsDown: false)
                .monospacedDigit()
                .foregroundStyle(.tint)
                .accessibilityLabel("Elapsed time")
        }
    }
}
