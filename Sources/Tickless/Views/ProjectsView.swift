import SwiftUI
import TicklessCore

/// The project tree on the left; the selected project's settings and rules on the right.
struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Int64?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
        PaneHeader(eyebrow: "\(model.projects.count) projects · \(model.rules.count) rules", title: "Projects & Rules") {
            Menu {
                Button("New project") { selection = model.addProject(name: "New project", parentID: nil) }
                if let selection {
                    Button("New sub-project of \(model.tree.name(selection))") {
                        self.selection = model.addProject(name: "New project", parentID: selection)
                    }
                }
            } label: {
                Text("New project")
            }
            .fixedSize()
            Button("Delete") { confirmDelete = true }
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
                                    .help("\(count) rules")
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
                EmptyState(symbol: "folder", title: "Choose a project",
                           message: "Projects sort your time. Give each one rules and Tickless files matching activity on its own.")
            }
        }
        }
        .onAppear { if selection == nil { selection = model.tree.roots.first?.id } }
        .confirmationDialog("Delete “\(model.tree.name(selection))”?", isPresented: $confirmDelete) {
            Button("Delete project", role: .destructive) {
                if let selection { model.deleteProject(selection) }
                selection = nil
            }
        } message: {
            Text("Its sub-projects and rules are deleted too. Activity filed under it goes back to your other rules, and its time entries become unassigned.")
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

    private static let levels: [(label: String, value: Double)] = [
        ("Very distracting", 0), ("Distracting", 0.25), ("Neutral", 0.5), ("Productive", 0.75), ("Very productive", 1),
    ]

    private var rules: [Rule] { model.rules.filter { $0.projectID == draft.id } }

    var body: some View {
        Form {
            Section("Project") {
                TextField("Name", text: $draft.name)
                ProjectPicker(title: "Inside", selection: $draft.parentID,
                              excluding: model.tree.descendants(of: draft.id).union([draft.id]),
                              noneLabel: "Top level")
                LabeledContent("Colour") {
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
                Picker("Productivity", selection: $draft.productivity) {
                    ForEach(Self.levels, id: \.value) { Text($0.label).tag($0.value) }
                }
                TextField("Hourly rate", value: $draft.hourlyRate, format: .number.precision(.fractionLength(0...2)))
                if draft.hourlyRate <= 0 {
                    let inherited = model.tree.effectiveRate(draft.parentID)
                    Text(inherited > 0
                         ? "Uses the parent project's rate of \(inherited.formatted(.number.precision(.fractionLength(0...2))))."
                         : "No rate: time entries here show hours but no amount.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if rules.isEmpty {
                    Text("No rules yet. Without one, activity lands here only when you file it by hand.")
                        .foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    HStack {
                        Text(rule.field.label).foregroundStyle(.secondary).frame(width: 100, alignment: .leading)
                        Text("contains").foregroundStyle(.secondary)
                        Text(rule.keyword).fontWeight(.medium).lineLimit(1)
                        Spacer()
                        Button { model.deleteRule(rule.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Delete this rule")
                    }
                }
                HStack {
                    Picker("Field", selection: $newField) {
                        ForEach(RuleField.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                    TextField("Keyword", text: $newKeyword, prompt: Text("contains…"))
                        .labelsHidden()
                        .onSubmit(addRule)
                    Button("Add rule", action: addRule)
                        .buttonStyle(.brandSecondary)
                        .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Rules")
            } footer: {
                Text("Activity matching any rule is filed here automatically, past and future. Matching ignores capitals and accents. When rules from several projects match, the oldest rule wins; anything you file by hand always stays put.")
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
