import Foundation

/// All reads and writes go through here. Everything lives in one local SQLite file.
public final class DataStore {
    public let db: Database
    /// Called with a readable message when a database operation fails.
    public var onError: ((String) -> Void)?

    public init(path: String) throws {
        db = try Database(path: path)
        try migrate()
    }

    /// Where the app keeps its database. `TICKLESS_DB` points somewhere else, for tests and demos.
    public static var defaultURL: URL {
        if let override = ProcessInfo.processInfo.environment["TICKLESS_DB"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Tickless", isDirectory: true).appendingPathComponent("tickless.sqlite")
    }

    /// In-memory store, for tests.
    public static func inMemory(seed: Bool = false) throws -> DataStore {
        let store = try DataStore(path: ":memory:")
        if !seed {
            try store.db.exec("DELETE FROM rules; DELETE FROM projects;")
        }
        return store
    }

    // MARK: - Schema

    private func migrate() throws {
        let version = try db.query("PRAGMA user_version") { $0.int(0) }.first ?? 0
        if version < 1 {
            try db.transaction {
                try db.exec("""
                CREATE TABLE projects(
                    id INTEGER PRIMARY KEY,
                    parent_id INTEGER REFERENCES projects(id) ON DELETE CASCADE,
                    name TEXT NOT NULL,
                    color INTEGER NOT NULL DEFAULT 0,
                    productivity REAL NOT NULL DEFAULT 0.5,
                    hourly_rate REAL NOT NULL DEFAULT 0,
                    sort INTEGER NOT NULL DEFAULT 0);
                CREATE TABLE rules(
                    id INTEGER PRIMARY KEY,
                    project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                    field TEXT NOT NULL,
                    keyword TEXT NOT NULL,
                    sort INTEGER NOT NULL DEFAULT 0);
                CREATE TABLE activities(
                    id INTEGER PRIMARY KEY,
                    start REAL NOT NULL,
                    end REAL NOT NULL,
                    bundle_id TEXT NOT NULL,
                    app TEXT NOT NULL,
                    title TEXT NOT NULL DEFAULT '',
                    url TEXT NOT NULL DEFAULT '',
                    path TEXT NOT NULL DEFAULT '',
                    project_id INTEGER REFERENCES projects(id) ON DELETE SET NULL,
                    manual INTEGER NOT NULL DEFAULT 0);
                CREATE INDEX idx_activities_start ON activities(start);
                CREATE INDEX idx_activities_end ON activities(end);
                CREATE TABLE entries(
                    id INTEGER PRIMARY KEY,
                    start REAL NOT NULL,
                    end REAL NOT NULL,
                    project_id INTEGER REFERENCES projects(id) ON DELETE SET NULL,
                    title TEXT NOT NULL DEFAULT '',
                    notes TEXT NOT NULL DEFAULT '',
                    billing TEXT NOT NULL DEFAULT 'undetermined');
                CREATE INDEX idx_entries_start ON entries(start);
                CREATE TABLE exclusions(
                    id INTEGER PRIMARY KEY,
                    kind TEXT NOT NULL,
                    value TEXT NOT NULL);
                CREATE TABLE settings(
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL);
                PRAGMA user_version = 1;
                """)
                try seedStarterProjects()
            }
        }
        if version < 2 {
            // Ignored time stays in the file so it can be restored, but nothing reads it as tracked.
            try db.transaction {
                try db.exec("""
                ALTER TABLE activities ADD COLUMN ignored INTEGER NOT NULL DEFAULT 0;
                PRAGMA user_version = 2;
                """)
            }
        }
        if version < 3 {
            try db.transaction {
                try db.exec("""
                CREATE TABLE focus_sessions(
                    id INTEGER PRIMARY KEY,
                    start REAL NOT NULL,
                    end REAL NOT NULL,
                    planned REAL NOT NULL,
                    focused REAL NOT NULL,
                    intent TEXT NOT NULL DEFAULT '',
                    completed INTEGER NOT NULL DEFAULT 0);
                CREATE INDEX idx_focus_start ON focus_sessions(start);
                PRAGMA user_version = 3;
                """)
            }
        }
    }

    /// A small editable starting set, so the first day of tracking is already sorted.
    private func seedStarterProjects() throws {
        func project(_ name: String, parent: Int64?, color: Int, productivity: Double, sort: Int) throws -> Int64 {
            try db.run("INSERT INTO projects(parent_id, name, color, productivity, sort) VALUES(?,?,?,?,?)",
                       [parent, name, color, productivity, sort])
        }
        var ruleSort = 0
        func rules(_ project: Int64, _ field: RuleField, _ keywords: [String]) throws {
            for keyword in keywords {
                ruleSort += 1
                try db.run("INSERT INTO rules(project_id, field, keyword, sort) VALUES(?,?,?,?)",
                           [project, field.rawValue, keyword, ruleSort])
            }
        }
        let work = try project("Work", parent: nil, color: 0, productivity: 0.75, sort: 1)
        let dev = try project("Development", parent: work, color: 6, productivity: 1.0, sort: 2)
        let comms = try project("Communication", parent: work, color: 2, productivity: 0.5, sort: 3)
        let docs = try project("Writing & Docs", parent: work, color: 5, productivity: 0.75, sort: 4)
        _ = try project("Personal", parent: nil, color: 3, productivity: 0.5, sort: 5)
        let distractions = try project("Distractions", parent: nil, color: 7, productivity: 0.0, sort: 6)

        try rules(distractions, .url, ["youtube.com", "reddit.com", "netflix.com", "instagram.com", "facebook.com", "tiktok.com"])
        try rules(dev, .app, ["Xcode", "Terminal", "iTerm", "Cursor", "com.microsoft.VSCode"])
        try rules(dev, .url, ["github.com", "stackoverflow.com"])
        try rules(comms, .app, ["Mail", "Slack", "Messages", "zoom.us", "Microsoft Teams"])
        try rules(comms, .url, ["mail.google.com"])
        try rules(docs, .app, ["Pages", "Microsoft Word", "Notion", "Obsidian"])
        try rules(docs, .url, ["docs.google.com"])
    }

    // MARK: - Error funnel

    private func read<T>(_ fallback: T, _ body: () throws -> T) -> T {
        do { return try body() } catch {
            onError?("\(error)")
            return fallback
        }
    }

    private func write(_ body: () throws -> Void) {
        do { try body() } catch { onError?("\(error)") }
    }

    // MARK: - Projects

    public func projects() -> [Project] {
        read([]) {
            try db.query("SELECT id, parent_id, name, color, productivity, hourly_rate, sort FROM projects ORDER BY sort, id") {
                Project(id: $0.int(0), parentID: $0.optInt(1), name: $0.text(2), colorIndex: Int($0.int(3)),
                        productivity: $0.double(4), hourlyRate: $0.double(5), sort: Int($0.int(6)))
            }
        }
    }

    @discardableResult
    public func addProject(name: String, parentID: Int64? = nil, colorIndex: Int = 0,
                           productivity: Double = 0.5, hourlyRate: Double = 0) -> Int64 {
        read(0) {
            let next = (try db.query("SELECT COALESCE(MAX(sort), 0) + 1 FROM projects") { $0.int(0) }.first) ?? 1
            return try db.run(
                "INSERT INTO projects(parent_id, name, color, productivity, hourly_rate, sort) VALUES(?,?,?,?,?,?)",
                [parentID, name, colorIndex, productivity, hourlyRate, next])
        }
    }

    public func updateProject(_ p: Project) {
        write {
            try db.run("UPDATE projects SET parent_id=?, name=?, color=?, productivity=?, hourly_rate=?, sort=? WHERE id=?",
                       [p.parentID, p.name, p.colorIndex, p.productivity, p.hourlyRate, p.sort, p.id])
        }
    }

    /// Deletes a project with its sub-projects and rules. Their activity goes back to the rules.
    public func deleteProject(id: Int64) {
        let subtree = [id] + ProjectTree(projects()).descendants(of: id)
        write {
            try db.transaction {
                for projectID in subtree {
                    try db.run("UPDATE activities SET manual=0, project_id=NULL WHERE project_id=?", [projectID])
                }
                try db.run("DELETE FROM projects WHERE id=?", [id])
            }
        }
        reapplyRules()
    }

    // MARK: - Rules

    public func rules() -> [Rule] {
        read([]) {
            try db.query("SELECT id, project_id, field, keyword, sort FROM rules ORDER BY sort, id") {
                Rule(id: $0.int(0), projectID: $0.int(1), field: RuleField(rawValue: $0.text(2)) ?? .any,
                     keyword: $0.text(3), sort: Int($0.int(4)))
            }
        }
    }

    @discardableResult
    public func addRule(projectID: Int64, field: RuleField, keyword: String) -> Int64 {
        read(0) {
            let next = (try db.query("SELECT COALESCE(MAX(sort), 0) + 1 FROM rules") { $0.int(0) }.first) ?? 1
            return try db.run("INSERT INTO rules(project_id, field, keyword, sort) VALUES(?,?,?,?)",
                              [projectID, field.rawValue, keyword, next])
        }
    }

    public func updateRule(_ r: Rule) {
        write {
            try db.run("UPDATE rules SET project_id=?, field=?, keyword=?, sort=? WHERE id=?",
                       [r.projectID, r.field.rawValue, r.keyword, r.sort, r.id])
        }
    }

    public func deleteRule(id: Int64) {
        write { try db.run("DELETE FROM rules WHERE id=?", [id]) }
    }

    /// Re-files every activity the user has not filed by hand. Returns how many changed.
    @discardableResult
    public func reapplyRules() -> Int {
        let engine = RulesEngine(rules: rules())
        var changed = 0
        write {
            let rows = try db.query(
                "SELECT id, bundle_id, app, title, url, path, project_id FROM activities WHERE manual=0"
            ) { row -> (Int64, Int64?, Int64?) in
                let target = engine.project(bundleID: row.text(1), app: row.text(2), title: row.text(3),
                                            url: row.text(4), path: row.text(5))
                return (row.int(0), row.optInt(6), target)
            }
            try db.transaction {
                for (id, old, new) in rows where old != new {
                    try db.run("UPDATE activities SET project_id=? WHERE id=?", [new, id])
                    changed += 1
                }
            }
        }
        return changed
    }

    // MARK: - Activities

    @discardableResult
    public func insertActivity(start: Double, end: Double, sample: Sample, projectID: Int64?) -> Int64 {
        read(0) {
            try db.run(
                "INSERT INTO activities(start, end, bundle_id, app, title, url, path, project_id, manual) VALUES(?,?,?,?,?,?,?,?,0)",
                [start, end, sample.bundleID, sample.app, sample.title, sample.url, sample.path, projectID])
        }
    }

    /// Moves an activity's end. Returns false when the row is gone or was ignored meanwhile,
    /// so the recorder starts a fresh row instead of growing one the user set aside.
    @discardableResult
    public func extendActivity(id: Int64, end: Double) -> Bool {
        read(false) {
            try db.run("UPDATE activities SET end=? WHERE id=? AND ignored=0", [end, id])
            return db.changes > 0
        }
    }

    public func deleteActivity(id: Int64) {
        write { try db.run("DELETE FROM activities WHERE id=?", [id]) }
    }

    /// Removes everything recorded after `time`: used when the user turns out to have been idle.
    public func trimActivities(after time: Double) {
        write {
            try db.transaction {
                try db.run("DELETE FROM activities WHERE start >= ?", [time])
                try db.run("UPDATE activities SET end=? WHERE end > ?", [time, time])
            }
        }
    }

    /// Activities overlapping [from, to), oldest first.
    public func activities(from: Double, to: Double) -> [Activity] {
        read([]) {
            try db.query(
                "SELECT id, start, end, bundle_id, app, title, url, path, project_id, manual FROM activities WHERE start < ? AND end > ? AND ignored=0 ORDER BY start, id",
                [to, from]
            ) {
                Activity(id: $0.int(0), start: $0.double(1), end: $0.double(2), bundleID: $0.text(3), app: $0.text(4),
                         title: $0.text(5), url: $0.text(6), path: $0.text(7), projectID: $0.optInt(8), manual: $0.int(9) != 0)
            }
        }
    }

    /// Seconds of recorded activity inside [from, to).
    public func trackedSeconds(from: Double, to: Double) -> Double {
        read(0) {
            try db.query(
                "SELECT COALESCE(SUM(MIN(end, ?) - MAX(start, ?)), 0) FROM activities WHERE start < ? AND end > ? AND ignored=0",
                [to, from, to, from]
            ) { $0.double(0) }.first ?? 0
        }
    }

    /// Files activities by hand. A nil project means "explicitly unassigned".
    public func assign(activityIDs: [Int64], to projectID: Int64?) {
        write {
            try db.transaction {
                for id in activityIDs {
                    try db.run("UPDATE activities SET project_id=?, manual=1 WHERE id=?", [projectID, id])
                }
            }
        }
    }

    /// The recorded activities with these ids, oldest first. Ids that do not exist are skipped.
    public func activities(ids: [Int64]) -> [Activity] {
        read([]) {
            try ids.flatMap { id in
                try db.query(
                    "SELECT id, start, end, bundle_id, app, title, url, path, project_id, manual FROM activities WHERE id=?",
                    [id]
                ) {
                    Activity(id: $0.int(0), start: $0.double(1), end: $0.double(2), bundleID: $0.text(3), app: $0.text(4),
                             title: $0.text(5), url: $0.text(6), path: $0.text(7), projectID: $0.optInt(8),
                             manual: $0.int(9) != 0)
                }
            }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        }
    }

    /// The ids among `ids` that belong to a recorded activity.
    public func existingActivityIDs(_ ids: [Int64]) -> [Int64] {
        read([]) {
            try ids.filter { id in
                try !db.query("SELECT 1 FROM activities WHERE id=?", [id]) { $0.int(0) }.isEmpty
            }
        }
    }

    /// Hands activities back to the rules.
    public func clearManualAssignment(activityIDs: [Int64]) {
        write {
            try db.transaction {
                for id in activityIDs {
                    try db.run("UPDATE activities SET manual=0 WHERE id=?", [id])
                }
            }
        }
        reapplyRules()
    }

    public func deleteActivities(ids: [Int64]) {
        write {
            try db.transaction {
                for id in ids { try db.run("DELETE FROM activities WHERE id=?", [id]) }
            }
        }
    }

    /// Sets activities aside: they leave every list, total and report, and can be restored.
    public func ignoreActivities(ids: [Int64]) {
        setIgnored(ids, true)
    }

    /// Brings ignored activities back.
    public func restoreActivities(ids: [Int64]) {
        setIgnored(ids, false)
    }

    private func setIgnored(_ ids: [Int64], _ ignored: Bool) {
        write {
            try db.transaction {
                for id in ids { try db.run("UPDATE activities SET ignored=? WHERE id=?", [ignored ? 1 : 0, id]) }
            }
        }
    }

    /// The ignored activities overlapping [from, to), and the seconds they cover inside it.
    public func ignoredActivities(from: Double, to: Double) -> (ids: [Int64], seconds: Double) {
        read(([], 0)) {
            let rows = try db.query(
                "SELECT id, MIN(end, ?) - MAX(start, ?) FROM activities WHERE start < ? AND end > ? AND ignored=1 ORDER BY start, id",
                [to, from, to, from]
            ) { ($0.int(0), $0.double(1)) }
            return (rows.map(\.0), rows.map(\.1).reduce(0, +))
        }
    }

    public func activityCount() -> Int {
        read(0) { Int(try db.query("SELECT COUNT(*) FROM activities") { $0.int(0) }.first ?? 0) }
    }

    // MARK: - Time entries

    /// Entries overlapping [from, to), oldest first.
    public func entries(from: Double, to: Double) -> [TimeEntry] {
        read([]) {
            try db.query(
                "SELECT id, start, end, project_id, title, notes, billing FROM entries WHERE start < ? AND end > ? ORDER BY start, id",
                [to, from]
            ) {
                TimeEntry(id: $0.int(0), start: $0.double(1), end: $0.double(2), projectID: $0.optInt(3),
                          title: $0.text(4), notes: $0.text(5),
                          billing: BillingStatus(rawValue: $0.text(6)) ?? .undetermined)
            }
        }
    }

    @discardableResult
    public func addEntry(start: Double, end: Double, projectID: Int64?, title: String,
                         notes: String = "", billing: BillingStatus = .undetermined) -> Int64 {
        read(0) {
            try db.run("INSERT INTO entries(start, end, project_id, title, notes, billing) VALUES(?,?,?,?,?,?)",
                       [start, end, projectID, title, notes, billing.rawValue])
        }
    }

    public func updateEntry(_ e: TimeEntry) {
        write {
            try db.run("UPDATE entries SET start=?, end=?, project_id=?, title=?, notes=?, billing=? WHERE id=?",
                       [e.start, e.end, e.projectID, e.title, e.notes, e.billing.rawValue, e.id])
        }
    }

    public func deleteEntries(ids: [Int64]) {
        write {
            try db.transaction {
                for id in ids { try db.run("DELETE FROM entries WHERE id=?", [id]) }
            }
        }
    }

    public func setBilling(_ status: BillingStatus, entryIDs: [Int64]) {
        write {
            try db.transaction {
                for id in entryIDs {
                    try db.run("UPDATE entries SET billing=? WHERE id=?", [status.rawValue, id])
                }
            }
        }
    }

    // MARK: - Exclusions

    public func exclusions() -> [Exclusion] {
        read([]) {
            try db.query("SELECT id, kind, value FROM exclusions ORDER BY kind, value") {
                Exclusion(id: $0.int(0), kind: ExclusionKind(rawValue: $0.text(1)) ?? .keyword, value: $0.text(2))
            }
        }
    }

    @discardableResult
    public func addExclusion(kind: ExclusionKind, value: String) -> Int64 {
        read(0) { try db.run("INSERT INTO exclusions(kind, value) VALUES(?,?)", [kind.rawValue, value]) }
    }

    public func deleteExclusion(id: Int64) {
        write { try db.run("DELETE FROM exclusions WHERE id=?", [id]) }
    }

    // MARK: - Focus sessions

    /// Focus rounds overlapping [from, to), oldest first.
    public func focusSessions(from: Double, to: Double) -> [FocusSession] {
        read([]) {
            try db.query(
                "SELECT id, start, end, planned, focused, intent, completed FROM focus_sessions WHERE start < ? AND end > ? ORDER BY start, id",
                [to, from]
            ) {
                FocusSession(id: $0.int(0), start: $0.double(1), end: $0.double(2), planned: $0.double(3),
                             focused: $0.double(4), intent: $0.text(5), completed: $0.int(6) != 0)
            }
        }
    }

    @discardableResult
    public func addFocusSession(start: Double, end: Double, planned: Double, focused: Double,
                                intent: String, completed: Bool) -> Int64 {
        read(0) {
            try db.run("INSERT INTO focus_sessions(start, end, planned, focused, intent, completed) VALUES(?,?,?,?,?,?)",
                       [start, end, planned, focused, intent, completed ? 1 : 0])
        }
    }

    public func deleteFocusSession(id: Int64) {
        write { try db.run("DELETE FROM focus_sessions WHERE id=?", [id]) }
    }

    // MARK: - Settings

    public func setting(_ key: String) -> String? {
        read(nil) { try db.query("SELECT value FROM settings WHERE key=?", [key]) { $0.text(0) }.first }
    }

    public func setSetting(_ key: String, _ value: String) {
        write {
            try db.run("INSERT INTO settings(key, value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",
                       [key, value])
        }
    }

    // MARK: - Usage, for feedback

    private static let screenPrefix = "opened."

    /// Adds one to the count of times a screen was opened. The count stays in this file
    /// and is only ever read into a feedback report the person sees before sending.
    public func noteScreenOpened(_ screen: String) {
        write {
            try db.run("""
                INSERT INTO settings(key, value) VALUES(?, '1')
                ON CONFLICT(key) DO UPDATE SET value = CAST(value AS INTEGER) + 1
                """, [Self.screenPrefix + screen])
        }
    }

    /// Counts that describe how Tickless is set up and used, without anything that was recorded.
    public func usageSummary(now: Double = Date().timeIntervalSince1970) -> UsageSummary {
        read(UsageSummary()) {
            func count(_ sql: String, _ params: [Any?] = []) throws -> Int {
                Int(try db.query(sql, params) { $0.int(0) }.first ?? 0)
            }
            var u = UsageSummary()
            u.projects = try count("SELECT COUNT(*) FROM projects")
            u.rules = try count("SELECT COUNT(*) FROM rules")
            u.exclusions = try count("SELECT COUNT(*) FROM exclusions")
            u.activities = try count("SELECT COUNT(*) FROM activities")
            u.filedByHand = try count("SELECT COUNT(*) FROM activities WHERE manual=1")
            u.entries = try count("SELECT COUNT(*) FROM entries")
            u.entriesWithBilling = try count("SELECT COUNT(*) FROM entries WHERE billing <> ?",
                                             [BillingStatus.undetermined.rawValue])
            u.daysTrackedLast30 = try count(
                "SELECT COUNT(DISTINCT date(start, 'unixepoch', 'localtime')) FROM activities WHERE start >= ? AND start < ?",
                [now - 30 * 86400, now])
            u.firstTracked = try db.query("SELECT MIN(start) FROM activities") { row -> Double? in
                row.optInt(0) == nil ? nil : row.double(0)
            }.first ?? nil
            let opened = try db.query("SELECT key, value FROM settings WHERE substr(key, 1, ?) = ?",
                                      [Self.screenPrefix.count, Self.screenPrefix]) {
                (String($0.text(0).dropFirst(Self.screenPrefix.count)), Int($0.text(1)) ?? 0)
            }
            u.screensOpened = Dictionary(opened, uniquingKeysWith: +)
            return u
        }
    }

    // MARK: - Erase

    /// Deletes all recorded activity, entries and focus rounds. Projects, rules and settings stay.
    public func eraseRecordedData() {
        write { try db.exec("DELETE FROM activities; DELETE FROM entries; DELETE FROM focus_sessions; VACUUM;") }
    }
}
