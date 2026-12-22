import Foundation
import SQLite3
import Testing
@testable import TicklessCore

@Suite struct IgnoreTests {
    private let day = 1_700_000_000.0

    private func sample(_ t: Double, _ app: String, _ title: String = "") -> Sample {
        Sample(time: t, bundleID: "test." + app.lowercased(), app: app, title: title)
    }

    @Test func ignoredTimeLeavesListsAndTotalsAndComesBackOnRestore() throws {
        let store = try DataStore.inMemory()
        let keep = store.insertActivity(start: day, end: day + 600, sample: sample(day, "Xcode"), projectID: nil)
        let drop = store.insertActivity(start: day + 600, end: day + 1020, sample: sample(day + 600, "Chrome"), projectID: nil)
        #expect(store.trackedSeconds(from: day, to: day + 3600) == 1020)

        store.ignoreActivities(ids: [drop])
        #expect(store.activities(from: day, to: day + 3600).map(\.id) == [keep])
        #expect(store.trackedSeconds(from: day, to: day + 3600) == 600)
        let ignored = store.ignoredActivities(from: day, to: day + 3600)
        #expect(ignored.ids == [drop])
        #expect(ignored.seconds == 420)
        // Only the part inside the asked range counts.
        #expect(store.ignoredActivities(from: day + 900, to: day + 3600).seconds == 120)
        // Ignoring keeps the record, so nothing is lost.
        #expect(store.activityCount() == 2)

        store.restoreActivities(ids: [drop])
        #expect(store.activities(from: day, to: day + 3600).map(\.id) == [keep, drop])
        #expect(store.ignoredActivities(from: day, to: day + 3600).ids.isEmpty)
    }

    @Test func workAfterIgnoringTheLiveRowIsRecordedInANewRow() throws {
        let store = try DataStore.inMemory()
        let recorder = ActivityRecorder(store: store, engine: RulesEngine(rules: []))
        #expect(recorder.record(sample(day, "Notes", "Shopping")))
        #expect(!recorder.record(sample(day + 5, "Notes", "Shopping")))
        let live = try #require(store.activities(from: day, to: day + 60).first)
        store.ignoreActivities(ids: [live.id])

        // The same window is still in front: it must not keep growing the ignored row.
        #expect(recorder.record(sample(day + 10, "Notes", "Shopping")))
        #expect(!recorder.record(sample(day + 15, "Notes", "Shopping")))
        let rows = store.activities(from: day, to: day + 60)
        #expect(rows.count == 1)
        #expect(rows[0].id != live.id)
        #expect(rows[0].start == day + 10)
        #expect(rows[0].end == day + 15)
        #expect(store.ignoredActivities(from: day, to: day + 60).seconds == 5)
    }

    @Test func aDatabaseFromBeforeIgnoreIsUpgradedWithEverythingStillCounted() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("tickless-v1-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        // A file as 0.2.2 and earlier wrote it: schema version 1 and no ignored column.
        var handle: OpaquePointer?
        #expect(sqlite3_open(path, &handle) == SQLITE_OK)
        let v1 = """
        CREATE TABLE projects(id INTEGER PRIMARY KEY, parent_id INTEGER, name TEXT NOT NULL, color INTEGER NOT NULL DEFAULT 0,
            productivity REAL NOT NULL DEFAULT 0.5, hourly_rate REAL NOT NULL DEFAULT 0, sort INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE rules(id INTEGER PRIMARY KEY, project_id INTEGER NOT NULL, field TEXT NOT NULL, keyword TEXT NOT NULL,
            sort INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE activities(id INTEGER PRIMARY KEY, start REAL NOT NULL, end REAL NOT NULL, bundle_id TEXT NOT NULL,
            app TEXT NOT NULL, title TEXT NOT NULL DEFAULT '', url TEXT NOT NULL DEFAULT '', path TEXT NOT NULL DEFAULT '',
            project_id INTEGER, manual INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE entries(id INTEGER PRIMARY KEY, start REAL NOT NULL, end REAL NOT NULL, project_id INTEGER,
            title TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '', billing TEXT NOT NULL DEFAULT 'undetermined');
        CREATE TABLE exclusions(id INTEGER PRIMARY KEY, kind TEXT NOT NULL, value TEXT NOT NULL);
        CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        INSERT INTO activities(start, end, bundle_id, app) VALUES(\(day), \(day + 300), 'test.xcode', 'Xcode');
        PRAGMA user_version = 1;
        """
        #expect(sqlite3_exec(handle, v1, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(handle)

        let store = try DataStore(path: path)
        #expect(try store.db.query("PRAGMA user_version") { $0.int(0) }.first == 3)
        #expect(store.focusSessions(from: day, to: day + 3600).isEmpty)
        #expect(store.trackedSeconds(from: day, to: day + 3600) == 300)
        #expect(store.activities(from: day, to: day + 3600).count == 1)
        // Opening it again, as the assistant server does, changes nothing.
        let again = try DataStore(path: path)
        #expect(again.activities(from: day, to: day + 3600).count == 1)
    }
}
