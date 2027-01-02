import Foundation

/// What the App Store says a person owns, when its answers overlap and when it has not listed a new purchase yet.
struct Owned {
    /// Nil until the App Store has said.
    private(set) var ids: Set<String>?
    /// Paid for on this device, and not in an answer so far.
    private var bought: Set<String> = []
    private var asked = 0
    private var answered = 0

    /// The number of a new question, to give back with its answer.
    mutating func ask() -> Int {
        asked += 1
        return asked
    }

    /// An answer to an older question undoes nothing newer.
    mutating func answer(_ found: Set<String>, to question: Int) {
        guard question > answered else { return }
        answered = question
        bought.subtract(found)
        ids = found.union(bought)
    }

    mutating func buy(_ id: String) {
        bought.insert(id)
        ids = (ids ?? []).union([id])
    }

    /// Taken back, so only an answer can give it again.
    mutating func refund(_ id: String) { bought.remove(id) }
}
