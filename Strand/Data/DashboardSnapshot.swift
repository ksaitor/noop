import Foundation
import WhoopStore

/// The raw rows one `Repository.refresh()` read from the store, kept so a cold launch can paint the
/// dashboard before the store has even opened (stale-while-revalidate).
///
/// What is stored is the store's OUTPUT, never a derived value: on launch the rows go back through the
/// same `Repository.mergeCaches` the live refresh uses, so a snapshot can never show a number that the
/// current build's merge would not have produced from those rows. The live refresh then replaces it; when
/// the store holds the same rows the refresh diffs identical and nothing re-publishes.
///
/// A UI cache only: it lives in the Caches directory (the OS may purge it, it is excluded from device
/// backups), it is never part of `.noopbak`, and it never leaves the device. Android has no twin; the
/// screens it feeds there read Room directly and nothing here is a stored value that crosses platforms.
struct DashboardSnapshotInputs: Codable, Equatable {
    var imported: [DailyMetric]
    var computed: [DailyMetric]
    var apple: [DailyMetric]
    var activityFile: [DailyMetric]
    var importedSleeps: [CachedSleepSession]
    var computedSleeps: [CachedSleepSession]
    var sleepPerformance: [MetricPoint]
    var sleepConsistency: [MetricPoint]
    var sleepNeed: [MetricPoint]
    var sleepDebt: [MetricPoint]
}

/// One `(day, value)` point of a cached series. A struct because tuples are not `Codable`.
struct DashboardSnapshotPoint: Codable, Equatable {
    let day: String
    let value: Double
}

/// The file format: the refresh inputs plus the resolved Rest (`sleep_performance`) series Today and
/// Trends plot, so the Rest score can paint before its own store read lands.
struct DashboardSnapshot: Codable, Equatable {
    /// Bump when the shape changes; a file with another version is ignored (and overwritten by the next
    /// refresh) rather than decoded into the wrong fields.
    static let currentFormat = 1

    var format: Int
    /// The database file the rows came from. A snapshot taken from another store (demo vs real, a moved
    /// container) is ignored.
    var databasePath: String
    var savedAt: Date
    var inputs: DashboardSnapshotInputs
    var restSeries: [DashboardSnapshotPoint]?
}

/// File I/O for `DashboardSnapshot`. Every call is synchronous and meant for a detached task.
enum DashboardSnapshotFile {
    static let fileName = "dashboard-snapshot.json"

    static func url() -> URL? {
        guard let caches = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true)
        else { return nil }
        return caches.appendingPathComponent(fileName)
    }

    /// The snapshot for `databasePath`, or nil when absent, unreadable, of another format or from
    /// another store. Never throws: a bad cache only costs the fast first paint.
    static func load(databasePath: String, from fileURL: URL? = url()) -> DashboardSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        guard let snap = try? JSONDecoder().decode(DashboardSnapshot.self, from: data),
              snap.format == DashboardSnapshot.currentFormat,
              snap.databasePath == databasePath
        else { return nil }
        return snap
    }

    /// Write atomically. On iOS the file takes the same protection class as the store
    /// (`completeUntilFirstUserAuthentication`, see `StorePaths`), so it is encrypted at rest and readable
    /// by the same background launches that can read the database.
    static func save(_ snapshot: DashboardSnapshot, to fileURL: URL? = url()) {
        guard let url = fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        #if os(iOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
    }

    static func remove(at fileURL: URL? = url()) {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
