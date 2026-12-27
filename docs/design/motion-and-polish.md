# Motion and polish

Design for the UI polish pass on branch `ui/motion-polish`. It covers the feel of starting and finishing a workout first, then logging sets, then the rest of the app.

Read `CLAUDE.md` before you start. Its rules win over anything here.

**How sure this is.** All four phases are built, and the code blocks below match what was built. Phase 4 says itself how it was tested. Phases 1 to 3 were run on simulators: iPhone on iOS 18.6 and 27.3, and iPad on iOS 27.0 (start, rest card and calendar only). Nothing has run on a real device, and haptics cannot be felt on a simulator. The fallback in 1.2 was not needed: ten discards and ten finishes in a row on iOS 18.6 neither crashed nor left the old screen behind. *How the app feels now* describes the app before this work.

**What has changed since.** The Workout tab is gone. A workout now opens over the tabs from Home, one set at a time, and the bar above the tabs leads back to it. The timings, haptics and rules here still hold; read "the Workout tab" as "the running workout". The screens and code blocks for the workout list, the rest card, the summary and the Home calendar describe the app before that.

## How the app feels now

The layout is good: clear hierarchy, system controls, fast logging. What is missing is continuity. Frame-by-frame recordings of the current build show that most state changes happen in a single frame:

| Moment | Now |
|---|---|
| Start a workout | The whole screen is replaced in one frame. No haptic |
| Finish | The question fades out, the old screen sits still for about 0.3 s, then the summary replaces it in one frame. No haptic |
| Done, Discard | One-frame replacement |
| Tick a set | The tick fades in over about 0.2 s, with a success haptic. Good |
| Rest timer appears, or is skipped | The bar appears or disappears in one frame, and the list jumps with it |
| Add Set | The row appears in one frame and everything below jumps |
| New record | The banner slides in with a heavy haptic. Good |
| Exercise picker | The add bar appears in one frame |
| Home calendar, change month | One-frame replacement, although the arrows suggest a direction |
| Progress chart, change range | One-frame replacement |
| End of onboarding | Cobalt to a white screen in one frame |

Two things are visibly off as well. The rest timer bar runs edge to edge, and the area around the tab bar turns white behind it while the rest of the screen is grey. The summary is a plain table with no sense of having finished something.

## Rules for all motion

1. **Save first, animate after.** The model changes and saves synchronously. Animation only draws the result. No `Task.sleep`, completion handler or disabled button may stand between a tap and a saved set.
2. **Never animate a screen or row whose model was just deleted.** Animating the deletion of a set in the prototype redrew the deleted row during the animation: its suggested reps changed to "–". That is the redraw that `CLAUDE.md` says can crash iOS 18.
3. **What arrives may move. What leaves on the Workout tab goes at once.** This follows from rule 2 and also keeps things quick.
4. **Reduce Motion** replaces movement with a short fade, or with no animation where rows would slide. Haptics stay.
5. **Short.** Rows 0.28 s, screens about 0.4 s. Only the summary, where nobody is waiting to log, takes about a second, and Done works from its first frame.
6. **No cheering.** `BRAND.md` says not to cheer at every tap. No confetti. The logo is not used as decoration.

## Phase 1: starting and finishing

### 1.1 Shared timings

New file `Chalk/Shared/Motion.swift` (*prototyped*). Folders are synchronized, so no project file change is needed.

```swift
import SwiftUI

/// The app's few animations, so that the same kind of change always moves the same way.
enum Motion {
    /// One screen taking the place of another.
    static let screen = Animation.spring(duration: 0.42, bounce: 0.12)
    /// Rows and bars making room for each other.
    static let row = Animation.snappy(duration: 0.28)
    /// Numbers rolling to a new value.
    static let number = Animation.snappy(duration: 0.4)
    /// What is left of all of them with Reduce Motion on.
    static let fade = Animation.easeInOut(duration: 0.2)
}

extension AnyTransition {
    /// For the screens of the Workout tab. The old one leaves at once, never animated: it may show a workout
    /// that was just deleted, and drawing that again can crash iOS 18.
    static func screen(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(
            insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 32)),
            removal: .identity)
    }
}
```

`.spring(duration:bounce:)`, `.snappy(duration:)`, `.numericText()` and `.symbolEffect(.replace)` all exist on iOS 17, so nothing in phases 1 to 3 needs `#available`.

### 1.2 Screens of the Workout tab arrive instead of appearing

**Sees and feels.** Tap Start: a firm tap in the hand, and the workout rises 32 points into place while it fades in. Finish, Done and Discard use the same movement for the screen that arrives. The old screen is gone at once.

**File.** `Chalk/Features/Workout/WorkoutTabView.swift` (*prototyped*). Replace the content of the `NavigationStack` and add the haptic and `stage`:

```swift
@Environment(\.accessibilityReduceMotion) private var reduceMotion

NavigationStack {
    ZStack {
        // Shows while the next screen fades in.
        Color(.systemGroupedBackground).ignoresSafeArea()
        if let workout = app.session.active {
            ActiveWorkoutView(
                workout: workout, app: app, onFinish: { summary = $0 }, onDiscardError: { discardError = $0 })
                .id(workout.id)
                .transition(.screen(reduceMotion: reduceMotion))
        } else if let summary {
            // Not a sheet: iOS 27 drops one that opens while the question that ended the workout is closing.
            WorkoutSummaryView(summary: summary) { self.summary = nil }
                .transition(.screen(reduceMotion: reduceMotion))
        } else {
            WorkoutStartView(discardError: discardError, onStartEmpty: startEmpty, onStartRoutine: start)
                .transition(.screen(reduceMotion: reduceMotion))
        }
    }
    .animation(reduceMotion ? Motion.fade : Motion.screen, value: stage)
}
// next to the existing .onChange, before .errorAlert($error):
.sensoryFeedback(.impact(weight: .medium), trigger: app.session.active?.id) { $0 == nil && $1 != nil }
```

