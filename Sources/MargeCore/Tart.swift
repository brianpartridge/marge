import Foundation

/// Reads the fleet's virtual machines from the Tart CLI on this Mac.
public struct TartClient: Sendable {
    public static let defaultPath = "/opt/homebrew/bin/tart"
    /// Tartelet stores its VM template name and VM count in this defaults domain.
    public static let tarteletDomain = "dk.shape.Tartelet"

    public let path: String

    public init(path: String = TartClient.defaultPath) {
        self.path = path.isEmpty ? Self.defaultPath : path
    }

    public var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: path) }

    /// One row of `tart list --format json`.
    public struct ListedVM: Decodable, Sendable {
        public let name: String
        public let source: String
        public let running: Bool

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case source = "Source"
            case running = "Running"
        }
    }

    /// Runs `tart list` and returns the local VMs.
    public func listVirtualMachines() throws -> [ListedVM] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["list", "--format", "json"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw TartError.failed(status: process.terminationStatus)
        }
        return try Self.parseList(data)
    }

    public static func parseList(_ data: Data) throws -> [ListedVM] {
        try JSONDecoder().decode([ListedVM].self, from: data).filter { $0.source == "local" }
    }

    /// The fleet's VMs: Tartelet's clones of its template when its settings are
    /// readable, else every local VM with a numeric suffix.
    public static func fleet(from vms: [ListedVM], tartelet: TarteletSettings?) -> [FleetVM] {
        if let tartelet {
            let byName = Dictionary(vms.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
            return tartelet.vmNames.map { FleetVM(name: $0, isRunning: byName[$0]?.running ?? false) }
        }
        return vms.filter { Self.hasNumericSuffix($0.name) }.map { FleetVM(name: $0.name, isRunning: $0.running) }
    }

    static func hasNumericSuffix(_ name: String) -> Bool {
        guard let dash = name.lastIndex(of: "-") else { return false }
        let suffix = name[name.index(after: dash)...]
        return !suffix.isEmpty && suffix.allSatisfy(\.isNumber)
    }
}

public enum TartError: Error, LocalizedError {
    case failed(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .failed(let status): "tart list exited with status \(status)"
        }
    }
}

/// What Tartelet stores about its fleet: the template VM and how many clones it runs.
public struct TarteletSettings: Hashable, Sendable {
    public let templateName: String
    public let count: Int

    public init(templateName: String, count: Int) {
        self.templateName = templateName
        self.count = count
    }

    /// Tartelet names its clones `<template>-1` ... `<template>-N`.
    public var vmNames: [String] {
        (1...max(count, 1)).map { "\(templateName)-\($0)" }
    }

    /// Reads Tartelet's defaults. Nil when Tartelet is not set up on this Mac.
    public static func read(domain: String = TartClient.tarteletDomain) -> TarteletSettings? {
        guard let defaults = UserDefaults(suiteName: domain),
            let raw = defaults.string(forKey: "virtualMachine")
        else { return nil }
        let count = defaults.integer(forKey: "numberOfVirtualMachines")
        return parse(virtualMachine: raw, count: count)
    }

    /// Tartelet stores the template as `virtualMachine=<name>`.
    static func parse(virtualMachine raw: String, count: Int) -> TarteletSettings? {
        let name = raw.split(separator: "=", maxSplits: 1).last.map(String.init) ?? raw
        guard !name.isEmpty else { return nil }
        return TarteletSettings(templateName: name, count: count > 0 ? count : 1)
    }
}
