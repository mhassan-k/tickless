import SwiftUI
import TicklessCore

/// The quick bar: one line, and under it exactly what Return would do.
struct QuickBarView: View {
    @Environment(AppModel.self) private var model
    @Bindable var bar: QuickBar
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                TextField(L("Quick bar"), text: $bar.line, prompt: Text(L("Acme call 2-3pm")))
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .foregroundStyle(Brand.ink)
                    .focused($typing)
                    .onSubmit { bar.submit() }
                    .onKeyPress(.downArrow) { bar.pick(1) ? .handled : .ignored }
                    .onKeyPress(.upArrow) { bar.pick(-1) ? .handled : .ignored }
                    .onExitCommand { bar.close() }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 15)
                Hairline()
                preview
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
            }
            .background {
                RoundedRectangle(cornerRadius: 12).fill(Brand.paper).shadow(color: .black.opacity(0.22), radius: 16, y: 6)
            }
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.hairline, lineWidth: 1))
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 660, height: 360)
        .onChange(of: bar.opened) { typing = true }
    }

    // MARK: What Return would do

    @ViewBuilder
    private var preview: some View {
        if bar.stage == .saved {
            Label(L("Done"), systemImage: "checkmark").foregroundStyle(Brand.ink)
        } else if bar.stage == .failed {
            Text(L("Tickless could not save this. Press Return to try again.")).foregroundStyle(Brand.signal)
        } else {
            switch bar.reading {
            case .empty:
                hint(L("Add time, or change the last entry: “make it 30 minutes”, “move it to Acme”, “delete it”."))
            case .unknown: hint(L("Not sure what this means. Try a line such as “Acme call 2-3pm” or “Standup 30m”."))
            case .badTime: hint(L("These times do not fit together. Check the start and the end."))
            case .noLastEntry: hint(L("There is no recent entry to change"))
            case .noProject(let name): hint(L("No project is called “\(name)”"))
            case .ready(let command): describe(command)
            case .whichProject(let command, let choices): projects(command, choices)
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).foregroundStyle(Brand.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func action(_ text: String, urgent: Bool = false) -> some View {
        Text(text).font(.caption).foregroundStyle(urgent ? Brand.signal : Brand.muted)
    }

    @ViewBuilder
    private func describe(_ command: QuickCommand) -> some View {
        switch command {
        case .add(let entry):
            VStack(alignment: .leading, spacing: 6) {
                summary(entry)
                action(L("Return adds this entry"))
            }
        case .change(let old, let new):
            VStack(alignment: .leading, spacing: 6) {
                summary(old)
                changes(from: old, to: new)
                if old != new { action(L("Return saves this change")) }
            }
        case .delete(let entry):
            VStack(alignment: .leading, spacing: 6) {
                summary(entry)
                if bar.stage == .confirmingDelete {
                    action(L("Delete this entry? Press Return again."), urgent: true)
                } else {
                    action(L("Return deletes this entry"))
                }
            }
        case .startFocus:
            hint(model.focus.phase == .focus ? L("A focus round is already running") : L("Return starts a focus round"))
        case .setPaused(let paused):
            hint(paused ? L("Return pauses tracking") : L("Return resumes tracking"))
        }
    }

    private func summary(_ entry: TimeEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(entry.title.isEmpty ? L("Untitled") : entry.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                if entry.billing != .undetermined { StatusBadge(status: entry.billing) }
            }
            HStack(spacing: 12) {
                ProjectLabel(projectID: entry.projectID, full: true)
                times(entry)
            }
            .font(.callout)
        }
        .accessibilityElement(children: .combine)
    }

    private func times(_ entry: TimeEntry) -> some View {
        Text([Clock.day(entry.start), Clock.range(entry.start, entry.end), L10n.duration(entry.duration)].joined(separator: " · "))
            .font(Brand.mono(12))
            .foregroundStyle(Brand.muted)
            .lineLimit(1)
    }

    @ViewBuilder
    private func changes(from old: TimeEntry, to new: TimeEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.forward").foregroundStyle(Brand.muted).accessibilityLabel(L("Becomes"))
            if old == new { Text(L("No change")).foregroundStyle(Brand.muted) }
            if old.title != new.title { Text(new.title).fontWeight(.medium).lineLimit(1) }
            if old.projectID != new.projectID { ProjectLabel(projectID: new.projectID, full: true) }
            if old.start != new.start || old.end != new.end { times(new) }
            if old.billing != new.billing { StatusBadge(status: new.billing) }
        }
        .foregroundStyle(Brand.ink)
        .accessibilityElement(children: .combine)
    }

    private func projects(_ command: QuickCommand, _ choices: [Int64]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch command {
            case .add(let entry), .change(let entry, _), .delete(let entry): summary(entry)
            case .startFocus, .setPaused: EmptyView()
            }
            Text(L("Which project?")).foregroundStyle(Brand.muted)
            ForEach(Array(choices.prefix(QuickBar.mostChoices).enumerated()), id: \.element) { index, id in
                Button {
                    bar.choice = index
                    bar.submit()
                } label: {
                    ProjectLabel(projectID: id, full: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(index == bar.choice ? Brand.track : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(index == bar.choice ? .isSelected : [])
            }
        }
    }
}
