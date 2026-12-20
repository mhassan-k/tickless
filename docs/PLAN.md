# Tickless plan: Free, Pro and Team

Written 20 December 2026. Covers January 2027 to March 2028.

This plan covers eight new features: cloud sync, team reports, a web or mobile companion, a local API and MCP server, calendar and task integrations, AI summaries, CSV import, and a Windows client. It says what each one is, how to build it on the code that exists today, which plan it belongs to, and when it ships.

The estimates assume one developer working full time. If the work is part time, keep the order and double the dates.

## Contents

1. [Summary](#1-summary)
2. [Where Tickless is today](#2-where-tickless-is-today)
3. [The rule for free and paid](#3-the-rule-for-free-and-paid)
4. [Plans and proposed prices](#4-plans-and-proposed-prices)
5. [Release timeline](#5-release-timeline)
6. [Foundations](#6-foundations)
7. [Feature specifications](#7-feature-specifications)
8. [The website](#8-the-website)
9. [Costs and break-even](#9-costs-and-break-even)
10. [Privacy, legal and licensing](#10-privacy-legal-and-licensing)
11. [Gates and measures](#11-gates-and-measures)
12. [Risks](#12-risks)
13. [Decisions needed from you](#13-decisions-needed-from-you)
14. [The first 30 days](#14-the-first-30-days)

---

## 1. Summary

Tickless today is a free, open source Mac app. Everything stays on the Mac. That promise is the brand, so the plan keeps it.

The plan adds two paid plans on top of the free app.

| Plan | Who it is for | What it adds | Proposed price |
| --- | --- | --- | --- |
| **Free** | Anyone on one computer | The whole local app, plus CSV import, the local API and MCP server, Apple Calendar and Reminders, and AI summaries that run on the device or with your own key | $0, forever |
| **Pro** | One person on several devices | Encrypted cloud sync, the web and mobile companion, hosted AI summaries, connected task tools | $8 a month, or $72 a year |
| **Team** | Agencies and small teams | Everything in Pro, plus a shared workspace, team reports, timesheet approval and roles | $12 a seat a month, or $120 a seat a year |

The order of work follows one idea. Ship the free, local features first because they need no server and they grow the audience. Build the paid server features second, once a waitlist shows people want them.

| Quarter | Release | What ships | Plan |
| --- | --- | --- | --- |
| Q1 2027 | v0.2 to v0.4 | CSV import, local API and MCP server, Apple Calendar and Reminders, AI summaries on device | Free |
| Q2 2027 | v1.0 | Accounts, billing, encrypted cloud sync, hosted AI summaries | Pro launches |
| Q3 2027 | v1.1 and v1.2 | Web companion, mobile companion, connected task tools | Pro |
| Q4 2027 | v1.3 | Team workspace and team reports | Team launches |
| Q1 2028 | v2.0 | Windows client | Free app, sync with Pro |

Total effort is about 57 working weeks plus a 20% buffer.

---

## 2. Where Tickless is today

These facts shape every design choice below.

| Area | Today | What it means for the plan |
| --- | --- | --- |
| Code | About 5,600 lines of Swift. `TicklessCore` (storage, rules, timeline, reports, export) has no UI. `Tickless` holds capture and SwiftUI views. | The core can be reused by a command line tool, an MCP server and an iOS app with no rewrite. |
| Storage | One local SQLite file in WAL mode. Tables: `projects`, `rules`, `activities`, `entries`, `exclusions`, `settings`. Schema version 1. | A second process can read the file safely. Sync needs a schema version 2. |
| Identifiers | Every row uses a local integer `id`. | Two devices would both create row 1. Sync needs a global identifier on every row. |
| Dependencies | None beyond the system SQLite. The disk image is 1.5 MB. | Keep the app free of dependencies. Put any new library in a separate target. |
| Export | CSV export for activities, time entries and reports, with formula injection protection. | CSV import can share the same field rules. There is no CSV parser yet. |
| Capture | Accessibility for window titles, AppleScript for browser tabs, idle detection, sleep and lock handling. | All of this is Mac only. Windows needs a new capture layer. |
| Privacy | The settings screen says "Everything stays on this Mac". The app has no account, no network code and no telemetry. | Any feature that sends data out must be off by default and say exactly what leaves. |
| Release | Tag a version and CI builds, signs and notarizes the disk image. Coverage gate of 75% on the core. | New core code needs tests to pass the gate. |
| Licence | MIT. | A feature that runs locally cannot be locked. Anyone can fork it. Paid value has to live on a server. |

---

## 3. The rule for free and paid

One rule decides the plan for every feature.

> **What runs on your computer is free. You pay for what runs on our servers, and for what serves a team.**

Three reasons support it.

1. **It is honest.** The app is MIT licensed. A paywall on local code would be removed by a fork in a day.
2. **It protects the promise.** Free users never need an account. Their data never leaves the machine.
3. **It matches cost.** Sync, hosting and AI calls cost money every month. Local code costs nothing to run.

The rule gives this split.

| Feature | Free | Pro | Team |
| --- | --- | --- | --- |
| Automatic tracking, rules, projects, billing, reports, CSV export | Yes | Yes | Yes |
| CSV import | Yes | Yes | Yes |
| Local API and MCP server | Yes | Yes | Yes |
| Apple Calendar and Reminders on the timeline | Yes | Yes | Yes |
| Issue key detection in titles and addresses | Yes | Yes | Yes |
| AI summaries on device, or with your own API key | Yes | Yes | Yes |
| AI summaries hosted by Tickless, with a weekly digest | No | Yes | Yes |
| Encrypted cloud sync between devices | No | Yes | Yes |
| Web companion | No | Yes | Yes |
| Mobile companion | No | Yes | Yes |
| Connected task tools (Linear, Jira, GitHub, Todoist, Asana) | No | Yes | Yes |
| Windows app | Yes | Yes | Yes |
| Shared workspace, shared projects and rates | No | No | Yes |
| Team reports, timesheet approval, roles | No | No | Yes |

Two promises go with the split. Both should appear on the website.

- **Export is always free.** If a subscription ends, sync pauses. The local data stays and still exports.
- **Tickless is not employee monitoring.** A team admin sees submitted time entries. An admin never sees window titles, addresses, apps or anyone's timeline.

---

## 4. Plans and proposed prices

These prices are a proposal. Please confirm them before the Pro launch. The website shows them as planned prices.

| | Free | Pro | Team |
| --- | --- | --- | --- |
| Monthly | $0 | $8 | $12 a seat |
| Yearly | $0 | $72 ($6 a month) | $120 a seat ($10 a month) |
| Trial | None needed | 14 days, no card | 14 days, no card |
| Devices | 1 | Unlimited | Unlimited |
| Minimum seats | | | 2 |

**How the numbers were chosen.** Automatic trackers for Mac sell at roughly $9 to $16 a month. Team timer tools sell at roughly $9 to $18 a seat. Tickless is newer and has a strong free plan, so it sits just under that range.

**Rules for billing.**

- Pro and Team are subscriptions. There is no lifetime licence because sync and AI cost money every month.
- A lapsed subscription gets a 14 day grace period. After that sync pauses and the hosted data is kept for 90 days, then deleted.
- No licence key lives in the app. The server checks the plan when a device asks to sync.
- Use a merchant of record such as Paddle, Lemon Squeezy or Polar. It collects VAT and sales tax in every country and pays you out. Stripe on its own leaves tax registration to you and is not available in every country.

**Optional launch offer.** Give the waitlist 30% off the first year. This is a promise, so it is not on the website until you approve it.

---

## 5. Release timeline

| Release | Target | Contents | Effort |
| --- | --- | --- | --- |
| **v0.2** | End of January 2027 | Schema version 2. CSV import. Website and waitlist live. | 3.5 weeks |
| **v0.3** | End of February 2027 | Local HTTP API. `tickless` command line tool. MCP server. | 3 weeks |
| **v0.4** | End of March 2027 | Apple Calendar and Reminders. Issue key detection. AI summaries on device or with your own key. Windows spike. | 5 weeks |
| **v1.0** | End of June 2027 | Accounts, billing, encrypted sync between Macs, hosted AI summaries. **Pro launches.** | 11 weeks |
| **v1.1** | Mid August 2027 | Web companion. | 6 weeks |
| **v1.2** | End of September 2027 | Mobile companion as an installable web app. Linear, Jira and GitHub connected. | 7 weeks |
| **v1.3** | End of November 2027 | Workspaces, team reports, approval, roles. **Team launches.** | 8 weeks |
| **v2.0** | End of March 2028 | Windows client, with sync. | 14 weeks |

**Dependencies.**

```
Schema v2 ──┬── CSV import
            └── Cloud sync ──┬── Web companion ──┬── Mobile companion
Accounts and billing ────────┤                   └── Team reports
                             ├── Hosted AI summaries
                             └── Connected task tools
Local API ── MCP server
Calendar and Reminders            (no dependency)
AI summaries on device            (no dependency)
Windows spike ── Windows client ── needs Cloud sync to be useful on two machines
```

**Why this order.**

- CSV import comes first because it removes the main reason not to switch. People bring their history with them.
- The MCP server comes second because it is small, it is new in this category, and it gives the project something to announce.
- Sync comes before the companion apps because they have nothing to show without it.
- Team comes after the web companion because admins need a browser view.
- Windows comes last because it is the largest piece and it is only worth its cost once sync exists.

---

## 6. Foundations

Four pieces of groundwork carry all eight features.

### 6.1 Schema version 2

This ships in v0.2, months before sync. Local users see no change. It lets every later feature assume stable identifiers.

**Changes to `projects`, `rules`, `activities`, `entries` and `exclusions`.**

| Column | Type | Purpose |
| --- | --- | --- |
| `uid` | `TEXT NOT NULL UNIQUE` | A UUID version 7. It is the row's identity on every device. |
| `updated_at` | `REAL NOT NULL` | Time of the last change, from a hybrid logical clock. |
| `deleted_at` | `REAL` | A tombstone. A deleted row is hidden, then purged after 90 days. |
| `device_id` | `TEXT NOT NULL` | The device that created the row. |

**Other changes.**

- `entries.source` (`manual`, `activity`, `calendar`, `import`) and `entries.import_batch`, so an import can be undone.
- `entries.external_ref`, so a calendar event or an issue is not added twice.
- A `devices` table with this device's identifier and name.
- A `sync_state` table with the server cursor. It stays empty until sync is turned on.

**Rules for the migration.**

- Keep the integer `id` as the local primary key. No view code has to change.
- Run it as `PRAGMA user_version = 2` in one transaction, like version 1 in `DataStore.migrate()`.
- Copy the database file to `tickless-v1-backup.sqlite` before migrating.
- Change `deleteProject`, `deleteActivities` and `deleteEntries` to set `deleted_at`. Add `deleted_at IS NULL` to every read.
- Test with a version 1 fixture file that migrates and reads back equal.

**Effort:** 1.5 weeks.

### 6.2 Accounts

- Sign in with a magic link by email, or with Sign in with Apple. No passwords to store.
- An account is only needed for Pro and Team. The free app never asks for one.
- The sign in is separate from the encryption key. See 7.1.

### 6.3 Backend

**Recommended stack.**

| Need | Choice | Why |
| --- | --- | --- |
| Database, sign in, row level security | Supabase (Postgres) in an EU region | One service covers sign in, storage and access rules. Good fit for one developer. |
| Server functions | Supabase Edge Functions | Billing webhooks, the AI proxy and the OAuth token broker. |
| Website and web companion | Vercel | Static hosting with previews for each change. |
| Billing | A merchant of record | See section 4. |
| Email | Resend or Postmark | Magic links and receipts. |

The server is small by design. With end to end encryption it mostly stores and forwards sealed records.

**Core tables on the server.**

```
accounts(id, email, plan, plan_status, trial_ends_at, created_at)
devices(id, account_id, name, platform, public_key, wrapped_data_key, approved_at, last_seen_at)
changes(seq BIGSERIAL, account_id, device_id, kind, uid, clock, ciphertext, created_at)
snapshots(account_id, upto_seq, ciphertext_url, created_at)
workspaces(id, name, owner_id, plan_status, seats)
members(workspace_id, account_id, role)
ws_projects(id, workspace_id, parent_id, name, client, hourly_rate, budget_hours, archived)
ws_entries(id, workspace_id, account_id, ws_project_id, start, end, title, notes, billing, status, period_id)
ws_periods(id, workspace_id, account_id, from_date, to_date, status, approved_by, approved_at)
integrations(account_id, provider, encrypted_tokens, scopes, connected_at)
```

**Effort:** 4 weeks for accounts, billing, plan checks and the device registry.

### 6.4 Entitlements

One function on the server answers one question: what may this account do? The apps ask it at sign in and once a day.

```json
{ "plan": "pro", "status": "active", "sync": true, "hosted_ai": true,
  "integrations": true, "workspace": null, "grace_until": null }
```

The app caches the answer for 14 days, so a server outage does not lock anyone out.

---

## 7. Feature specifications

Each specification has the same parts: what it is, who it is for, how it works, how to build it, what leaves the machine, how to know it is done, and the effort.

### 7.1 Cloud sync

**Plan:** Pro. **Release:** v1.0, June 2027. **Effort:** 6 weeks after the foundations.

**What it is.** The same projects, rules, activities and time entries on every device you own. The server cannot read any of it.

**Who it is for.** Someone with a work Mac and a home Mac. Later, someone with a Mac and a Windows PC.

**What the user sees.**

1. A new "Sync" section in Settings with a "Turn on sync" button.
2. Sign in by email link.
3. The app shows a recovery key once and asks the user to save it.
4. On a second device, sign in, then approve it from the first device or type the recovery key.
5. A small status line: "Synced 2 minutes ago". The menu bar mark does not change.

**How encryption works.**

- The first device makes a random 256 bit data key. It never leaves a device unwrapped.
- Every record is sealed with AES-256-GCM before upload. Apple CryptoKit, the browser's WebCrypto and Windows CNG all support it.
- Each device has its own P-256 key pair. The private key lives in the Keychain.
- To add a device, an approved device wraps the data key for the new device's public key.
- The recovery key is a second wrapped copy of the data key. It is a random 32 byte key shown as text.
- The server stores sealed records, sizes, times and device names. It cannot read projects, titles or addresses.

**The cost of this design.** If a user loses every device and the recovery key, the synced copy cannot be opened. The app must say this plainly when sync is turned on.

**How records move.**

- Each change is one sealed record: its kind, its `uid`, its clock value and the sealed body.
- **Push:** send local rows where `updated_at` is newer than the last push, in batches of 500.
- **Pull:** ask the server for changes after the stored cursor. Apply them in one transaction.
- **Timing:** on launch, on wake, every 5 minutes while active, and 30 seconds after a local edit.
- **First sync:** upload a sealed snapshot of the database, then switch to changes.
- **Compaction:** the server keeps one snapshot and the changes after it. A device builds a fresh snapshot once a month.

**How conflicts are settled.**

| Kind of record | Rule |
| --- | --- |
| Activities | Only the device that recorded one may change its times. Any device may change its project. The later project change wins. |
| Projects, rules, entries, exclusions | The later change wins, by hybrid logical clock. Device identifier breaks a tie. |
| Deletes | A tombstone beats an older edit. A newer edit brings the row back. |
| Settings | Idle time and login item stay local. Rounding and exclusions sync. |

**Two devices active at once.** A Mac and a PC can both record the same minute. Reports must count that minute once. The timeline shows one lane per device. Totals use the union of the lanes. Where they overlap, the device with the most recent input owns the minute. This goes in `Timeline.swift` with tests.

**Build steps.**

1. Add a `TicklessSync` target: sealing, the change queue, the HTTP client, the clock.
2. Add push and pull endpoints on the server with a limit per account.
3. Add the device registry and the approval flow.
4. Add the Settings section and the recovery key screen.
5. Add union logic for overlapping devices.
6. Test with two in-memory stores and a fake server. Cover offline edits, deletes, clock skew and replays.

**What leaves the machine.** Sealed records, the account email, device names and record sizes.

**Done when.**

- Two Macs show the same day within 60 seconds of an edit.
- A week of offline work on each Mac merges with no lost entry.
- A dump of the server database shows no readable title, address or project name.
- Turning sync off leaves all local data in place.
- Deleting the account removes every server record within 24 hours.

### 7.2 Team reports

**Plan:** Team. **Release:** v1.3, November 2027. **Effort:** 8 weeks.

**What it is.** A shared workspace where each member submits time entries and an admin sees the totals.

**Who it is for.** An agency or studio of 2 to 30 people that bills clients by the hour.

**The privacy line.** A member's activities stay in their own encrypted vault. Only time entries they submit reach the workspace. An entry holds a project, a start, an end, a title, notes and a billing status. It never holds a window title, an address or an app name unless the member typed it into the title.

Workspace data is encrypted in transit and at rest, and the server can read it. It has to, because the server builds the reports, the exports and the email digests. The website must say this clearly.

**What members do.**

- Join a workspace from an invite link.
- Map their own projects to workspace projects, once.
- Press "Submit week" on the Time Entries screen. The app shows exactly what will be sent.
- See which weeks are approved and locked.

**What admins see in the web companion.**

| View | Contents |
| --- | --- |
| Overview | Hours this week and month. Billable share. Amount to invoice. |
| By project | Hours and amount for each project and client. Budget used. |
| By member | Hours for each person. Billable share. Weeks not yet submitted. |
| Timesheets | Each member's week. Approve, or send back with a note. |
| Exports | CSV for any view. An invoice export grouped by client and project. |

**Roles.**

| Role | Can do |
| --- | --- |
| Owner | Everything, plus billing and deleting the workspace. |
| Admin | Projects, rates, members, approvals, all reports. |
| Manager | Reports and approvals for assigned projects. |
| Member | Their own entries only. |

**Build steps.**

1. Workspace, member and invite tables with row level security for each role.
2. The submit flow in the Mac app, with the preview sheet.
3. Report queries as Postgres views.
4. Admin pages in the web companion.
5. Approval, locking and the audit log.
6. Seat billing through the merchant of record.

**Done when.**

- A member's unsubmitted entries are not visible to anyone else, checked by a test for every role.
- An approved week cannot be changed by the member.
- A report for 30 members and 12 months loads in under 2 seconds.
- Removing a member stops their access at once and keeps their past entries.

**Later, if teams ask for it:** single sign on, QuickBooks and Xero export, client logins.

### 7.3 Web and mobile companion

**Plan:** Pro. **Release:** web in v1.1 (August 2027), mobile in v1.2 (September 2027). **Effort:** 6 weeks plus 3 weeks.

**What it is.** A way to see your time and add entries away from your computer. It does not track anything. A browser or phone cannot see what a desktop does.

**Web companion, first version.**

| Screen | What it does |
| --- | --- |
| Today and timeline | The day strip with project blocks and entries. Read only for activities. |
| Time entries | Add, edit and delete entries. Change billing status. |
| Reports | Hours by day, project, time of day. The same figures as the Mac app. |
| Projects | Read only at first. Editing in a later release. |
| Export | CSV for entries and reports. |
| Account | Devices, plan, recovery key check, delete account. |

**How it stays encrypted.**

- It is a static single page app. The server sends no user data inside the page.
- The browser is approved like any other device. Its key is a non-extractable WebCrypto key in IndexedDB.
- Records are opened in the browser. Reports are computed in the browser.
- A strict content security policy. No third party scripts on the app domain.

**Report logic in two languages.** The Mac app computes reports in Swift. The web app needs the same answers in TypeScript. Write a set of JSON fixtures: input rows and expected output. Both versions must pass them. The Windows client will use the same fixtures.

**Mobile companion.**

- **Step 1, v1.2:** make the web app installable on a phone. Add an offline cache and a quick "Add a meeting" screen. One codebase covers iPhone and Android.
- **Step 2, 2028, only if people ask:** a native iPhone app in SwiftUI. `TicklessCore` already builds for iOS because it needs only Foundation and SQLite. It adds a home screen widget for today's total.

**Done when.**

- A day looks the same on the Mac and in the browser, to the minute.
- An entry added on a phone appears on the Mac within 60 seconds.
- The app works offline for reading and queues new entries.
- The app domain makes no request to any third party.

### 7.4 Local API and MCP server

**Plan:** Free. **Release:** v0.3, February 2027. **Effort:** 3 weeks.

**What it is.** Three ways for other programs on the same machine to use your Tickless data.

1. A `tickless` command line tool.
2. An HTTP API on `127.0.0.1`.
3. An MCP server, so an AI assistant such as Claude can answer "what did I work on this week?".

Nothing here uses the network beyond the machine itself.

**Command line tool.**

```
tickless today                      # totals by project
tickless report --from 2027-02-01 --to 2027-02-07 --by project --json
tickless activities --date 2027-02-03 --search "invoice"
tickless entry add --project "Client A" --start 14:00 --end 15:00 --title "Call"
tickless export entries --from 2027-02-01 --to 2027-02-28 > feb.csv
```

It is a new SwiftPM executable target that links `TicklessCore`. It ships inside the app bundle. Settings gets an "Install command line tool" button.

**HTTP API.** Off by default. Turned on in Settings, which also shows the port and the token.

| Method and path | Returns |
| --- | --- |
| `GET /v1/status` | Tracking or paused. The current activity. |
| `GET /v1/activities?from=&to=&q=` | Activities in a range. |
| `GET /v1/projects` | The project tree. |
| `GET /v1/entries?from=&to=` | Time entries. |
| `GET /v1/reports/summary?from=&to=&by=project,app,day` | Totals. |
| `POST /v1/entries` | Creates an entry. |
| `PATCH /v1/activities/{id}` | Files an activity under a project. |

**Security for the HTTP API.**

- Listens on the loopback address only.
- Every request needs a bearer token. The token is random, stored in the Keychain, and can be reset.
- Rejects any request with a browser `Origin` header. Checks the `Host` header. This stops a web page from reaching the API.
- Read only by default. Write access is a second switch.

**MCP server.** A `tickless-mcp` program that speaks MCP over standard input and output. It opens the database read only.

| Tool | What it answers |
| --- | --- |
| `get_summary(from, to, group_by)` | Hours by project, app or day. |
| `list_activities(from, to, project?)` | What was in front, and when. |
| `search_activities(query, from?, to?)` | Where a word appeared in titles and addresses. |
| `what_was_i_doing(at)` | The activity at one moment. |
| `list_projects()` | The project tree with rates. |
| `list_time_entries(from, to, billing?)` | Entries and their billing status. |
| `create_time_entry(...)` | Adds an entry. Off unless writes are on. |
| `assign_project(activity_ids, project)` | Files activities. Off unless writes are on. |

Settings gets a "Connect to Claude" row that shows the config lines to copy.

**Build notes.**

- The app and the tools share one SQLite file. WAL mode allows a reader beside the app.
- After a write from outside, the tool posts a Darwin notification. The app reloads its model when it hears it.
- Evaluate the official MCP Swift SDK. If it is used, keep it in the `tickless-mcp` target only so the app stays free of dependencies.
- Exclusions already apply at capture, so excluded data never reaches the API.
- Add a "Hide titles and addresses" switch for the MCP server. With it on, tools return app and project only.

**Done when.**

- Claude Desktop and Claude Code can list the week's hours through the MCP server.
- A request without the token gets `401`. A request with an `Origin` header gets `403`.
- With the API off, no port is open.
- An entry created through the API appears in the app within 2 seconds.

### 7.5 Calendar and task integrations

**Plan:** Free for Apple Calendar, Reminders and issue key detection. Pro for connected tools. **Release:** v0.4 (March 2027) and v1.2 (September 2027). **Effort:** 3 weeks plus 4 weeks.

**What it is.** Meetings and tasks appear next to tracked time, so the time a computer cannot see is one click away.

**Part 1, free and local: Apple Calendar.**

- Read events with EventKit. This covers every account added to the Mac's Calendar app, including Google and Exchange. No server is involved.
- Show events as a thin lane above the timeline.
- Click an event to turn it into a time entry. Title, start and end are filled in.
- Suggest entries: an event that overlaps a gap in tracking appears as a dashed block with "Add".
- Rules gain two fields: `Calendar name` and `Event title`. A rule can file "Standup" under a project.
- Nothing is added without a click, unless the user turns on "Add events from this calendar automatically" for a chosen calendar.
- Declined events, all day events and events marked free are skipped.

**Part 2, free and local: Reminders and issue keys.**

- Completed reminders appear as small markers on the day.
- Tickless finds issue keys in titles and addresses on its own. Examples: `ENG-123` in a window title, or `github.com/acme/app/issues/45` in an address.
- Activities with the same key are grouped. The Activities screen gains an "Issues" tab.

**Part 3, Pro: connected task tools.**

| Tool | First version | Later |
| --- | --- | --- |
| Linear | Fetch the issue title, project and status. Map a Linear project to a Tickless project. | |
| Jira | The same, plus write a worklog from a time entry. | |
| GitHub | Fetch issue and pull request titles. Map a repository to a project. | |
| Todoist, Asana | | Fetch task titles. Show completed tasks. |

Connected tools need an account because Tickless registers the OAuth app and a server function exchanges the tokens. Tokens are stored encrypted on the server. The Mac app calls the tool's API through a thin proxy, or directly where the tool allows it.

**Build steps.**

1. Add `NSCalendarsFullAccessUsageDescription` and `NSRemindersFullAccessUsageDescription` to the Info.plist in `scripts/build-app.sh`.
2. Add the calendar and reminders entitlements to `scripts/Tickless.entitlements` for the hardened runtime.
3. Add a `CalendarSource` in the app target and pure matching logic in `TicklessCore`.
4. Add the event lane and the suggestion blocks to `DayView.swift`.
5. Add an issue key extractor to `Matching.swift` with tests.
6. For v1.2, add the OAuth broker and one adapter per tool behind a shared protocol.

**What leaves the machine.** Nothing for parts 1 and 2. For part 3, the issue keys you look up go to that tool's API.

**Done when.**

- A one hour meeting in Google Calendar, synced to the Mac, becomes an entry in one click.
- The same event is never added twice.
- Denying calendar access leaves the rest of the app working, with a clear row in Settings.
- A Jira worklog written from Tickless shows the same minutes as the entry.

### 7.6 AI summaries

**Plan:** Free on device or with your own key. Pro for hosted. **Release:** v0.4 (March 2027) and v1.0 (June 2027). **Effort:** 2 weeks plus 1 week.

**What it is.** A short written account of a day or a week, made from tracked time.

| Summary | Example use |
| --- | --- |
| Daily summary | Paste into a standup or a work log. |
| Weekly digest | A Friday review. Where the week went and what changed from last week. |
| Entry notes | A draft description for a billable entry, from the activities under it. |
| Rule suggestions | "These 14 unfiled windows look like Client A. Make a rule?" |

**Three engines.**

| Engine | Plan | How it works |
| --- | --- | --- |
| On device | Free | Apple's on-device model through the Foundation Models framework, on macOS 26 with Apple Intelligence. Nothing leaves the Mac. |
| Your own key | Free | The app calls the Claude API directly with a key you paste. The key is stored in the Keychain. |
| Hosted by Tickless | Pro | The app calls a Tickless server function, which calls the Claude API. No key needed. Includes the weekly digest by email. |

**Rules that protect privacy.**

- Off by default. Each engine is turned on separately.
- The app sends a compact table, not the raw log: app, tidied title, minutes, project. Addresses are cut to the site name.
- Exclusions apply first.
- A "See what will be sent" button shows the exact text before the first request, and any time after.
- The hosted proxy does not log or store request bodies.
- Summaries are saved locally in a new `summaries` table and sync like any other record.

**Model choice.** Use a small, fast Claude model for daily summaries and a larger one for the weekly digest. Set the model names in one place on the server, so they can change without an app update. Measure the real cost per user in the first week of the build and set the fair use cap from that. Do not publish a cap before measuring.

**Build steps.**

1. Add a `SummaryInput` builder to `TicklessCore`. It is pure and testable.
2. Add a `SummaryEngine` protocol with three implementations.
3. Guard the on-device engine with `#available(macOS 26, *)` and a model availability check.
4. Add a Summary card to the top of the Reports screen and a "Draft notes" button on entries.
5. For v1.0, add the proxy function with a check of the plan and a daily limit per account.

**Done when.**

- A daily summary appears in under 10 seconds on each engine.
- The preview text matches what is sent, byte for byte.
- With all engines off, the app makes no network request.
- A summary never names an excluded app or site.

### 7.7 CSV import

**Plan:** Free. **Release:** v0.2, January 2027. **Effort:** 2 weeks.

**What it is.** Bring past time from another tracker, or from a spreadsheet, into Tickless as time entries.

**Sources in the first version.**

| Source | Columns it maps |
| --- | --- |
| Toggl Track | Client, Project, Description, Start date, Start time, End date, End time, Billable |
| Clockify | Project, Client, Description, Start Date, Start Time, End Date, End Time, Billable |
| Harvest | Date, Client, Project, Task, Notes, Hours, Billable? |
| Timing | Project, Title, Start Date, End Date, Notes |
| Tickless | Its own entries export, for moving between machines before sync exists |
| Any CSV | The user matches columns by hand |

**What the user sees.**

1. File, Import, then pick a file. Or drag a file onto the Time Entries screen.
2. Tickless detects the source from the header row.
3. A preview shows the first 20 rows as they will be imported, with a count: "412 entries, 9 new projects, 3 rows skipped".
4. Options: create missing projects, choose the time zone, mark all as Billed.
5. Import. A banner offers Undo.

**Rules.**

- Imported rows become `entries`, never `activities`. They are deliberate records.
- Client and Project become a parent and child project.
- A row with a date and hours but no start time is placed from 09:00 that day, one after another, and flagged.
- A row that matches an existing entry on start, end and title is skipped.
- Every import gets a batch identifier. Undo deletes that batch.
- The parser reads quoted fields, quoted line breaks, a byte order mark, comma or semicolon separators, and decimal commas.
- A leading apostrophe added by Tickless's own export is removed on the way in.

**Build steps.**

1. Add `CSVParser` and `ImportPlan` to `TicklessCore`, next to `Export.swift`.
2. Add one preset per source: a header signature and a column map.
3. Add the import sheet to `BillingView.swift`.
4. Add sample files for each source to the tests. Keep coverage above the 75% gate.

**Done when.**

- A year of Toggl history, about 5,000 rows, imports in under 5 seconds.
- An export from Tickless imports back with no difference.
- A broken row is reported with its line number and does not stop the import.
- Undo leaves the database exactly as it was.

### 7.8 Windows client

**Plan:** Free app. Sync needs Pro. **Release:** v2.0, March 2028. **Effort:** 14 weeks, after a 1 week spike in March 2027.

**What it is.** Tickless for Windows 11, with the same automatic tracking, rules, timeline and reports.

**The first decision: how to share the core.** Run a one week spike in March 2027 to choose.

| Option | For | Against |
| --- | --- | --- |
| **A. Build `TicklessCore` with Swift for Windows** and call it from a native shell | Reuses 1,500 tested lines. One source of truth. | The Swift toolchain on Windows is less common. Needs a C interface between the core and the shell. |
| **B. Port the core to C#** | The most common path on Windows. Easy hiring later. | Two copies of the logic to keep equal. |

The spike builds `TicklessCore` and runs its tests on a Windows CI runner. If they pass, choose A. If not, choose B. Either way, the JSON fixtures from 7.3 keep the versions equal.

**The shell.** WinUI 3 in C#, with a tray icon and the same five screens.

**Capture on Windows.**

| What | How on the Mac today | How on Windows |
| --- | --- | --- |
| App in front | `NSWorkspace` | `SetWinEventHook` for foreground changes, then the process name and its product name |
| Window title | Accessibility | `GetWindowText`, plus a hook for title changes |
| Browser tab address | AppleScript | UI Automation on the address bar for Chrome, Edge and Firefox. A browser extension is the fallback. |
| Document path | Accessibility | Best effort from the title. Skipped where it cannot be read. |
| Idle | Event tap timing | `GetLastInputInfo` |
| Video or call | Display sleep assertions | System power requests |
| Sleep and lock | Workspace notifications | Session change and power broadcast messages |
| Private windows | Skipped | Skipped, by window class and title |

**Other work.**

- Signed installer as MSIX, and a `winget` package.
- A code signing certificate or a signing service.
- Open at sign in, dark mode, high contrast, and display scaling.
- The title tidying rules must match the Mac. They go in the shared fixtures.

**Risks specific to Windows.**

- Reading the address bar breaks when a browser changes its layout. Budget time each quarter to fix it.
- Some antivirus tools flag programs that watch windows. A signed build and a clear privacy page help.

**Done when.**

- A full work day on Windows 11 produces a timeline with no gaps and no time counted while locked.
- The same rules file a Windows activity and a Mac activity under the same project.
- A day worked on both machines shows two device lanes and one correct total.
- Idle use stays under 1% of one CPU core and under 100 MB of memory.

---

## 8. The website

The website is built and sits in [`website/`](../website/). It has no build step and no dependencies.

| Page | Job |
| --- | --- |
| [`index.html`](../website/index.html) | Explain the product. Offer the free download. Show what is coming and on which plan. |
| [`pricing.html`](../website/pricing.html) | Compare Free, Pro and Team. Full feature table. Questions and answers. |
| [`roadmap.html`](../website/roadmap.html) | The eight features by quarter, with their plan. |

**Rules the site follows.**

- **It says what is true today.** Free is "Available now". Pro and Team are "Planned" with a date. No feature is shown as shipped before it ships.
- **It has no invented proof.** No testimonials, no user counts, no logos.
- **It loads nothing from a third party.** System fonts, local images, no cookies, no analytics. That matches the product.
- **It uses the app's brand.** Ink on paper, monospaced figures, and the signal colour only for what is live.

**The waitlist.** The forms are in place and switched off. Set `WAITLIST_ENDPOINT` at the top of [`website/site.js`](../website/site.js) to turn them on. Until then each form shows a link to watch releases on GitHub.

The simplest endpoint is one Supabase table and one Edge Function:

```
waitlist(id, email UNIQUE, plan, created_at, confirmed_at)
```

Send one confirmation email. Send nothing else until the launch.

**To publish.**

1. Choose a domain. Check `tickless.app` and `gettickless.com`.
2. Deploy the `website/` folder to Vercel or GitHub Pages.
3. Create the waitlist table and set the endpoint.
4. Write the privacy policy and terms pages before taking any email address.
5. Point the README at the site.

**Updating the site at each release.** Change the status of the shipped feature in three places: the "coming" cards on the home page, the table on the pricing page, and the entry on the roadmap page.

---

## 9. Costs and break-even

These are rough monthly figures at launch. Check current prices before committing.

| Item | Before Pro launch | After Pro launch |
| --- | --- | --- |
| Apple Developer Program | About $8 (paid yearly) | About $8 |
| Domain | About $2 | About $2 |
| Website hosting | $0 to $20 | $20 |
| Database and sign in | $0 | About $25 |
| Email | $0 | $0 to $20 |
| Windows code signing (from 2028) | | About $10 |
| AI for hosted summaries | | Varies with use. Capped per user. |
| Merchant of record | | About 5% of sales plus a fixed fee |
| **Fixed total** | **About $10 to $30** | **About $65 to $85** |

**Break-even.** At $6 to $8 per Pro user after fees of about 5%, the fixed costs are covered by roughly 12 to 15 Pro subscribers. Everything after that pays for time.

**A sober target.** 100 paying Pro users by the end of 2027 is about $600 to $800 a month. That covers costs well. It does not replace a salary. Team is where the larger numbers are: 20 teams of 5 at $10 a seat is $1,000 a month.

---

## 10. Privacy, legal and licensing

**Before taking the first email address.**

- A privacy policy in plain words. What is collected, where it is stored, how to delete it.
- Terms of service.
- A waitlist confirmation email with a one click way to leave.

**Before the Pro launch.**

- A list of the other companies that handle data: hosting, email, billing, AI.
- A data processing agreement that Team customers can sign.
- Account deletion that works without writing to support.
- Hosting in an EU region.
- A written security page: how encryption works, what the server can and cannot see.

**Before the Team launch.**

- The terms forbid using Tickless to watch staff without their knowledge.
- The submit screen shows a member exactly what an admin will see.

**Licensing.**

| Part | Recommendation |
| --- | --- |
| Mac app, Windows app, core, command line tool, MCP server | Stay MIT. |
| Sync client code | MIT, in the same repository. People can check the encryption. |
| Server | Closed at first. Decide later whether to open it. |
| The name and the mark | Keep the trademark. A fork needs its own name. |

**Telemetry.** The app sends none today. Keep it that way. Product numbers come from downloads, the waitlist and the server, never from watching people use the app.

---

## 11. Gates and measures

Building the server is the expensive step. Check demand before taking it.

**Gate 1, end of March 2027, before starting sync.** Go ahead if at least two of these are true.

- 300 or more people on the waitlist.
- 1,000 or more downloads across v0.2 to v0.4.
- 20 or more people answered the question "what would you pay for?" and most chose sync.

If the gate is missed, spend April on the free product and on reaching people, then check again.

**Gate 2, end of September 2027, before starting Team.**

- 50 or more paying Pro users.
- 10 or more requests that name a team or an agency.

**Measures after launch.**

| Measure | Target |
| --- | --- |
| Waitlist to trial | 30% |
| Trial to paid | 25% |
| Pro users lost each month | Under 4% |
| Sync errors per 1,000 syncs | Under 1 |
| Support messages per 100 paying users per month | Under 10 |

---

## 12. Risks

| Risk | How likely | How bad | What to do |
| --- | --- | --- | --- |
| Sync weakens trust in the privacy promise | Medium | High | End to end encryption. Sync off by default. A public security page. Open client code. |
| A user loses the recovery key and all devices | Medium | Medium | Clear warning. A yearly "check your recovery key" prompt. Local data is never touched. |
| One developer cannot hold the schedule | High | Medium | The 20% buffer. Fixed order. Cut Todoist and Asana first, then the native iPhone app. |
| Few people pay because the free plan is generous | Medium | High | The gates in section 11. Team is the main paid bet. |
| The local API is reached by a malicious web page | Low | High | Token, loopback only, `Origin` and `Host` checks, off by default. |
| Hosted AI costs more than a subscription earns | Low | Medium | Small model by default. A daily cap per account. Measure before launch. |
| Windows address capture breaks with a browser update | High | Low | The extension fallback. A test page checked each release. |
| Billing is not available in your country | Unknown | High | Confirm with the merchant of record in January, before any build work depends on it. |
| An on-device summary is poor in quality | Medium | Low | Label it as on device. Offer the other engines beside it. |
| Schema version 2 migration loses data | Low | High | Back up the file first. Test against real version 1 fixtures. |

---

## 13. Decisions needed from you

| # | Decision | My recommendation |
| --- | --- | --- |
| 1 | The prices in section 4 | $8 and $72 for Pro. $12 and $120 a seat for Team. |
| 2 | Is the free and paid rule right? | Yes. Local is free. Servers and teams are paid. |
| 3 | The merchant of record | Check Paddle first, then Lemon Squeezy and Polar, for your country. |
| 4 | The domain | `tickless.app` if it is free. |
| 5 | Website hosting | Vercel. It will host the web companion later too. |
| 6 | A launch discount for the waitlist | 30% off the first year. |
| 7 | Team workspace data readable by the server | Accept it for the first version, and say so openly. |
| 8 | Full time or part time | This sets every date in the plan. |
| 9 | Keep the plan file out of the public repository? | It contains prices and costs. Your choice. |

---

## 14. The first 30 days

**Week 1**

- Confirm decisions 1 to 5.
- Publish the website. Turn on the waitlist.
- Write the privacy policy and terms.
- Confirm the merchant of record works for you.

**Week 2**

- Schema version 2: columns, backup, migration, tests.
- Soft deletes across `DataStore`.

**Week 3**

- `CSVParser` and `ImportPlan` with tests for each source.

**Week 4**

- The import sheet, preview and undo.
- Release v0.2.
- Post about it. Link to the roadmap page and the waitlist.
