<p align="center">
  <img src="brand/tickless-app-icon.svg" width="112" alt="Tickless app icon: a clock face with no ticks and no hands">
</p>

<h1 align="center">tickless</h1>

<p align="center">
  <b>Time tracking for macOS with nothing to start and nothing to stop.</b><br>
  It watches what is in front, files it under your projects, and keeps every second on your Mac.
</p>

<p align="center">
  <a href="https://github.com/mhassan-k/tickless/releases/download/v0.1.0/Tickless-0.1.0.dmg"><b>Download Tickless 0.1.0 for Mac</b></a><br>
  <sub>1.4 MB disk image · macOS 14 or later · <a href="https://github.com/mhassan-k/tickless/releases">all releases</a></sub>
</p>

<p align="center">
  <img src="docs/screenshots/timeline.png" alt="The Tickless timeline: a day drawn as a strip, with a card showing the tab that was in front at 10:24">
</p>

## The timer is the problem

Every time tracker asks for the same thing. Press start when you begin. Press stop when you finish. Pick a project.

Nobody does it for long. You forget to start, you forget to stop, and by Friday the timesheet is a guess.

Tickless removes the timer. It runs in the menu bar and writes down what you actually did: the app, the window, the document, the browser tab. Your rules turn that into projects. You only step in for the time a computer cannot see, like a meeting or a phone call.

The mark says the same thing. It is a clock face with no ticks and no hands. Only the time you have already spent is filled in.

## What it looks like

| Where the day went | Where the week went |
| --- | --- |
| ![Activities grouped into websites, applications, windows and keywords](docs/screenshots/activities.png) | ![Reports with hours per day, time of day and days of the week](docs/screenshots/reports.png) |

Dark mode has its own palette. It is not the light one inverted.

![The timeline in dark mode](docs/screenshots/timeline-dark.png)

## What it does

**It captures deeply.**

- The app in front, its window title and its open document.
- The active browser tab with its title and address.
- A switch between tabs or windows is recorded the moment it happens.
- Titles are tidied first. A terminal spinner or an unread counter like `(3)` no longer splits one task into fifty rows.

**It shows the same day four ways.**

- **Websites**: time per site, with the pages behind each one.
- **Applications**: time per app, with its windows.
- **Windows and documents**: the files and windows you worked in.
- **Keywords**: the words that keep turning up in titles and addresses.

Any row can be filed under a project, turned into a rule, or excluded for good.

**It files time for you.**

- Projects can be nested, with a colour, an hourly rate and a productivity rating.
- Rules match on app, title, address or file path. They ignore case and accents, so `café` matches `Cafe`.
- The first matching rule wins. Anything you file by hand stays where you put it.

**It respects the gaps.**

- No keyboard or mouse for three minutes and the clock stops, back to your last input.
- A video or a call keeps the display awake, so that time still counts.
- Sleep, a locked screen and private browser windows are never recorded.

**It turns time into something you can bill.**

- One click turns a tracked block into a time entry.
- Drag across the timeline to add a meeting that happened away from the Mac.
- Entries carry a billing status: Undetermined, Not billable, Billable, Billed or Paid.
- Rounding, hourly rates and CSV export are built in.

**It shows the pattern.**

- Hours per day, stacked by project.
- Time of day, hour by hour, with the busiest hour named.
- Days of the week, once you look at seven days or more.
- A productivity score weighted by your own project ratings.

## Everything stays on your Mac

Tickless makes no network connections. There is no account, no server and no telemetry.

Your history is one SQLite file:

```
~/Library/Application Support/Tickless/tickless.sqlite
```

You can open it, back it up, query it or delete it. The app also has an erase button and a never-track list for apps, websites and keywords.

## How it works

