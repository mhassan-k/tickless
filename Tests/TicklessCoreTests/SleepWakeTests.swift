import Foundation
import Testing
@testable import TicklessCore

@Suite struct SleepWakeTests {
    private let day = 1_700_000_000.0

    private func sample(_ t: Double, _ app: String = "Xcode") -> Sample {
        Sample(time: t, bundleID: "test." + app.lowercased(), app: app, title: "Tracker.swift")
    }

    @Test func lockedOrSwitchedAwaySessionsAreAway() {
        #expect(Presence.isAway(session: ["CGSSessionScreenIsLocked": NSNumber(value: true)]))
        #expect(Presence.isAway(session: ["kCGSSessionOnConsoleKey": NSNumber(value: false)]))
        #expect(!Presence.isAway(session: ["kCGSSessionOnConsoleKey": NSNumber(value: true)]))
        // After unlocking, macOS drops the key rather than setting it to false.
        #expect(!Presence.isAway(session: ["kCGSSessionOnConsoleKey": NSNumber(value: true), "CGSSessionUserNameKey": "me"]))
        #expect(!Presence.isAway(session: ["CGSSessionScreenIsLocked": NSNumber(value: false)]))
    }

    @Test func anUnreadableSessionNeverStopsTracking() {
        #expect(!Presence.isAway(session: nil))
        #expect(!Presence.isAway(session: [:]))
    }

    @Test func aHangingCaptureIsGivenUpAndTrackingGoesOn() {
        var slot = CaptureSlot(timeout: 6)
        let first = slot.begin(at: day)
        #expect(first != nil)
        // Only one capture at a time.
        let overlapping = slot.begin(at: day + 2)
        #expect(overlapping == nil)
        #expect(!slot.isStalled(at: day + 2))
        // Six seconds on, it counts as hanging.
        #expect(slot.isStalled(at: day + 6))

        // When it finally returns, its old answer is dropped and the slot is free again.
        let late = slot.finish(first!, at: day + 40)
        #expect(late == false)
        #expect(!slot.isStalled(at: day + 40))
        let second = slot.begin(at: day + 40)
        #expect(second != nil && second != first)
        let onTime = slot.finish(second!, at: day + 40.3)
        #expect(onTime)
    }

    @Test func aStaleAnswerCannotFreeTheSlotOfANewerCapture() {
        var slot = CaptureSlot()
        let first = slot.begin(at: day)!
        let firstDone = slot.finish(first, at: day + 1)
        #expect(firstDone)
        let second = slot.begin(at: day + 2)!
        let stale = slot.finish(first, at: day + 3)
        #expect(stale == false)
        let blocked = slot.begin(at: day + 3)
        #expect(blocked == nil)
        let secondDone = slot.finish(second, at: day + 3)
        #expect(secondDone)
    }

    @Test func timeAsleepIsNeverCounted() throws {
        let store = try DataStore.inMemory()
        let recorder = ActivityRecorder(store: store, engine: RulesEngine(rules: []))
        // Working, then the lid closes without any notice reaching the app.
        for t in stride(from: 0.0, through: 60, by: 2) { recorder.record(sample(day + t)) }
        // An hour later the same window is still in front.
        let wake = day + 3660
        for t in stride(from: 0.0, through: 30, by: 2) { recorder.record(sample(wake + t)) }
        recorder.close(at: wake + 31)

        let rows = store.activities(from: day, to: day + 7200)
        #expect(rows.count == 2)
        #expect(store.trackedSeconds(from: day, to: day + 7200) == 60 + 31)
    }

    @Test func closingOnLockKeepsTheTimeUpToTheLock() throws {
        let store = try DataStore.inMemory()
        let recorder = ActivityRecorder(store: store, engine: RulesEngine(rules: []))
        for t in stride(from: 0.0, through: 20, by: 2) { recorder.record(sample(day + t)) }
        recorder.close(at: day + 21)
        // A late duplicate of the lock notice changes nothing.
        recorder.close(at: day + 25)
        #expect(store.trackedSeconds(from: day, to: day + 600) == 21)
        // Back after unlocking: a fresh row starts, the locked minutes stay out.
        recorder.record(sample(day + 300))
        recorder.record(sample(day + 302))
        #expect(store.activities(from: day, to: day + 600).count == 2)
        #expect(store.trackedSeconds(from: day, to: day + 600) == 23)
    }
}

@Suite struct TimelineZoomTests {
    private let day = TimeWindow(lo: 0, hi: 17 * 3600)

    @Test func zoomingKeepsThePointUnderThePointerInPlace() {
        let anchor = 4 * 3600.0
        let closer = TimelineZoom.zoom(day, by: 4, anchor: anchor, bounds: day)
        #expect(closer.span == day.span / 4)
        let before = (anchor - day.lo) / day.span
        let after = (anchor - closer.lo) / closer.span
        #expect(abs(before - after) < 1e-9)
    }

    @Test func zoomStopsAtHalfAnHourAndAtTheWholeDay() {
        let close = TimelineZoom.zoom(day, by: 1000, anchor: 3600, bounds: day)
        #expect(close.span == TimelineZoom.minSpan)
        let far = TimelineZoom.zoom(close, by: 0.0001, anchor: 3600, bounds: day)
        #expect(far == day)
        #expect(!TimelineZoom.isZoomed(far, in: day))
        #expect(TimelineZoom.isZoomed(close, in: day))
    }

    @Test func zoomingNearAnEdgeStaysInsideTheDay() {
        let edge = TimelineZoom.zoom(day, by: 3, anchor: day.hi, bounds: day)
        #expect(edge.hi == day.hi)
        #expect(edge.lo >= day.lo)
    }

    @Test func panningStopsAtEitherEndOfTheDay() {
        let window = TimeWindow(lo: 3600, hi: 7200)
        #expect(TimelineZoom.pan(window, by: 1800, bounds: day) == TimeWindow(lo: 5400, hi: 9000))
        #expect(TimelineZoom.pan(window, by: -99_999, bounds: day) == TimeWindow(lo: 0, hi: 3600))
        #expect(TimelineZoom.pan(window, by: 99_999, bounds: day) == TimeWindow(lo: day.hi - 3600, hi: day.hi))
    }

    @Test func labelsGetFinerAsTheStripZoomsIn() {
        // The whole day across 1,800 points: one label an hour.
        #expect(TimelineZoom.tickStep(pointsPerSecond: 1800 / (17 * 3600)) == 3600)
        // A narrow window: every two hours.
        #expect(TimelineZoom.tickStep(pointsPerSecond: 600 / (17 * 3600)) == 7200)
        // Two hours across the strip: every five minutes.
        #expect(TimelineZoom.tickStep(pointsPerSecond: 1800 / 7200.0) == 300)
        // Half an hour across a narrow strip still leaves room for each label.
        let pps = 600 / 1800.0
        let step = TimelineZoom.tickStep(pointsPerSecond: pps)
        #expect(step * pps >= 56)
    }
}
