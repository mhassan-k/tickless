import Foundation
import Testing
@testable import TicklessCore

@Suite struct FocusTests {
    private let t0 = 1_700_000_000.0

    private func activity(_ id: Int64, _ app: String, _ start: Double, _ end: Double) -> Activity {
        Activity(id: id, start: t0 + start, end: t0 + end, bundleID: "test." + app.lowercased(), app: app,
                 title: "", url: "", path: "", projectID: nil, manual: false)
    }

    @Test func theCountdownReadsFromTheClock() {
        let timer = FocusTimer(phase: .focus, duration: 1500, startedAt: t0)
        #expect(timer.remaining(at: t0) == 1500)
        #expect(timer.remaining(at: t0 + 60) == 1440)
        #expect(timer.progress(at: t0 + 750) == 0.5)
        #expect(!timer.isFinished(at: t0 + 1499))
        #expect(timer.isFinished(at: t0 + 1500))
        // Long after the end, as after a night asleep, it stays at zero.
        #expect(timer.remaining(at: t0 + 90_000) == 0)
        #expect(timer.elapsed(at: t0 + 90_000) == 1500)
    }

    @Test func pausedTimeIsNotCounted() {
        var timer = FocusTimer(phase: .focus, duration: 1500, startedAt: t0)
        timer.pause(at: t0 + 100)
        #expect(timer.isPaused)
        // The countdown holds while paused.
        #expect(timer.remaining(at: t0 + 400) == 1400)
        timer.resume(at: t0 + 400)
        #expect(!timer.isPaused)
        #expect(timer.remaining(at: t0 + 500) == 1300)
        #expect(timer.endsAt == t0 + 1800)
        // Pausing twice, or resuming when not paused, changes nothing.
        timer.resume(at: t0 + 600)
        #expect(timer.remaining(at: t0 + 600) == 1200)
    }

    @Test func theCountdownIsWrittenLikeAClock() {
        #expect(FocusClock.countdown(1500) == "25:00")
        #expect(FocusClock.countdown(1499.2) == "25:00")
        #expect(FocusClock.countdown(245) == "4:05")
        #expect(FocusClock.countdown(0.4) == "0:01")
        #expect(FocusClock.countdown(0) == "0:00")
        #expect(FocusClock.countdown(3725) == "1:02:05")
    }

    @Test func extendingAddsToTheCountdown() {
        var timer = FocusTimer(phase: .focus, duration: 1500, startedAt: t0)
        timer.extend(by: 300)
        #expect(timer.remaining(at: t0 + 1500) == 300)
    }

    @Test func aSavedTimerComesBackTheSame() throws {
        var timer = FocusTimer(phase: .shortBreak, duration: 300, startedAt: t0, intent: "Write the docs")
        timer.pause(at: t0 + 10)
        let data = try JSONEncoder().encode(timer)
        #expect(try JSONDecoder().decode(FocusTimer.self, from: data) == timer)
    }

    @Test func everyFourthRoundEndsInALongBreak() {
        let plan = FocusPlan.standard
        #expect(plan.breakAfter(finishedRounds: 1) == .shortBreak)
        #expect(plan.breakAfter(finishedRounds: 3) == .shortBreak)
        #expect(plan.breakAfter(finishedRounds: 4) == .longBreak)
        #expect(plan.breakAfter(finishedRounds: 8) == .longBreak)
        #expect(plan.seconds(for: .focus) == 1500)
        #expect(plan.seconds(for: .longBreak) == 900)
    }

    @Test func plansStayInARange() {
        let plan = FocusPlan(focusMinutes: 0, shortBreakMinutes: 500, longBreakMinutes: 15, roundsBeforeLongBreak: 0).clamped
        #expect(plan.focusMinutes == 1)
        #expect(plan.shortBreakMinutes == 180)
        #expect(plan.roundsBeforeLongBreak == 1)
    }

    @Test func theReviewSaysWhereTheRoundWent() {
        let activities = [
            activity(1, "Xcode", -300, 600),      // starts before the round
            activity(2, "Safari", 600, 700),
            activity(3, "Xcode", 700, 1200),
            activity(4, "Xcode", 1200, 1300),     // same app, new window: not a switch
            // 1300 to 1500: nothing recorded
            activity(5, "Mail", 1600, 1700),      // after the round
        ]
        let review = FocusReview.build(from: t0, to: t0 + 1500, activities: activities)
        #expect(review.trackedSeconds == 1300)
        #expect(review.awaySeconds == 200)
        #expect(review.switches == 2)
        #expect(review.apps.map(\.name) == ["Xcode", "Safari"])
        #expect(review.apps.first?.seconds == 1200)
        #expect(abs(review.mainShare - 1200.0 / 1300.0) < 0.0001)
    }

    @Test func aRoundWithNothingRecordedIsAllAway() {
        let review = FocusReview.build(from: t0, to: t0 + 1500, activities: [])
        #expect(review.awaySeconds == 1500)
        #expect(review.mainShare == 0)
        #expect(review.switches == 0)
    }

    @Test func focusRoundsAreStoredAndErased() throws {
        let store = try DataStore.inMemory()
        let id = store.addFocusSession(start: t0, end: t0 + 1500, planned: 1500, focused: 1500,
                                       intent: "Ship the timer", completed: true)
        store.addFocusSession(start: t0 + 2000, end: t0 + 2600, planned: 1500, focused: 600,
                              intent: "", completed: false)
        let saved = store.focusSessions(from: t0, to: t0 + 86400)
        #expect(saved.map(\.id).first == id)
        #expect(saved.map(\.completed) == [true, false])
        #expect(saved.first?.intent == "Ship the timer")
        #expect(store.focusSessions(from: t0 + 3000, to: t0 + 86400).isEmpty)
        store.deleteFocusSession(id: id)
        #expect(store.focusSessions(from: t0, to: t0 + 86400).count == 1)
        store.eraseRecordedData()
        #expect(store.focusSessions(from: t0, to: t0 + 86400).isEmpty)
    }
}
