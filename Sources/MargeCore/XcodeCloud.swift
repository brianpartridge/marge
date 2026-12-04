import Foundation

/// Reads the Xcode Cloud compute minutes from the `asc` CLI on this Mac.
///
/// `asc web xcode-cloud usage summary --output json` asks App Store Connect for the plan's
/// quota through an Apple web session. The session comes from `asc web auth login` in a
/// terminal, with the password and a two-factor code. Marge never signs in: it runs `asc`
/// without a terminal, so a missing or expired session fails at once with a hint.
public struct AscClient: Sendable {
    public static let defaultPath = "/opt/homebrew/bin/asc"
    /// `asc` talks to App Store Connect. A stuck call must not hold the quota poll.
    public static let timeout: TimeInterval = 60

    public let path: String
    /// The Apple Account of the cached session. Blank uses the last or only session.
    public let appleID: String

    public init(path: String = AscClient.defaultPath, appleID: String = "") {
        self.path = path.isEmpty ? Self.defaultPath : path
        self.appleID = appleID.trimmingCharacters(in: .whitespaces)
    }

    public var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: path) }

    /// The arguments for the usage summary.
    public var summaryArguments: [String] {
        var arguments = ["web", "xcode-cloud", "usage", "summary", "--output", "json"]
        if !appleID.isEmpty {
            arguments += ["--apple-id", appleID]
        }
        return arguments
    }

    /// One reading: the plan's usage, or why there is none.
    public func reading(now: Date = .now) -> QuotaReading {
        guard isInstalled else {
            return QuotaReading(
                provider: .xcodeCloud, account: "Xcode Cloud",
                problem: "asc not found at \(path). Install it with `brew install asc`, or set its path in Settings")
        }
        do {
            let output = try run(summaryArguments)
            return QuotaReading(usage: try Self.parseSummary(output, now: now))
        } catch {
            return QuotaReading(provider: .xcodeCloud, account: "Xcode Cloud", problem: Self.problem(for: error))
        }
    }

    /// Runs `asc` without a terminal and returns its standard output.
    func run(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        // Read both pipes while `asc` runs, so a full pipe never blocks it.
        let outputData = Self.readAll(output)
        let errorData = Self.readAll(errors)
        if done.wait(timeout: .now() + Self.timeout) == .timedOut {
            process.terminate()
            throw AscError.timedOut
        }
        guard process.terminationStatus == 0 else {
            throw AscError.failed(status: process.terminationStatus, message: Self.firstLine(errorData.value))
        }
        return outputData.value
    }

    /// Reads a pipe to its end on another thread.
    private static func readAll(_ pipe: Pipe) -> PipeReader {
        let reader = PipeReader()
        let handle = pipe.fileHandleForReading
        reader.thread = Thread {
            reader.store(handle.readDataToEndOfFile())
        }
        reader.thread?.start()
        return reader
    }

    private final class PipeReader: @unchecked Sendable {
        var thread: Thread?
        private let lock = NSCondition()
        private var data: Data?

        func store(_ value: Data) {
            lock.lock()
            data = value
            lock.signal()
            lock.unlock()
        }

        /// Waits for the reader thread, at most a few seconds past the process's end.
        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            let deadline = Date.now.addingTimeInterval(5)
            while data == nil, lock.wait(until: deadline) {}
            return data ?? Data()
        }
    }

    static func firstLine(_ data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self)
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.hasPrefix("Error: ") ? String(line.dropFirst(7)) : line
    }

    /// The reply of `asc web xcode-cloud usage summary --output json`.
    public struct Summary: Decodable, Sendable {
        public struct Plan: Decodable, Sendable {
            public let name: String?
            public let resetDate: String?
            public let resetDateTime: String?
            public let available: Double?
            public let used: Double
            public let total: Double?

            enum CodingKeys: String, CodingKey {
                case name, available, used, total
                case resetDate = "reset_date"
                case resetDateTime = "reset_date_time"
            }
        }

        public let plan: Plan
    }

    /// The plan's usage. The period is the month before the reset.
    public static func parseSummary(_ data: Data, now: Date) throws -> QuotaUsage {
        let plan: Summary.Plan
        do {
            plan = try JSONDecoder().decode(Summary.self, from: data).plan
        } catch {
            throw AscError.unreadable(String(describing: error))
        }
        let total = plan.total ?? plan.available.map { $0 + plan.used }
        let resetsAt = resetDate(plan) ?? GitHubActionsQuota.month(containing: now).end
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let periodStart = calendar.date(byAdding: .month, value: -1, to: resetsAt) ?? resetsAt
        let name = plan.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Xcode Cloud"
        return QuotaUsage(
            provider: .xcodeCloud,
            account: name,
            used: plan.used,
            included: total.flatMap { $0 > 0 ? $0 : nil },
            periodStart: periodStart,
            resetsAt: resetsAt
        )
    }

    /// `reset_date_time` as ISO 8601, else `reset_date` as a day in UTC.
    static func resetDate(_ plan: Summary.Plan) -> Date? {
        if let text = plan.resetDateTime {
            let full = ISO8601DateFormatter()
            full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = full.date(from: text) ?? ISO8601DateFormatter().date(from: text) {
                return date
            }
        }
        if let text = plan.resetDate {
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX")
            day.timeZone = TimeZone(identifier: "UTC")
            day.dateFormat = "yyyy-MM-dd"
            return day.date(from: String(text.prefix(10)))
        }
        return nil
    }

    /// `asc`'s refusal, with what to do.
    public static func problem(for error: Error) -> String {
        if case .failed(_, let message)? = error as? AscError {
            let lower = message.lowercased()
            let signedOut = ["no apple web session", "expired", "two-factor", "2fa", "sign in", "not authenticated"]
            if signedOut.contains(where: lower.contains) {
                return "No Apple web session. Run `asc web auth login --apple-id EMAIL` in a terminal"
            }
        }
        return error.localizedDescription
    }
}

public enum AscError: Error, LocalizedError, Equatable {
    case failed(status: Int32, message: String)
    case timedOut
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .failed(let status, let message):
            message.isEmpty ? "asc exited with status \(status)" : "asc: \(message)"
        case .timedOut: "asc did not answer in \(Int(AscClient.timeout)) seconds"
        case .unreadable(let detail): "asc usage summary: \(detail)"
        }
    }
}
