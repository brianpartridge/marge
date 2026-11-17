import Testing

@testable import MargeCore

struct DiffStatTests {
    private func blocks(_ additions: Int, _ deletions: Int) -> [Int] {
        let blocks = DiffStat(additions: additions, deletions: deletions).blocks()
        return [blocks.added, blocks.deleted, blocks.empty]
    }

    @Test func emptyChangeFillsNoBoxes() {
        #expect(blocks(0, 0) == [0, 0, 5])
    }

    @Test func smallChangeFillsOneBoxPerLine() {
        #expect(blocks(1, 0) == [1, 0, 4])
        #expect(blocks(2, 1) == [2, 1, 2])
        #expect(blocks(2, 2) == [2, 2, 1])
    }

    @Test func largeChangeFillsEveryBoxByRatio() {
        #expect(blocks(500, 0) == [5, 0, 0])
        #expect(blocks(0, 500) == [0, 5, 0])
        #expect(blocks(300, 200) == [3, 2, 0])
        #expect(blocks(142, 38) == [4, 1, 0])
    }

    @Test func eachSideWithLinesKeepsOneBox() {
        #expect(blocks(1000, 1) == [4, 1, 0])
        #expect(blocks(1, 1000) == [1, 4, 0])
    }

    @Test func negativeCountsClampToZero() {
        #expect(DiffStat(additions: -3, deletions: 2) == DiffStat(additions: 0, deletions: 2))
    }

    @Test(arguments: [
        (0, "0"), (999, "999"), (1000, "1k"), (1234, "1.2k"), (9949, "9.9k"), (9950, "10k"),
        (12_345, "12k"), (999_499, "999k"), (999_500, "1M"), (1_500_000, "1.5M"),
    ])
    func compactCounts(value: Int, text: String) {
        #expect(DiffStat.compact(value) == text)
    }
}