```swift
private enum Stage: Equatable { case start, active(UUID), summary(UUID) }

private var stage: Stage {
    if let workout = app.session.active { return .active(workout.id) }
    return summary.map { .summary($0.id) } ?? .start
}
```

**Pitfalls**

- Keep `removal: .identity`. A symmetric `.opacity` would keep `ActiveWorkoutView` on screen with a deleted workout after Discard, and with deleted sets after Finish.
- Drive it with `.animation(_:value: stage)`, not `withAnimation` around the store calls. The watch and History can also start or end a workout.
- The navigation bar switches at once and is not part of the transition. That is fine.
- "Repeat Workout" in History starts the workout and then switches tabs. If the Workout tab has never been opened, no haptic plays. Accept that.
- On Discard the action already runs after the question has closed. Leave the confirmation code alone.

**Reduce Motion.** A 0.2 s fade without movement.

**Verify.** Start from the button, a routine row, the routine sheet and History's Repeat. Finish with and without unfinished sets. Discard. On iOS 18, start Workout A, tick two sets and discard, ten times in a row, then do the same with Finish. If iOS 18 crashes or the old screen lingers, pass `nil` to `.animation` there with `if #available(iOS 26, *)` and report it.

### 1.3 The summary confirms and adds up

**Sees and feels.** The screen rises. A circle in the accent color grows in and a checkmark draws itself inside, with a success haptic. Duration, sets and volume roll up from zero. If records were broken, their trophies pop in one after another. All done in about a second. Done can be tapped from the start.

**Files.** New `Chalk/Features/Workout/CompletionMark.swift` (*prototyped*):

```swift
import SwiftUI

/// A checkmark that draws itself once, when a workout has been saved.
struct CompletionMark: View {
    let isDrawn: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var size = 72

    var body: some View {
        let diameter = min(size, 120)
        ZStack {
            Circle()
                .fill(.tint)
                .scaleEffect(isDrawn ? 1 : 0.6)
                .opacity(isDrawn ? 1 : 0)
                .animation(.spring(duration: 0.45, bounce: 0.3), value: isDrawn)
            Checkmark()
                .trim(from: 0, to: isDrawn ? 1 : 0)
                .stroke(
                    Color(.systemBackground),
                    style: StrokeStyle(lineWidth: diameter / 12, lineCap: .round, lineJoin: .round))
                .animation(.easeOut(duration: 0.3).delay(0.2), value: isDrawn)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

nonisolated private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * 0.29, y: rect.height * 0.52))
        path.addLine(to: CGPoint(x: rect.width * 0.44, y: rect.height * 0.67))
        path.addLine(to: CGPoint(x: rect.width * 0.72, y: rect.height * 0.36))
        return path
    }
}
```

Replace `Chalk/Features/Workout/WorkoutSummaryView.swift` with (*prototyped*):

```swift
import ChalkCore
import SwiftUI

/// Takes the place of the workout once it is finished.
struct WorkoutSummaryView: View {
    let summary: FinishedWorkoutSummary
    let onDone: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false

    var body: some View {
        let shows = isRevealed || reduceMotion
        List {
            if summary.saveError == nil {
                Section {
                    VStack(spacing: 12) {
                        CompletionMark(isDrawn: shows)
                        Text("Workout Saved").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            Section {
                SummaryFigure(name: "Duration", value: summary.duration.workoutLength, start: TimeInterval(0).workoutLength, shows: shows)
                SummaryFigure(name: "Sets", value: summary.setCount.formatted(), start: 0.formatted(), shows: shows)
                if summary.volumeKilograms > 0 {
                    SummaryFigure(
                        name: "Volume", value: settings.weightUnit.volume(fromKilograms: summary.volumeKilograms),
                        start: settings.weightUnit.volume(fromKilograms: 0), shows: shows)
                }
            } footer: {
                if let saveError = summary.saveError {
                    Label(saveError.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            if !summary.records.isEmpty {
                Section("New Records") {
                    ForEach(Array(summary.records.enumerated()), id: \.element.id) { index, record in
                        Label {
                            VStack(alignment: .leading) {
                                Text(record.exerciseName)
                                Text(WorkoutRecordBook.names(of: record.kinds))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(.orange)
                                .scaleEffect(shows ? 1 : 0.4)
                                .opacity(shows ? 1 : 0)
                                .animation(
                                    .spring(duration: 0.4, bounce: 0.4).delay(0.45 + 0.08 * Double(min(index, 5))),
                                    value: shows)
                        }
                    }
                }
            }
        }
        .navigationTitle(summary.title.isEmpty ? String(localized: "Workout") : summary.title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
        }
        // Never celebrates a workout that is not stored.
        .sensoryFeedback(.success, trigger: isRevealed) { _, new in new && summary.saveError == nil }
        .task {
            // The first layout has to be on screen before anything can animate from it.
            try? await Task.sleep(for: .milliseconds(120))
            isRevealed = true
        }
    }
}

/// One total, which rolls up from zero.
private struct SummaryFigure: View {
    let name: LocalizedStringKey
    let value: String
    let start: String
    let shows: Bool

    var body: some View {
        LabeledContent(name) {
            Text(shows ? value : start)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(Motion.number.delay(0.1), value: shows)
                // VoiceOver reads the total, even while zero is showing.
                .accessibilityLabel(value)
        }
    }
}
```

**Pitfalls**

- The 120 ms wait is needed. Setting `isRevealed` straight away in `.task` put the finished state into the first layout, and nothing animated. It delays only the decoration.
- When `summary.saveError` is set there is no mark, no "Workout Saved" and no haptic, only the red message. Never celebrate a workout that is not stored.
- Keep the text "Workout Saved". `LiveWorkoutTests` looks for it.
- `.accessibilityLabel(value)` makes VoiceOver read the final number even while zero is showing.
- Rows stay in the list from the start and only their contents fade. Inserting rows would make the list jump.

