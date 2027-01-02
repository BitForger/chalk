# Chalk

Free workout tracker. Goals, in order: never lose data, fast to use mid-set, feels like a built-in iOS app.

Audience: beginners and experienced lifters alike. Avoid unexplained jargon, and do not talk down to people who know their lifts.

Positioning: "A free workout tracker for your first set or your thousandth. Quick to log, no account, and your history stays yours."

## Layout

- `Packages/ChalkCore`: models, exercise catalog, calculations, session store. No UI. Runs on macOS for fast tests.
- `Packages/ChalkCore` also holds `ChalkPlanFormat`: plans as OpenSet YAML. Its own target, so the watch app and widgets don't carry Yams.
- `Chalk/App`: launch, `AppModel` (creates and connects everything), tabs.
- `Chalk/Features/<Name>`: one folder per feature. `Chalk/Services/<Name>`: things that outlive a screen.
- `Chalk/Shared`: small helpers used by several features.
- `ChalkWidgets`, `ChalkWatch`, `Config` (Info.plist files and entitlements).
- `ChalkPreview`: the Quick Look preview of plan files. Messages opens a file only if it has a preview. It also compiles some files of `Chalk`, listed as exceptions of that folder in the project: a new file they need has to be added there.

Folders are synchronized with Xcode: adding a file never needs a project file change.

## Rules

- Swift 6 language mode, no concurrency warnings. The app is main-actor by default; `ChalkCore` is not.
- `@Observable`, async/await, SwiftUI, Swift Testing. XCTest only for UI tests. A new third-party package needs the user’s approval: ask first, and say why. Yams is used only by `ChalkPlanFormat`.
- Support iOS 18. Put newer APIs behind `if #available`.
- Change workouts only through `WorkoutSessionStore`, and exercises or their preferences only through `ExerciseLibrary`. Both save at once. If saving fails the change stays in memory, `SaveError` is thrown, and the next save includes it. Show errors with `.errorAlert`; never hide a failed save with `try?`.
- Never call `ModelContext.rollback()` on the shared context. On iOS 18 it leaves wrong values in loaded models and can crash. Edit forms work on plain value drafts and write once. Bulk work uses its own context.
- What a routine suggests next is worked out from history by `ProgressionReader`, never written to the routine. The phone, the watch and the Live Activity all ask it, so they agree. Reps and weights typed in the routine editor are kept in `RoutineSet.start` and count for the next workout only. A rep range belongs to the whole exercise, and changing it never changes the numbers of a set.
- Weights are stored in kilograms. Convert and format with `WeightUnit`, and never write back a value the user did not edit.
- Add children with `append` on the parent (`workout.append(exercise)`), never by setting the child's side (`exercise.workout = workout`). On iOS 18 the latter saves but does not update screens.
- A `#Predicate` must not reach through two optional relationships (`$0.exercise?.workout?.startedAt`). It crashes on iOS 18 and works on 27, so always test queries on both.
- Read children only through `orderedExercises` and `orderedSets`, never the relationship itself. iCloud can delete a model without the screen's context noticing, and iOS 18 crashes on reading it. The accessors return only what the store still has, and `wasDeleted` asks the store.
- A context of its own must fetch every kind of model it reads and hold on to it, as `readingFinishedEntries` does. Prefetching is not enough.
- Screens that load by themselves listen to `storeChanges`, not `ModelContext.didSave`: iCloud's changes post no save. Attach an editor's sheet outside the part that goes away when its item is deleted.
- iCloud Sync is SwiftData's own, off by default. The switch opens the store anew while the app runs: `AppModel.applySyncSwitch` moves the session, the library and sharing to the new container. Whatever else keeps a container or a model has to let go, or the old one goes on syncing. Only the app opens the store with it, never the widgets. The rules for models are at the top of `ChalkSchemaV1.swift`, and how to add a version is in `ChalkSchema.swift`.
- Put a new value on the model it describes, even when that takes a new schema version: declare new versions of that model and the ones it has relationships with, and add a migration stage. Never add a model only to avoid changing a shipped one, or only to link one value to an item. A model of its own is for something that exists by itself, that one parent can have several of, or that has no stored parent (built-in exercises, hence `ExercisePreference`).
- Avoid removing a model from the schema. It cuts off the store’s history, and iCloud Sync then deletes the synced data from the device and downloads it again, without what was not uploaded yet. Version 5 did it while there were hardly any users. Before a new version first syncs, `LaunchStore` keeps a safety copy. Types and fields in the CloudKit production schema can never be removed.
- A device with an older schema version never receives the newer values. `SyncVersion` keeps the newest version in the user's iCloud, and Chalk then asks for an update on the devices that are behind. It follows `CurrentSchema` by itself.
- There are no unique constraints, so another device can bring duplicates: `tidy()` removes them. Another device's unfinished workout is never shown or resumed here.
- Training partners see only what `SharedWorkout` lists. They get copies, never the store itself.
- Temporary stores and tests must never reach CloudKit. Changing a model, or the record in `SharedRecord` or `SyncVersion`, means deploying the CloudKit schema to production before a release. `-initialize-cloud-schema` creates the types of the store and of `SyncVersion` in development first.
- Built-in exercises are referenced by catalog ID and never stored in the database.
- Confirm before deleting anything, with `@Environment(\.confirm)`. Never attach a dialog to a row or screen that its own button removes: on iOS 27 every later popup is then dead until relaunch. A sheet that asks needs its own `.confirmationHost()`.
- Never put `minimumScaleFactor` on a `TextField`. At the largest text size it can freeze iOS 27.
- Prefer system controls, text styles and materials. Support Dynamic Type, VoiceOver, dark mode and iPad.
- Write user-facing text as plain string literals so it lands in the string catalog.
- Do not copy code, art or text from other apps, including the Iron fork.

## Running

- Core tests: `cd Packages/ChalkCore && swift test`
- Everything: `xcodebuild test -project Chalk.xcodeproj -scheme Chalk -destination 'id=<simulator>'`
- Debug launch arguments: `-sample-data` (fills an empty store), `-store-sample-data` (the data in the App Store pictures, see `AppStore/README.md`), `-in-memory` (saves nothing), `-skip-onboarding`, `-sharing-sample` (with `-in-memory`: follows a made-up training partner, Alex, and shares without iCloud), `-sync-sample` (with `-in-memory`: changes arrive as from another device, see `SyncSample`), `-initialize-cloud-schema` (on a device signed in to iCloud).
- Tests must not use Live Activities or animations: `launchChalk` passes `-ui-testing`, and `AppModel` leaves the Live Activity off unless asked. Try changes to tests on a newly created simulator, which is what Xcode Cloud uses.
- Previews: `#Preview(traits: .sampleData)`.
