import SwiftUI
import TicklessCore

/// The focus timer: a countdown drawn as the Tickless mark, the rounds done today,
/// and what the tracker saw during each one.
struct FocusView: View {
    @Environment(AppModel.self) private var model
    @State private var sessions: [FocusSession] = []
    @State private var weekSeconds: Double = 0
    @State private var activities: [Activity] = []
    @State private var appSlots: [String: Int] = [:]
    @FocusState private var editingIntent: Bool

    private var focus: FocusModel { model.focus }
    private var dayStart: Double { Clock.startOfDay(Date()).timeIntervalSince1970 }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(eyebrow: eyebrow, title: title,
                       detail: L("Tickless keeps tracking either way. The timer marks the stretch you mean to focus.")) {}
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 16) {
                        timerCard
                        VStack(spacing: 16) {
                            todayCard
                            planCard
                        }
                        .frame(width: 300)
                    }
                    roundsCard
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
        .task(id: model.revision) { load() }
    }

    // MARK: - Header

    private var eyebrow: String {
        guard let phase = focus.phase else { return L("Focus") }
        return focus.isPaused ? "\(L10n.text(phase.label)) · paused" : L10n.text(phase.label)
    }

    private var title: String {
        switch focus.phase {
        case nil: return L("Ready to focus")
        case .focus: return focus.timer?.intent.isEmpty == false ? focus.timer!.intent : L("Focusing")
        case .shortBreak, .longBreak: return L("On a break")
        }
    }

    // MARK: - The timer

    private var timerCard: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                SectionLabel(focus.phase.map { L10n.text($0.label) } ?? L("Next round · \(L10n.count(focus.plan.focusMinutes, .minutes))"))
                Spacer()
                RoundDots(total: focus.roundsInCycle, done: focus.roundsDoneInCycle,
                          current: focus.phase == .focus)
            }
            FocusDial(remaining: focus.isRunning ? 1 - focus.progress : 1,
                      style: dialStyle)
                .frame(width: 210, height: 210)
                .padding(.top, 4)
            Text(FocusClock.countdown(focus.remaining))
                .font(Brand.mono(56, .medium))
                .tracking(-2)
                .monospacedDigit()
                .foregroundStyle(focus.isPaused ? Brand.muted : Brand.ink)
                .contentTransition(.numericText(countsDown: true))
                .accessibilityLabel(L("\(L10n.duration(focus.remaining)) left"))
            intentRow
            controls
            if let line = liveLine {
                Text(line)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .card(padding: 20)
    }

    private var dialStyle: FocusDial.Style {
        guard let phase = focus.phase else { return .ready }
        if focus.isPaused { return .paused }
        return phase.isBreak ? .onBreak : .live
    }

    @ViewBuilder private var intentRow: some View {
        @Bindable var focus = focus
        if let timer = focus.timer {
            Text(timer.isPaused
                 ? L("Paused. The countdown waits for you.")
                 : timer.phase == .focus
                 ? L("Ends at \(Clock.time(timer.endsAt))")
                 : L("Step away from the screen. Back at \(Clock.time(timer.endsAt))."))
                .font(.callout)
                .foregroundStyle(Brand.muted)
                .lineLimit(1)
                .frame(height: 30)
        } else {
            TextField(L("What will you work on?"), text: $focus.intent)
                .textFieldStyle(.plain)
                .font(.callout)
                .multilineTextAlignment(.center)
                .focused($editingIntent)
                .onSubmit { focus.startFocus() }
                .padding(.horizontal, 10)
                .frame(width: 320, height: 30)
                .background(Brand.paper, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(editingIntent ? Brand.ink : Brand.hairline,
                                                                        lineWidth: 1))
        }
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 8) {
            switch focus.phase {
            case nil:
                Button(L("Start focus")) { focus.startFocus() }
                    .buttonStyle(.brandPrimary)
                    .keyboardShortcut(.return, modifiers: .command)
                if focus.finishedRounds > 0 {
                    Button(L("Take a break")) { focus.startBreak() }
                        .buttonStyle(.brandSecondary)
                }
            case .focus:
                Button(focus.isPaused ? L("Resume") : L("Pause")) { focus.togglePause() }
                    .buttonStyle(.brandPrimary)
                    .keyboardShortcut(.space, modifiers: [])
                Button(L("5 more minutes")) { focus.addFiveMinutes() }
                    .buttonStyle(.brandSecondary)
                Button(L("Stop")) { focus.stop() }
                    .buttonStyle(.brandSecondary)
                    .keyboardShortcut(".", modifiers: .command)
            case .shortBreak, .longBreak:
                Button(focus.isPaused ? L("Resume") : L("Pause")) { focus.togglePause() }
                    .buttonStyle(.brandPrimary)
                    .keyboardShortcut(.space, modifiers: [])
                Button(L("Skip break")) { focus.skipBreak() }
                    .buttonStyle(.brandSecondary)
            }
        }
        .frame(height: 30)
    }

    /// While a round runs, what the tracker has seen so far.
    private var liveLine: String? {
        guard let timer = focus.timer, timer.phase == .focus else { return nil }
        let review = FocusReview.build(from: timer.startedAt, to: min(focus.now, timer.endsAt), activities: activities)
        guard let main = review.apps.first, review.trackedSeconds >= 30 else { return L("Tickless is recording this round.") }
        return L("So far: mostly \(main.name), \(Format.percent(review.mainShare)) · \(Self.switches(review.switches))")
    }

    // MARK: - Today

    private var todayCard: some View {
        let done = sessions.filter(\.completed)
        let seconds = sessions.reduce(0) { $0 + $1.focused }
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(L("Focus today"))
            Text(L10n.total(seconds))
                .font(Brand.mono(30, .medium))
                .tracking(-1)
                .foregroundStyle(Brand.ink)
            Hairline()
            figure(L("Rounds finished"), "\(done.count)")
            figure(L("Stopped early"), "\(sessions.count - done.count)")
            figure(L("In the main app"), mainShareToday.map(Format.percent) ?? "–")
            figure(L("This week"), L10n.total(weekSeconds))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }

    /// Across today's rounds, the share of tracked time spent in each round's main app.
    private var mainShareToday: Double? {
        var main = 0.0, tracked = 0.0
        for session in sessions {
            let review = FocusReview.build(from: session.start, to: session.end, activities: activities)
            main += review.apps.first?.seconds ?? 0
            tracked += review.trackedSeconds
        }
        return tracked > 0 ? main / tracked : nil
    }

    private func figure(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Brand.muted)
            Spacer()
            Text(value).font(Brand.mono(12, .medium)).foregroundStyle(Brand.ink)
        }
        .font(.callout)
    }

    // MARK: - Lengths

    private var planCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(L("Lengths"))
            length(L("Focus"), \.focusMinutes, unit: .minutes, range: 5...180, step: 5)
            length(L("Short break"), \.shortBreakMinutes, unit: .minutes, range: 1...60, step: 1)
            length(L("Long break"), \.longBreakMinutes, unit: .minutes, range: 5...90, step: 5)
            length(L("Long break after"), \.roundsBeforeLongBreak, unit: .rounds, range: 2...8, step: 1)
            Hairline().padding(.vertical, 2)
            toggle(L("Start breaks by themselves"), focus.autoStartBreaks, focus.setAutoStartBreaks)
            toggle(L("Start the next round by itself"), focus.autoStartFocus, focus.setAutoStartFocus)
            toggle(L("Play a sound at the end"), focus.playsSound, focus.setPlaysSound)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }

    private func length(_ label: String, _ key: WritableKeyPath<FocusPlan, Int>, unit: L10n.Noun,
                        range: ClosedRange<Int>, step: Int) -> some View {
        let value = focus.plan[keyPath: key]
        return HStack(spacing: 8) {
            Text(label).foregroundStyle(Brand.ink)
            Spacer()
            Text(L10n.count(value, unit)).font(Brand.mono(12, .medium)).foregroundStyle(Brand.ink)
            Stepper(label, value: Binding(get: { value }, set: { new in
                var plan = focus.plan
                plan[keyPath: key] = min(range.upperBound, max(range.lowerBound, new))
                focus.setPlan(plan)
            }), in: range, step: step)
            .labelsHidden()
            .controlSize(.small)
        }
        .font(.callout)
    }

    private func toggle(_ label: String, _ isOn: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(label).foregroundStyle(Brand.ink)
            Spacer()
            Toggle(label, isOn: Binding(get: { isOn }, set: set))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .font(.callout)
    }

    // MARK: - Rounds

    private var roundsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionLabel(L("Today's rounds"))
                Spacer()
                if !sessions.isEmpty {
                    Text(L("Where each round went, from what Tickless recorded"))
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                }
            }
            .padding(.bottom, 10)
            if sessions.isEmpty {
                Text(L("No rounds yet today. Start one above, and Tickless will show where the time went."))
                    .font(.callout)
                    .foregroundStyle(Brand.muted)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(sessions.reversed().enumerated()), id: \.element.id) { index, session in
                    if index > 0 { Hairline() }
                    RoundRow(session: session,
                             review: FocusReview.build(from: session.start, to: session.end, activities: activities),
                             color: color(for:),
                             onDelete: { focus.delete(session) })
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }

    /// The same colour an app has on today's timeline.
    private func color(for key: String) -> Color {
        appSlots[key].map(Palette.color) ?? Palette.unassigned
    }

    static func switches(_ count: Int) -> String {
        L10n.count(count, .switches)
    }

    private func load() {
        let end = dayStart + 86400
        sessions = model.store.focusSessions(from: dayStart, to: end)
        activities = model.store.activities(from: dayStart, to: end)
        var seconds: [String: Double] = [:]
        for activity in activities {
            seconds[AppColors.key(for: activity), default: 0] += activity.duration
        }
        appSlots = AppColors.assign(seconds: seconds, slots: Palette.count)
        let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start.timeIntervalSince1970 ?? dayStart
        weekSeconds = model.store.focusSessions(from: week, to: end).reduce(0) { $0 + $1.focused }
    }
}

