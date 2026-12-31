import Foundation
import Testing
@testable import TicklessCore

/// 2026-03-10 00:00:00 UTC, a Tuesday.
private let day: Double = 1_773_100_800

private func calendar(_ zone: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: zone)!
    return c
}

@Suite struct QuickTimeTests {
    private let time = QuickTime(calendar: calendar("UTC"), now: Date(timeIntervalSince1970: day + 15.5 * 3600))

    private static func span(_ from: Double, _ to: Double, on offset: Double = 0) -> QuickTime.Reading {
        .span(start: day + offset * 86400 + from * 3600, end: day + offset * 86400 + to * 3600)
    }

    @Test(arguments: [
        ("Acme call 2-3pm", span(14, 15), "Acme call"),
        ("from 2 to 3 review", span(14, 15), "review"),
        ("9-5 workshop", span(9, 17), "workshop"),
        ("11-1pm lunch", span(11, 13), "lunch"),
        ("sync 14:00-15:30", span(14, 15.5), "sync"),
        ("sync 2:30-3", span(14.5, 15), "sync"),
        ("sync 09:00-10:00", span(9, 10), "sync"),
        ("call at 2pm for 30m", span(14, 14.5), "call"),
        ("call 30m at 2pm", span(14, 14.5), "call"),
        ("2 to 3 p.m. call", span(14, 15), "call"),
        ("Standup 30m", .length(1800), "Standup"),
        ("Standup for half an hour", .length(1800), "Standup"),
        ("deep work 1h 30m", .length(5400), "deep work"),
        ("deep work 1h30", .length(5400), "deep work"),
        ("deep work 1.5h", .length(5400), "deep work"),
        ("deep work two hours", .length(7200), "deep work"),
        ("planning yesterday 10-11", span(10, 11, on: -1), "planning"),
        ("planning tomorrow 10-11", span(10, 11, on: 1), "planning"),
        ("planning on monday 10-11", span(10, 11, on: -1), "planning"),
        ("planning tuesday 10-11", span(10, 11), "planning"),
        ("deploy 11pm-1am", span(23, 25), "deploy"),
        ("Q1 plan for 10-15 people 2-3pm", span(14, 15), "Q1 plan for 10-15 people"),
        ("interview 5-6 people 30m", .length(1800), "interview 5-6 people"),
        ("one to one 30m", .length(1800), "one to one"),
        ("مكالمة من 2 إلى 3 أمس", span(14, 15, on: -1), "مكالمة"),
        ("مكالمة من ٢ إلى ٣ م", span(14, 15), "مكالمة"),
        ("اجتماع ٣٠ دقيقة", .length(1800), "اجتماع"),
        ("اجتماع نصف ساعة", .length(1800), "اجتماع"),
        ("اجتماع لمدة ساعة", .length(3600), "اجتماع"),
        ("اجتماع ساعتين", .length(7200), "اجتماع"),
        ("call at 2pm", .none, "call at 2pm"),
        ("release 2026-03-10", .none, "release 2026-03-10"),
        ("standup yesterday 30m", .none, "standup yesterday 30m"),
        ("call 3pm-3pm", .bad, "call"),
        ("call 5pm-3pm", .bad, "call"),
        ("call 15:00-14:00", .bad, "call"),
        ("call 30h", .bad, "call"),
        ("call 0m", .bad, "call"),
    ])
    func reads(_ line: String, _ reading: QuickTime.Reading, _ rest: String) {
        let out = time.read(line)
        #expect(out.reading == reading)
        #expect(out.rest == rest)
    }

    @Test func aClockChangeKeepsTheTypedTimes() {
        // Clocks in Berlin go from 02:00 to 03:00 on 29 March 2026.
        let berlin = calendar("Europe/Berlin")
        let noon = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 12))!
        guard case .span(let start, let end) = QuickTime(calendar: berlin, now: noon).read("1-4am").reading else {
            Issue.record("No span")
            return
        }
        #expect(berlin.component(.hour, from: Date(timeIntervalSince1970: start)) == 1)
        #expect(berlin.component(.hour, from: Date(timeIntervalSince1970: end)) == 4)
        #expect(end - start == 7200)
    }
}
