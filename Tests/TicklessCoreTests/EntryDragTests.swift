import Foundation
import Testing
@testable import TicklessCore

@Suite struct EntryDragTests {
    private func span(_ part: EntryDrag.Part, _ seconds: Double, from start: Double = 36000, to end: Double = 39600) -> [Double] {
        let entry = TimeEntry(id: 1, start: start, end: end, projectID: nil, title: "", notes: "", billing: .undetermined)
        let out = EntryDrag.dragged(entry, part, by: seconds, in: 0...86400)
        return [out.start, out.end]
    }

    @Test func movingSnapsToFiveMinutesAndKeepsTheLength() {
        #expect(span(.whole, 1000) == [36900, 40500])
    }

    @Test func anEdgeLandsOnAFiveMinuteMark() {
        #expect(span(.end, 1000) == [36000, 40500])
        #expect(span(.start, -1000) == [35100, 39600])
    }

    @Test func anEntryIsNeverShorterThanFiveMinutes() {
        #expect(span(.start, 9000) == [39300, 39600])
        #expect(span(.end, -9000) == [36000, 36300])
    }

    @Test func movingStopsAtTheEdgesOfTheDay() {
        #expect(span(.whole, 90000) == [82800, 86400])
        #expect(span(.whole, -90000) == [0, 3600])
        #expect(span(.end, 90000) == [36000, 86400])
    }

    @Test func anEntryFromTheDayBeforeKeepsItsStart() {
        #expect(span(.end, 600, from: -3600, to: 3600) == [-3600, 4200])
        #expect(span(.end, -9000, from: -3600, to: 3600) == [-3600, 300])
        #expect(span(.start, 600, from: -3600, to: 3600) == [-3600, 3600])
        #expect(span(.whole, 600, from: -3600, to: 3600) == [-3600, 3600])
    }
}