```mermaid
flowchart LR
    A[App, window<br>or tab in front] -->|every 2 s, and on every switch| B[Capture]
    B --> C[Tidy the title]
    C --> D{Private, excluded<br>or idle?}
    D -->|yes| X[Nothing is written]
    D -->|no| E[Recorder]
    E -->|same thing as before| F[Extend the current row]
    E -->|something new| G[Start a row<br>and apply the rules]
    F --> H[(SQLite)]
    G --> H
    H --> I[Timeline, Activities,<br>Reports, Time Entries]
```

Two sources feed the capture step.

- **Accessibility** gives window titles, documents and the moment focus changes.
- **Each browser** hands over its active tab. Safari and Chrome-family browsers (Chrome, Edge, Brave, Arc, Vivaldi, Opera and others) answer directly. Firefox-family and other browsers are read through Accessibility.

macOS asks for each permission once. Without them, Tickless still records which app is in front.

## Install it

1. [Download Tickless-0.1.0.dmg](https://github.com/mhassan-k/tickless/releases/download/v0.1.0/Tickless-0.1.0.dmg) and open it.
2. Drag Tickless to Applications.
3. The app is not notarized. Open it once, then choose Open Anyway under System Settings, Privacy & Security.
4. Press **Allow…** in the notice so Tickless can read window titles.

Needs macOS 14 or later. Runs on Apple silicon and Intel.

## Build it

You need macOS 14 or later and the Swift toolchain. The Xcode Command Line Tools are enough. Full Xcode is not required.

```bash
./scripts/build-app.sh
```

```bash
open build/Tickless.app
```

```bash
./scripts/test.sh
```

To make a disk image you can share:

```bash
./scripts/make-dmg.sh
```

This writes `dist/Tickless-<version>.dmg` with a universal app for Apple silicon and Intel. The app is not notarized. On another Mac, open it once and then choose Open Anyway under System Settings, Privacy & Security.

## Inside

About 5,500 lines of Swift, no third-party dependencies, 23 tests.

| Path | What lives there |
| --- | --- |
| `Sources/TicklessCore` | Storage, rules, recording, breakdowns and reports. No UI, covered by the tests. |
| `Sources/Tickless` | Capture (Accessibility, browser scripting, idle detection) and the SwiftUI views. |
| `Sources/Tickless/Brand.swift` | Colours, the mark, buttons, cards and headers. Every screen takes its look from here. |
| `Tests/TicklessCoreTests` | Tests for the core. |
| `brand/` | The mark and the app icon as SVG. |
| `scripts/` | Build, test, icon and disk image scripts. |

A few details that were worth getting right:

- **Permissions survive rebuilds.** macOS ties a privacy approval to the code signature. The build script signs with a requirement that names the app by its identifier, so you approve Accessibility once and not after every build.
- **The app can photograph itself.** Run it with `TICKLESS_SNAPSHOT_DIR` set to a folder. It saves a PNG of every screen and quits, without recording anything. The screenshots on this page were made this way from demo data.
- **A second database is one variable away.** Set `TICKLESS_DB` to try things without touching your real history.

More snapshot options: `TICKLESS_APPEARANCE=dark`, `TICKLESS_SNAPSHOT_SIZE=1240x820`, and `TICKLESS_SNAPSHOT_HOVER=10.4` to show the timeline card at that hour.

If the Accessibility switch is on but Tickless still shows its notice, press **Allow…** in the notice. It clears the old answer and asks again, and the notice disappears by itself once access works.

## The brand

Ink on cool paper, one signal colour, monospaced time.

Three rules keep it quiet:

1. **Signal marks only what is live.** The wedge, the recording dot and the now line. Nothing else is orange. (`#CC3410`, `#FF6A3D` in dark.)
2. **Colour belongs to your data.** The eight project colours are the only other colour on screen.
3. **The interface stays ink and paper.** Buttons, labels and frames carry no colour of their own.

## Not built yet

Cloud sync, team reports, a web or mobile companion, a local API and MCP server, calendar and task integrations, AI summaries, CSV import, and a Windows client.

Ideas and pull requests are welcome.

## License

MIT. See [LICENSE](LICENSE).