**Reduce Motion.** `shows` is true from the first frame, so the mark, numbers and trophies are simply there. The haptic still plays.

**Verify.** Finish with no record, one record and several. Check dark mode and the largest text size. Check that a save error shows no mark, with a preview or a temporary summary that has `saveError` set. Tap Done immediately after the screen appears.

### 1.4 Brand guide

`BRAND.md`, section Motion, says "Nothing else in the brand moves." That is about the logo, but it reads as a ban. Change that sentence to: "The logo never moves again. Elsewhere in the app, motion is short and only shows what changed: see `docs/design/motion-and-polish.md`."

## Phase 2: logging sets

### 2.1 The rest timer becomes a card that slides in

**Sees and feels.** Tick a set and the rest card slides up from the tab bar while the list makes room. Skip, or the end of the rest, slides it away. It has the same margins and background as the exercise cards, and the white strip behind the tab bar is gone.

**Files** (*prototyped*)

`Chalk/Services/RestTimer/RestTimerBar.swift`, replacing the `.background` line at the end of the `VStack`:

```swift
.padding(12)
.background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
.padding(.vertical, 8)
.transition(.move(edge: .bottom).combined(with: .opacity))
```

`Chalk/Features/Workout/ActiveWorkoutView.swift`:

```swift
@Environment(RestTimer.self) private var restTimer
@Environment(\.accessibilityReduceMotion) private var reduceMotion

// in the VStack
if focus == nil {
    RestTimerBar()
        .padding(.horizontal, listMargin)
}

// on the VStack, before .onChange(of: focus)
.background(Color(.systemGroupedBackground), ignoresSafeAreaEdges: .all)
.animation(reduceMotion ? nil : Motion.row, value: restTimer.endDate == nil)

/// Where the list's cards start, so the rest card below lines up with them.
private var listMargin: CGFloat {
    if let sideMargin { return sideMargin }
    if #available(iOS 26, *), contentWidth < 414 { return 16 }
    return 20
}
```

The list's own margin is not always 16: it is 20 on iOS 18, and on iOS 26 and later on wider phones (430 points and up). A fixed 16 left the card 4 points wider than the rows there.

**Pitfalls**

- Keep the bar in the `VStack`. The comment there explains why a safe area inset is not used.
- The animation belongs on the outer `VStack`, not inside `RestTimerBar`. Otherwise the bar moves and the list still jumps.
- Do not use `focus` as an animation value. The keyboard brings its own animation.
- Ticking a set while the keyboard is open swaps the keyboard bar for the rest card. This was recorded and looks right.
- When the card leaves, the strip of list behind the tab bar fills in only at the end. This is barely visible. Leave it.

**Reduce Motion.** Appears and disappears at once, as today.

**Verify.** Tick, Skip, −15 until it ends, and let a short rest run out. Tick with the keyboard open. Then type in a field during a rest: the focused field must still scroll into view. Check iPad width and dark mode.

### 2.2 Ticking a set

**Sees and feels.** The circle turns into the filled checkmark with the system's symbol replacement. The existing success haptic stays.

**File.** `Chalk/Features/Workout/ActiveSetRow.swift` (*prototyped*):

```swift
@Environment(\.accessibilityReduceMotion) private var reduceMotion

// on the checkmark Image, after .foregroundStyle
.contentTransition(.symbolEffect(.replace))

private func toggle() {
    focus.wrappedValue = withAnimation(reduceMotion ? nil : Motion.row) { editor.toggle(set, in: exercise) }
}
```

**Pitfalls.** `withAnimation` runs its closure at once, so the set is saved before the first frame is drawn. Assign `focus` outside the closure, as shown. Do not add a second haptic.

**Verify.** Tick and untick quickly, and tick several sets in a row while the previous animation runs. Every tap must count. Tick an empty set: focus must still jump to its first field. Tick a record: the banner must still appear.

### 2.3 Adding a set

**Sees and feels.** The new row opens and the rows below slide down.

**File.** `Chalk/Features/Workout/ActiveExerciseSection.swift` (*prototyped*), with the same `reduceMotion` property:

```swift
Button("Add Set", systemImage: "plus") {
    withAnimation(reduceMotion ? nil : Motion.row) { editor.addSet(to: exercise) }
}
```

**Pitfalls.** Only additions. Do not wrap `editor.remove(set)` or `editor.remove(exercise)`: see rule 2. Exercises added from the picker are already in place behind the closing sheet and need nothing.

**Verify.** Add five sets quickly. Delete a set and an exercise on iOS 18 to confirm nothing changed there.

## Phase 3: the rest of the app

Each of these stands alone. Ordered by value.

### 3.1 Home calendar moves in the direction of the arrow

`Chalk/Features/Home/ActivityCalendarCard.swift` (*prototyped*):

```swift
@Environment(\.accessibilityReduceMotion) private var reduceMotion
@State private var isGoingBack = true

HStack(alignment: .top, spacing: 32) {
    ForEach(months) { month in
        ActivityMonthView(month: month, overview: overview)
            .transition(reduceMotion ? .opacity : .push(from: isGoingBack ? .leading : .trailing))
    }
}
.clipped()

private func showEarlier() { show(monthsAgo + 1) }
private func showLater() { show(monthsAgo - 1) }

private func show(_ new: Int) {
    isGoingBack = new > monthsAgo
    withAnimation(reduceMotion ? Motion.fade : Motion.row) { monthsAgo = new }
}
```

**Pitfalls.** Without `.clipped()` the months slide across the edges of the card. The card's height animates when a month has a different number of weeks.

**Verify.** Go back and forth quickly, including reversing direction. On iPad two or three months show at once and move together as one strip. This looks right, so `.opacity` is not used there.

### 3.2 Exercise picker

`Chalk/Features/Exercises/ExercisePicker.swift` (*prototyped*). The add bar slides up with the first pick, and each pick gives a light selection haptic.

