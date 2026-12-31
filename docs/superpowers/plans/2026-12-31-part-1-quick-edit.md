# Part 1: Quick bar, undo and direct edits. Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add, change and undo time entries from one typed line, or by dragging on the timeline.

**Architecture:** `TicklessCore` gains three pure, tested pieces: reversible store changes, a line parser, and drag arithmetic. The app keeps one `UndoManager` on `AppModel`, and every entry or filing change goes through one method there. The quick bar is a non-activating `NSPanel` opened by a Carbon hot key, so it needs no extra permission and does not change which app is being tracked.

**Tech Stack:** Swift 5.10, SwiftUI, AppKit, Carbon `RegisterEventHotKey`, SQLite, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-31-quick-edit-voice-assistant-design.md`

## Global Constraints

- macOS 14 stays the oldest supported version. No new package dependencies.
- Every `L("…")` needs an entry in `Sources/TicklessCore/Arabic.swift`. `LocalizationTests` fails otherwise.
- Nothing typed in the quick bar leaves the Mac.
- Deletes always ask first.
- Run tests with `./scripts/test.sh`. The baseline is 143 passing tests.
- Work on a branch, not on `main`. Leave `.claude/` and `reports/` out of every commit.

## Review Focus

1. A title that contains numbers, such as `Q1 plan for 10-15 people 2-3pm`: the time is 14:00 to 15:00 and the other numbers stay in the title. (Task 4)
2. Undo after the same entry was changed elsewhere: refuse and keep the newer change. (Task 1)
3. Undo after "Erase recorded data": nothing comes back. (Task 2)
4. An entry across midnight or a clock change: the wall-clock times are the ones typed. (Task 4)
5. Two projects with the same name: ask which one, never pick silently. (Task 5)

## Files

| File | Responsibility |
|---|---|
| Create `Sources/TicklessCore/StoredChange.swift` | A change with its before and after, and applying it safely |
| Create `Sources/TicklessCore/EntryDrag.swift` | Move and resize arithmetic |
| Create `Sources/TicklessCore/QuickTime.swift` | Finds a time span in a line |
| Create `Sources/TicklessCore/QuickParser.swift` | Turns a line into a command |
| Create `Sources/Tickless/GlobalShortcut.swift` | Registers one system-wide shortcut |
| Create `Sources/Tickless/QuickBar.swift` | The panel and its state |
| Create `Sources/Tickless/Views/QuickBarView.swift` | The line and its preview |
| Modify `AppModel.swift`, `TicklessApp.swift`, `Views/DayView.swift`, `Views/Shared.swift`, `Views/BillingView.swift`, `Views/SettingsView.swift`, `TicklessCore/Arabic.swift` | Wiring |

---

### Task 1: Reversible changes in the store

**Files:** Create `Sources/TicklessCore/StoredChange.swift`. Test: `Tests/TicklessCoreTests/StoredChangeTests.swift`.

**Interfaces, produced:**

```swift
public struct Filing: Equatable { public let id: Int64; public let projectID: Int64?; public let manual: Bool }
public struct StoredChange: Equatable {
    public var entriesBefore: [TimeEntry], entriesAfter: [TimeEntry]
    public var filingBefore: [Filing], filingAfter: [Filing]
    public var reversed: StoredChange { get }
    public var isEmpty: Bool { get }
}
extension DataStore {
    public func entries(ids: [Int64]) -> [TimeEntry]
    public func filings(ids: [Int64]) -> [Filing]
    /// Runs `body` and records what it did. `body` returns the ids of entries it created.
    public func recording(entryIDs: [Int64], activityIDs: [Int64], _ body: () -> [Int64]) -> StoredChange
    /// Moves the rows from `before` to `after`. False, with nothing changed, if they are no longer as `before` says.
    public func apply(_ change: StoredChange) -> Bool
}
```

- [ ] **Step 1: Write the failing tests**

```swift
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
        let change = store.recording(entryIDs: [], activityIDs: []) { [store.addEntry(start: 100, end: 200, projectID: nil, title: "New")] }
        #expect(store.apply(change.reversed))
        #expect(store.entries(from: 0, to: 1000).map(\.id) == [kept])
    }
    @Test func undoIsRefusedWhenTheEntryChangedSince() throws {
        let store = try DataStore.inMemory()
        let id = store.addEntry(start: 0, end: 50, projectID: nil, title: "A")
        var entry = store.entries(ids: [id])[0]
        let change = store.recording(entryIDs: [id], activityIDs: []) { entry.title = "B"; store.updateEntry(entry); return [] }
        entry.title = "C"; store.updateEntry(entry)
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
        let a = store.addProject(name: "A"), b = store.addProject(name: "B")
        let id = store.addEntry(start: 0, end: 50, projectID: a, title: "T")
        var entry = store.entries(ids: [id])[0]
        let change = store.recording(entryIDs: [id], activityIDs: []) { entry.projectID = b; store.updateEntry(entry); return [] }
        store.deleteProject(id: a)
        #expect(!store.apply(change.reversed))
        #expect(store.entries(ids: [id])[0].projectID == b)
    }
}
```

- [ ] **Step 2: Run** `./scripts/test.sh --filter StoredChangeTests`. Expected: a build failure that says `entries(ids:)` is missing.
- [ ] **Step 3: Implement the interface above.** `apply` does the comparison and the writes in one `db.transaction`. A mismatch throws a private error that becomes `false`. A foreign key error also becomes `false`, and neither one reaches `onError`. Insert entries with their original `id`. Compare lists sorted by id.
- [ ] **Step 4: Run** `./scripts/test.sh`. Expected: 148 tests pass.
- [ ] **Step 5: Commit** `Record entry and filing changes so they can be undone`.

### Task 2: Undo in the app, and deletes that ask

**Files:** Modify `Sources/Tickless/AppModel.swift` (Activities and Entries sections, `eraseRecordedData`), `TicklessApp.swift` (commands), `Views/Shared.swift` (`EntryEditor`), `Views/BillingView.swift` (context menu), `Arabic.swift`.

**Interfaces, consumes:** Task 1. **Produces, on `AppModel`:**

```swift
@ObservationIgnored let undo = UndoManager()
/// The entry most recently added or edited in this session.
private(set) var lastTouchedEntryID: Int64?
/// The last touched entry if it still exists, else the latest one of the past 7 days that has started.
func lastEntry() -> TimeEntry?
func perform(_ name: String, entryIDs: [Int64] = [], activityIDs: [Int64] = [], _ body: () -> [Int64])
func record(_ change: StoredChange, named name: String)
```

- [ ] **Step 1: Add `perform` and `record`.** `perform` wraps `store.recording`, then `record`, then `dataChanged()`. `record` ignores an empty change. Its undo handler applies `change.reversed`, registers the opposite so redo works, and calls `dataChanged()`. On `false` it sets `errorMessage` to `L("This was changed since, so it can no longer be undone.")`.
- [ ] **Step 2: Send these through `perform`:** `assign`, `letRulesDecide`, `save`, `deleteEntries`, `setBilling`. The names are `L("Add Entry")`, `L("Edit Entry")`, `L("Delete Entry")`, `L("Change Billing")` and `L("File Activity")`.
- [ ] **Step 3: Clear history** with `undo.removeAllActions()` in `eraseRecordedData()`.
- [ ] **Step 4: Replace the `.undoRedo` command group** with Undo (⌘Z) and Redo (⇧⌘Z). If the key window's first responder is an `NSTextView`, send the action to that view's own undo manager. Otherwise use `model.undo`. Leave both buttons enabled, because `UndoManager` is not observable.
- [ ] **Step 5: Ask before deleting** with a `confirmationDialog` in `EntryEditor` and in `BillingView`. Title: `L("Delete this entry?")`, or `L("Delete \(L10n.count(n, .entries))?")` for several. Buttons: Delete and Cancel.
- [ ] **Step 6: Run** `./scripts/test.sh`. Expected: all pass, including `everyTextHasArabic`.
- [ ] **Step 7: Check in the app** with `TICKLESS_DB` pointing at a scratch file. Add, edit, delete, set billing and file activity, then press ⌘Z and ⇧⌘Z after each. Type in a text field and confirm that ⌘Z undoes the typing only. Erase recorded data, press ⌘Z, and confirm that nothing returns.
- [ ] **Step 8: Commit** `Undo entry and filing changes, and ask before deleting entries`.

### Task 3: Move, resize and rename in place

**Files:** Create `Sources/TicklessCore/EntryDrag.swift`. Modify `Views/DayView.swift` (`TimelineStrip.entryChip`, `entriesSection`). Test: `Tests/TicklessCoreTests/EntryDragTests.swift`.

**Interfaces, produced:**

```swift
public enum EntryDrag {
    public enum Part { case start, whole, end }
    /// `day` is the day on show. The result stays inside it, and is at least 300 seconds long.
    public static func dragged(_ entry: TimeEntry, _ part: Part, by seconds: Double, in day: ClosedRange<Double>) -> TimeEntry
}
```

- [ ] **Step 1: Write the failing tests** for an entry from 36000 to 39600 in day `0...86400`:

```swift
#expect(span(.whole, 1000) == [36900, 40500])   // moves by 900: snapped to five minutes, length kept
#expect(span(.end, 1000) == [36000, 40500])     // the edge lands on a five-minute mark
#expect(span(.start, 9000) == [39300, 39600])   // never shorter than five minutes
#expect(span(.whole, 90000) == [82800, 86400])  // stops at the end of the day, length kept
```

Add one more test: an entry that began before the shown day (start `-3600`, end `3600`) can have its end dragged, and its start stays at `-3600`.

- [ ] **Step 2: Run** `./scripts/test.sh --filter EntryDragTests`. Expected: a build failure.
- [ ] **Step 3: Implement `dragged`.** `.whole` leaves an entry unchanged when it begins or ends outside the day.
- [ ] **Step 4: Run it again.** Expected: PASS.
- [ ] **Step 5: Add the gesture to `entryChip`.** Use a `highPriorityGesture` drag with a minimum distance of 4, so it wins over the strip's own drag that creates entries. The outer 6 points on each side resize when the chip is at least 24 points wide. Otherwise the whole chip moves. Show the dragged entry live and save once, on release, through `model.save`. A click still opens the editor. Show `NSCursor.resizeLeftRight` over the edges.
- [ ] **Step 6: Add rename to the entry list.** A row's context menu gains `L("Rename")`, which swaps the title for a focused `TextField`. Return saves and Escape cancels. The menu also gains File under, Set status and Delete, which reuse the controls in `BillingView` and `AssignMenu`.
- [ ] **Step 7: Add accessibility actions** to the chip: `L("Start 5 minutes earlier")`, `L("Start 5 minutes later")`, `L("End 5 minutes earlier")`, `L("End 5 minutes later")`.
- [ ] **Step 8: Check in the app,** zoomed in and zoomed out, in English and Arabic. The strip runs left to right in both.
- [ ] **Step 9: Commit** `Move, resize and rename entries in place`.

### Task 4: Read a time from a line

**Files:** Create `Sources/TicklessCore/QuickTime.swift`. Test: `Tests/TicklessCoreTests/QuickTimeTests.swift`.

**Interfaces, produced:**

```swift
struct QuickTime {
    enum Reading: Equatable {
        case none
        case span(start: Double, end: Double)
        /// A length with no clock time: ends now for a new entry, or sets the length of an existing one.
        case length(Double)
        case bad
    }
    let calendar: Calendar
    let now: Date
    /// The reading, and the line with the time words taken out.
    func read(_ line: String) -> (reading: Reading, rest: String)
}
```

**Rules**

- Arabic-Indic digits are read as 0 to 9. The words one to twelve, "half an hour", and their Arabic forms count as numbers.
- A time range joins two times with `-`, `–`, `to`, `until`, `إلى` or `حتى`, optionally after `from` or `من`. A digit that touches a letter is not a time.
- If a line has several ranges, one with am, pm, ص, م or a colon wins. Otherwise the last one wins.
- A marker on the end also applies to the start, unless that would put the start after the end. A bare start hour from 7 to 11 is morning, and one from 12 or 1 to 6 is afternoon. A bare end hour is the first reading after the start. Hours of 13 or more, and hours with a leading zero, are 24-hour times.
- `at 2pm for 30m` is a span. A single clock time without a length is `.none`.
- Lengths are `30m`, `1h`, `1h 30m`, `1.5h`, `30 minutes`, `2 hours`, `٣٠ دقيقة`, `ساعة` and `نصف ساعة`.
- Days are today, yesterday, the weekday names (most recent, including today), and their Arabic forms. The default is today.
- An end earlier than the start means the next day when both markers were written (`11pm-1am`), and is `.bad` otherwise. An end equal to the start is `.bad`, and so is a length of zero or more than 24 hours.
- A length with a day other than today has no clear start, so it is `.none`.
- Build times with `calendar.date(bySettingHour:minute:second:of:)`, so clock changes do not move them.

- [ ] **Step 1: Write the failing test** as a table. Now is Tuesday 10 March 2026, 15:30 UTC.

| Line | Reading | Rest |
|---|---|---|
| `Acme call 2-3pm` | 14:00–15:00 | `Acme call` |
| `from 2 to 3 review` | 14:00–15:00 | `review` |
| `9-5 workshop` | 09:00–17:00 | `workshop` |
| `11-1pm lunch` | 11:00–13:00 | `lunch` |
| `sync 14:00-15:30` | 14:00–15:30 | `sync` |
| `call at 2pm for 30m` | 14:00–14:30 | `call` |
| `Standup 30m` | length 1800 | `Standup` |
| `planning yesterday 10-11` | 9 March, 10:00–11:00 | `planning` |
| `planning monday 10-11` | 9 March, 10:00–11:00 | `planning` |
| `deploy 11pm-1am` | 23:00–01:00 the next day | `deploy` |
| `Q1 plan for 10-15 people 2-3pm` | 14:00–15:00 | `Q1 plan for 10-15 people` |
| `مكالمة من 2 إلى 3 أمس` | 9 March, 14:00–15:00 | `مكالمة` |
| `اجتماع ٣٠ دقيقة` | length 1800 | `اجتماع` |
| `call at 2pm` | none | `call at 2pm` |
| `call 3pm-3pm` | bad | `call` |
| `standup yesterday 30m` | none | `standup yesterday 30m` |

Add a clock-change test in `Europe/Berlin` with now set to 29 March 2026, 12:00. `1-4am` starts at 01:00 and ends at 04:00 local time, which is 7200 seconds.

- [ ] **Step 2: Run** `./scripts/test.sh --filter QuickTimeTests`. Expected: a build failure.
- [ ] **Step 3: Implement with Swift `Regex`.**
- [ ] **Step 4: Run it again.** Expected: PASS.
- [ ] **Step 5: Commit** `Read times from a typed line in English and Arabic`.

### Task 5: Turn a line into a command

**Files:** Create `Sources/TicklessCore/QuickParser.swift`. Test: `Tests/TicklessCoreTests/QuickParserTests.swift`.

**Interfaces, consumes:** `QuickTime`, `ProjectTree`, `String.folded`. **Produces:**

```swift
public enum QuickCommand: Equatable {
    case add(TimeEntry)                          // id is 0
    case change(from: TimeEntry, to: TimeEntry)
    case delete(TimeEntry)
    case startFocus
    case setPaused(Bool)
}
public enum QuickReading: Equatable {
    case empty
    case ready(QuickCommand)
    /// Everything but the project is clear. The choices are the matching projects.
    case whichProject(QuickCommand, choices: [Int64])
    case noLastEntry
    case badTime
    case unknown
}
public struct QuickParser {
    public init(tree: ProjectTree, lastEntry: TimeEntry?, calendar: Calendar = .current, now: Date = Date())
    public func read(_ line: String) -> QuickReading
}
extension QuickCommand { public func filed(under projectID: Int64) -> QuickCommand }
```

**Rules**

- A line that ends in `?` or `؟` is `.unknown`. So is a new entry without a time or a length.
- Focus and pause phrases must be the whole line.
- Edits start with make, move, rename, mark or delete, followed by `it` or `the last entry`. The Arabic verbs are اجعل, انقل, سمّ, علّم and احذف, followed by an attached ه or ها, or by آخر إدخال. A length keeps the start. A span replaces both ends.
- Projects match whole words with `folded`, and the longest name wins. After `for`, `on`, `under`, `to`, `لـ`, `على` or `ضمن`, the project phrase leaves the title. Elsewhere it stays. A full path also matches. Equal names give `.whichProject`.
- Billing words are `billable`, `not billable`, `billed`, `paid`, and the Arabic labels already in `Arabic.swift`. `not billable` is checked first.
- An empty title becomes the project's name.

- [ ] **Step 1: Write the failing tests.** Use the same clock as Task 4. The projects are `Acme`, `Work ▸ Website` and `Client ▸ Website`. The last entry is `Kickoff`, 10:00 to 11:00, with no project.

| Line | Expected |
|---|---|
| `Acme call 2-3pm billable` | add: `Acme call`, Acme, 14:00–15:00, billable |
| `call for Acme 2-3pm` | add: `call`, Acme |
| `Acme 30m not billable` | add: `Acme`, 15:00–15:30, not billable |
| `Website 2-3pm` | whichProject, with both Website ids |
| `Acmeville trip 2-3pm` | add: no project |
| `make the last entry 30 minutes` | change: 10:00–10:30 |
| `make it 2-3pm` | change: 14:00–15:00 |
| `move it to Acme` | change: project Acme |
| `rename it to Design review` | change: title `Design review` |
| `mark it billed` | change: billed |
| `delete it` | delete Kickoff |
| `اجعل آخر إدخال ٣٠ دقيقة` | change: 10:00–10:30 |
| `انقله إلى Acme` | change: project Acme |
| `احذفه` | delete Kickoff |
| `start focus`, `ابدأ التركيز` | startFocus |
| `pause tracking`, `أوقف التتبع` | setPaused(true) |
| `where did my week go?` | unknown |
| `Acme call` | unknown |
| `call 3pm-3pm` | badTime |
| `delete it`, with no last entry | noLastEntry |

Add a speed test: 500 projects and 100 reads of the first line finish in under 1 second.

- [ ] **Step 2: Run** `./scripts/test.sh --filter QuickParserTests`. Expected: a build failure.
- [ ] **Step 3: Implement.** Check commands first, then edits, then a new entry.
- [ ] **Step 4: Run** `./scripts/test.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `Understand quick lines that add or change time`.

