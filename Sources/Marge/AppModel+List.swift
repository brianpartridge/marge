import Foundation
import MargeCore

/// How the rows are grouped and ordered.
extension AppModel {
    func section(for pr: PullRequest) -> ListSection {
        ListSection.of(pr, phase: phase(for: pr))
    }

    /// How many members of the pull request's stack are ready. Nil outside a stack.
    func stackReadiness(for pr: PullRequest) -> StackReadiness? {
        StackDetector.readiness(of: pr, in: pullRequests, phase: phase(for:))
    }

    /// The lowest unready pull request below this one in its stack, if any. Its row is muted.
    func stackBlocker(for pr: PullRequest) -> PullRequestID? {
        StackDetector.lowestUnreadyAncestor(of: pr, in: pullRequests, phase: phase(for:))
    }

    /// The headed groups of the list, by status or by repository.
    var listGroups: [ListGroup] {
        listGrouping.groups(of: pullRequests, phase: phase(for:))
    }

    /// Pull requests in list order, the collapsed groups included.
    var sortedPullRequests: [PullRequest] {
        listGroups.flatMap(\.pullRequests)
    }

    /// Changes how the list groups its rows, and stores the choice.
    func setListGrouping(_ grouping: ListGrouping) {
        guard grouping != listGrouping else { return }
        listGrouping = grouping
        UserDefaults.standard.set(grouping.rawValue, forKey: SettingsKey.listGrouping)
    }

    /// True when the group or block with this identifier shows only its header.
    func isCollapsed(_ groupID: String) -> Bool {
        collapsedGroups.contains(groupID)
    }

    /// Collapses an open group, or opens a collapsed one, and stores the result.
    func toggleCollapsed(_ groupID: String) {
        if collapsedGroups.contains(groupID) {
            collapsedGroups.remove(groupID)
        } else {
            collapsedGroups.insert(groupID)
        }
        UserDefaults.standard.set(collapsedGroups.sorted(), forKey: SettingsKey.collapsedGroups)
    }

    /// The stored hidden sections. A section that no stored value names shows its count.
    static var storedMenuBarHiddenSections: Set<ListSection> {
        let stored = UserDefaults.standard.stringArray(forKey: SettingsKey.menuBarHiddenSections) ?? []
        return Set(stored.compactMap { Int($0).flatMap(ListSection.init(rawValue:)) })
    }

    /// True when the menu bar item shows the count of this section.
    func showsMenuBarCount(for section: ListSection) -> Bool {
        !menuBarHiddenSections.contains(section)
    }

    /// Shows or hides the count of one section in the menu bar item, and stores the result.
    func setMenuBarCount(_ section: ListSection, shown: Bool) {
        if shown {
            menuBarHiddenSections.remove(section)
        } else {
            menuBarHiddenSections.insert(section)
        }
        UserDefaults.standard.set(
            menuBarHiddenSections.map { String($0.rawValue) }.sorted(), forKey: SettingsKey.menuBarHiddenSections)
    }
}
