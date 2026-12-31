import Foundation
import Testing
@testable import TicklessCore

/// 2026-03-10 00:00:00 UTC, a Tuesday.
private let day: Double = 1_773_100_800

private func parser(_ zone: String = "UTC", now: Double = day + 15.5 * 3600) -> QuickParser {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    let acme = Project(id: 1, parentID: nil, name: "Acme", colorIndex: 0, productivity: 0.5, hourlyRate: 0, sort: 1)
    let last = TimeEntry(id: 9, start: day - 14 * 3600, end: day - 13 * 3600, projectID: nil, title: "Kickoff", notes: "",
                         billing: .undetermined)
    return QuickParser(tree: ProjectTree([acme]), lastEntry: last, calendar: calendar, now: Date(timeIntervalSince1970: now))
}

/// A line that is only partly clear must not become a confident entry.
@Suite struct QuickGuessTests {
    @Test(arguments: [
        // Lengths that are part of a longer one.
        "2-3 hours research", "10-15 minutes standup", "2 to 3 hours research", "call 14h-15h",
        "call 1h 30",
        // Dates and days that cannot be placed.
        "call 5 March 2-3pm", "call March 5 2-3pm", "call 2026-03-05 2-3pm", "call on 3/5 2-3pm", "call 2 days ago 2-3pm",
        "next monday 2-3pm", "call next friday 2-3pm", "the day before yesterday 2-3pm", "Monday call 2-3pm",
        "اجتماع الأحد القادم من 2 إلى 3", "اجتماع أول أمس من 2 إلى 3", "اجتماع أول من أمس من 2 إلى 3", "اجتماع 5 مارس من 2 إلى 3",
        // Times told from now.
        "call 30 minutes ago", "call in 30 minutes", "started 2 hours ago", "اجتماع قبل ساعة", "اجتماع بعد ساعة",
        // Numbers that are not times.
        "Review pages 10-15", "Read chapters 3-4", "Phase 1-2 planning", "Trip Jan 5-6", "Conference March 10-11",
        "invoice #10-12 to Acme", "مراجعة صفحات 10-15",
        // Two times.
        "call 2-3pm and 4-5pm",
        // Edits that are not understood.
        "move it 30 minutes later", "move it back 30 minutes", "extend it by 30m", "shorten it by 15m",
        "move the last entry 1 hour earlier", "make the entry 30m", "make it nice 30m", "make it 1h 30", "مدده 30 دقيقة", "delete the last one 30m",
        // Phrases that change what the number means.
        "1h buy 5m cable", "call half past 2 to 3", "call quarter to 3-4", "اجتماع ثلاثة أرباع ساعة", "read chapters from 3 to 4",
        "قراءة الفصول من 3 إلى 4",
    ])
    func refusesToGuess(_ line: String) {
        #expect(parser().read(line) == .unknown)
    }

    @Test(arguments: ["move it to Acme Internal", "move it to Acme 2-3pm", "move it to Acme and mark it billable", "انقله إلى Acme الجديدة"])
    func movesOnlyToAWholeProjectName(_ line: String) {
        guard case .noProject = parser().read(line) else {
            Issue.record("\(parser().read(line))")
            return
        }
    }

