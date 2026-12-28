import Foundation
import WhoopStore

/// The user's most recently used sports, newest first, cached in `UserDefaults` so the live-workout
/// picker can pre-select the last one synchronously, with no database read before the sheet paints.
///
/// History is the source of truth: `Repository.workoutRows` refreshes the cache as a by-product of reads
/// it does anyway. `AppModel` also notes a sport as it is started / saved, so the cache is right even
/// before the next history read.
enum RecentSports {
    static let defaultsKey = "workouts.recentSports"
    static let limit = 5

    static func load(_ defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: defaultsKey) ?? []
    }

    /// Move `sport` to the front.
    static func note(_ sport: String, defaults: UserDefaults = .standard) {
        save(distinct([sport] + load(defaults)), defaults)
    }

    /// Replace the cache from `rows` (newest first). History naming no sport leaves the cache alone.
    static func update(fromNewestFirst rows: [WorkoutRow], defaults: UserDefaults = .standard) {
        let names = distinct(rows.lazy.map(\.sport))
        if !names.isEmpty { save(names, defaults) }
    }

    /// First `limit` distinct sports (case-insensitive), spelled as the catalogue spells them when it
    /// knows them. Unclassified detected bouts name no sport, so they are skipped.
    static func distinct<S: Sequence>(_ sports: S) -> [String] where S.Element == String {
        var out: [String] = []
        for raw in sports {
            let sport = raw.trimmingCharacters(in: .whitespaces)
            if sport.isEmpty || sport == "detected" { continue }
            let shown = WorkoutSource.displaySport(sport)
            let name = WorkoutCatalog.sport(named: shown)?.name ?? shown
            if out.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { continue }
            out.append(name)
            if out.count == limit { break }
        }
        return out
    }

    private static func save(_ names: [String], _ defaults: UserDefaults) {
        if names != load(defaults) { defaults.set(names, forKey: defaultsKey) }
    }
}
