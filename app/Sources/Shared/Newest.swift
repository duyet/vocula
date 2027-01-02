import Foundation

/// Reads something that can change while it is read, such as what the App Store says a person owns.
/// A caller gets an answer that is not older than its call, and an older answer never replaces a newer one.
@MainActor
final class Newest<Value> {
    private let read: @MainActor () async -> Value
    private let apply: @MainActor (Value) -> Void
    /// Counts questions, and what makes every answer so far old.
    private var asked = 0
    private var reading: Task<Void, Never>?

    /// `apply` hears each answer that was not outdated while it was read.
    init(read: @escaping @MainActor () async -> Value, apply: @escaping @MainActor (Value) -> Void) {
        self.read = read
        self.apply = apply
    }

    /// Something happened that an answer under way may not have seen, such as a purchase.
    func outdate() { asked += 1 }

    /// Returns when `apply` has heard an answer to a question asked now or later. Callers that meet a read under
    /// way wait for it. It reads again only when something newer was asked meanwhile, so it ends once nobody asks.
    func ask() async {
        asked += 1
        let task = reading ?? Task { [self] in
            while true {
                let mine = asked
                let value = await read()
                if mine == asked {
                    apply(value)
                    reading = nil
                    return
                }
            }
        }
        reading = task
        await task.value
    }
}