### Task 6: The quick bar

**Files:** Create `Sources/Tickless/GlobalShortcut.swift`, `QuickBar.swift` and `Views/QuickBarView.swift`. Modify `AppModel.swift`, `TicklessApp.swift` (`MenuBarView`), `Views/SettingsView.swift`, `DebugSnapshots.swift`, `Arabic.swift`, `README.md`.

**Interfaces, consumes:** `QuickParser`, `AppModel.perform`, `AppModel.lastEntry()`. **Produces:**

```swift
@MainActor final class GlobalShortcut {
    /// `keyCode` and `modifiers` are Carbon values. Nil when macOS refuses the shortcut.
    init?(id: UInt32, keyCode: UInt32, modifiers: UInt32, pressed: @escaping () -> Void, released: @escaping () -> Void = {})
}
enum QuickShortcut: String, CaseIterable { case controlCommandT, optionShiftSpace, controlShiftSpace, off }
@MainActor @Observable final class QuickBar {
    var line: String
    private(set) var reading: QuickReading
    private(set) var confirmingDelete: Bool
    func open(); func close(); func submit()
}
```

- [ ] **Step 1: Write `GlobalShortcut`** on `RegisterEventHotKey` with `GetApplicationEventTarget()`. Handle `kEventHotKeyPressed` and `kEventHotKeyReleased`, and unregister in `deinit`.
- [ ] **Step 2: Write the panel.** Use an `NSPanel` with `.nonactivatingPanel`, level `.floating`, that can become key. Center it in the upper third of the screen that holds the pointer. It closes on Escape and when it loses key. Opening it must not make Tickless the front app, or the tracker would record Tickless.
- [ ] **Step 3: Write the view.** Show the line, then a preview. For a new entry, show the project dot, title, day, times, length and billing. For a change, show the old value and the new one. `.whichProject` shows the choices as buttons, chosen with ↑, ↓ and Return. Use this copy for the other states:
  - `L("Add a time, such as 2-3pm or 30m")` for `.unknown`
  - `L("The end has to be after the start")` for `.badTime`
  - `L("There is no recent entry to change")` for `.noLastEntry`
