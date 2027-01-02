import XCTest
@testable import Strand

/// `BackfillPolicy` rate-limiter, incl. the empty-streak backoff that stops an off-wrist / not-banking
/// strap from being re-offloaded every event floor (#77/#120/#216). Pure value logic, no CoreBluetooth seam.
final class BackfillPolicyTests: XCTestCase {
    private let fe = BackfillPolicy.eventFloorSeconds      // 90
    private let fp = BackfillPolicy.periodicFloorSeconds   // 900

    // MARK: OffloadWatchdog / AlarmArmDeferral

    func testSilentStartRepeatsTheRequestThenGivesUp() {
        XCTAssertEqual(OffloadWatchdog.silenceSeconds(family: .whoop4, sawHistory: false), 15)
        for sent in 0..<OffloadWatchdog.maxStartResends {
            XCTAssertEqual(OffloadWatchdog.onSilence(family: .whoop4, sawHistory: false, resends: sent, linkReady: true),
                           .resendRequest)
        }
        XCTAssertEqual(OffloadWatchdog.onSilence(family: .whoop4, sawHistory: false,
                                                 resends: OffloadWatchdog.maxStartResends, linkReady: true), .endSession)
    }

    func testSilenceMidDrainKeepsTheLongWaitAndNeverRepeats() {
        XCTAssertEqual(OffloadWatchdog.silenceSeconds(family: .whoop4, sawHistory: true), 60)
        XCTAssertEqual(OffloadWatchdog.onSilence(family: .whoop4, sawHistory: true, resends: 0, linkReady: true), .endSession)
    }

    func testSilentStartOnADeadLinkEndsTheSession() {
        XCTAssertEqual(OffloadWatchdog.onSilence(family: .whoop4, sawHistory: false, resends: 0, linkReady: false), .endSession)
    }

    func testWhoop5KeepsItsSingleRequest() {
        XCTAssertEqual(OffloadWatchdog.silenceSeconds(family: .whoop5, sawHistory: false), 60)
        XCTAssertEqual(OffloadWatchdog.onSilence(family: .whoop5, sawHistory: false, resends: 0, linkReady: true), .endSession)
    }

    /// Unprompted traffic must not pass for a served request, or a silent start would wait the long timeout.
    func testOnlyHistoryAndMetadataProveServing() {
        func frame(_ type: UInt8, at index: Int) -> [UInt8] {
            var f = [UInt8](repeating: 0, count: 16); f[index] = type; return f
        }
        for type: UInt8 in [47, 49, 56] {
            XCTAssertTrue(OffloadWatchdog.provesServing(frame(type, at: 4), family: .whoop4))
            XCTAssertTrue(OffloadWatchdog.provesServing(frame(type, at: 8), family: .whoop5))
        }
        for type: UInt8 in [40, 43, 48, 50] {
            XCTAssertFalse(OffloadWatchdog.provesServing(frame(type, at: 4), family: .whoop4))
        }
        XCTAssertFalse(OffloadWatchdog.provesServing([0xAA, 0, 0, 0], family: .whoop4))
    }

    /// EVENT and console frames arrive unprompted; before serving starts they must not postpone the resend.
    func testUnpromptedFramesDoNotRestartTheClockBeforeServing() {
        func frame(_ type: UInt8, at index: Int) -> [UInt8] {
            var f = [UInt8](repeating: 0, count: 16); f[index] = type; return f
        }
        for type: UInt8 in [48, 50] {
            XCTAssertFalse(OffloadWatchdog.restartsClock(frame(type, at: 4), family: .whoop4, sawHistory: false))
            XCTAssertTrue(OffloadWatchdog.restartsClock(frame(type, at: 4), family: .whoop4, sawHistory: true))
            XCTAssertTrue(OffloadWatchdog.restartsClock(frame(type, at: 8), family: .whoop5, sawHistory: false))
        }
        for type: UInt8 in [47, 49, 56] {
            XCTAssertTrue(OffloadWatchdog.restartsClock(frame(type, at: 4), family: .whoop4, sawHistory: false))
        }
    }

