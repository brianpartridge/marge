import Foundation

/// The verdict line of a Copilot review body.
///
/// Current format:
/// ```
/// <!-- ccr-overview-v2 -->
/// ## Copilot review overview
/// ### 🟡 Changes recommended
/// ...
/// **Findings:** 2
/// ```
/// The older format starts with the `### 🟡 ...` heading directly.
public struct CopilotOverview: Hashable, Sendable {
    public let verdict: CopilotReviewState
    public let findings: Int?

    public init(verdict: CopilotReviewState, findings: Int?) {
        self.verdict = verdict
        self.findings = findings
    }

    private static let emojiVerdicts: [(String, CopilotReviewState)] = [
        ("🔴", .red),
        ("🟡", .yellow),
        ("🔵", .blue),
        ("🟢", .green),
    ]

    public static func parse(_ body: String?) -> CopilotOverview? {
        guard let body, !body.isEmpty else { return nil }
        var verdict: CopilotReviewState?
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("###") else { continue }
            if let match = emojiVerdicts.first(where: { line.contains($0.0) }) {
                verdict = match.1
                break
            }
        }
        if verdict == nil {
            // Legacy bodies: "Copilot reviewed N files and generated no comments."
            if body.localizedCaseInsensitiveContains("generated no comments") {
                verdict = .green
            } else if body.localizedCaseInsensitiveContains("copilot reviewed") {
                verdict = .blue
            }
        }
        guard let verdict else { return nil }
        return CopilotOverview(verdict: verdict, findings: parseFindings(body))
    }

    private static func parseFindings(_ body: String) -> Int? {
        guard let range = body.range(of: "**Findings:**") else { return nil }
        let rest = body[range.upperBound...].trimmingCharacters(in: .whitespaces)
        if rest.hasPrefix("None") {
            return 0
        }
        let digits = rest.prefix { $0.isNumber }
        return Int(digits)
    }
}