    /// Title, start and end in hours of 10 March.
    @Test(arguments: [
        ("Standup 9am 15m", "Standup", 9, 9.25), ("call at 2pm 30m", "call", 14, 14.5), ("call at 2pm, 30m", "call", 14, 14.5),
        ("30m call at 2pm", "call", 14, 14.5), ("45m standup at 9am", "standup", 9, 9.75), ("call 9:30 15m", "call", 9.5, 9.75),
        ("Lunch 12:30 45m", "Lunch", 12.5, 13.25), ("call at 2 30m", "call", 14, 14.5), ("اجتماع الساعة 2 نصف ساعة", "اجتماع", 14, 14.5),
        ("call .5h", "call", 15, 15.5), ("call 1,5h", "call", 14, 15.5), ("اجتماع ١٫٥ ساعة", "اجتماع", 14, 15.5),
        ("اجتماع ١،٥ ساعة", "اجتماع", 14, 15.5), ("Buy 5m cable 1h", "Buy 5m cable", 14.5, 15.5),
        ("اجتماع يوم الأحد الماضي من 2 إلى 3", "اجتماع", 14 - 48, 15 - 48),
        ("forty-five minutes review", "review", 14.75, 15.5), ("thirty minutes standup", "standup", 15, 15.5),
        ("quarter of an hour call", "call", 15.25, 15.5), ("call three quarters of an hour", "call", 14.75, 15.5),
        ("call an hour and 15 minutes", "call", 14.25, 15.5), ("call one hour and thirty minutes", "call", 14, 15.5),
        ("call 1h, 30m", "call", 14, 15.5), ("call 2 hours and a half", "call", 13, 15.5), ("call 2 and a half hours", "call", 13, 15.5),
        ("1-hour call", "call", 14.5, 15.5), ("اجتماع ساعة و30 دقيقة", "اجتماع", 14, 15.5), ("اجتماع ساعة و 30 دقيقة", "اجتماع", 14, 15.5),
        ("اجتماع ساعة وربع", "اجتماع", 14.25, 15.5), ("اجتماع ساعة إلا ربع", "اجتماع", 14.75, 15.5), ("اجتماع نص ساعة", "اجتماع", 15, 15.5),
        ("اجتماع ساعتين ونصف", "اجتماع", 13, 15.5), ("اجتماع 3 ساعات ونصف", "اجتماع", 12, 15.5), ("اجتماع ثلاث ساعات", "اجتماع", 12.5, 15.5),
        ("اجتماع ثلاثين دقيقة", "اجتماع", 15, 15.5),
        ("dinner 8-9 tonight", "dinner", 20, 21), ("call 8-9 in the evening", "call", 20, 21), ("gym 6-7 this morning", "gym", 6, 7),
        ("عشاء من 8 إلى 9 ليلًا", "عشاء", 20, 21), ("رياضة من 5 إلى 6 فجرًا", "رياضة", 5, 6), ("call 8-9pm tonight", "call", 20, 21),
        ("Black Friday campaign 2-3pm", "Black Friday campaign", 14, 15), ("prepare Monday meeting 2-3pm", "prepare Monday meeting", 14, 15),
        ("Monday.com setup 2-3pm", "Monday.com setup", 14, 15), ("yesterday's notes 2-3pm", "yesterday's notes", 14, 15),
        ("last tuesday review 2-3pm", "review", 14 - 168, 15 - 168), ("9-5 workshop", "workshop", 9, 17), ("call 2-3", "call", 14, 15),
        ("Phase 2 30m", "Phase 2", 15, 15.5), ("24/7 support 2-3pm", "24/7 support", 14, 15), ("shift 22:00-06:00", "shift", 22, 30),
        ("15 minute demo 2-3pm", "15 minute demo", 14, 15),
    ] as [(String, String, Double, Double)])
    func readsTheWholeTime(_ line: String, _ title: String, _ from: Double, _ to: Double) {
        #expect(parser().read(line) == .ready(.add(TimeEntry(id: 0, start: day + from * 3600, end: day + to * 3600, projectID: nil,
                                                              title: title, notes: "", billing: .undetermined))))
    }

    @Test(arguments: [
        ("non billable admin 2-3pm", "admin", BillingStatus.notBillable), ("admin 2-3pm not-billable", "admin", .notBillable),
        ("admin 2-3pm isn't billable", "admin", .notBillable), ("call 2-3 billable", "call", .billable),
        ("invoice 2-3pm not paid", "invoice not paid", .undetermined), ("invoice 2-3pm not yet billed", "invoice not yet billed", .undetermined),
        ("chase until paid 2-3pm", "chase until paid", .undetermined),
        ("فاتورة من 2 إلى 3 غير مدفوع", "فاتورة غير مدفوع", .undetermined),
        ("فاتورة من 2 إلى 3 لم تمت الفوترة", "فاتورة لم تمت الفوترة", .undetermined),
    ])
    func neverReversesABillingStatus(_ line: String, _ title: String, _ billing: BillingStatus) {
        #expect(parser().read(line) == .ready(.add(TimeEntry(id: 0, start: day + 14 * 3600, end: day + 15 * 3600, projectID: nil,
                                                              title: title, notes: "", billing: billing))))
    }

    @Test func aTypedLengthStaysThatLengthAcrossAClockChange() {
        // Clocks in Berlin go from 02:00 to 03:00 on 29 March 2026. Noon that day is 10:00 UTC.
        guard case .ready(.add(let entry)) = parser("Europe/Berlin", now: 1_774_778_400).read("watch at 1am for 3h") else {
            Issue.record("Not read")
            return
        }
        #expect(entry.duration == 3 * 3600)
    }
}
