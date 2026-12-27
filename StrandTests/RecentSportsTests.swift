import XCTest
import WhoopStore
@testable import Strand

/// Pins the cached recent-sport list that lets the live-workout picker open without a database read.
final class RecentSportsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "RecentSportsTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func row(_ sport: String) -> WorkoutRow {
        WorkoutRow(startTs: 0, endTs: 60, sport: sport, source: "manual", durationS: 60, energyKcal: nil,
                   avgHr: nil, maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil, notes: nil)
    }

    func testHistoryKeepsNewestFirstDistinctAndSkipsDetected() {
        RecentSports.update(fromNewestFirst: ["detected", "Strength", "Running", "strength", "Yoga"].map(row),
                            defaults: defaults)
        XCTAssertEqual(RecentSports.load(defaults), ["Strength", "Running", "Yoga"])
    }

    func testNoteMovesSportToFront() {
        RecentSports.update(fromNewestFirst: ["Running", "Strength"].map(row), defaults: defaults)
        RecentSports.note("Strength", defaults: defaults)
        XCTAssertEqual(RecentSports.load(defaults), ["Strength", "Running"])
    }

    func testEmptyHistoryLeavesCacheAlone() {
        RecentSports.note("Strength", defaults: defaults)
        RecentSports.update(fromNewestFirst: [], defaults: defaults)
        XCTAssertEqual(RecentSports.load(defaults), ["Strength"])
    }

    func testCapAndOffCatalogueNames() {
        let names = RecentSports.distinct(["TraditionalStrengthTraining", "A", "B", "C", "D", "E"])
        XCTAssertEqual(names, ["Traditional Strength Training", "A", "B", "C", "D"])
    }

    func testPickerListsRecentsFirstWithoutDuplicates() {
        let all = WorkoutCatalog.matching("", recents: ["Strength", "Kettlebell"])
        XCTAssertEqual(all.prefix(3).map(\.name), ["Strength", "Kettlebell", "Running"])
        XCTAssertEqual(all.filter { $0.name == "Strength" }.count, 1)
        XCTAssertEqual(all.count, WorkoutCatalog.all.count + 1)
        XCTAssertEqual(WorkoutCatalog.matching("kettle", recents: ["Strength", "Kettlebell"]).map(\.name),
                       ["Kettlebell"])
    }
}
