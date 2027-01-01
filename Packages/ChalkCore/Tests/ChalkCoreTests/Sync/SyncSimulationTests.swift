import Foundation
import SwiftData
import Testing
@testable import ChalkCore

/// Several devices that create, edit and delete at random and sync through one cloud, with passes that stop
/// anywhere and others that write what a pass is about to send. Afterwards all must hold the same, and nothing
/// that nobody deleted may be gone.
///
/// iCloud saves and deletes only what the sender saw. With an even seed every edit is also noted when it is made,
/// and each one is unlike any before. Then the last edit of an item must also be what remains. With an odd seed
/// none of that holds, and the zone is sometimes made anew.
@MainActor @Suite struct SyncSimulationTests {
    /// Set `CHALK_SYNC_SEEDS` to try many more.
    nonisolated static let seeds =
        0..<(ProcessInfo.processInfo.environment["CHALK_SYNC_SEEDS"].flatMap { UInt64($0) } ?? 16)

    @Test(.serialized, arguments: seeds)
    func devicesEndUpWithTheSame(seed: UInt64) async throws {
        var world = try World(seed: seed)
        if world.isStrict { try await world.syncAll() }
        for _ in 0..<60 {
            if world.random.chance(45) {
                try world.userDoesSomething(on: world.randomDevice())
            } else {
                try await world.interruptibleSync(world.randomDevice())
            }
            if !world.isStrict, world.random.chance(2) { world.cloud.startOver() }
        }
        try await world.settle()
    }
}

private struct Random: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func below(_ limit: Int) -> Int { Int.random(in: 0..<limit, using: &self) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
    mutating func pick<Element>(_ elements: [Element]) -> Element { elements[below(elements.count)] }
}

private struct Cloud {
    struct Stored {
        /// As it was sent.
        var data: Data
        var changedAt: Date
        var writer: Int

        /// Device 2 runs a version that writes items differently, so what it wrote looks different to the others.
        /// To itself it is as it sent it, which its ledger relies on.
        func document(_ key: SyncKey, for reader: Int) throws -> SyncDocument {
            let sent = try SyncDocument(key: key, data: data)
            return writer == 2 && reader != 2 ? try sent.writtenByAnotherVersion() : sent
        }
    }

    var records: [SyncKey: Stored] = [:]
    /// When each key was last written or deleted.
    var written: [SyncKey: Int] = [:]
    var sequence = 0
    var epoch = 1

    mutating func startOver() {
        records = [:]
        written = [:]
        epoch += 1
    }

    private mutating func write(_ key: SyncKey, _ stored: Stored?) {
        sequence += 1
        written[key] = sequence
        records[key] = stored
    }

    private func digest(of key: SyncKey, for reader: Int) throws -> String? {
        try records[key]?.document(key, for: reader).digest
    }

    /// `false` for a conflict, which changes nothing.
    mutating func save(_ key: SyncKey, _ stored: Stored, replacing: String?) throws -> Bool {
        guard try digest(of: key, for: stored.writer) == replacing else { return false }
        write(key, stored)
        return true
    }

    /// One that is gone already counts as deleted.
    mutating func delete(_ deletion: SyncDeletion, by device: Int) throws -> Bool {
        guard let digest = try digest(of: deletion.key, for: device) else { return true }
        guard digest == deletion.expected else { return false }
        write(deletion.key, nil)
        return true
    }

    func fetch(since token: Data?, by device: Int, cannotRead: Set<SyncKey>) throws -> (SyncFetch, upTo: Data) {
        let since = token.map { Int(String(decoding: $0, as: UTF8.self))! }
        var fetch = SyncFetch(isComplete: since == nil)
        for key in Set(records.keys).union(written.keys).sorted() {
            if let since, written[key, default: 0] <= since { continue }
            if let stored = records[key] {
                if cannotRead.contains(key) {
                    fetch.unreadable.insert(key)
                } else {
                    let document = try stored.document(key, for: device)
                    fetch.records.append(SyncRecord(document: document, changedAt: stored.changedAt))
                }
            } else if since != nil {
                fetch.deleted.insert(key)
            }
        }
        return (fetch, Data(String(sequence).utf8))
    }
}

