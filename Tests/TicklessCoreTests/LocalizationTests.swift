import Foundation
import Testing
@testable import TicklessCore

/// These never change `L10n.language`: tests run side by side, and the others expect English.
@Suite struct LocalizationTests {
    // MARK: Nothing on screen without Arabic

    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources")

    private static func swiftFiles() -> [URL] {
        let all = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        return (all?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
    }

    /// Reads one string literal starting at its opening quote, as the key `Phrase` makes of it.
    private static func key(in text: [Character], from open: Int) -> (key: String, end: Int) {
        var key = "", values = 0, i = open + 1
        while text[i] != "\"" {
            if text[i] == "\\", text[i + 1] == "(" {
                var depth = 1
                i += 2
                while depth > 0 {
                    if text[i] == "\"" { i = Self.key(in: text, from: i).end; continue }
                    if text[i] == "(" { depth += 1 }
                    if text[i] == ")" { depth -= 1 }
                    i += 1
                }
                values += 1
                key += "{\(values)}"
            } else if text[i] == "\\" {
                key.append(text[i + 1])
                i += 2
            } else {
                key.append(text[i])
                i += 1
            }
        }
        return (key, i + 1)
    }

    private static func keysInSource() throws -> Set<String> {
        var keys: Set<String> = []
        for file in swiftFiles() where file.lastPathComponent != "Localization.swift" {
            let text = Array(try String(contentsOf: file, encoding: .utf8))
            for i in text.indices.dropFirst().dropLast(2)
            where text[i] == "L" && text[i + 1] == "(" && text[i + 2] == "\""
                && !(text[i - 1].isLetter || text[i - 1].isNumber || text[i - 1] == "_") {
                keys.insert(key(in: text, from: i + 2).key)
            }
        }
        return keys
    }

    /// Labels kept in models and translated where they are shown.
    private static var labels: [String] {
        RuleField.allCases.map(\.label) + BillingStatus.allCases.map(\.label) + ExclusionKind.allCases.map(\.label)
            + FocusPhase.allCases.map(\.label) + FeedbackKind.allCases.map(\.label) + MCPClient.allCases.map(\.hint)
            + MCPSettings.abilities.map(\.title) + [SummaryEngineKind.off.label, SummaryEngineKind.device.label]
            // The screens, and the rows of a proposed time entry.
            + ["Timeline", "Focus", "Activities", "Reports", "Time Entries", "Ask", "Projects & Rules",
               "Integrations", "Privacy & Settings", "Title", "When", "Project", "Billing", "Notes"]
    }

    @Test func everyTextHasArabic() throws {
        let keys = try Self.keysInSource()
        #expect(keys.count > 400, "The source was not read")
        let missing = keys.union(Self.labels).filter { Arabic.table[$0] == nil }.sorted()
        #expect(missing.isEmpty, "No Arabic for: \(missing)")
    }

    @Test func noArabicIsLeftOver() throws {
        let used = try Self.keysInSource().union(Self.labels)
        #expect(Arabic.table.keys.filter { !used.contains($0) }.sorted() == [])
    }

    @Test func arabicKeepsEveryValue() {
        func values(_ text: String) -> [String] {
            text.matches(of: #/\{[0-9]+\}/#).map { String($0.output) }.sorted()
        }
        for (english, arabic) in Arabic.table {
            #expect(values(english) == values(arabic), "\(english)")
            let onlyValues = !arabic.contains { $0.isLetter }
            #expect(arabic.hasArabic || onlyValues, "\(english)")
        }
    }

    // MARK: Putting text together

    @Test func phrasesTakeTheirValuesOut() {
        let phrase: Phrase = "Written \("today") by \(3)"
        #expect(phrase.key == "Written {1} by {2}")
        #expect(phrase.text(in: .english) == "Written today by 3")
        // Values with braces of their own are left alone.
        let search = "{2}"
        #expect(("Never track \(search)" as Phrase).text(in: .english) == "Never track {2}")
    }

    @Test func latinNamesAreSetApartInArabic() {
        let phrase: Phrase = "Never track \("GitHub")"
        #expect(phrase.text(in: .arabic) == "عدم تتبّع \u{2068}GitHub\u{2069} أبدًا")
        #expect(L10n.text("When##rule", in: .english) == "When")
        #expect(L10n.text("Not a known text", in: .arabic) == "Not a known text")
    }

    @Test func arabicRunsFromTheRightWhateverItOpensWith() {
        let mark = "\u{200F}"
        #expect(L10n.reading("Claude أو Codex", in: .arabic) == mark + "Claude أو Codex")
        #expect(L10n.reading("\u{2068}Figma\u{2069} · 5 د", in: .arabic) == "\u{2068}Figma\u{2069} · 5 د")
        #expect(L10n.reading("\u{2068}Figma\u{2069} · \u{2068}Xcode\u{2069}", in: .arabic).hasPrefix(mark))
        #expect(L10n.reading("5 د", in: .arabic) == "5 د")
        #expect(L10n.reading("CSV", in: .arabic) == "CSV")
        #expect(L10n.reading("Claude أو Codex", in: .english) == "Claude أو Codex")
    }

    @Test func countsFollowArabicGrammar() {
        let shown = [0, 1, 2, 3, 10, 11, 99, 100, 103, 111].map { L10n.count($0, .projects, in: .arabic) }
        #expect(shown == ["0 مشروع", "مشروع واحد", "مشروعان", "3 مشاريع", "10 مشاريع", "11 مشروعًا", "99 مشروعًا",
                          "100 مشروع", "103 مشاريع", "111 مشروعًا"])
        #expect(L10n.count(1, .projects, in: .english) == "1 project")
        #expect(L10n.count(2, .projects, in: .english) == "2 projects")
    }

    @Test func durationsInBothLanguages() {
        #expect([45, 720, 7500].map { L10n.duration($0, in: .english) } == ["45s", "12m", "2h 05m"])
        #expect([45, 720, 7500].map { L10n.duration($0, in: .arabic) } == ["45 ث", "12 د", "2 س 05 د"])
    }

    // MARK: Choosing

    @Test func languageFollowsPreferences() {
        #expect(Language.best(for: ["ar-AE", "en-AE"]) == .arabic)
        #expect(Language.best(for: ["en-AE", "ar-AE"]) == .english)
        #expect(Language.best(for: ["fr-FR"]) == .english)
        #expect(Language.best(for: []) == .english)
    }

    @Test func choiceIsReadBackFromMacOS() {
        #expect(LanguageChoice(appLanguages: nil) == .system)
        #expect(LanguageChoice(appLanguages: ["ar"]) == .arabic)
        #expect(LanguageChoice(appLanguages: ["ar-EG", "en"]) == .arabic)
        #expect(LanguageChoice(appLanguages: ["en-GB"]) == .english)
    }

    @Test func arabicKeepsTheRegionAndUsesOneSetOfDigits() {
        let egypt = L10n.locale(for: .arabic, current: Locale(identifier: "en_EG"))
        #expect(egypt.language.languageCode == .arabic)
        #expect(egypt.region == .egypt)
        #expect(1234.formatted(.number.grouping(.never).locale(egypt)) == "1234")
        let british = Locale(identifier: "en_GB")
        #expect(L10n.locale(for: .english, current: british) == british)
        #expect(L10n.locale(for: .english, current: Locale(identifier: "ar_EG")).language.languageCode == .english)
    }
}
