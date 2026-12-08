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
    /// readable, else every local VM with a numeric suffix. A clone that Tart does not
    /// list is a VM that is not running. `FleetHost.localLanes` leaves them out on a spare host.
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

extension FleetHost {
    /// A sample spare host: Tartelet is set up for two VMs, is quit, and does not start them on launch.
    public static let sampleSpare = FleetHost(
        tartelet: TarteletSettings(templateName: "macos-runner", count: 2), tarteletIsRunning: false)
}

public enum TartError: Error, LocalizedError {
    case failed(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .failed(let status): "tart list exited with status \(status)"
        }
    }
}

/// What Tartelet stores about its fleet: the template VM, how many clones it runs,
/// and whether it starts them when it launches.
public struct TarteletSettings: Hashable, Sendable {
    public let templateName: String
    public let count: Int
    /// Tartelet's `startVirtualMachinesOnLaunch`. False when the setting is off or not set.
    public let startsOnLaunch: Bool

    public init(templateName: String, count: Int, startsOnLaunch: Bool = false) {
        self.templateName = templateName
        self.count = count
        self.startsOnLaunch = startsOnLaunch
    }

    /// Tartelet names its clones `<template>-1` ... `<template>-N`.
    public var vmNames: [String] {
        (1...max(count, 1)).map { "\(templateName)-\($0)" }
    }

    /// Reads Tartelet's defaults. Nil when Tartelet is not set up on this Mac.
    public static func read(domain: String = TartClient.tarteletDomain) -> TarteletSettings? {
        UserDefaults(suiteName: domain).flatMap(read(from:))
    }

    /// Reads Tartelet's keys from a defaults object.
    static func read(from defaults: UserDefaults) -> TarteletSettings? {
        guard let raw = defaults.string(forKey: "virtualMachine") else { return nil }
        let count = defaults.integer(forKey: "numberOfVirtualMachines")
        let startsOnLaunch = defaults.bool(forKey: "startVirtualMachinesOnLaunch")
        return parse(virtualMachine: raw, count: count, startsOnLaunch: startsOnLaunch)
    }

    /// Tartelet stores the template as `virtualMachine=<name>`.
    static func parse(virtualMachine raw: String, count: Int, startsOnLaunch: Bool = false) -> TarteletSettings? {
        let name = raw.split(separator: "=", maxSplits: 1).last.map(String.init) ?? raw
        guard !name.isEmpty else { return nil }
        return TarteletSettings(templateName: name, count: count > 0 ? count : 1, startsOnLaunch: startsOnLaunch)
    }
}

/// This Mac as a host of the fleet: Tartelet's settings, and whether Tartelet runs.
///
/// A host that serves the fleet starts its VMs when Tartelet launches. A spare host keeps
/// Tartelet's settings so that it can take over, but Tartelet is quit and its launch
/// setting is off. A spare has no lanes that can take a job, so it gives none: not its
/// VMs, and not the offline runners that GitHub still lists for them.
public struct FleetHost: Hashable, Sendable {
    /// The line for a spare host in the fleet's tooltip and in the dump.
    public static let spareNote = "This Mac is a spare host, so its VMs are left out"

    /// Nil when Tartelet is not set up on this Mac.
    public let tartelet: TarteletSettings?
    public let tarteletIsRunning: Bool

    public init(tartelet: TarteletSettings?, tarteletIsRunning: Bool) {
        self.tartelet = tartelet
        self.tarteletIsRunning = tarteletIsRunning
    }

    /// True when Tartelet is set up here, does not run, and does not start its VMs on launch.
    ///
    /// A running Tartelet always serves, whatever the launch setting is: a spare that takes
    /// over can run Tartelet with the setting off. A Tartelet that does not run with the
    /// setting on is a host that serves and whose Tartelet quit.
    public var isSpare: Bool {
        guard let tartelet else { return false }
        return !tarteletIsRunning && !tartelet.startsOnLaunch
    }

    /// Whether Tartelet runs, for `FleetHealthTracker`. Nil when its absence says nothing:
    /// Tartelet is not set up here, or this Mac is a spare.
    public var tarteletRunning: Bool? {
        guard tartelet != nil, !isSpare else { return nil }
        return tarteletIsRunning
    }

    /// This Mac's lanes from the VMs that Tart lists. A spare gives none, also when Tart
    /// still lists its stopped clones.
    public func localLanes(from vms: [TartClient.ListedVM]) -> [FleetVM] {
        isSpare ? [] : TartClient.fleet(from: vms, tartelet: tartelet)
    }

    /// The names of this Mac's clones while it is a spare. Empty for every other host.
    public var spareCloneNames: Set<String> {
        guard isSpare, let tartelet else { return [] }
        return Set(tartelet.vmNames)
    }

    /// The runners that count for the fleet, from the runners that GitHub lists.
    ///
    /// GitHub keeps the runner of a stopped clone in its list, offline, until it removes the
    /// registration. On a spare host that runner cannot take a job, so it is left out. An
    /// online runner with the name of a clone serves, so it stays.
    public func fleetRunners(from listed: [FleetRunner]) -> [FleetRunner] {
        let clones = spareCloneNames
        guard !clones.isEmpty else { return listed }
        return listed.filter { $0.isOnline || !clones.contains($0.name) }
    }

    /// The fleet's lanes: this Mac's lanes, each joined with its runner, then the other runners
    /// that count for the fleet.
    public func lanes(local: [FleetVM], runners: [FleetRunner]) -> [FleetVM] {
        FleetVM.merge(local: local, runners: fleetRunners(from: runners))
    }

    /// The tooltip's line about this Mac. Only a spare host has one.
    public var note: String? { isSpare ? Self.spareNote : nil }

    /// This Mac's role in two words, for Settings. Nil when Tartelet is not set up here.
    public var title: String? {
        guard tartelet != nil else { return nil }
        return isSpare ? "Spare host" : "Fleet host"
    }

    /// Why this Mac has that role, and what Marge does with its VMs. Marge finds the role
    /// by itself, so the text also says what makes a host a spare.
    public var detail: String? {
        guard let tartelet else { return nil }
        if isSpare {
            return "Automatic: Tartelet is quit and does not start VMs on launch. Marge leaves this Mac's VMs out."
        }
        if tarteletIsRunning {
            let vms = tartelet.count == 1 ? "1 VM" : "\(tartelet.count) VMs"
            return "Automatic: Tartelet runs. Marge shows this Mac's \(vms)."
        }
        return "Tartelet is quit, but it starts VMs on launch, so Marge reports this Mac's VMs as stopped. "
            + "Turn that setting off in Tartelet to make this Mac a spare."
    }
}
