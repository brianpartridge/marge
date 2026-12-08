import AppKit
import Foundation
import MargeCore
import Observation

/// Keys for values stored in `UserDefaults`.
enum SettingsKey {
    static let pollIntervalSeconds = "pollIntervalSeconds"
    static let searchQuery = "github.searchQuery"
    static let ghPath = "github.ghPath"
    static let agentEmailMarker = "github.agentEmailMarker"
    static let linearWorkspace = "github.linearWorkspace"
    static let useFeedTrigger = "github.useFeedTrigger"
    static let fleetEnabled = "fleet.enabled"
    static let fleetLabel = "fleet.label"
    static let fleetInList = "fleet.showInList"
    static let tartPath = "fleet.tartPath"
    static let actionsQuotaEnabled = "quota.actions.enabled"
    static let actionsIncludedMinutes = "quota.actions.includedMinutes"
    static let xcodeCloudQuotaEnabled = "quota.xcodeCloud.enabled"
    static let ascPath = "quota.xcodeCloud.ascPath"
    static let ascAppleID = "quota.xcodeCloud.appleID"
    static let defaultFleetLabel = "tartelet"
    static let requireCopilot = "policy.requireCopilot"
    static let requireResolvedThreads = "policy.requireResolvedThreads"
    static let includeDrafts = "policy.includeDrafts"
    static let agentOnly = "policy.agentOnly"
    static let detached = "window.detached"
    static let presence = "app.presence"
    static let popDownFrame = "window.popDownFrame"
    static let layoutWidth = "layout.width"
    static let layoutMaxListHeight = "layout.maxListHeight"
    static let listGrouping = "list.grouping"
    static let collapsedGroups = "list.collapsedGroups"

    static let defaultLayoutWidth: CGFloat = 460
    static let defaultMaxListHeight: CGFloat = 520
    static let minimumLayoutWidth: CGFloat = 360
    static let minimumMaxListHeight: CGFloat = 120
    static let notifyReadyForYou = "notify.readyForYou"
    static let notifyStackReady = "notify.stackReady"
    static let notifyMergeOutcome = "notify.mergeOutcome"
    static let notifyAutoMergeStopped = "notify.autoMergeStopped"
    static let notifyBlocked = "notify.blocked"
    static let notifyFleetHealth = "notify.fleetHealth"

    static let activePollIntervalSeconds = "activePollIntervalSeconds"
    /// The interval while the list is hidden. The key name predates the active interval.
    static let defaultPollIntervalSeconds = 60
    /// The interval while the pop-down or the floating panel is on screen.
    static let defaultActivePollIntervalSeconds = 10
    /// Without keyboard or mouse input for this long, the hidden interval applies even on screen.
    /// Debug aid: `MARGE_IDLE_AFTER=<seconds>` shortens it for a test run.
    static let idleThreshold: TimeInterval =
        ProcessInfo.processInfo.environment["MARGE_IDLE_AFTER"].flatMap(Double.init) ?? 300
    /// The intervals Settings offers, in seconds. A stored value snaps to the nearest one.
    static let pollIntervalChoices = [5, 10, 15, 30, 60, 120, 300, 600, 900]

    /// The offered interval closest to `seconds`. Older builds stored any multiple of 30.
    static func nearestPollIntervalChoice(to seconds: Int) -> Int {
        pollIntervalChoices.min { abs($0 - seconds) < abs($1 - seconds) } ?? seconds
    }
    static let defaultSearchQuery = "is:pr is:open author:@me archived:false"
    static let defaultAgentEmailMarker = "+claude"
}

/// Delays another source. Used to test the menu before data arrives.
struct DelayedPullRequestSource: PullRequestSource {
    let delay: Duration
    let wrapped: any PullRequestSource

    func fetchSnapshot() async throws -> Snapshot {
        try await Task.sleep(for: delay)
        return try await wrapped.fetchSnapshot()
    }
}