/// One finished or stopped round: when, what for, and where the time went.
private struct RoundRow: View {
    let session: FocusSession
    let review: FocusReview
    let color: (String) -> Color
    let onDelete: () -> Void
    @State private var asksToDelete = false

    var body: some View {
        HStack(spacing: 14) {
            Text(Clock.range(session.start, session.end, spaced: true))
                .font(Brand.mono(12))
                .foregroundStyle(Brand.muted)
                .frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.intent.isEmpty ? L("Focus round") : session.intent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            RoundShareBar(review: review, total: max(1, session.end - session.start), color: color)
                .frame(width: 150, height: 8)
            Text(L10n.duration(session.focused))
                .font(Brand.mono(12, .medium))
                .foregroundStyle(Brand.ink)
                .frame(width: 56, alignment: .trailing)
            StateLabel(on: session.completed, text: session.completed ? L("Done") : L("Stopped"))
                .font(.caption)
                .frame(width: 72, alignment: .leading)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .contextMenu {
            Button(L("Delete this round"), role: .destructive) { asksToDelete = true }
        }
        .confirmationDialog(L("Delete this round?"), isPresented: $asksToDelete) {
            Button(L("Delete"), role: .destructive, action: onDelete)
            Button(L("Cancel"), role: .cancel) {}
        }
    }

    private var detail: String {
        guard let main = review.apps.first else { return L("Nothing was recorded during this round") }
        var parts = [L("Mostly \(main.name), \(Format.percent(review.mainShare))"), FocusView.switches(review.switches)]
        if review.awaySeconds >= 60 { parts.append(L("\(L10n.duration(review.awaySeconds)) away")) }
        return parts.joined(separator: " · ")
    }
}

/// The round as one bar: each app in its timeline colour, then the time nothing was recorded.
private struct RoundShareBar: View {
    let review: FocusReview
    let total: Double
    let color: (String) -> Color

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(review.apps.prefix(4), id: \.key) { share in
                    Rectangle()
                        .fill(color(share.key))
                        .frame(width: max(1, geo.size.width * share.seconds / total))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Brand.track)
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .help(review.apps.prefix(4).map { "\($0.name) \(L10n.duration($0.seconds))" }.joined(separator: ", "))
        .accessibilityHidden(true)
    }
}