- [ ] **Step 4: Write `submit`.** `.add` and `.change` go through `perform`. After saving, show `L("Saved")` for 0.8 seconds and close. For `.delete`, the first Return shows `L("Delete this entry? Press Return again.")` and the second deletes. Any edit to the line resets that. If the entry in `.change` or `.delete` no longer equals the stored one, read the line again instead of saving.
- [ ] **Step 5: Add the settings.** A Settings section `L("Quick bar")` has a shortcut picker stored under `quick.shortcut`, with ⌃⌘T as the default. If registering fails, show `L("Another app is using this shortcut. Pick a different one.")`. The menu bar panel gains a `L("Quick add…")` button. Do not register shortcuts while `DebugSnapshots.active`.
- [ ] **Step 6: Run** `./scripts/test.sh`. Expected: all pass.
- [ ] **Step 7: Check in the app.** Build with `./scripts/build-app.sh` and use a scratch `TICKLESS_DB`. From another app and from a full-screen app, press ⌃⌘T, add an entry, and confirm that the other app stays in front and that Tickless is not in Activities. Repeat in Arabic and in dark mode. Check VoiceOver reads the preview.
- [ ] **Step 8: Add a short "Quick bar" section to `README.md`** with the forms from the spec's table.
- [ ] **Step 9: Commit** `Add the quick bar`.