/// Owns the pull request snapshot, the polling loop, and the owner's self-review marks.
@MainActor
@Observable
final class AppModel {
    private(set) var pullRequests: [PullRequest] = []
    /// The merge queues of the pull requests' repositories, from the last refresh.
    private(set) var mergeQueues: [RepositoryMergeQueue] = []
    /// The self-hosted CI fleet, from its own poll. Nil until the first poll, or when off.
    var fleet: FleetSnapshot?
    /// What the last fleet poll did. Shown in Settings and in the footer tooltip.
    var fleetStatus = "Not started"
    /// This Mac as a fleet host, from the last fleet poll: a host that serves, or a spare.
    /// Nil until the first poll, or when the fleet is off.
    var fleetHost: FleetHost?
    /// Since when each lane is down, and whether Tartelet runs. Updated by each fleet poll.
    var fleetTracker = FleetHealthTracker()
    /// The fleet's health from the last poll. Healthy until a fault lasts past the threshold.
    var fleetHealth = FleetHealth.healthy
    /// True while the fleet block is open under the list.
    var fleetListShown = UserDefaults.standard.bool(forKey: SettingsKey.fleetInList)
    @ObservationIgnored var fleetTask: Task<Void, Never>?
    /// The CI quotas, from their own slow poll. Each provider replaces only its own readings.
    var quotas = QuotaBoard()
    /// What the last quota poll did. Shown in Settings.
    var quotaStatus = "Not started"
    @ObservationIgnored var quotaTask: Task<Void, Never>?
    /// The accounts the last Actions quota poll read. A change starts the next poll early.
    @ObservationIgnored var polledActionsOwners: [String] = []
    private(set) var sessionIndex: ClaudeSessionIndex
    var reviewedHeads: [String: String] = [:]
    private(set) var lastRefresh: Date?
    private(set) var rateLimit: RateLimit?
    private(set) var isRefreshing = false
    var lastError: String?
    /// True while the floating panel is open.
    var isDetached = false
    /// True while the pop-down or the floating panel is on screen. Polling runs faster.
    private(set) var isListPresented = false
    /// True after `idleThreshold` without input. Polling slows down even with the list on screen.
    var isUserIdle = false
    /// The windows that show the list right now.
    @ObservationIgnored private var presentedWindows: Set<ObjectIdentifier> = []
    /// Menu bar, Dock, or both.
    var presence = AppPresence.stored
    /// True while the screen is locked or the Mac sleeps. Polling waits.
    var isPaused = false
    /// Width of the list, set by resizing the window.
    var layoutWidth: CGFloat = {
        let stored = UserDefaults.standard.double(forKey: SettingsKey.layoutWidth)
        return stored > 0 ? CGFloat(stored) : SettingsKey.defaultLayoutWidth
    }()
    /// Height the list may grow to before it scrolls, set by resizing the window.
    var layoutMaxListHeight: CGFloat = {
        let stored = UserDefaults.standard.double(forKey: SettingsKey.layoutMaxListHeight)
        return stored > 0 ? CGFloat(stored) : SettingsKey.defaultMaxListHeight
    }()
    /// By status or by repository. Set with the control in the header.
    var listGrouping =
        UserDefaults.standard.string(forKey: SettingsKey.listGrouping).flatMap(ListGrouping.init) ?? .status
    /// The identifiers of the groups and blocks that show only their header.
    var collapsedGroups = Set(UserDefaults.standard.stringArray(forKey: SettingsKey.collapsedGroups) ?? [])
    @ObservationIgnored private var screenLock: ScreenLockObserver?
    /// Where the pop-down last appeared. The panel slides here when it docks.
    @ObservationIgnored var popDownFrame: NSRect? = {
        guard let stored = UserDefaults.standard.string(forKey: SettingsKey.popDownFrame) else { return nil }
        let rect = NSRectFromString(stored)
        return rect.isEmpty ? nil : rect
    }()

    private var source: any PullRequestSource
    /// The notifications feed, when the source is GitHub and the trigger is on.
    @ObservationIgnored var feed: GitHubNotificationsFeed?
    @ObservationIgnored var feedTask: Task<Void, Never>?
    /// What the last feed poll did. Shown in Settings.
    var feedStatus = "Not started"
    let store: ReviewedHeadsStore
    private let rowStateStore: RowStateStore
    /// Row states from the last refresh, or from the last run when just launched.
    private var previousRowStates: [PullRequestID: RowState]
    /// When set, the index is fixed and never reloaded from disk. Used with sample data.
    private let fixedSessionIndex: ClaudeSessionIndex?
    @ObservationIgnored var pollTask: Task<Void, Never>?
    @ObservationIgnored let floatingPanel = FloatingPanelController()