/// One dot per round in the cycle: filled when done, a ring around the one under way.
struct RoundDots: View {
    let total: Int
    let done: Int
    let current: Bool

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(1, total), id: \.self) { index in
                Circle()
                    .fill(index < done ? Brand.ink : Color.clear)
                    .overlay(Circle().strokeBorder(index < done || (current && index == done) ? Brand.ink : Brand.hairline,
                                                   lineWidth: 1.5))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Round \(min(total, done + 1)) of \(total)"))
    }
}

/// The Tickless mark as a countdown: the ring stays, and the wedge is the time left.
/// Like the mark itself it has no ticks and no hands.
struct FocusDial: View {
    enum Style { case ready, live, onBreak, paused }
    /// From 1 when a round starts to 0 when it ends.
    let remaining: Double
    let style: Style

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .strokeBorder(Brand.ink, lineWidth: side * 0.045)
                Circle()
                    .fill(Brand.track)
                    .frame(width: side * 0.66, height: side * 0.66)
                Wedge(fraction: remaining)
                    .fill(wedgeColor)
                    .frame(width: side * 0.66, height: side * 0.66)
                    .animation(.linear(duration: 1), value: remaining)
            }
            .frame(width: side, height: side)
        }
        .accessibilityHidden(true)
        // A clock turns the same way in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var wedgeColor: Color {
        switch style {
        case .ready: return Brand.ink.opacity(0.85)
        case .live: return Brand.signal
        case .onBreak: return Brand.signal.opacity(0.45)
        case .paused: return Brand.muted
        }
    }
}

/// A slice from twelve o'clock, clockwise, that animates as it shrinks.
private struct Wedge: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let f = min(1, max(0, fraction))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        guard f > 0 else { return path }
        if f >= 0.9999 { return Path(ellipseIn: rect) }
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * f), clockwise: false)
        path.closeSubpath()
        return path
    }
}
