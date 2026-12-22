import SwiftUI
import TicklessCore

/// The project tree on the left; the selected project's settings and rules on the right.
struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Int64?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
        PaneHeader(eyebrow: L10n.count(model.projects.count, .projects) + " · " + L10n.count(model.rules.count, .rules), title: L("Projects & Rules")) {
            Menu {
                Button(L("New project")) { selection = model.addProject(name: L("New project"), parentID: nil) }
                if let selection {
                    Button(L("New sub-project of \(model.tree.name(selection))")) {
                        self.selection = model.addProject(name: L("New project"), parentID: selection)
                    }
                }
            } label: {
                Text(L("New project"))
            }
            .fixedSize()
            Button(L("Delete")) { confirmDelete = true }
                .buttonStyle(.brandSecondary)
                .disabled(selection == nil)
        }
        Hairline()
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.tree.flattened(), id: \.project.id) { item in
                        HStack(spacing: 8) {
                            ProjectDot(color: Palette.color(item.project.colorIndex))
                            Text(item.project.name).lineLimit(1)
                            Spacer()
                            let count = model.rules.filter { $0.projectID == item.project.id }.count
                            if count > 0 {
                                Text("\(count)").font(Brand.mono(11)).foregroundStyle(Brand.muted)
                                    .help(L10n.count(count, .rules))
                            }
                        }
                        .padding(.leading, CGFloat(item.depth) * 16)
                        .tag(item.project.id)
                    }
                }
                .listStyle(.inset)
                .onPaper()
            }
            .frame(width: 270)
            Rectangle().fill(Brand.hairline).frame(width: 1)

            if let selection, let project = model.tree.byID[selection] {
                ProjectDetail(project: project).id(project.id)
            } else {
                EmptyState(symbol: "folder", title: L("Choose a project"),
                           message: L("Projects sort your time. Give each one rules and Tickless files matching activity on its own."))
            }
        }
        }
        .onAppear { if selection == nil { selection = model.tree.roots.first?.id } }
        .confirmationDialog(L("Delete “\(model.tree.name(selection))”?"), isPresented: $confirmDelete) {
            Button(L("Delete project"), role: .destructive) {
                if let selection { model.deleteProject(selection) }
                selection = nil
            }
        } message: {
            Text(L("Its sub-projects and rules are deleted too. Activity filed under it goes back to your other rules, and its time entries become unassigned."))
        }
    }
}

private struct ProjectDetail: View {
    @Environment(AppModel.self) private var model
    @State private var draft: Project
    @State private var newField: RuleField = .any
    @State private var newKeyword = ""

    init(project: Project) {
        _draft = State(initialValue: project)
    }

    private static var levels: [(label: String, value: Double)] { [
        (L("Very distracting"), 0), (L("Distracting"), 0.25), (L("Neutral"), 0.5), (L("Productive"), 0.75), (L("Very productive"), 1),
    ] }

    private var rules: [Rule] { model.rules.filter { $0.projectID == draft.id } }

    var body: some View {
        Form {
            Section(L("Project")) {
                TextField(L("Name"), text: $draft.name)
                ProjectPicker(title: L("Inside"), selection: $draft.parentID,
                              excluding: model.tree.descendants(of: draft.id).union([draft.id]),
                              noneLabel: L("Top level"))
                LabeledContent(L("Colour")) {
                    HStack(spacing: 8) {
                        ForEach(0..<Palette.count, id: \.self) { index in
                            Button { draft.colorIndex = index } label: {
                                Circle()
                                    .fill(Palette.color(index))
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(Brand.ink, lineWidth: draft.colorIndex == index ? 2 : 0).padding(-3))
                            }
                            .buttonStyle(.plain)
                            .help(Palette.names[index])
                            .accessibilityLabel(Palette.names[index])
                        }
                    }
                }
                Picker(L("Productivity"), selection: $draft.productivity) {
                    ForEach(Self.levels, id: \.value) { Text($0.label).tag($0.value) }
                }
                TextField(L("Hourly rate"), value: $draft.hourlyRate, format: L10n.number.precision(.fractionLength(0...2)))
                if draft.hourlyRate <= 0 {
                    let inherited = model.tree.effectiveRate(draft.parentID)
                    Text(inherited > 0
                         ? L("Uses the parent project's rate of \(inherited.formatted(L10n.number.precision(.fractionLength(0...2)))).")
                         : L("No rate: time entries here show hours but no amount."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if rules.isEmpty {
                    Text(L("No rules yet. Without one, activity lands here only when you file it by hand."))
                        .foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    HStack {
                        Text(L10n.text(rule.field.label)).foregroundStyle(.secondary).frame(width: 100, alignment: .leading)
                        Text(L("contains")).foregroundStyle(.secondary)
                        Text(rule.keyword).fontWeight(.medium).lineLimit(1)
                        Spacer()
                        Button { model.deleteRule(rule.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help(L("Delete this rule"))
                    }
                }
                HStack {
                    Picker(L("Field"), selection: $newField) {
                        ForEach(RuleField.allCases) { Text(L10n.text($0.label)).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                    TextField(L("Keyword"), text: $newKeyword, prompt: Text(L("contains…")))
                        .labelsHidden()
                        .onSubmit(addRule)
                    Button(L("Add rule"), action: addRule)
                        .buttonStyle(.brandSecondary)
                        .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text(L("Rules"))
            } footer: {
                Text(L("Activity matching any rule is filed here automatically, past and future. Matching ignores capitals and accents. When rules from several projects match, the oldest rule wins; anything you file by hand always stays put."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onPaper()
        .onChange(of: draft) { _, updated in
            guard !updated.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            model.updateProject(updated)
        }
    }

    private func addRule() {
        model.addRule(projectID: draft.id, field: newField, keyword: newKeyword)
        newKeyword = ""
    }
}
