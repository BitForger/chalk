import ChalkCore
import SwiftUI

/// How to do an exercise: the figure moving from start to end and back. A tap pauses it.
/// With Reduce Motion on, the two positions are shown next to each other instead.
struct ExerciseFigureView: View {
    let figure: ExerciseFigure
    /// The exercise, for VoiceOver.
    let name: String
    var colors = FigureColors()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            StillFigures(figure: figure, colors: colors)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("How to do \(name)"))
                .accessibilityAddTraits(.isImage)
        } else {
            MovingFigure(figure: figure, name: name, colors: colors).frame(height: 180)
        }
    }
}

/// The figure moving from start to end and back. A tap pauses it, or starts it.
struct MovingFigure: View {
    let figure: ExerciseFigure
    /// The exercise, for VoiceOver.
    let name: String
    let colors: FigureColors
    /// What is shown until it moves for the first time.
    private let still: Double?

    @Environment(\.scenePhase) private var scenePhase
    @State private var isPaused: Bool
    @State private var hasMoved = false
    @State private var isOnScreen = false
    @State private var clock = MovementClock()

    /// - Parameter still: Waits for a tap, and shows this moment of the movement until then.
    init(figure: ExerciseFigure, name: String, colors: FigureColors = FigureColors(), still: Double? = nil) {
        self.figure = figure
        self.name = name
        self.colors = colors
        self.still = still
        _isPaused = State(initialValue: still != nil)
    }

    var body: some View {
        let isRunning = !isPaused && isOnScreen && scenePhase == .active
        Button {
            isPaused.toggle()
            hasMoved = true
        } label: {
            // Smooth enough for a slow movement, without drawing 120 times a second.
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !isRunning)) { timeline in
                let moment = FigureMovement.progress(after: clock.seconds(at: timeline.date))
                FigureCanvas(figure: figure, progress: hasMoved ? moment : still ?? moment, colors: colors)
            }
            .overlay(alignment: .bottomTrailing) {
                if isPaused {
                    Image(systemName: "play.fill").foregroundStyle(colors.body.opacity(0.6))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("How to do \(name)"))
        .accessibilityValue(isPaused ? Text("Paused") : Text("Moving"))
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
        .onChange(of: isRunning, initial: true) { clock.setRunning(isRunning) }
    }
}

/// Counts only the time the figure has been moving, so that it goes on from where it stopped.
private struct MovementClock {
    private var counted: TimeInterval = 0
    private var runningSince: Date?

    func seconds(at date: Date) -> TimeInterval {
        counted + max(0, runningSince.map { date.timeIntervalSince($0) } ?? 0)
    }

    mutating func setRunning(_ running: Bool) {
        let now = Date.now
        counted = seconds(at: now)
        runningSince = running ? now : nil
    }
}

private struct StillFigures: View {
    let figure: ExerciseFigure
    let colors: FigureColors

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Captions at the largest sizes need the whole width.
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            still(0, caption: Text("Start"), height: isStacked ? 160 : 190)
            still(1, caption: Text("End"), height: isStacked ? 160 : 190)
        }
    }

    private func still(_ progress: Double, caption: Text, height: CGFloat) -> some View {
        VStack(spacing: 4) {
            FigureCanvas(figure: figure, progress: progress, colors: colors).frame(height: height)
            caption.font(.caption).foregroundStyle(colors.body)
        }
    }
}

#Preview {
    List {
        if let figure = FigureLibrary.figure(for: "Barbell_Squat") {
            ExerciseFigureView(figure: figure, name: "Barbell Squat")
        }
    }
}
