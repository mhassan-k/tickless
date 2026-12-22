import AppKit
import SwiftUI
import TicklessCore

/// Write a message, read exactly what would go with it, then open it as a GitHub issue
/// or copy it. Tickless itself sends nothing: the browser does, once the person submits.
struct FeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var report: FeedbackReport
    @State private var crash: (url: URL, date: Date)?
    @State private var copied = false
    /// Shown when the message was too long for a link and went to the clipboard instead.
    @State private var cutNotice = false

    init(report: FeedbackReport) {
        _report = State(initialValue: report)
        _crash = State(initialValue: CrashReports.latest())
    }

    private var placeholder: String {
        switch report.kind {
        case .problem: return L("What happened, and what did you expect instead?")
        case .idea: return L("What would make Tickless more useful to you?")
        case .other: return L("What is on your mind?")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Send feedback")).font(.system(size: 17, weight: .semibold))
                Text(L("Say what to fix or what to build next. You see everything before it leaves this Mac."))
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            }

            Picker(L("About"), selection: $report.kind) {
                ForEach(L10n.inSegmentOrder(FeedbackKind.allCases)) { Text(L10n.text($0.label)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(alignment: .trailing, spacing: 4) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $report.message)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                    if report.message.isEmpty {
                        Text(placeholder)
                            .foregroundStyle(Brand.muted)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }
                }
                .frame(height: 130)
                .background(Brand.sunken, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Brand.hairline))
                .onChange(of: report.message) { _, text in
                    if text.count > FeedbackReport.maxMessageLength {
                        report.message = String(text.prefix(FeedbackReport.maxMessageLength))
                    }
                }
                Text("\(report.message.count) / \(FeedbackReport.maxMessageLength)")
                    .font(Brand.mono(10))
                    .foregroundStyle(Brand.muted)
            }

            if report.kind == .problem, let crash {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.signal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Tickless quit unexpectedly on \(L10n.dateAndTime(crash.date))."))
                            .fontWeight(.medium)
                        Text(L("Its crash report can show the cause. Drag the file into the issue to attach it. Read it first: it names folders on your Mac."))
                            .font(.caption)
                            .foregroundStyle(Brand.muted)
                    }
                    Spacer(minLength: 8)
                    Button(L("Show in Finder")) { CrashReports.reveal(crash.url) }
                        .buttonStyle(.brandSecondary)
                }
                .card(padding: 12)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(L("Include these details"), isOn: $report.includeDetails)
                ScrollView {
                    Text(report.detailsText)
                        .font(Brand.code(11))
                        .foregroundStyle(Brand.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        // The report is written in English, whatever the app is shown in.
                        .environment(\.layoutDirection, .leftToRight)
                }
                .frame(height: 150)
                .background(Brand.sunken, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Brand.hairline))
                .opacity(report.includeDetails ? 1 : 0.45)
                Text(L("Counts and settings only. No window titles, addresses, app names, file paths, project names or rules."))
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            }

            Hairline()

            Text(L("Open on GitHub starts a new public issue in your browser with this filled in. Nothing is sent until you submit it there. No GitHub account? Copy the text and send it any way you like."))
                .font(.caption)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)

            if cutNotice {
                Label(L("The message was too long for a link, so the full text is on the clipboard. Paste it into the issue."),
                      systemImage: "doc.on.clipboard")
                    .font(.caption)
                    .foregroundStyle(Brand.ink)
            }

            HStack(spacing: 8) {
                Spacer()
                Button(cutNotice ? L("Done") : L("Cancel"), role: .cancel) { dismiss() }
                    .buttonStyle(.brandSecondary)
                    .keyboardShortcut(.cancelAction)
                Button(copied ? L("Copied") : L("Copy text")) { copy() }
                    .buttonStyle(.brandSecondary)
                    .disabled(!report.canSend)
                Button(L("Open on GitHub")) { openIssue() }
                    .buttonStyle(.brandPrimary)
                    // Return belongs to the message, so sending takes Command-Return.
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!report.canSend)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(Brand.paper)
        .onChange(of: report.message) { copied = false }
        .onChange(of: report.includeDetails) { copied = false }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report.plainText, forType: .string)
        copied = true
    }

    private func openIssue() {
        let (url, truncated) = report.issueURL()
        if truncated {
            copy()
            cutNotice = true
        }
        NSWorkspace.shared.open(url)
        if !truncated { dismiss() }
    }
}

/// Help menu items that open the feedback window from anywhere, even with the window closed.
struct FeedbackMenuItems: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // Read here so the menu is written again when the language changes.
        let _ = TicklessApp.model.language
        Button(L("Send Feedback…")) { FeedbackMenuItems.show(.idea, openWindow: openWindow) }
        Button(L("Report a Problem…")) { FeedbackMenuItems.show(.problem, openWindow: openWindow) }
    }

    /// Brings the main window forward, then shows the feedback window over it.
    @MainActor
    static func show(_ kind: FeedbackKind, openWindow: OpenWindowAction) {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in TicklessApp.model.openFeedback(kind) }
    }
}