@MainActor
private final class Device {
    let number: Int
    let container: ModelContainer
    let store: WorkoutSessionStore
    var ledger: Data
    var appVersion = 1
    /// As if a newer Chalk had written these.
    var cannotRead: Set<SyncKey> = []
    /// The ledger of the pass that is running, as the app would hold it.
    var running: SyncLedger?
    var isScanning = false

    var context: ModelContext { container.mainContext }

    init(_ number: Int) throws {
        self.number = number
        container = try ChalkStore.inMemory()
        store = try WorkoutSessionStore(context: container.mainContext)
        ledger = try JSONEncoder().encode(SyncLedger(accountID: "me"))
    }

    func load() throws -> SyncLedger { try JSONDecoder().decode(SyncLedger.self, from: ledger) }
    func save() throws { ledger = try JSONEncoder().encode(running) }

    func noteEdits(at date: Date) throws {
        let documents = try SyncDocument.all(from: context)
        running?.noteEdits(documents, at: date)
        var stored = try load()
        stored.noteEdits(documents, at: date)
        ledger = try JSONEncoder().encode(stored)
    }
}

private struct Cut: Error {}

@MainActor
private struct World {
    var random: Random
    var cloud = Cloud()
    let devices: [Device]
    var now = syncDate
    let seed: UInt64
    let isStrict: Bool

    // What the users did.
    var created: Set<SyncKey> = []
    var deleted: Set<SyncKey> = []
    var imports: Set<String> = []
    var importKeys: Set<SyncKey> = []
    var deletedImports: Set<String> = []
    var editors: [SyncKey: Set<Int>] = [:]
    /// The digest each item had after the last thing a user did to it, unless that was deleting it.
    var lastEdit: [SyncKey: String] = [:]
    var nextID = 0

    init(seed: UInt64) throws {
        self.seed = seed
        random = Random(state: seed)
        isStrict = seed % 2 == 0
        devices = try (0..<3).map(Device.init)
    }

    mutating func randomDevice() -> Device { random.pick(devices) }

    // MARK: Users

    mutating func userDoesSomething(on device: Device) throws {
        try userActs(on: device) { world in try world.doSomething(on: device) }
    }

    /// Notes what `action` did to the items.
    private mutating func userActs(on device: Device, _ action: (inout World) throws -> Void) throws {
        // While the app reads the store, its user waits. Otherwise the time of an edit could be lost.
        if isStrict, device.isScanning { return }
        // Without this, two things may happen at the same moment.
        now += Double(isStrict ? 1 : random.below(3))
        func digests() throws -> [SyncKey: String] {
            Dictionary(uniqueKeysWithValues: try SyncDocument.all(from: device.context).map { ($0.key, $0.digest) })
        }
        let before = try digests()
        try action(&self)
        try device.context.save()

        let after = try digests()
        for (key, digest) in after where before[key] != digest {
            if before[key] == nil { created.insert(key) }
            editors[key, default: []].insert(device.number)
            lastEdit[key] = digest
        }
        for key in before.keys where after[key] == nil {
            deleted.insert(key)
            editors[key, default: []].insert(device.number)
            lastEdit[key] = nil
        }
        // The app notes an edit when it is made, but may be closed right after.
        if isStrict || random.chance(60) { try device.noteEdits(at: now) }
    }

