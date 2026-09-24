import Foundation

/// Links pull requests into stacks.
///
/// A pull request is in a stack when its base branch is the head branch of
/// another open pull request in the same repository. The stack is `official`
/// when any member carries an official stack marker.
public enum StackDetector {
    private struct BranchKey: Hashable {
        let owner: String
        let repository: String
        let ref: String
    }

    public static func annotate(_ prs: [PullRequest]) -> [PullRequest] {
        var indexByHead: [BranchKey: Int] = [:]
        for (index, pr) in prs.enumerated() {
            indexByHead[BranchKey(owner: pr.id.owner, repository: pr.id.repository, ref: pr.headRef)] = index
        }

        var parent: [Int: Int] = [:]
        var children: [Int: [Int]] = [:]
        for (index, pr) in prs.enumerated() {
            let key = BranchKey(owner: pr.id.owner, repository: pr.id.repository, ref: pr.baseRef)
            guard let parentIndex = indexByHead[key], parentIndex != index else { continue }
            parent[index] = parentIndex
            children[parentIndex, default: []].append(index)
        }

        var result = prs
        for index in prs.indices {
            guard parent[index] != nil || children[index] != nil else {
                result[index].stack = nil
                continue
            }

            let members = component(of: index, parent: parent, children: children)
            let kind: StackKind = members.contains { prs[$0].hasOfficialStackMarker } ? .official : .unofficial
            result[index].stack = StackInfo(
                kind: kind,
                position: position(of: index, parent: parent),
                size: members.count,
                parent: parent[index].map { prs[$0].id },
                children: (children[index] ?? []).map { prs[$0].id }.sorted { $0.number < $1.number }
            )
        }
        return result
    }

    /// 1-based count of ancestors plus one. Cycles stop at the first repeated node.
    private static func position(of index: Int, parent: [Int: Int]) -> Int {
        var position = 1
        var current = index
        var seen: Set<Int> = [index]
        while let next = parent[current], !seen.contains(next) {
            position += 1
            current = next
            seen.insert(next)
        }
        return position
    }

    /// Every index reachable through parent or child links.
    private static func component(of index: Int, parent: [Int: Int], children: [Int: [Int]]) -> Set<Int> {
        var seen: Set<Int> = []
        var queue = [index]
        while let current = queue.popLast() {
            guard seen.insert(current).inserted else { continue }
            if let up = parent[current] {
                queue.append(up)
            }
            queue.append(contentsOf: children[current] ?? [])
        }
        return seen
    }
}