    init(
        source: (any PullRequestSource)? = nil,
        store: ReviewedHeadsStore = .default(),
        rowStateStore: RowStateStore = .default(),
        sessionIndex: ClaudeSessionIndex? = nil,
        autoStart: Bool = true
    ) {
        SettingsMigration.migrateIfNeeded()
        // Sample data must never touch the real marks and row states.
        let temp = FileManager.default.temporaryDirectory
        self.store =
            Self.wantsSample ? ReviewedHeadsStore(fileURL: temp.appending(path: "marge-sample-reviewed.json")) : store
        self.rowStateStore =
            Self.wantsSample
            ? RowStateStore(fileURL: temp.appending(path: "marge-sample-row-states.json")) : rowStateStore
        self.previousRowStates = self.rowStateStore.load()
        self.source = source ?? Self.makeSource()
        self.fixedSessionIndex = sessionIndex ?? (Self.wantsSample ? .sample : nil)
        self.sessionIndex = fixedSessionIndex ?? .empty
        self.reviewedHeads = store.load()
        AppDelegate.model = self
        if autoStart {
            if notificationSettings
                != NotificationSettings(
                    readyForYou: false, stackReady: false, mergeOutcome: false, autoMergeStopped: false,
                    fleetHealth: false)
            {
                Notifier.shared.requestAuthorization()
            }
            screenLock = ScreenLockObserver { [weak self] paused in
                self?.setPaused(paused)
            }
            startPolling()
            startFeedPolling()
            startFleetPolling()
            startQuotaPolling()
            let reopen =
                UserDefaults.standard.bool(forKey: SettingsKey.detached)
                || ProcessInfo.processInfo.environment["MARGE_AUTO_DETACH"] == "1"
                || !presence.showsMenuBarItem
            if reopen {
                // Reopen the floating panel once the app has finished launching.
                DispatchQueue.main.async { [weak self] in self?.detach() }
            }
            // Debug aid: `MARGE_AUTO_DETACH_AT=x,y` detaches at that origin one second after launch.
            if let spec = ProcessInfo.processInfo.environment["MARGE_AUTO_DETACH_AT"] {
                let parts = spec.split(separator: ",").compactMap { Double($0) }
                if parts.count == 2 {
                    let origin = NSPoint(x: parts[0], y: parts[1])
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                        self?.detach(at: NSRect(origin: origin, size: NSSize(width: 460, height: 626)))
                    }
                }
            }
        }
    }

    /// The API client behind the current GitHub source, for the notifications feed.
    nonisolated(unsafe) static var lastAPI: GitHubAPI?

    static var wantsSample: Bool {
        ProcessInfo.processInfo.environment["MARGE_SAMPLE"] == "1" || CommandLine.arguments.contains("--sample")
    }

    /// The sample source. `MARGE_BUDGET=<points>` sets the API points it reports as left.
    static var sampleSource: SamplePullRequestSource {
        let budget = ProcessInfo.processInfo.environment["MARGE_BUDGET"].flatMap(Int.init)
        return SamplePullRequestSource(remainingBudget: budget ?? 5000)
    }

    /// Builds the GitHub source from settings, or the sample source with `MARGE_SAMPLE=1`.
    static func makeSource() -> any PullRequestSource {
        if wantsSample {
            return sampleSource
        }
        if let delay = ProcessInfo.processInfo.environment["MARGE_DELAY"].flatMap(Double.init), delay > 0 {
            // Debug aid: open the menu before data arrives.
            return DelayedPullRequestSource(delay: .seconds(delay), wrapped: sampleSource)
        }
        let defaults = UserDefaults.standard
        let ghPath = defaults.string(forKey: SettingsKey.ghPath).flatMap { $0.isEmpty ? nil : $0 }
        let api = GitHubAPI(tokenProvider: GitHubCLITokenProvider(explicitPath: ghPath))
        lastAPI = api
        var configuration = GitHubPullRequestSource.Configuration()
        if let query = defaults.string(forKey: SettingsKey.searchQuery), !query.isEmpty {
            configuration.searchQuery = query
        }
        if let marker = defaults.string(forKey: SettingsKey.agentEmailMarker) {
            configuration.agentEmailMarker = marker
        }
        if let workspace = defaults.string(forKey: SettingsKey.linearWorkspace), !workspace.isEmpty {
            configuration.linearWorkspace = workspace
        }
        return GitHubPullRequestSource(api: api, configuration: configuration)
    }

    /// Rebuilds the source after a GitHub setting changed, then refreshes.
    func reconfigureSource() {
        source = Self.makeSource()
        startPolling()
        startFeedPolling()
        startFleetPolling()
        startQuotaPolling()
    }

    var notificationSettings: NotificationSettings {
        let defaults = UserDefaults.standard
        func flag(_ key: String, default value: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? value
        }
        return NotificationSettings(
            readyForYou: flag(SettingsKey.notifyReadyForYou, default: true),
            stackReady: flag(SettingsKey.notifyStackReady, default: true),
            mergeOutcome: flag(SettingsKey.notifyMergeOutcome, default: true),
            autoMergeStopped: flag(SettingsKey.notifyAutoMergeStopped, default: true),
            blocked: flag(SettingsKey.notifyBlocked, default: false),
            fleetHealth: flag(SettingsKey.notifyFleetHealth, default: true)
        )
    }

    var policy: SelfReviewPolicy {
        let defaults = UserDefaults.standard
        return SelfReviewPolicy(
            requireCopilot: defaults.object(forKey: SettingsKey.requireCopilot) as? Bool ?? true,
            requireResolvedThreads: defaults.object(forKey: SettingsKey.requireResolvedThreads) as? Bool ?? true,
            includeDrafts: defaults.bool(forKey: SettingsKey.includeDrafts),
            agentOnly: defaults.object(forKey: SettingsKey.agentOnly) as? Bool ?? true
        )
    }

    /// Records that a window started or stopped showing the list.
    ///
    /// The first window on screen refreshes at once and switches polling to the
    /// active interval. The last one leaving switches back without a refresh.
    func setListPresented(_ window: ObjectIdentifier, _ presented: Bool) {
        if presented {
            presentedWindows.insert(window)
        } else {
            presentedWindows.remove(window)
        }
        let nowPresented = !presentedWindows.isEmpty
        guard nowPresented != isListPresented else { return }
        isListPresented = nowPresented
        MenuDebug.log(nowPresented ? "list presented: refresh now, then poll fast" : "list hidden: poll slow")
        startPolling(refreshNow: nowPresented)
    }

    var rollup: Rollup {
        Rollup(rows: pullRequests.map { (phase(for: $0), section(for: $0)) })
    }

    /// Head SHAs the owner marked as reviewed, for every tracked pull request.
    private var reviewedSHAs: Set<String> { Set(reviewedHeads.values) }

    func phase(for pr: PullRequest) -> Phase {
        Phase.of(pr, policy: policy, reviewedHeads: reviewedSHAs)
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let snapshot = try await source.fetchSnapshot()
            pullRequests = snapshot.pullRequests
            mergeQueues = snapshot.mergeQueues
            rateLimit = snapshot.rateLimit
            lastRefresh = snapshot.fetchedAt
            lastError = nil
            pruneReviewedHeads()
            await notifyChanges()
        } catch {
            lastError = error.localizedDescription
        }
        if fixedSessionIndex == nil {
            sessionIndex = await Task.detached(priority: .utility) { ClaudeSessionIndex.load() }.value
        }
    }

    /// Compares this refresh with the last one and posts notifications for the changes.
    private func notifyChanges() async {
        let current = Dictionary(
            pullRequests.map { pr in
                (pr.id, RowState.make(pr, phase: phase(for: pr), readiness: stackReadiness(for: pr)))
            },
            uniquingKeysWith: { first, _ in first }
        )
        let gone = previousRowStates.keys.filter { current[$0] == nil }
        var outcomes: [PullRequestID: PullRequestClosure] = [:]
        if !gone.isEmpty {
            outcomes = (try? await source.outcomes(for: Array(gone))) ?? [:]
        }
        let events = NotificationPlanner.plan(
            before: previousRowStates,
            after: current,
            outcomes: outcomes,
            settings: notificationSettings
        )
        Notifier.shared.post(events)
        previousRowStates = current
        do {
            try rowStateStore.save(current)
        } catch {
            MenuDebug.log("cannot save row states: \(error.localizedDescription)")
        }
    }

    func sendTestNotification() {
        Notifier.shared.postTest()
    }

    /// Records a window size chosen by the user, within the minimums.
    func setLayout(width: CGFloat, maxListHeight: CGFloat) {
        let newWidth = max(width.rounded(), SettingsKey.minimumLayoutWidth)
        let newHeight = max(maxListHeight.rounded(), SettingsKey.minimumMaxListHeight)
        guard newWidth != layoutWidth || newHeight != layoutMaxListHeight else { return }
        layoutWidth = newWidth
        layoutMaxListHeight = newHeight
        UserDefaults.standard.set(Double(newWidth), forKey: SettingsKey.layoutWidth)
        UserDefaults.standard.set(Double(newHeight), forKey: SettingsKey.layoutMaxListHeight)
    }

    /// Claude desktop sessions that worked on the pull request, most relevant first.
    func sessions(for pr: PullRequest) -> [ClaudeSession] {
        sessionIndex.sessions(for: pr)
    }

}