    private mutating func doSomething(on device: Device) throws {
        switch random.below(100) {
        case 0..<14: insertWorkout(on: device)
        case 14..<20: try importWorkout(on: device)
        case 20..<42: try editWorkout(on: device)
        case 42..<52: try deleteWorkout(on: device)
        case 52..<66: try changeRoutine(on: device)
        case 66..<74: try changePlan(on: device)
        case 74..<80: try changeCustomExercise(on: device)
        case 80..<86: try changePreference(random.pick(["Plank", "Pullups"]), on: device)
        case 86..<91: try toggleAvoided(random.pick(["Plank", "Pullups"]), on: device)
        case 91..<95: try useActiveWorkout(on: device)
        case 95..<98:
            if let key = cloud.records.keys.sorted().randomElement(using: &random) { device.cannotRead.insert(key) }
        default:
            device.cannotRead = []
            device.appVersion += 1
        }
    }

    /// Edits or deletes this item, if the device has it. A preference or an avoided exercise is made if not.
    private mutating func change(_ key: SyncKey, on device: Device) throws {
        let removes = random.chance(30)
        switch key.kind {
        case .workout:
            guard let workout = try stored(Workout.self, on: device).first(where: { .workout($0.id) == key }),
                  !workout.isActive else { return }
            if removes { try delete(workout, on: device) } else { try edit(workout, on: device) }
        case .routine:
            guard let routine = try stored(Routine.self, on: device).first(where: { .routine($0.id) == key })
            else { return }
            if removes { device.context.delete(routine) } else { routine.name = text() }
        case .plan:
            guard let plan = try stored(TrainingPlan.self, on: device).first(where: { .plan($0.id) == key })
            else { return }
            if removes { try delete(plan, on: device) } else { plan.name = text() }
        case .customExercise:
            guard let exercise = try stored(CustomExercise.self, on: device).first(where: { $0.exerciseID == key.id })
            else { return }
            if removes { device.context.delete(exercise) } else { exercise.name = text() }
        case .preference: try changePreference(key.id, on: device)
        case .avoidedExercise: try toggleAvoided(key.id, on: device)
        }
    }

    private func stored<Model: PersistentModel>(_ type: Model.Type, on device: Device) throws -> [Model] {
        try device.context.fetch(FetchDescriptor<Model>())
    }

    /// In an order that does not change from run to run.
    private mutating func any<Model: PersistentModel>(
        _ type: Model.Type, on device: Device, by name: (Model) -> String
    ) throws -> Model? {
        try stored(type, on: device).sorted { name($0) < name($1) }.randomElement(using: &random)
    }

    private mutating func newID() -> UUID {
        nextID += 1
        return fixedID(nextID)
    }

    private mutating func text() -> String {
        if !isStrict { return random.pick(["a", "b", "c", "d"]) }
        nextID += 1
        return "v\(nextID)"
    }

    private mutating func exercise(_ index: Int) -> WorkoutExercise {
        let exercise = WorkoutExercise(exerciseID: "Plank", exerciseName: text(), sortIndex: index)
        exercise.id = newID()
        return exercise
    }

    private mutating func set(_ index: Int) -> WorkoutSet {
        let set = WorkoutSet(sortIndex: index, reps: 1 + random.below(3), completedAt: now)
        set.id = newID()
        return set
    }

    @discardableResult
    private mutating func insertWorkout(on device: Device, isFinished: Bool = true) -> Workout {
        let workout = Workout(title: text(), startedAt: now, endedAt: isFinished ? now : nil)
        workout.id = newID()
        device.context.insert(workout)
        let exercise = exercise(0)
        workout.append(exercise)
        exercise.append(set(0))
        return workout
    }

    private mutating func importWorkout(on device: Device) throws {
        let importID = "strong:\(random.below(3))"
        guard try !stored(Workout.self, on: device).contains(where: { $0.importID == importID }) else { return }
        let workout = insertWorkout(on: device)
        workout.importID = importID
        imports.insert(importID)
        importKeys.insert(.workout(workout.id))
    }

    private mutating func editWorkout(on device: Device) throws {
        guard let workout = try any(Workout.self, on: device, by: \.id.uuidString), !workout.isActive else { return }
        try edit(workout, on: device)
    }

