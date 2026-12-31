/// Runs work one after the other, in the order it was added.
final class TaskQueue {
    /// Ends when everything added so far is done.
    private var last: Task<Void, Never>?

    /// The work goes on even if whoever waits for it is cancelled.
    func add<Answer: Sendable>(_ work: @escaping @MainActor () async throws -> Answer) -> Task<Answer, any Error> {
        let previous = last
        let task = Task {
            await previous?.value
            return try await work()
        }
        last = Task { _ = await task.result }
        return task
    }
}