```swift
// ExercisePicker
@Environment(\.accessibilityReduceMotion) private var reduceMotion

private func choose(_ id: String) {
    withAnimation(reduceMotion ? nil : Motion.row) { picks.toggle(id) }
    if !allowsMultipleSelection { finish() }
}

// ExercisePickBar
var body: some View {
    VStack(spacing: 0) {
        if !picks.ids.isEmpty {
            VStack { /* unchanged */ }
                .padding()
                .background(.bar)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
    .sensoryFeedback(.selection, trigger: picks.ids)
}
```

**Pitfall.** Do not put `.sensoryFeedback` on `ExercisePicker`. It would read `picks.ids`, so its body, and with it the list of 900 exercises, would run again on every pick. `ExerciseList` warns against exactly that. The haptic sits on a container in `ExercisePickBar` that is always there, so only the bar depends on the picks. Where only one exercise can be picked there is no bar, and so no haptic: the picker closes at once.

**Verify.** Pick and unpick quickly, with and without a search.

### 3.3 Home fills in softly

(*prototyped*) `Chalk/Features/Home/HomeView.swift`, on the `ZStack` before `.navigationTitle`:

```swift
.animation(Motion.fade, value: loader.value == nil)
```

`Chalk/Features/Home/ThisWeekCard.swift`, on the value in `WeekFigure`:

```swift
Text(value).font(.title2.bold())
    .contentTransition(.numericText())
    .animation(reduceMotion ? nil : Motion.number, value: value)
```

Add the `reduceMotion` property to `WeekFigure`. The second change is the quiet reward after a workout: Home reloads when it appears again, and this week's numbers roll to their new values instead of changing abruptly. Both were seen working.

**Verify.** Open Home, finish a workout, open Home again.

### 3.4 Progress chart

`Chalk/Features/Progress/ProgressChartSection.swift` (*prototyped*). The chart crossfades when the range or metric changes. The number above already has `.contentTransition(.numericText())`, but nothing animates it, so today it has no effect.

```swift
Text(quantity.string(shown.value))
    .font(.title.bold())
    .contentTransition(.numericText())
    // Rolls only for a new metric or range. While dragging, it has to keep up with the finger.
    .animation(reduceMotion ? nil : Motion.number, value: key)

let key = ChartKey(metric: metric, range: range)   // next to `shown`, above the VStack
ZStack {
    ProgressChart(/* unchanged */)
        .id(key)
        .transition(.opacity)
}
.animation(Motion.fade, value: key)
.frame(height: min(chartHeight, 340))   // and the rest as before

private struct ChartKey: Hashable {
    let metric: ExerciseMetric
    let range: ProgressRange
}
```

**Pitfalls.** The `ZStack` is needed: with the modifiers directly on the chart, nothing faded. Do not try to morph the line. It is one `LinePlot` for speed, and the points differ between ranges.

Animating the number on `shown.value` was tried: while dragging, the digits stayed blurred and behind the finger. That is why it follows `key`.

**Verify.** Change range and metric. Drag across the chart: the number must keep up with the finger.

### 3.5 End of onboarding

`Chalk/App/RootView.swift` (*prototyped*): cobalt fades away to reveal the app.

```swift
ZStack {                                 // was Group
    if settings.hasFinishedOnboarding {
        TabView(selection: $router.tab) { /* unchanged */ }
    } else {
        OnboardingView()
            .transition(.opacity)
            .zIndex(1)
    }
}
.animation(.easeInOut(duration: 0.35), value: settings.hasFinishedOnboarding)
```

**Pitfalls.** With `Group` it stayed a hard cut. This is the root of the app, so run the full UI tests. The status bar and back button change to light mode just before the fade starts. This was visible only frame by frame.

**Verify.** Launch with `-in-memory` but without `-skip-onboarding`. Finish it once with the last button and once with Skip. A normal launch must not fade.

## Phase 4: five improvements

The owner has asked for all five suggestions, S1 to S5. They are ordered by risk, lowest first. Build and check one at a time.

| Step | Was | Needs | Status |
|---|---|---|---|
| 4.1 Completed rows are tinted | S1 | Nothing | Built |
| 4.2 Finish stands out when every set is done | S4 | Nothing | Built |
| 4.3 Rest countdown above the keyboard | S2 | Nothing | Built |
| 4.4 View Workout on the summary | S5 | Nothing | Built |
| 4.5 A running workout on the other tabs | S3 | `RestCountdownLabel` from 4.3 | Built |

**How sure this is.** All five are built in the app, one at a time, and were run on simulators:

| Simulator | What was run |
|---|---|
| iPhone 17, iOS 27.3 | All tests, and the flows by hand |
| iPhone 16, iOS 18.6 | All tests, and the new screens by hand |
| iPad Pro 13-inch, iOS 27.0 | All UI tests, and the new screens by hand |

Dark mode and the largest text size were checked on iPhone with iOS 27.3, Reduce Motion there too, and dark mode in History on iPad. Not tried: iOS 26 (both the 26.0 bar and the system accessory on 26.1 and later), VoiceOver by ear, the watch, a workout that cannot be saved, an empty title in the bar, and a real device.

**Where the rest time shows.** There is always exactly one place, and it never overlaps another:

| Where the user is | Rest time is in |
|---|---|
| Workout tab, no field focused | The rest card, with its buttons (2.1) |
| Workout tab, typing | A line in the keyboard bar (4.3) |
| Any other tab | The running workout bar (4.5) |

Only the rest card can change or skip the rest. The other two are for reading.

**For every step**

- New user-facing text is a plain literal and lands in `Localizable.xcstrings` when Xcode builds. Keep that change to the file.
- Do not change `WorkoutSessionStore` or any model. Nothing here saves anything new.
- Run the checks in *Checking a phase* after each step.

### 4.1 Completed rows are tinted (S1)

**Sees and feels.** A ticked set gets a very light wash of the accent color across the whole row. Ticked sets that follow each other form one block, and the first white row is where the user was. Unticking takes the color away.

**Decisions**

