import Foundation
import Testing
@testable import TicklessCore

@Suite struct StoredChangeTests {
    @Test func aDeletedEntryComesBackWithItsIDAndEveryField() throws {
        let store = try DataStore.inMemory()
        let work = store.addProject(name: "Work")
        let id = store.addEntry(start: 100, end: 400, projectID: work, title: "Call", notes: "n", billing: .billed)
        let before = store.entries(ids: [id])
        let change = store.recording(entryIDs: [id], activityIDs: []) { store.deleteEntries(ids: [id]); return [] }
        #expect(store.entries(ids: [id]).isEmpty)
        #expect(store.apply(change.reversed))
        #expect(store.entries(ids: [id]) == before)
        #expect(store.apply(change))
        #expect(store.entries(ids: [id]).isEmpty)
    }

    @Test func undoingANewEntryRemovesOnlyThatEntry() throws {
        let store = try DataStore.inMemory()
        let kept = store.addEntry(start: 0, end: 50, projectID: nil, title: "Kept")
        let change = store.recording(entryIDs: [], activityIDs: []) {
            [store.addEntry(start: 100, end: 200, projectID: nil, title: "New")]
        }
        #expect(store.apply(change.reversed))
        #expect(store.entries(from: 0, to: 1000).map(\.id) == [kept])
    }

    @Test func undoIsRefusedWhenTheEntryChangedSince() throws {
        let store = try DataStore.inMemory()
        let id = store.addEntry(start: 0, end: 50, projectID: nil, title: "A")
        var entry = store.entries(ids: [id])[0]
        let change = store.recording(entryIDs: [id], activityIDs: []) {
            entry.title = "B"
            store.updateEntry(entry)
            return []
        }
        entry.title = "C"
        store.updateEntry(entry)
        #expect(!store.apply(change.reversed))
        #expect(store.entries(ids: [id])[0].title == "C")
    }

    @Test func filingGoesBackToItsProjectAndToTheRules() throws {
        let store = try DataStore.inMemory()
        let a = store.addProject(name: "A"), b = store.addProject(name: "B")
        let id = store.insertActivity(start: 0, end: 60, sample: Sample(time: 0, bundleID: "x", app: "X"), projectID: a)
        let change = store.recording(entryIDs: [], activityIDs: [id]) { store.assign(activityIDs: [id], to: b); return [] }
        #expect(store.filings(ids: [id]) == [Filing(id: id, projectID: b, manual: true)])
        #expect(store.apply(change.reversed))
        #expect(store.filings(ids: [id]) == [Filing(id: id, projectID: a, manual: false)])
    }

    @Test func undoIsRefusedWhenTheOldProjectIsGone() throws {
        let store = try DataStore.inMemory()
        var errors: [String] = []
        store.onError = { errors.append($0) }
        let a = store.addProject(name: "A"), b = store.addProject(name: "B")
        let id = store.addEntry(start: 0, end: 50, projectID: a, title: "T")
        var entry = store.entries(ids: [id])[0]
        let change = store.recording(entryIDs: [id], activityIDs: []) {
            entry.projectID = b
            store.updateEntry(entry)
            return []
        }
        store.deleteProject(id: a)
        #expect(!store.apply(change.reversed))
        #expect(store.entries(ids: [id])[0].projectID == b)
        #expect(errors.isEmpty)
    }
}
