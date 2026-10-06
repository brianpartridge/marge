import AppKit
import MargeCore
import SwiftUI

/// The pop-down content under the menu bar item.
struct MenuView: View {
    let model: AppModel
    /// True inside the floating panel, false inside the menu bar pop-down.
    var isDetached = false

    /// Measured height of the row list. Starts at one row so the window is never zero-height.
    @State private var listHeight: CGFloat = 44
    /// Measured height of the whole menu, to tell the chrome from the list.
    @State private var totalHeight: CGFloat = 0
    @State private var window: NSWindow?
    @Environment(\.openSettings) private var openSettings
    /// Mouse and window positions when a header drag started.
    @State private var dragStart: DragStart?

    private struct DragStart {
        let mouse: NSPoint
        let origin: NSPoint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: model.layoutWidth)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            totalHeight = height
            fitDetachedWindow()
        }
        .panelChrome()
        .contentShape(Rectangle())
        .gesture(windowDrag)
        .tooltipHost()
        .background(
            WindowReader(
                onWindow: { window in
                    self.window = window
                    describe("window attached")
                    makeResizable(window)
                    if window != nil {
                        fitDetachedWindow()
                    }
                    if !isDetached, let window, window.isVisible, dragStart == nil {
                        model.notePopDownFrame(window.frame)
                    }
                },
                onResize: applyUserResize,
                onVisibility: model.setListPresented
            )
        )
        .onAppear {
            // Debug aid: `MARGE_AUTO_SETTINGS=1` opens Settings one second after the menu shows.
            if ProcessInfo.processInfo.environment["MARGE_AUTO_SETTINGS"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: showSettings)
            }
        }
        .onChange(of: listHeight) {
            describe("list height \(listHeight)")
            fitDetachedWindow()
        }
        .onChange(of: model.pullRequests.isEmpty) {
            fitDetachedWindow()
        }
    }

    /// The floating panel follows its content height. The menu bar window does this itself.
    /// The floating panel follows the menu's measured ideal size. The pop-down does this itself.
    private func fitDetachedWindow() {
        guard isDetached, let window, !window.inLiveResize, totalHeight > 0 else { return }
        // Skip the loading placeholder, so the panel does not shrink and grow at launch.
        guard model.lastRefresh != nil || model.lastError != nil else { return }
        let size = CGSize(width: model.layoutWidth, height: totalHeight)
        DispatchQueue.main.async {
            model.floatingPanel.fit(to: size)
        }
    }

    private func showSettings() {
        SettingsWindow.show(open: { openSettings() })
    }

    /// Opens the floating panel and closes the pop-down it was opened from.
    private func detach() {
        model.detach()
        if !isDetached, let window, window.isVisible {
            AppDelegate.openStatusItemMenu()
        }
    }

    private func describe(_ event: String) {
        guard MenuDebug.enabled else { return }
        guard let window else {
            MenuDebug.log("\(event): no window")
            return
        }
        let content = window.contentView
        let typeName = content.map { String(describing: type(of: $0)) } ?? "nil"
        let fitting = content?.fittingSize ?? .zero
        MenuDebug.log("\(event): frame=\(window.frame) content=\(typeName) fitting=\(fitting)")
        if let screen = window.screen ?? NSScreen.main {
            MenuDebug.log("screen visible=\(screen.visibleFrame) level=\(window.level.rawValue)")
        }
        if let button = AppDelegate.statusBarButton(), let statusWindow = button.window {
            MenuDebug.log("status item frame=\(statusWindow.convertToScreen(button.frame))")
        }
    }

    private var header: some View {
        HStack {
            Text("Marge")
                .font(.headline)
            Spacer()
            RollupSummary(rollup: model.rollup)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Dragging anywhere in the list moves the window. Clicks still reach the rows and
    /// buttons. Releasing the pop-down far from where it started detaches it into the
    /// floating panel at that spot. The panel docks back through its own drop watcher.
    private var windowDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { _ in
                guard let window else { return }
                let mouse = NSEvent.mouseLocation
                if dragStart == nil {
                    dragStart = DragStart(mouse: mouse, origin: window.frame.origin)
                }
                guard let start = dragStart else { return }
                window.setFrameOrigin(
                    NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y)
                )
            }
            .onEnded { _ in
                guard let window, let start = dragStart else { return }
                dragStart = nil
                guard !isDetached else { return }
                let moved = WindowDocking.distance(from: start.origin, to: window.frame.origin)
                if moved > WindowDocking.detachDistance {
                    // The panel appears under the pop-down first, so the swap is invisible.
                    model.detach(at: window.frame)
                    if window.isVisible {
                        AppDelegate.openStatusItemMenu()
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        window.setFrameOrigin(start.origin)
                    }
                } else {
                    window.setFrameOrigin(start.origin)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.lastError, model.pullRequests.isEmpty {
            Text(error)
                .font(.callout)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        } else if model.pullRequests.isEmpty {
            EmptyState(isLoading: model.lastRefresh == nil, interval: model.pollInterval)
        } else {
            // The menu bar window takes the view's ideal size. A scroll view has no
            // ideal height of its own, so measure the list and ask for exactly that,
            // capped so a long list scrolls.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let sorted = model.sortedPullRequests
                    ForEach(sorted) { pr in
                        if let header = sectionHeader(before: pr, in: sorted) {
                            header
                        }
                        PullRequestRow(
                            pr: pr,
                            phase: model.phase(for: pr),
                            sessions: model.sessions(for: pr),
                            stackReadiness: model.stackReadiness(for: pr),
                            stackBlocker: model.stackBlocker(for: pr),
                            isReviewed: model.isReviewed(pr),
                            onMarkReviewed: { model.markReviewed(pr) },
                            onClearReviewed: { model.clearReviewed(pr) }
                        )
                        Divider().padding(.leading, 12)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    listHeight = height
                }
            }
            .frame(height: shownListHeight)
        }
    }

    /// The list's current height: its content, capped by the user's chosen maximum.
    private var shownListHeight: CGFloat {
        min(listHeight, model.layoutMaxListHeight)
    }

    /// Lets the user drag the window edges. Both windows are borderless, and AppKit
    /// still offers resize edges for a borderless window with this style.
    private func makeResizable(_ window: NSWindow?) {
        guard let window else { return }
        window.styleMask.insert(.resizable)
        window.minSize = NSSize(width: SettingsKey.minimumLayoutWidth, height: 200)
        window.maxSize = NSSize(width: 1200, height: 4000)
    }

    /// Turns a resize by the user into the list width and its maximum height, and
    /// refits once the drag ends. Resizes that Marge makes itself are ignored, so a
    /// fit never triggers another fit.
    private func applyUserResize(_ window: NSWindow, phase: ResizePhase) {
        switch phase {
        case .live:
            let size = window.contentRect(forFrameRect: window.frame).size
            let chrome = totalHeight - shownListHeight
            model.setLayout(width: size.width, maxListHeight: size.height - chrome)
        case .ended:
            fitDetachedWindow()
        case .programmatic:
            break
        }
    }

    /// A header when `pr` is the first row of its section.
    private func sectionHeader(before pr: PullRequest, in sorted: [PullRequest]) -> SectionHeader? {
        let section = model.section(for: pr)
        guard sorted.first(where: { model.section(for: $0) == section })?.id == pr.id else { return nil }
        let count = sorted.count { model.section(for: $0) == section }
        return SectionHeader(title: section.title, count: count)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            refreshControl
            if let lastRefresh = model.lastRefresh {
                Text("Updated \(lastRefresh, style: .relative) ago")
            }
            if let rateLimit = model.rateLimit {
                Text("API \(rateLimit.remaining)/\(rateLimit.limit)\(model.isSlowed ? " · slowed" : "")")
                    .foregroundStyle(model.isSlowed ? Color.orange : Color.secondary)
                    .tooltip(rateLimitHelp(rateLimit))
            }
            if let error = model.lastError, !model.pullRequests.isEmpty {
                GlyphImage(glyph: .octicon("alert-fill-16"))
                    .foregroundStyle(.red)
                    .tooltip(error)
            }
            Spacer()
            if isDetached {
                if model.presence.showsMenuBarItem {
                    Button {
                        model.attach()
                    } label: {
                        Image(systemName: "menubar.rectangle")
                    }
                    .buttonStyle(.borderless)
                    .tooltip("Attach back to the menu bar")
                }
            } else {
                Button(action: detach) {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .tooltip(model.isDetached ? "Show the floating window" : "Detach into a floating window")
            }
            Button("Settings…", action: showSettings)
                .buttonStyle(.borderless)
            Button("Quit") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.borderless)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

extension MenuView {
    @ViewBuilder
    fileprivate var refreshControl: some View {
        if model.isRefreshing {
            ProgressView()
                .controlSize(.mini)
                .frame(width: 16, height: 16)
        } else {
            Button {
                Task { await model.refresh() }
            } label: {
                GlyphImage(glyph: .octicon("sync-16"))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.borderless)
            .tooltip("Refresh now")
        }
    }

    fileprivate func rateLimitHelp(_ rateLimit: RateLimit) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let reset = formatter.localizedString(for: rateLimit.resetAt, relativeTo: .now)
        var text = "GitHub API budget: \(rateLimit.remaining) of \(rateLimit.limit) points left, resets \(reset)"
        if model.isSlowed {
            text += "\nPolling every \(Int(model.nextPollInterval)) seconds until the budget recovers"
        }
        return text
    }
}

/// A label that starts a group of rows.
struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
            Text(String(count))
                .foregroundStyle(.tertiary)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(.quaternary.opacity(0.35))
    }
}

/// Compact section counts shown in the header. Matches the menu bar item.
struct RollupSummary: View {
    let rollup: Rollup

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ListSection.allCases, id: \.self, content: count)
        }
        .font(.caption)
    }

    @ViewBuilder
    private func count(_ section: ListSection) -> some View {
        let value = rollup.count(section)
        if value > 0 {
            HStack(spacing: 3) {
                GlyphImage(glyph: section.glyph)
                Text(String(value))
            }
            .foregroundStyle(section.tint)
            .tooltip("\(value) \(section.title.lowercased())")
        }
    }
}

/// Shown while loading and when there are no open pull requests.
struct EmptyState: View {
    let isLoading: Bool
    let interval: Duration

    var body: some View {
        VStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                Text("Loading pull requests…")
                    .foregroundStyle(.secondary)
            } else {
                GlyphImage(glyph: .octicon("check-circle-24"), size: 28)
                    .foregroundStyle(.secondary)
                Text("No open pull requests")
                    .font(.headline)
                Text("Marge checks GitHub every \(Int(interval.components.seconds)) seconds.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}