- 8% of the accent color in light mode and 12% in dark mode. At 8% the wash is hard to see on a dark row, and 16% was too strong.
- Warm-ups are tinted like any other set.
- Only set rows. The exercise's header and Add Set stay plain, also when every set is done.

**Files.** Replace `Chalk/Features/Workout/SupersetRowBackground.swift`:

```swift
import SwiftUI

/// The usual row background, lightly tinted once a set is done, with a stripe down the side that ties the
/// exercises of a superset together.
struct SupersetRowBackground: View {
    let isGrouped: Bool
    var isCompleted = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay {
                // The light strength is hard to see on a dark row.
                Rectangle().fill(.tint).opacity(isCompleted ? (colorScheme == .dark ? 0.12 : 0.08) : 0)
            }
            .overlay(alignment: .leading) {
                if isGrouped { Rectangle().fill(.tint).frame(width: 4) }
            }
    }
}
```

`Chalk/Features/Workout/ActiveSetRow.swift`: a new input after `number`, and the background after `.id(set.id)` in `body`:

```swift
let isGrouped: Bool

.id(set.id)
.listRowBackground(SupersetRowBackground(isGrouped: isGrouped, isCompleted: set.isCompleted))
```

`Chalk/Features/Workout/ActiveExerciseSection.swift`: pass it to `ActiveSetRow`, after `number:`. Keep the section's own `.listRowBackground`, which still draws the header and Add Set.

```swift
isGrouped: superset != nil,
```

**Pitfalls**

- The background on the row wins over the one on the section. Both are needed.
- Read `set.isCompleted` inside `ActiveSetRow`, not in the section's `ForEach`. The row reads it already for its tick, so nothing new runs again, and a deleted set is not read in a new place.
- Do not add an animation. `toggle()` already runs inside `withAnimation` (2.2), and the opacity follows it.
- Draw the wash over the solid row color, not instead of it. Otherwise the grey of the list shows through.

**iOS versions.** The same code everywhere.

**Accessibility.** The tick still carries the meaning, as `BRAND.md` asks, so the color adds nothing for VoiceOver to say. With Reduce Motion the color changes at once, because `toggle()` passes `nil`. At accessibility sizes the row has several lines and the wash covers all of them.

**Supersets.** The 4-point stripe is drawn over the wash and stays solid.

**Verify.** Tick and untick. Tick all sets of an exercise. Join two exercises in a superset and tick sets in both: the stripe must be unbroken. Delete a ticked set on iOS 18. Check dark mode, and the grey "Previous" text on a tinted row.

### 4.2 Finish stands out when every set is done (S4)

**Sees and feels.** Finish looks as it does now until the last open set is ticked. Then it becomes a filled button in the accent color. Adding a set or unticking one makes it plain again.

**Decisions**

- Ready means at least one set is ticked and none is open. An empty workout is not ready.
- No haptic, movement or text. The tick has its own haptic.
- Finish always works, ready or not, and asks the same question as now.

**Files.** New `Chalk/Features/Workout/FinishWorkoutButton.swift`:

```swift
import SwiftUI

/// Ends the workout, and stands out once every set is ticked. A view of its own, so that ticking a set
/// does not run the whole workout screen again.
struct FinishWorkoutButton: View {
    let editor: WorkoutEditor
    let action: () -> Void

    var body: some View {
        let isReady = editor.canFinish && editor.unfinishedSetCount == 0
        Button("Finish", action: action)
            .bold()
            .modifier(Prominence(isOn: isReady))
            .accessibilityHint(isReady ? String(localized: "Every set is done") : "")
    }
}

/// The two styles have different types, so a ternary cannot choose between them.
private struct Prominence: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.buttonStyle(.borderedProminent) } else { content }
    }
}
```

`Chalk/Features/Workout/ActiveWorkoutView.swift`, in the toolbar:

```swift
ToolbarItem(placement: .confirmationAction) {
    FinishWorkoutButton(editor: editor, action: requestFinish)
}
```

**Pitfalls**

- Do not compute `isReady` in `ActiveWorkoutView.body`. It reads every set, so the whole screen would run again at each tick.
- `if isOn` replaces the button when the state changes. That is acceptable here: it holds no state, and it changes when a set is ticked, not while Finish is pressed. Do not use this pattern on rows.
- After Finish or Discard, `orderedExercises` is empty for a deleted workout, so the button can be drawn once more safely. Keep using `canFinish` and `unfinishedSetCount`, and do not read `workout.exercises`.
- Keep the label "Finish". `LiveWorkoutTests` looks for it.

**iOS versions.** The same code everywhere. On iOS 18 `.borderedProminent` in a toolbar is a filled rounded rectangle. From iOS 26 the system draws it as a filled glass capsule. Before that state, `.confirmationAction` stays plain on iOS 27.

**Accessibility.** VoiceOver reads "Every set is done" as a hint when ready. Toolbar text grows only a little with Dynamic Type; the system shows a large version on a long press.

**Supersets and iPad.** Nothing special.

**Verify.** Tick the last open set, add a set, delete that set, untick one. Remove the only exercise with open sets: Finish must become filled. Finish when ready must not ask anything.

### 4.3 Rest countdown above the keyboard (S2)

**Sees and feels.** While a field is focused and a rest is running, a small grey timer symbol and the time left are centered above the buttons of the keyboard bar. When the rest ends, the line goes away.

**Decisions**

- A line of its own. Between the buttons was tried on a 402-point wide iPhone: "Next" and "Done" were cut to "N…" and "D…" for barbell weights, where the Plates button shows too. Hiding the countdown when there is no room would hide it for exactly the lifts with the longest rests. The line costs about 24 points and only during a rest.
- It shows for every field, the title and notes included.
- It cannot be tapped. Done brings back the rest card with its buttons.

**Files.** New `Chalk/Services/RestTimer/RestCountdownLabel.swift`. 4.5 uses it too.

