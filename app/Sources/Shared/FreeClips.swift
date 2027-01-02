import Foundation

/// Counts the clips made today, as only so many a day are free on an iPhone or iPad.
struct FreeClips {
    static let daily = 5
    private static let day = "clipsDay", made = "clipsMade"
    var defaults = UserDefaults.standard

    func left(on now: Date = .now) -> Int { max(0, Self.daily - made(on: now)) }

    func spend(on now: Date = .now) {
        let count = made(on: now) + 1
        defaults.set(Calendar.current.startOfDay(for: now), forKey: Self.day)
        defaults.set(count, forKey: Self.made)
    }

    private func made(on now: Date) -> Int {
        guard let day = defaults.object(forKey: Self.day) as? Date, Calendar.current.isDate(day, inSameDayAs: now)
        else { return 0 }
        return defaults.integer(forKey: Self.made)
    }

    func forget() { [Self.day, Self.made].forEach(defaults.removeObject) }
}