    func testAlarmArmIsHeldOnlyDuringASyncAndNeverWhenImminent() {
        XCTAssertTrue(AlarmArmDeferral.shouldHold(backfilling: true, secondsUntilAlarm: 8 * 3600))
        XCTAssertFalse(AlarmArmDeferral.shouldHold(backfilling: false, secondsUntilAlarm: 8 * 3600))
        XCTAssertFalse(AlarmArmDeferral.shouldHold(backfilling: true, secondsUntilAlarm: 600))
        // The longest hold must still land before the closest alarm it can be applied to.
        XCTAssertLessThan(TimeInterval(AlarmArmDeferral.maxHoldSeconds), AlarmArmDeferral.imminentSeconds)
    }

    func testFirstSyncAlwaysRuns() {
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .periodic, now: 1000, lastBackfillAt: nil))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: nil))
    }

    func testManualAlwaysRunsRegardlessOfFloorOrStreak() {
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .manual, now: 1000, lastBackfillAt: 999, emptyStreak: 99))
    }

    // #364: the expedited auto-continue is deliberately un-floored like .manual — it must run even
    // immediately after the previous backfill (a 60s session just ended). Its runaway protection lives in
    // BLEManager's consecutive-cap + trim spin-detector, NOT in this policy, so the floor must NOT block it.
    func testAutoContinueAlwaysRunsRegardlessOfFloorOrStreak() {
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .autoContinue, now: 1000, lastBackfillAt: 999, emptyStreak: 99))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .autoContinue, now: 1000, lastBackfillAt: 1000))
    }

    func testBaselineFloors() {
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: 1000 - fe + 1))
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: 1000 - fe))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 10000, lastBackfillAt: 10000 - fp + 1))
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .periodic, now: 10000, lastBackfillAt: 10000 - fp))
    }

    func testEmptyStreakBacksOffStrap() {
        // 200s elapsed: passes at baseline (floor 90), blocked once the 4x cap applies (floor 360).
        let last = 1000.0 - 200
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 0))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 5))
    }

    func testBackoffIsGraduatedThenCapped() {
        // streak 3 → 2x floor (180s): 100s elapsed passes at baseline, blocked at 2x.
        let last = 1000.0 - 100
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 0))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 3))
        // cap holds: a huge streak never stretches beyond 4x (floor 360); 360s elapsed still passes.
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: 1000 - fe * 4, emptyStreak: 99))
    }

    func testBackoffNeverDelaysConnectOrForeground() {
        let last = 1000 - fe   // exactly at the baseline event floor
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .connect, now: 1000, lastBackfillAt: last, emptyStreak: 99))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .foreground, now: 1000, lastBackfillAt: last, emptyStreak: 99))
    }

    // MARK: - #160: future-dated clock backoff

    /// #160: a future-dated-clock strap's recurring automatic offloads are SKIPPED ENTIRELY (not just
    /// throttled) — each ~60s offload starves the WHOOP4 realtime-HR re-arm, and #1012 won't trust the
    /// range anyway. `.strap` never runs while `clockUntrusted`, no matter how long since the last pass.
    func testClockUntrustedSkipsStrapEntirely() {
        // A huge elapsed that would trivially pass every floor: still skipped when the clock is untrusted.
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 0, clockUntrusted: false))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 0, clockUntrusted: true))
    }

    func testClockUntrustedSkipsPeriodicEntirely() {
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .periodic, now: 1_000_000, lastBackfillAt: 0,
                                                clockUntrusted: false))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 1_000_000, lastBackfillAt: 0,
                                                clockUntrusted: true))
    }

    /// The skip is independent of `emptyStreak`: a clock-untrusted strap that is ALSO banking real rows
    /// (emptyStreak 0) is skipped just the same as one with a long empty streak.
    func testClockUntrustedSkipRegardlessOfEmptyStreak() {
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 0, clockUntrusted: true))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 99, clockUntrusted: true))
    }

    /// clockUntrusted must never delay a user- or connection-driven sync — the .connect pass is exactly
    /// how a self-corrected clock gets picked up again after the automatic triggers were skipped.
    func testClockUntrustedNeverDelaysConnectForegroundManualOrAutoContinue() {
        let last = 1000 - fe
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .connect, now: 1000, lastBackfillAt: last, clockUntrusted: true))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .foreground, now: 1000, lastBackfillAt: last, clockUntrusted: true))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .manual, now: 1000, lastBackfillAt: 999, clockUntrusted: true))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .autoContinue, now: 1000, lastBackfillAt: 999, clockUntrusted: true))
    }
}