    private mutating func edit(_ workout: Workout, on device: Device) throws {
        let exercises = workout.orderedExercises
        switch random.below(6) {
        case 0: workout.title = text()
        case 1: exercises.first?.orderedSets.first?.reps = 1 + random.below(3)
        case 2: exercises.first?.append(set(random.below(2)))
        case 3: workout.append(exercise(random.below(2)))
        case 4:
            guard exercises.count > 1, let gone = exercises.last else { return }
            workout.exercises?.removeAll { $0 === gone }
            device.context.delete(gone)
        default:
            if let adjustment = try device.context.adjustments(for: [workout.id]).last {
                device.context.delete(adjustment)
            } else if let first = exercises.first, random.chance(50) {
                device.context.insert(SteadinessAnswer(workoutExerciseID: first.id, isSteady: true, answeredAt: now))
            } else {
                device.context.insert(WorkoutAdjustment(workoutID: workout.id, isLighter: true, createdAt: now))
            }
        }
        // Taking back what was just added would otherwise give the bytes of before, which is no edit.
        if isStrict { workout.notes = text() }
    }

    private mutating func deleteWorkout(on device: Device) throws {
        guard let workout = try any(Workout.self, on: device, by: \.id.uuidString), !workout.isActive else { return }
        try delete(workout, on: device)
    }

    private mutating func delete(_ workout: Workout, on device: Device) throws {
        if let importID = workout.importID { deletedImports.insert(importID) }
        try device.store.delete(workout)
    }

    private mutating func changeRoutine(on device: Device) throws {
        let routine = try any(Routine.self, on: device, by: \.id.uuidString)
        if let routine, random.chance(25) {
            device.context.delete(routine)
        } else if let routine, random.chance(60) {
            if random.chance(50) {
                routine.name = text()
            } else {
                let exercise = RoutineExercise(exerciseID: "Plank", exerciseName: text(), sortIndex: random.below(2))
                exercise.id = newID()
                routine.append(exercise)
            }
        } else {
            let routine = Routine(name: text())
            routine.id = newID()
            routine.createdAt = now
            device.context.insert(routine)
        }
    }

    private mutating func changePlan(on device: Device) throws {
        let plan = try any(TrainingPlan.self, on: device, by: \.id.uuidString)
        if let plan, random.chance(25) {
            try delete(plan, on: device)
        } else if let plan, random.chance(60) {
            if random.chance(50) {
                plan.name = text()
            } else {
                try device.context.reviews(of: plan.id).forEach(device.context.delete)
                device.context.insert(PlanReview(planID: plan.id, reviewedAt: now))
            }
        } else {
            let plan = TrainingPlan(name: text())
            (plan.id, plan.sharedID, plan.createdAt) = (newID(), newID(), now)
            device.context.insert(plan)
        }
    }

    private func delete(_ plan: TrainingPlan, on device: Device) throws {
        try device.context.reviews(of: plan.id).forEach(device.context.delete)
        device.context.delete(plan)
    }

    private mutating func changeCustomExercise(on device: Device) throws {
        let exercise = try any(CustomExercise.self, on: device, by: \.exerciseID)
        if let exercise, random.chance(30) {
            device.context.delete(exercise)
        } else if let exercise, random.chance(60) {
            exercise.name = text()
        } else {
            let exercise = CustomExercise(name: text())
            exercise.exerciseID = "custom.\(newID().uuidString)"
            exercise.createdAt = now
            device.context.insert(exercise)
        }
    }

    private mutating func changePreference(_ id: String, on device: Device) throws {
        let existing = try stored(ExercisePreference.self, on: device).first { $0.exerciseID == id }
        let preference = existing ?? ExercisePreference(exerciseID: id)
        if existing == nil { device.context.insert(preference) }
        preference.note = text()
        preference.updatedAt = now
    }

