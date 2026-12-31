import Foundation

/// Where an activity is filed, and whether by hand.
public struct Filing: Equatable {
    public let id: Int64
    public let projectID: Int64?
    public let manual: Bool

    public init(id: Int64, projectID: Int64?, manual: Bool) {
        self.id = id
        self.projectID = projectID
        self.manual = manual
    }
}

/// A change to entries and filing with what was there before and after, so it can be undone.
/// An entry on one side only was added or deleted.
public struct StoredChange: Equatable {
    public var entriesBefore: [TimeEntry] = []
    public var entriesAfter: [TimeEntry] = []
    public var filingBefore: [Filing] = []
    public var filingAfter: [Filing] = []

    public init() {}

    public var reversed: StoredChange {
        var out = StoredChange()
        out.entriesBefore = entriesAfter
        out.entriesAfter = entriesBefore
        out.filingBefore = filingAfter
        out.filingAfter = filingBefore
        return out
    }

    public var isEmpty: Bool { entriesBefore == entriesAfter && filingBefore == filingAfter }
}

public extension DataStore {
    /// The entries with these ids, by id. Ids that do not exist are skipped.
    func entries(ids: [Int64]) -> [TimeEntry] {
        rows(ids, "SELECT id, start, end, project_id, title, notes, billing FROM entries WHERE id=?") {
            TimeEntry(id: $0.int(0), start: $0.double(1), end: $0.double(2), projectID: $0.optInt(3),
                      title: $0.text(4), notes: $0.text(5),
                      billing: BillingStatus(rawValue: $0.text(6)) ?? .undetermined)
        }
    }

    /// Where the activities with these ids are filed, by id. Ids that do not exist are skipped.
    func filings(ids: [Int64]) -> [Filing] {
        rows(ids, "SELECT id, project_id, manual FROM activities WHERE id=?") {
            Filing(id: $0.int(0), projectID: $0.optInt(1), manual: $0.int(2) != 0)
        }
    }

    private func rows<T>(_ ids: [Int64], _ sql: String, _ map: (Row) -> T) -> [T] {
        do {
            return try Set(ids).sorted().flatMap { try db.query(sql, [$0], map) }
        } catch {
            onError?("\(error)")
            return []
        }
    }

    /// Runs `body` and records what it did to these entries and activities.
    /// `body` returns the ids of any entries it created.
    func recording(entryIDs: [Int64], activityIDs: [Int64], _ body: () -> [Int64]) -> StoredChange {
        var change = StoredChange()
        change.entriesBefore = entries(ids: entryIDs)
        change.filingBefore = filings(ids: activityIDs)
        let created = body()
        change.entriesAfter = entries(ids: entryIDs + created)
        change.filingAfter = filings(ids: activityIDs)
        return change
    }

    /// Takes the rows from `before` to `after`. Returns false, with nothing changed, when they are
    /// no longer as `before` says, so an undo never overwrites something newer.
    func apply(_ change: StoredChange) -> Bool {
        struct Stale: Error {}
        do {
            try db.transaction {
                let entryIDs = (change.entriesBefore + change.entriesAfter).map(\.id)
                let filingIDs = change.filingBefore.map(\.id)
                guard entries(ids: entryIDs) == change.entriesBefore, filings(ids: filingIDs) == change.filingBefore
                else { throw Stale() }
                for entry in change.entriesBefore { try db.run("DELETE FROM entries WHERE id=?", [entry.id]) }
                for e in change.entriesAfter {
                    try db.run("INSERT INTO entries(id, start, end, project_id, title, notes, billing) VALUES(?,?,?,?,?,?,?)",
                               [e.id, e.start, e.end, e.projectID, e.title, e.notes, e.billing.rawValue])
                }
                for filing in change.filingAfter {
                    try db.run("UPDATE activities SET project_id=?, manual=? WHERE id=?",
                               [filing.projectID, filing.manual, filing.id])
                }
            }
            return true
        } catch {
            return false
        }
    }
}
