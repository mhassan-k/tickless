# Part 3: A stronger assistant. Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ask Tickless can propose edits, deletions, projects and rules, with one approval for several changes.

**Architecture:** `LocalTools` gains four tools of its own beside the MCP server's eight. They follow the existing `propose` then `commit` path. The MCP server does not change, because outside assistants have no approval card. `AskSession` groups the proposals from one round into one card.

**Tech Stack:** Swift, SwiftUI, the existing Claude, OpenAI and Gemini requests.

**Spec:** `docs/superpowers/specs/2026-12-31-quick-edit-voice-assistant-design.md`. **Needs:** Part 1, Tasks 1 and 2. Task 4 also needs Part 1, Task 6.

## Global Constraints

- `MCPServer.tools` and `MCPSettings.abilities` keep their current eight tools.
- No change is written without the user pressing a button on its card.
- Every `L("…")` needs Arabic. Tool names, descriptions and errors sent to the model stay English.

## Review Focus

1. The entry changed after its card appeared: the card fails and the newer version stays. (Task 1)
2. One change in "Add all" fails: the others are saved, and the failed one says why. (Task 3)
3. A rule with a short keyword would move months of time: the card shows how much before approval. (Task 2)
4. A project name that already exists under the same parent: refuse, and do not create a second one. (Task 2)
5. The model sends an entry id that does not exist, or no ids: return an error to the model, with no card. (Task 1)

---

### Task 1: Propose editing and deleting entries

**Files:** Modify `Sources/TicklessMCP/LocalTools.swift`. Create `Sources/TicklessMCP/LocalWrites.swift`. Test: `Tests/TicklessMCPTests/LocalWritesTests.swift`, `LocalToolsTests.swift`.

**Interfaces, produced:**

```swift
extension LocalTools {
    static let ownTools: [ToolDefinition]   // offered only inside the app
}
// WriteProposal.Kind gains the cases editEntry, deleteEntries, newProject and newRule.
// WriteProposal gains: public let entriesBefore: [TimeEntry]
// LocalTools.writes(_:) and LocalTools.title(_:) also look in ownTools.
public struct CommitResult { public let output: AssistantToolOutput; public let change: StoredChange }
public func commit(_ proposal: WriteProposal) -> CommitResult   // replaces the old return type
```

| Tool | Arguments |
|---|---|
| `update_time_entry` | `id` (required), and any of `start`, `end`, `title`, `project` (null clears it), `notes`, `billing` |
| `delete_time_entries` | `ids` (required, 1 to 100) |

- [ ] **Step 1: Write the failing tests:**
  - `MCPServer.tools.count == 8`, and none of the own tools is in it.
  - `LocalTools.tools(allowWrites: true)` has 10 tools, and `allowWrites: false` offers none of the own tools. Update the old count check in `LocalToolsTests`.
  - An edit proposal changes nothing until `commit`. Only the named fields change afterwards.
  - The edit card's fields show the old and new values as `14:00–15:00 → 14:00–14:30`.
  - A stored entry edited after `propose` makes `commit` return an error, and the newer values stay.
  - An unknown id, an empty `ids` list, an end before the start, and an edit with no fields each return a failure from `propose`.
  - `commit(...).change.reversed` restores a deleted entry through `store.apply`.
- [ ] **Step 2: Run** `./scripts/test.sh --filter LocalWritesTests`. Expected: a build failure.
- [ ] **Step 3: Implement.** Reuse `Moments.parse`, `resolveProject` and the billing check from `Tools.swift`. `commit` compares `entriesBefore` with the store first. All kinds of commit use `store.recording`, including the two existing ones.
- [ ] **Step 4: Update `AskSession.add`** to pass the change to `model.record(_:named:)`, so ⌘Z works on assistant changes.
- [ ] **Step 5: Run** `./scripts/test.sh`. Expected: all pass.
- [ ] **Step 6: Commit** `Let Ask Tickless propose editing and deleting entries`.

### Task 2: Propose projects and rules

**Files:** Modify `Sources/TicklessMCP/LocalWrites.swift`, `Sources/TicklessCore/DataStore.swift`. Test: `LocalWritesTests.swift`, `Tests/TicklessCoreTests/CoreTests.swift`.

**Interfaces, produced:**

```swift
extension DataStore {
    /// What adding this rule would file differently, without adding it.
    public func impact(ofRule field: RuleField, keyword: String, projectID: Int64) -> (count: Int, seconds: Double)
}
```