```swift
import SwiftUI

/// The rest time left, as small text for places without room for the rest card. Empty when no timer runs.
struct RestCountdownLabel: View {
    @Environment(RestTimer.self) private var timer

    var body: some View {
        if let interval = timer.interval {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                Text(timerInterval: interval, countsDown: true).monospacedDigit()
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rest")
            .accessibilityValue(Text(timerInterval: interval, countsDown: true))
        }
    }
}
```

`Chalk/Features/Workout/WorkoutKeyboardBar.swift`: wrap the `HStack` in a `VStack`. The buttons do not change.

```swift
    var body: some View {
        VStack(spacing: 6) {
            // On a line of its own: beside the buttons there is no room on most iPhones.
            RestCountdownLabel().transition(.opacity)
            HStack {
                if editor.focused?.setValue != nil {
                    Group {
                        Button { editor.step(up: false) } label: {
                            Label("Decrease", systemImage: "minus").frame(minWidth: 36, minHeight: 32)
                        }
                        Button { editor.step(up: true) } label: {
                            Label("Increase", systemImage: "plus").frame(minWidth: 36, minHeight: 32)
                        }
                    }
                    .buttonRepeatBehavior(.enabled)
                    .labelStyle(.iconOnly)
                    if let kilograms = editor.focusedPlateWeight {
                        Button { onShowPlates(PlateCalculatorTarget(kilograms: kilograms)) } label: {
                            Label("Plates", systemImage: "circle.circle").frame(minWidth: 36, minHeight: 32)
                        }
                        .labelStyle(.iconOnly)
                    }
                }
                Spacer()
                if editor.nextField != nil {
                    Button(action: onNext) { Text("Next").frame(minHeight: 32) }
                }
                Button(action: onDone) { Text("Done").bold().frame(minHeight: 32) }
            }
        }
        .buttonStyle(.bordered)
        .lineLimit(1)
        // Larger than this, the buttons would no longer fit beside each other.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }
```

**Pitfalls**

- Read the timer only in `RestCountdownLabel`. If `WorkoutKeyboardBar` read it, the buttons would run again with every change.
- Keep `.fixedSize()`. Without it, a timer text takes all the width it is offered.
- Use `Text(timerInterval:)`. No `Timer` or `TimelineView`: the system draws the seconds.
- Leave the bar in the `VStack` of `ActiveWorkoutView`. Do not turn it into a keyboard toolbar or safe area inset; the comments there say why.
- Do not add an animation. The one on the outer stack (2.1) already follows the end of the rest.
- Ticking a set clears the focus, so a rest normally starts with the rest card. The line can appear while typing only when the watch or a notification starts a rest.

**iOS versions.** The same code everywhere.

**Accessibility.** VoiceOver reads one element, "Rest", with the time left. The bar stops growing at `.xxxLarge`, as before, and the line follows that. With Reduce Motion the line comes and goes at once.

**iPad.** The bar sits above the on-screen keyboard, or at the bottom with a hardware keyboard. The line is centered in both.

**Verify.** Tick a set, tap the next weight, and compare the time with the rest card after Done. Let a 15-second rest end while typing: the text, the selection and the focus must stay. Use the smallest iPhone, a barbell weight and the largest text size: the focused field must be visible, and the buttons must look the same with and without the countdown. "Done" is already cut off there (see bug 4).

### 4.4 View Workout on the summary (S5)

**Sees and feels.** Below the totals is a View Workout row. It pushes the same screen that History shows, with Edit, Share, Repeat and Save as Routine. Back returns to the summary.

**Decisions**

- It is pushed on the Workout tab. Switching to History would need a way to select a workout there and would leave the summary behind on another tab.
- The row sits above New Records, so it is visible without scrolling.
- If the workout was edited, the summary shows the new numbers and records after Back.
- If it was deleted, Back goes to the start screen. "Workout Saved" would no longer be true.
- Repeat closes the pushed screen and shows the new workout.
- The row is hidden when `summary.saveError` is set. The only message then is that the workout is not stored yet.

**Files.** `Chalk/Features/Workout/WorkoutSummaryView.swift`: a new closure, and a section between the totals and New Records.

```swift
let summary: FinishedWorkoutSummary
let onView: () -> Void
let onDone: () -> Void

if summary.saveError == nil {
    Section { Button("View Workout", systemImage: "list.bullet.rectangle", action: onView) }
}
```

`Chalk/Features/Home/HomeWorkoutView.swift` passes on the deletion. Home keeps calling it without the closure.

```swift
struct HomeWorkoutView: View {
    @Query private var workouts: [Workout]

    private let onDelete: () -> Void

    init(id: UUID, onDelete: @escaping () -> Void = {}) {
        self.onDelete = onDelete
        _workouts = Query(filter: #Predicate { $0.id == id })
    }

    var body: some View {
        if let workout = workouts.first {
            WorkoutDetailView(workout: workout, onDelete: onDelete)
        } else {
            ContentUnavailableView("Workout Deleted", systemImage: "trash")
        }
    }
}
```

`Chalk/Features/Workout/WorkoutTabView.swift` (add `import SwiftData`):

```swift
@State private var viewedID: UUID?

WorkoutSummaryView(
    summary: summary, onView: { viewedID = summary.id }, onDone: { self.summary = nil })
    .transition(.screen(reduceMotion: reduceMotion))

// on the ZStack, after .animation(_:value: stage)
.navigationDestination(item: $viewedID) { id in
    HomeWorkoutView(id: id) { summary = nil }
}

// on the NavigationStack: first line after the guard in the existing .onChange
viewedID = nil

// before .errorAlert($error). Also runs when the tab comes back, which picks up changes made in History.
.task(id: viewedID) {
    // A summary of a workout that is not stored keeps saying so.
    guard viewedID == nil, let summary, summary.saveError == nil else { return }
    await refreshSummary(summary.id)
}

    /// The workout may have been edited or deleted since the summary was made.
    private func refreshSummary(_ id: UUID) async {
        do {
            var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let workout = try app.session.context.fetch(descriptor).first else { return summary = nil }
            let broken = try await WorkoutRecords.find(in: workout, container: app.container)
            guard summary?.id == id, !workout.isGone else { return }
            summary = FinishedWorkoutSummary(workout, broken: broken, library: app.library, saveError: nil)
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
```