    private mutating func toggleAvoided(_ id: String, on device: Device) throws {
        let existing = try stored(AvoidedExercise.self, on: device).filter { $0.exerciseID == id }
        if existing.isEmpty {
            let avoided = AvoidedExercise(exerciseID: id)
            avoided.createdAt = now
            device.context.insert(avoided)
        } else {
            existing.forEach(device.context.delete)
        }
    }

    private mutating func useActiveWorkout(on device: Device) throws {
        if device.store.active == nil {
            insertWorkout(on: device, isFinished: false)
            try device.context.save()
            try device.store.reload()
        } else {
            try device.store.finish(at: now)
        }
    }

    // MARK: Syncing

    /// A pass, during which other things may happen and which may stop anywhere.
    mutating func interruptibleSync(_ device: Device) async throws {
        do {
            _ = try await sync(device) { world in
                if world.random.chance(5) { throw Cut() }
                if world.random.chance(10) { try world.userDoesSomething(on: world.randomDevice()) }
            }
        } catch is Cut {
        }
    }

    /// Another device gets this item, changes it and syncs, so that what `device` is about to send is out of date.
    private mutating func overtake(_ device: Device, at key: SyncKey) async throws {
        let others = devices.filter { $0 !== device && $0.running == nil }
        guard !others.isEmpty, random.chance(8) else { return }
        let other = random.pick(others)
        _ = try await sync(other, isNested: true) { _ in }
        try userActs(on: other) { world in try world.change(key, on: other) }
        _ = try await sync(other, isNested: true) { _ in }
    }

    mutating func syncAll() async throws {
        for device in devices { _ = try await sync(device, isNested: true) { _ in } }
    }

