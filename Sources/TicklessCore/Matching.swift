import Foundation

public extension String {
    /// Lower-cased with accents removed, so "Café" matches "cafe".
    var folded: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// Host of a URL string, without a leading "www.".
public func hostOf(_ url: String) -> String {
    guard let host = URLComponents(string: url)?.host?.lowercased() else { return "" }
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
}

/// Files captured activity under projects. The first matching rule (lowest sort) wins.
public struct RulesEngine {
    private struct Compiled {
        let projectID: Int64
        let field: RuleField
        let keyword: String
    }
    private let compiled: [Compiled]

    public init(rules: [Rule]) {
        compiled = rules
            .sorted { ($0.sort, $0.id) < ($1.sort, $1.id) }
            .compactMap { rule in
                let keyword = rule.keyword.trimmingCharacters(in: .whitespacesAndNewlines).folded
                return keyword.isEmpty ? nil : Compiled(projectID: rule.projectID, field: rule.field, keyword: keyword)
            }
    }

    public func project(bundleID: String, app: String, title: String, url: String, path: String) -> Int64? {
        guard !compiled.isEmpty else { return nil }
        let fApp = app.folded + "\n" + bundleID.folded
        let fTitle = title.folded
        let fURL = url.folded
        let fPath = path.folded
        for rule in compiled {
            let hit: Bool
            switch rule.field {
            case .app: hit = fApp.contains(rule.keyword)
            case .title: hit = fTitle.contains(rule.keyword)
            case .url: hit = fURL.contains(rule.keyword)
            case .path: hit = fPath.contains(rule.keyword)
            case .any:
                hit = fApp.contains(rule.keyword) || fTitle.contains(rule.keyword)
                    || fURL.contains(rule.keyword) || fPath.contains(rule.keyword)
            }
            if hit { return rule.projectID }
        }
        return nil
    }

    public func project(for sample: Sample) -> Int64? {
        project(bundleID: sample.bundleID, app: sample.app, title: sample.title, url: sample.url, path: sample.path)
    }
}

/// Decides whether something must never be recorded.
public struct ExclusionMatcher {
    private let apps: [String]
    private let domains: [String]
    private let keywords: [String]

    public init(_ exclusions: [Exclusion]) {
        func values(_ kind: ExclusionKind) -> [String] {
            exclusions.filter { $0.kind == kind }
                .map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines).folded }
                .filter { !$0.isEmpty }
        }
        apps = values(.app)
        domains = values(.domain).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
        keywords = values(.keyword)
    }

    public func excludes(_ sample: Sample) -> Bool {
        if !apps.isEmpty {
            let name = sample.app.folded
            let bundle = sample.bundleID.folded
            if apps.contains(where: { $0 == name || $0 == bundle }) { return true }
        }
        if !domains.isEmpty {
            let host = hostOf(sample.url)
            if !host.isEmpty, domains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return true }
        }
        if !keywords.isEmpty {
            let title = sample.title.folded
            let url = sample.url.folded
            if keywords.contains(where: { title.contains($0) || url.contains($0) }) { return true }
        }
        return false
    }
}