**Pitfalls**

- Put `.navigationDestination` on the `ZStack`, which is always there. On `WorkoutSummaryView` it would be removed together with the summary when Repeat starts a workout from the pushed screen.
- Do not bind a path to the `NavigationStack`. `ActiveWorkoutView` uses `navigationDestination(item:)` in the same stack.
- Pass the ID, never the `Workout`. `HomeWorkoutView` looks it up and copes with it being gone, and `WorkoutDetailView` draws only its own copy.
- The delete question belongs to the app's `confirmationHost()`. Do not add a dialog to the summary or the pushed screen.
- Do not refresh on `ModelContext.didSave`. Apple Health saves its ID into the workout shortly after Finish.
- The refresh also runs when the tab comes back, not only after Back. It must skip a summary with a `saveError`: refreshing would replace the message with "Workout Saved".
- The refresh keeps `summary.id`, so `stage` does not change and the summary does not animate in again.
- A deletion that cannot be saved shows "Workout Deleted" with the error, as from Home. Back then finds no workout and goes to the start screen.

**iOS versions.** The same code everywhere. `navigationDestination(item:)` is iOS 17.

**Accessibility.** A normal button in a list. The push is the system's. With Reduce Motion alone it still slides; iOS cross-fades it only with Prefer Cross-Fade Transitions on.

**Supersets and iPad.** The pushed screen handles supersets already. On iPad it fills the tab.

**Verify.** On iOS 18 and 27, finish a workout, open it, then:

1. Go back. The summary is unchanged and its animation does not play again.
2. Edit a number and go back. Volume and records are right.
3. Delete it. The start screen shows, and New Routine still opens a sheet.
4. Tap Repeat. The new workout shows without a back button.
5. Leave it open, switch tabs and return.

3 and 4 are in `LiveWorkoutTests`.

### 4.5 A running workout on the other tabs (S3)

**Sees and feels.** While a workout runs, Home, History, Exercises and Settings show a bar above the tab bar: a dumbbell, the workout's title, and on the right the time since the start, or the rest time left during a rest. A tap opens the Workout tab. The Workout tab does not show it.

**Decisions**

- Title and time only. The next set is on the Live Activity already, and showing it here would make the bar follow every set.
- No Finish, Skip or other buttons. A stray tap on another tab must not change a workout.
- The tab bar keeps its size when scrolling (`tabBarMinimizeBehavior` is not used).
- Before iOS 26.1 a bar made with `safeAreaInset` does the same.

**Availability, read from the iOS 27.3 SDK**

| API | From |
|---|---|
| `tabViewBottomAccessory(content:)` | iOS 26.0 |
| `tabViewBottomAccessory(isEnabled:content:)` | iOS 26.1 |

Only the second can hide the accessory. On 26.0 the choices are an accessory that is always there, or adding and removing the modifier, which rebuilds the `TabView` and loses every tab's navigation and scroll position. So iOS 26.0 gets the iOS 18 bar, and the check is `#available(iOS 26.1, *)` in both places.

**Files.** New `Chalk/Features/Workout/RunningWorkoutBar.swift`:

```swift
import ChalkCore
import SwiftUI

/// The workout in progress, shown on the other tabs. Tapping it opens the Workout tab.
/// Takes plain values, because the workout may be deleted while this is still on screen.
struct RunningWorkoutBar: View {
    let title: String
    let startedAt: Date

    @Environment(AppRouter.self) private var router

    var body: some View {
        let name = title.isEmpty ? String(localized: "Workout") : title
        Button { router.tab = .workout } label: {
            HStack(spacing: 10) {
                Image(systemName: "dumbbell.fill").foregroundStyle(.tint)
                Text(name).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                RunningWorkoutTime(startedAt: startedAt)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The system gives the bar a fixed height. Larger sizes get the large content viewer.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Workout in Progress")
        .accessibilityValue(Text("\(name), \(Text(startedAt, style: .relative))"))
        .accessibilityHint("Opens the workout")
        .accessibilityShowsLargeContentViewer { Label(name, systemImage: "dumbbell.fill") }
    }
}

/// The rest time left, or the time since the workout started.
private struct RunningWorkoutTime: View {
    let startedAt: Date

    @Environment(RestTimer.self) private var restTimer

    var body: some View {
        if restTimer.interval != nil {
            RestCountdownLabel()
        } else {
            Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

extension View {
    /// Put on the tab view. Uses the system's place above the tab bar, which can only be hidden from iOS 26.1.
    func runningWorkoutAccessory() -> some View { modifier(RunningWorkoutAccessory()) }

    /// Put on the content of every tab but Workout. Does the same on systems before iOS 26.1.
    func runningWorkoutInset() -> some View { modifier(RunningWorkoutInset()) }
}

private struct RunningWorkoutAccessory: ViewModifier {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            // Copied here, so the closure never reads the model after it has been deleted.
            let workout = router.tab == .workout ? nil : session.active
            let title = workout?.title
            let startedAt = workout?.startedAt
            content.tabViewBottomAccessory(isEnabled: workout != nil) {
                if let title, let startedAt { RunningWorkoutBar(title: title, startedAt: startedAt) }
            }
        } else {
            content
        }
    }
}

private struct RunningWorkoutInset: ViewModifier {
    @Environment(WorkoutSessionStore.self) private var session

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if let workout = session.active {
                    RunningWorkoutBar(title: workout.title, startedAt: workout.startedAt)
                        .frame(height: 48)
                        .background(.regularMaterial, in: .rect(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                        .frame(maxWidth: 600)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            }
        }
    }
}
```

`Chalk/App/RootView.swift`:

```swift
TabView(selection: $router.tab) {
    Tab("Home", systemImage: "house", value: AppTab.home) { HomeView().runningWorkoutInset() }
    Tab("History", systemImage: "calendar", value: AppTab.history) { HistoryView().runningWorkoutInset() }
    Tab("Workout", systemImage: "dumbbell", value: AppTab.workout) { WorkoutTabView() }
    Tab("Exercises", systemImage: "list.bullet", value: AppTab.exercises) { ExercisesView().runningWorkoutInset() }
    Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView().runningWorkoutInset() }
}
.runningWorkoutAccessory()
```

**Pitfalls**

- Never pass the `Workout` into the bar. It can be discarded from the watch while another tab is showing, and the system draws the accessory again while it closes. Title and start date are copied while the workout is active.
- Never add or remove `.tabViewBottomAccessory` with a condition that changes while the app runs. `#available` is safe, because it never changes.
- Read `session.active` and `router.tab` in the modifiers, not in `RootView.body`.
- Keep the accessibility label "Workout in Progress" without the title. `HistoryFlowTests` looks for buttons whose label starts with "Workout B, " or contains "Edited", and a title in the label would match. A label of only "Workout" would be confused with the tab.
- Do not put the inset on the `TabView`. It would sit under the tab bar.
- Do not put it on `WorkoutTabView`. The rest card and keyboard bar are there, and a bottom inset makes the list scroll the focused field out of view.
- Sheets cover the bar. That is right.
- Before iOS 26.1 the bar rides above the keyboard while searching. From 26.1 the keyboard covers it. Leave both.

**Reduce Motion.** Nothing is animated by the app. The system shows and hides the accessory.

**VoiceOver.** One button: "Workout in Progress", then the title and the time since the start, then "Opens the workout". It is reached just before the tab bar.

**Dynamic Type.** The system fixes the bar's height, so text stops at `.xxLarge`. At accessibility sizes a long press shows the title in the large content viewer.

**Dark mode.** Glass or material, both from the system.

**iPad.** The tab bar is at the top, and the bar sits alone at the bottom. From iOS 26.1 the system stretches it across the window. Before that it is at most 600 points wide and centered. In History it spans both columns, and the last row of the list and of the workout both scroll clear of it. Seen on a 13-inch iPad with iOS 27.0, with the list always showing.

**Verify.** Start a workout and visit every tab, with and without a rest. Push a screen in Home, History, Exercises and Settings: the bar stays and the last row scrolls clear of it. Let a rest end on Home: the bar changes to the elapsed time. Finish, then Discard, and check that the bar is gone everywhere with no empty capsule. Start or discard from the watch while Home shows. Scroll halfway down History, start and finish a workout, and check that the position is kept. Use a very long title and an empty one. Run all UI tests on iPhone and iPad, on iOS 18, 26 and 27.

`testRunningWorkoutBarFollowsTheWorkout` in `LiveWorkoutTests` covers the tabs, the tap, Discard and the History position.

## Checking a phase

1. Build without warnings. Run `cd Packages/ChalkCore && swift test`, then the full `xcodebuild test` on an iOS 27 and an iOS 18 simulator. This Mac has the runtimes 18.2, 18.6, 26.2, 26.5, 27.0, 27.2 and 27.3.
2. Run the app with `-in-memory -sample-data -skip-onboarding`, record the screen, and step through the frames. Problems here last one or two frames.
3. Repeat with Reduce Motion on (Settings > Accessibility > Motion), in dark mode and at the largest text size.
4. The owner should try each phase on a real iPhone. Haptics and the feel of the springs cannot be judged on a simulator.

## Considered and rejected

- **Animating the deletion of sets and exercises.** It redraws deleted models. See rule 2. It could work if the live rows drew plain values like History does, but that is a refactor of the most important screen.
- **Zooming from the Start button into the workout** (`navigationTransition(.zoom)`). It needs a push or a cover, which adds a back gesture that must not end a workout, and brings back the presentation problems that the code comments describe.
- **Presenting the summary as a sheet.** iOS 27 drops it. The comment in `WorkoutTabView` explains.
- **Confetti, or a full-screen celebration.** `BRAND.md` rules out cheering, and it would wear off after a week.
- **Drawing the logo on the summary.** `BRAND.md` keeps it off ordinary screens.
- **A 3-2-1 countdown before a workout.** It delays the first set.
- **Bars and lines that grow when Home opens.** It repeats on every visit and slows reading.
- **Glass effects on the rest card.** They need a separate look for iOS 18 with little gain.

## Bugs found, not fixed

1. While the rest timer runs, the area behind the tab bar is white instead of grey in light mode. Fixed by 2.1.
2. The progress number's `.numericText()` transition never runs, because nothing animates it. Fixed by 3.4.
3. The same record has two names: "Set Volume" in the live workout and summary (`WorkoutRecordBook.name`), and "Best Set Volume" in History and exercise details (`RecordKind.name` in `StatisticsNames.swift`). One table should be used for both.
4. In the keyboard bar, "Done" is cut to "Do…" for a barbell weight at the largest text sizes, seen on a 393-point wide iPhone with iOS 18.6. The buttons are the same without 4.3. Fewer points between them or a lower `dynamicTypeSize` limit would fix it.
5. `testEveryTabOpens`, `testEditRepeatAndDelete` and `testStartPickLogAndFinish` failed on an 11-inch iPad with iOS 18.6 in portrait before `HistoryView` was changed to always show the list. The app itself worked there, and the tabs did not report being selected. Not rerun on that simulator since. All UI tests pass on a 13-inch iPad with iOS 27.0.
6. **Fixed.** On iPad with iOS 27.0, History's title and search field moved up the first time the tab came back, by 20 points in the original `HistoryView`. It looks like an iPadOS problem with a split view inside a tab. `HistoryView` now puts two navigation stacks side by side where there is room, and one elsewhere. The tab bar can open as a sidebar on iPad (`.sidebarAdaptable`), which iPadOS docks in landscape and slides over in portrait.
