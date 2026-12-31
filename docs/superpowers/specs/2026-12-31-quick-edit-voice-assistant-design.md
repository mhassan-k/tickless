# Quick edits, voice and a stronger assistant

Approved in conversation on 31 December 2026. Voice saves only after a confirming key press.

## Why

Less bookkeeping. Adding or correcting time should take one line, spoken or typed, so more people keep using Tickless. These features are free and local, like the rest of the app.

## Goals

1. Add or change time from any app with one typed line.
2. Do the same by voice, with audio that never leaves the Mac.
3. Let Ask Tickless propose edits, deletions, projects and rules, as well as new entries and filing.
4. Undo any change to entries or filing.

## Non-goals

Spoken replies, a wake word, cloud speech recognition, custom shortcut recording, undo for projects and rules, and undo for deleted recorded activity.

## What would make this a failure

- A change is saved that the user did not see first.
- Audio, or a typed line, leaves the Mac without the user choosing it.
- An outside assistant connected through MCP gains the power to edit or delete.

## Part 1: quick bar, undo and direct edits

**Quick bar.** ⌃⌘T opens one text line over any app without switching to Tickless. A preview below it updates on every keystroke. Return saves, Escape closes. The shortcut can be changed to one of two others or switched off in Settings, and the menu bar panel has a button for it.

| Typed line | Result |
|---|---|
| `Acme call 2-3pm billable` | New entry, 14:00 to 15:00, project Acme, billable |
| `Standup 30m` | New entry that ends now |
| `make the last entry 30 minutes` | Keeps the start, moves the end |
| `move it to Acme` | Changes the project of the last entry |
| `rename it to Kickoff`, `mark it billable`, `delete it` | Changes the last entry |
| `start focus`, `pause tracking`, `resume tracking` | Runs the command |

Each form has an Arabic equivalent. "The last entry" is the one most recently added or edited in this session. If there is none, it is the latest entry that has started. The preview always names it.

**Understanding happens on the Mac, without AI.** An AI provider needs at least one network trip per question, so it cannot meet the "under a second" goal.

**Bare hours** are read as working hours: 7 to 11 is morning, and 12 to 6 is afternoon. The preview shows the result.

**Undo.** ⌘Z and ⇧⌘Z cover adding, editing and deleting entries, billing status, and filing activity. If the data has changed since, for example through MCP, undo refuses and says so. It never overwrites the newer change. Erasing recorded data also clears the undo history.

**Timeline.** Drag an entry to move it. Drag an edge to resize it. Both snap to five minutes. Rename an entry in place in the day's entry list.

## Part 2: voice

Hold ⌃⌘V, speak, and release. The words appear in the quick bar with the same preview. **Return saves. Nothing is saved on release.** The words can be edited first.

- Voice is off until switched on in Settings. macOS then asks for the microphone and speech recognition.
- Recognition runs on the device only. Audio is not written to disk.
- Voice follows the app's language. If that language cannot run on this Mac, voice is unavailable and Settings says why. Typing still works.
- Arabic needs macOS 26 or later and a one-time download from Apple, which the user starts.

**Checked on this Mac (macOS 27.3.1):** English is available on the device through the older speech API. Arabic (`ar_SA`) is offered by `DictationTranscriber`, with status `supported`, which means it is not installed. Its accuracy is untested, so Part 2 starts by testing it.

## Part 3: a stronger assistant

- New proposals: edit an entry, delete entries, create a project, create a rule.
- Every change waits for approval on a card. Several changes from one answer share a card with "Add all".
- A rule's card says how much past activity it would file again, because that can change a month already billed.
- If an entry changed after its card appeared, the card fails and nothing is overwritten.
- The new tools exist only inside the app. The MCP server keeps its current eight tools.
- When the quick bar cannot understand a line and Ask Tickless is on, it offers "Ask Tickless". The line is sent only when the user picks that.

## Rules for all parts

- Deletes always ask first. This includes the two places that do not ask today: the entry editor and the Time Entries list.
- Every new text on screen has English and Arabic.
- macOS 14 stays the oldest supported version. No new package dependencies.

## Approaches

**Understanding a line**

| Approach | Trade-off |
|---|---|
| **Rules on the Mac (chosen)** | Instant, private, and works in both languages. It knows only the forms listed above. |
| Apple's built-in model | Handles freer wording. It needs macOS 26 and Apple Intelligence, and it does not list Arabic. |
| The user's AI provider | Handles anything. It is slower, needs a key, and sends the line away. Used only as the "Ask Tickless" step. |

**After speaking:** saving at once with Undo was recommended because it is faster. The user chose to confirm first.

## Calls made while writing this

- The shortcuts are ⌃⌘T and ⌃⌘V. ⌃⌥Space was avoided because macOS uses it to switch input sources, which matters to people who type in Arabic. ⌃⌥ combinations were avoided because VoiceOver uses them. Clashes with other apps have not been checked.
- Deleting from the quick bar takes a second Return.
- A new project and activity filed under it cannot share one card. The project has to exist first.

## Order

Part 1, then Part 2, then Part 3. Part 2 needs the quick bar. Part 3 needs undo. Each part can ship alone.