    /// What the service does, with `pause` at every point where something else can happen.
    private mutating func sync(
        _ device: Device, isNested: Bool = false, pause: (inout World) throws -> Void
    ) async throws -> SyncPlan {
        /// Also another device's whole pass can happen here.
        func happen(_ world: inout World) async throws {
            try pause(&world)
            guard !isNested, world.random.chance(4) else { return }
            let other = world.randomDevice()
            guard other.running == nil else { return }
            do {
                _ = try await world.sync(other, isNested: true) { if $0.random.chance(4) { throw Cut() } }
            } catch is Cut {
            }
        }

        var ledger = try device.load()
        ledger.startOver(epoch: String(cloud.epoch))
        device.running = ledger
        defer {
            device.running = nil
            device.isScanning = false
        }
        let appVersion = String(device.appVersion)
        // Now and then the token has expired.
        let token = random.chance(5) ? nil : ledger.token(appVersion: appVersion)
        let (fetch, upTo) = try cloud.fetch(since: token, by: device.number, cannotRead: device.cannotRead)
        try await happen(&self)
        device.isScanning = true
        let local = try await SyncDocument.all(in: device.container)
        try await happen(&self)
        device.isScanning = false
        let plan = device.running!.merge(local, with: fetch, inProgress: device.store.active?.id, now: now)
        device.running = plan.ledger
        try device.save()
        try await happen(&self)

        var isApplied = true
        for chunk in chunks(plan.changes) {
            let digests = try device.store.applySynced(chunk)
            try await happen(&self)
            device.running!.didApply(chunk, digests: digests)
            isApplied = isApplied && digests.count == chunk.count
            try device.save()
            try await happen(&self)
        }
        if isApplied {
            device.running!.didRead(upTo: upTo, appVersion: appVersion)
            try device.save()
        }
        try await happen(&self)

        let read = Int(String(decoding: upTo, as: UTF8.self))!
        func expectWrittenSinceTheFetch(_ key: SyncKey) {
            #expect(
                cloud.written[key, default: 0] > read,
                "Seed \(seed): \(key.recordName) was refused though nobody has written it")
        }
        for batch in chunks(plan.uploads) {
            var saved: [SyncDocument] = []
            for upload in batch {
                let document = upload.record.document
                if !isNested { try await overtake(device, at: document.key) }
                let stored = Cloud.Stored(
                    data: document.data, changedAt: upload.record.changedAt, writer: device.number)
                if try cloud.save(document.key, stored, replacing: upload.replacing) {
                    saved.append(document)
                } else {
                    expectWrittenSinceTheFetch(document.key)
                }
            }
            try await happen(&self)
            device.running!.didStore(saved: saved, deleted: [])
            try device.save()
            try await happen(&self)
        }
        for batch in chunks(plan.deletions) {
            var gone: [SyncKey] = []
            for deletion in batch {
                if !isNested { try await overtake(device, at: deletion.key) }
                if try cloud.delete(deletion, by: device.number) {
                    gone.append(deletion.key)
                } else {
                    expectWrittenSinceTheFetch(deletion.key)
                }
            }
            try await happen(&self)
            device.running!.didStore(saved: [], deleted: gone)
            try device.save()
            try await happen(&self)
        }
        return plan
    }

    private mutating func chunks<Element>(_ elements: [Element]) -> [[Element]] {
        let size = 1 + random.below(3)
        return stride(from: 0, to: elements.count, by: size)
            .map { Array(elements[$0..<min($0 + size, elements.count)]) }
    }

    // MARK: The end

    /// Lets every device sync until there is nothing left to do, then compares.
    mutating func settle() async throws {
        for device in devices {
            if device.store.active != nil { try useActiveWorkout(on: device) }
            device.cannotRead = []
            device.appVersion += 1
        }
        var rounds = 0
        var isQuiet = false
        while !isQuiet {
            try #require(rounds < 6, "Seed \(seed): still busy after \(rounds) rounds")
            rounds += 1
            isQuiet = true
            for device in devices {
                let plan = try await sync(device, isNested: true) { _ in }
                isQuiet = isQuiet && plan.isEmpty
            }
        }

        var inCloud: [SyncKey: String] = [:]
        var importCounts: [String: Int] = [:]
        for (key, stored) in cloud.records {
            let document = try SyncDocument(key: key, data: stored.data)
            inCloud[key] = document.storedDigest
            if let importID = document.importID { importCounts[importID, default: 0] += 1 }
        }
        for device in devices {
            let local = try await SyncDocument.all(in: device.container)
            let digests = Dictionary(uniqueKeysWithValues: local.map { ($0.key, $0.digest) })
            let differing = Set(digests.keys).union(inCloud.keys).filter { digests[$0] != inCloud[$0] }
            #expect(differing.isEmpty, "Seed \(seed): device \(device.number) differs from iCloud")
        }

        for importID in imports {
            let count = importCounts[importID, default: 0]
            #expect(count <= 1, "Seed \(seed): \(importID) is there \(count) times")
            if !deletedImports.contains(importID) {
                #expect(count == 1, "Seed \(seed): \(importID) is gone")
            }
        }
        // Of two copies of an import only one stays, which the counts above check.
        for key in created.subtracting(importKeys).sorted() {
            if !deleted.contains(key) {
                #expect(inCloud[key] != nil, "Seed \(seed): \(key.recordName) is gone though nobody deleted it")
            } else if lastEdit[key] == nil, editors[key]?.count == 1, cloud.epoch == 1 {
                // No other device has a version of its own, so not even a lost upload may bring one back.
                #expect(inCloud[key] == nil, "Seed \(seed): \(key.recordName) is back though it was deleted")
            }
            // An edit beats a deletion and an older edit. Where only one device ever changed an item, its last
            // version wins even when times are lost. A zone made anew forgets which of two versions is newer.
            let isSole = cloud.epoch == 1 && editors[key]?.count == 1 && !deleted.contains(key)
            guard let last = lastEdit[key], isStrict || isSole else { continue }
            #expect(inCloud[key] == last, "Seed \(seed): \(key.recordName) lost its last edit")
        }
    }
}
