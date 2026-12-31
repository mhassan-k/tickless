<p align="center">
  <img src="brand/tickless-app-icon.svg" width="112" alt="Tickless app icon: a clock face with no ticks and no hands">
</p>

<h1 align="center">tickless</h1>

<p align="center">
  <a href="https://github.com/mhassan-k/tickless/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/mhassan-k/tickless/ci.yml?branch=main&label=CI&logo=github" alt="CI status"></a>
  <a href="https://github.com/mhassan-k/tickless/actions/workflows/ci.yml"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fmhassan-k%2Ftickless%2Fbadges%2Fcoverage.json" alt="Line coverage of the core library"></a>
  <a href="https://github.com/mhassan-k/tickless/actions/workflows/security.yml"><img src="https://img.shields.io/github/actions/workflow/status/mhassan-k/tickless/security.yml?branch=main&label=security&logo=github" alt="Security checks status"></a>
  <a href="https://github.com/mhassan-k/tickless/releases/latest"><img src="https://img.shields.io/github/v/release/mhassan-k/tickless?label=release&color=CC3410" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/mhassan-k/tickless?label=license" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-14171A?logo=apple" alt="macOS 14 or later">
</p>

<p align="center">
  <b>Time tracking for macOS with nothing to start and nothing to stop.</b><br>
  It watches what is in front, files it under your projects, and keeps every second on your Mac.
</p>

<p align="center">
  <a href="https://github.com/mhassan-k/tickless/releases/latest/download/Tickless.dmg"><b>Download Tickless for Mac</b></a><br>
  <sub>3.3 MB disk image · macOS 14 or later · <a href="https://mhassan-k.github.io/tickless/">website</a> · <a href="https://github.com/mhassan-k/tickless/releases">all releases</a></sub>
</p>

Or install it from Terminal with one line:

```bash
curl -fsSL https://raw.githubusercontent.com/mhassan-k/tickless/main/scripts/install.sh | bash
```

Tickless is not notarized by Apple yet, so macOS warns about the copy you download in a browser. The Terminal install does not get that warning, because a file fetched with `curl` is not marked the same way. You are trusting [the script](scripts/install.sh), so read it first. It downloads the latest release, checks it against the published checksum, and copies the app into Applications.

<p align="center">
  <img src="docs/demo.gif" alt="A walkthrough of Tickless: the timeline and its hover card, zooming into the day, opened blocks, the focus timer, activities, search, reports, time entries, rules, integrations, privacy settings, the menu bar panel and dark mode">
</p>

<p align="center">
  <sub>A 46 second tour of every screen. The app recorded it itself, from made-up demo data.</sub>
</p>

## The timer is the problem

Every time tracker asks for the same thing. Press start when you begin. Press stop when you finish. Pick a project.

Nobody does it for long. You forget to start, you forget to stop, and by Friday the timesheet is a guess.

Tickless removes the timer. It runs in the menu bar and writes down what you actually did: the app, the window, the document, the browser tab. Your rules turn that into projects. You only step in for the time a computer cannot see, like a meeting or a phone call.

The mark says the same thing. It is a clock face with no ticks and no hands. Only the time you have already spent is filled in.

## What it looks like

![The Tickless timeline: a day drawn as a strip, with a card showing the tab that was in front at 10:24](docs/screenshots/timeline.png)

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
- On the timeline each app has its own colour. One switch colours the day by project instead.

**It takes one line to add or fix time.**

- Press ⌃⌘T in any app and type `Acme call 2-3pm billable` or `Standup 30m`. A preview shows what will be saved, and Return saves it.
- Change the last entry the same way: `make it 30 minutes`, `move it to Acme`, `rename it to Kickoff`, `mark it billable`, `delete it`.
- `start focus`, `pause tracking` and `resume tracking` work too. So do the same lines in Arabic.
- Rules on your Mac read the line. It is not sent anywhere.
- On the timeline, drag an entry to move it, or drag its edge to resize it. ⌘Z undoes changes to entries and filing.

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

**It answers questions about your time.**

- Tickless includes an MCP server. An assistant such as Claude, Codex or Gemini can start it and answer "what did I work on this week?".
- It is off until you switch it on under Integrations. It is read only until you allow changes.
- A second switch hides window titles, addresses and file paths from assistants.
- The server opens no network connection. What an assistant reads goes to that assistant's provider.

To connect Claude Code, turn the server on and run:

```bash
claude mcp add tickless -- /Applications/Tickless.app/Contents/MacOS/tickless-mcp
```

The Integrations screen copies this command with the right path. It also has the block for Claude Desktop and the commands for OpenAI Codex and the Gemini CLI.

**It writes the summary for you.**

- Reports can write a short account of a day or a week. This is off by default.
- Choose the model built into macOS, and nothing leaves the Mac. This needs macOS 26 with Apple Intelligence.
- Or choose Claude, OpenAI or Gemini with your own API key. Each key is kept in the macOS keychain.
- "See what will be sent" shows the exact text first. Addresses are cut to the site name and file paths to the file name.

**It fits the way you read.**

- The app is in English and Arabic. Arabic runs from right to left, with its own plurals and dates.
- It follows the light or dark setting and the language of your Mac. Settings can fix either one for Tickless alone.
- CSV exports and what assistants read stay in English, so spreadsheets and scripts keep working.

## Checks on every push

| Check | What it does |
| --- | --- |
| **CI** | Builds the package, runs the tests, and builds the universal app bundle on a macOS runner. |
| **Coverage** | Measures line coverage of `TicklessCore` and fails the build under 75%. The views and the capture code are not measured. |
| **Secret scan** | Gitleaks reads the whole history for keys and tokens. |
| **CodeQL** | GitHub's static analysis for Swift, on every push and once a week. |

## License

MIT. See [LICENSE](LICENSE).