| Tool | Arguments |
|---|---|
| `create_project` | `name` (required), `parent`, `hourly_rate` (0 or more) |
| `create_rule` | `project`, `keyword` (required), `field` (`any`, `app`, `title`, `url`, `path`; default `any`) |

- [ ] **Step 1: Write the failing tests:**
  - `impact` equals the number of rows `reapplyRules()` changes once the same rule is added. It leaves out activity filed by hand and activity an earlier rule already matches.
  - The rule card's detail contains the count and the length of time, and says past activity is filed again.
  - A keyword that is blank after trimming is refused.
  - A project with the same folded name under the same parent is refused, with the existing path in the error.
  - Committing a rule files past activity again. Committing a project uses the next color, as `AppModel.addProject` does.
- [ ] **Step 2: Run** `./scripts/test.sh --filter LocalWritesTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** `impact` compares `RulesEngine` results with the rule appended last, which is where `addRule` puts it.
- [ ] **Step 4: Call `dataChanged(rulesChanged: true)`** in `AskSession.add` after a rule, so the live tracker uses it at once.
- [ ] **Step 5: Run** `./scripts/test.sh`. Expected: all pass, with 12 tools offered.
- [ ] **Step 6: Commit** `Let Ask Tickless propose projects and rules`.

### Task 3: One card for several changes

**Files:** Modify `Sources/Tickless/AskSession.swift`, `Views/AskView.swift`, `DebugSnapshots.swift`, `Arabic.swift`.

**Interfaces, produced:** `AskSession.Item.proposal(Proposal)` becomes `.proposals([Proposal])`. `add(_ rowID: Int, _ index: Int)`, `discard(_ rowID: Int, _ index: Int)`, `addAll(_ rowID: Int)` and `discardAll(_ rowID: Int)` replace the current two methods.

- [ ] **Step 1: Group the proposals** from one round of tool calls into one row, in call order.
- [ ] **Step 2: Draw the card.** One change looks as it does today. Several are listed with their own Add and Discard, above `L("Add all")` and `L("Discard all")`. Buttons name the action: `L("Save change")` for an edit, `L("Delete")` for a deletion.
- [ ] **Step 3: Handle deletions.** If the list contains one, "Add all" becomes `L("Apply all, including deletions")`.
- [ ] **Step 4: Write `addAll`.** It commits each pending change in order, continues past a failure, shows the reason on the failed line, and puts everything it saved in one undo group.
- [ ] **Step 5: Tell the model** the result of each change with its next question, as `outcomes` does now.
- [ ] **Step 6: Run** `./scripts/test.sh`, then check the card with one change, three changes, and one failure among three, in both languages.
- [ ] **Step 7: Commit** `Approve several assistant changes at once`.

### Task 4: Wording, and handing over from the quick bar

**Files:** Modify `Sources/TicklessCore/Assistant.swift` (`AssistantPrompt`), `AskSession.swift`, `Views/IntegrationsView.swift`, `QuickBar.swift`, `Views/QuickBarView.swift`, `Arabic.swift`, `README.md`. Test: `AssistantTests.swift`.

- [ ] **Step 1: Update the prompt.** It says the tools can propose adding, editing and deleting entries, filing activity, and creating projects and rules. It tells the model to look up an entry's id first, and to propose a new project on its own and wait until the user has added it before filing anything under it. Add a test that the prompt still ends with the date, because the fixed part must come first.
- [ ] **Step 2: Rename the switch** to `L("Let Ask Tickless propose changes")`, with the detail `L("Adding, editing and deleting entries, filing activity, and new projects and rules. Nothing is written until you approve it.")`. Update the sentence in `AskSession` that quotes the old name, and remove the old Arabic keys.
- [ ] **Step 3: Offer the assistant in the quick bar.** For `.unknown`, when `model.askReady`, show `L("Ask Tickless")` as a button with ⌘Return. It opens the Ask screen with the line and sends it. Plain Return never sends anything.
- [ ] **Step 4: Run** `./scripts/test.sh`. Expected: all pass.
- [ ] **Step 5: Check with a real key,** which the user enters. Try "make yesterday's standup 30 minutes", "delete the duplicate call on Monday", "file everything from figma.com under Design", and a question that changes nothing.
- [ ] **Step 6: Update the README** and commit `Hand quick bar lines to Ask Tickless`.
