import XCTest
import WhoopStore
@testable import Strand

/// Pins the launch snapshot's file contract: the rows a refresh read come back from disk unchanged (so the
/// shared merge derives the same caches from them), and a file from another store or format is ignored.
final class DashboardSnapshotTests: XCTestCase {
    private var fileURL: URL!

    override func setUp() {
        super.setUp()
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dashboard-snapshot-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: fileURL)
        super.tearDown()
    }

    private func sample(path: String = "/db/whoop.sqlite", format: Int = DashboardSnapshot.currentFormat) -> DashboardSnapshot {
        let day = DailyMetric(day: "2026-12-12", totalSleepMin: 452.5, efficiency: 91.2, deepMin: 88,
                              remMin: 101, lightMin: 263.5, disturbances: 7, restingHr: 52, avgHrv: 64.25,
                              recovery: 71, strain: 12.4, exerciseCount: 1, spo2Pct: 96.5,
                              skinTempDevC: -0.12, respRateBpm: 14.8, steps: 9_312, activeKcalEst: 612.4,
                              sleepHrOnly: false)
        let computed = DailyMetric(day: "2026-12-13", totalSleepMin: nil, efficiency: nil, deepMin: nil,
                                   remMin: nil, lightMin: nil, disturbances: nil, restingHr: 55, avgHrv: 58,
                                   recovery: nil, strain: 3.1, exerciseCount: nil)
        let sleep = CachedSleepSession(startTs: 1_765_580_400, endTs: 1_765_608_000, efficiency: 90.1,
                                       restingHr: 51, avgHrv: 66.5,
                                       stagesJSON: #"[{"start":1765580400,"end":1765582200,"stage":"light"}]"#,
                                       userEdited: true, startTsAdjusted: 1_765_580_700, stagingSparse: false,
                                       deviceId: "my-whoop-noop")
        let inputs = DashboardSnapshotInputs(
            imported: [day], computed: [computed], apple: [], activityFile: [],
            importedSleeps: [], computedSleeps: [sleep],
            sleepPerformance: [MetricPoint(day: "2026-12-12", key: "sleep_performance", value: 88)],
            sleepConsistency: [], sleepNeed: [MetricPoint(day: "2026-12-12", key: "sleep_need_min", value: 470)],
            sleepDebt: [])
        return DashboardSnapshot(format: format, databasePath: path,
                                 savedAt: Date(timeIntervalSince1970: 1_765_610_000), inputs: inputs,
                                 restSeries: [DashboardSnapshotPoint(day: "2026-12-12", value: 88)])
    }

    func testRoundTripPreservesEveryRow() {
        let snap = sample()
        DashboardSnapshotFile.save(snap, to: fileURL)
        XCTAssertEqual(DashboardSnapshotFile.load(databasePath: "/db/whoop.sqlite", from: fileURL), snap)
    }

    func testSnapshotFromAnotherStoreIsIgnored() {
        DashboardSnapshotFile.save(sample(path: "/other/whoop.sqlite"), to: fileURL)
        XCTAssertNil(DashboardSnapshotFile.load(databasePath: "/db/whoop.sqlite", from: fileURL))
    }

    func testSnapshotOfAnotherFormatIsIgnored() {
        DashboardSnapshotFile.save(sample(format: DashboardSnapshot.currentFormat + 1), to: fileURL)
        XCTAssertNil(DashboardSnapshotFile.load(databasePath: "/db/whoop.sqlite", from: fileURL))
    }

    func testCorruptOrMissingFileIsIgnored() throws {
        XCTAssertNil(DashboardSnapshotFile.load(databasePath: "/db/whoop.sqlite", from: fileURL))
        try Data("not json".utf8).write(to: fileURL)
        XCTAssertNil(DashboardSnapshotFile.load(databasePath: "/db/whoop.sqlite", from: fileURL))
    }

    func testRemoveDeletesTheFile() {
        DashboardSnapshotFile.save(sample(), to: fileURL)
        DashboardSnapshotFile.remove(at: fileURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }
}
