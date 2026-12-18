import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

@MainActor private func measured(_ status: String, source: String?) -> TaskRowLayout {
    TaskRowLayout(
        status: status, source: source,
        statusWidth: { Typeface.width($0, font: Typeface.taskStatus) },
        sourceWidth: { Typeface.width($0, font: Typeface.taskSource) })
}

@Test func taskRowLayoutGeometry() {
    // Both slots present: right-aligned, compact 11 pt gaps, title gets the rest.
    let both = TaskRowLayout(statusWidth: 33, sourceWidth: 22)
    #expect(both.status == CGRect(x: 445, y: 0, width: 33, height: 32))
    #expect(both.source == CGRect(x: 412, y: 0, width: 22, height: 32))
    #expect(both.title == CGRect(x: 29, y: 0, width: 372, height: 32))

    // No source: the status touches the right edge and the title only leaves one gap.
    let statusOnly = TaskRowLayout(statusWidth: 33, sourceWidth: 0)
    #expect(statusOnly.status?.minX == 445)
    #expect(statusOnly.source == nil)
    #expect(statusOnly.title.maxX == 434)

    // No status: the source takes the right edge instead of floating left of an empty slot.
    let sourceOnly = TaskRowLayout(statusWidth: 0, sourceWidth: 22)
    #expect(sourceOnly.status == nil)
    #expect(sourceOnly.source == CGRect(x: 456, y: 0, width: 22, height: 32))
    #expect(sourceOnly.title.maxX == 445)

    // Neither: the title uses the whole row up to the end of the list padding.
    let bare = TaskRowLayout(statusWidth: 0, sourceWidth: 0)
    #expect(bare.status == nil && bare.source == nil)
    #expect(bare.title == CGRect(x: 29, y: 0, width: 449, height: 32))

    // Invalid or runaway values clamp instead of producing negative boxes.
    let huge = TaskRowLayout(statusWidth: 500, sourceWidth: 500)
    #expect(huge.status?.width == TaskRowLayout.statusLimit)
    #expect(huge.source?.width == TaskRowLayout.sourceLimit)
    let hugeTitleWidth: CGFloat = 478 - 2 * 11 - 92 - 86 - 29
    #expect(huge.title.width == hugeTitleWidth)
    let negative = TaskRowLayout(statusWidth: -10, sourceWidth: .nan)
    #expect(negative.status == nil && negative.source == nil)
    #expect(negative.title.width == 449)
}

@MainActor @Test func taskRowLayoutMeasuresRealText() throws {
    // Short Chinese status is about 33 pt, not the old forced 52 pt floor.
    let short = measured("自测中", source: "生图")
    let shortStatus = try #require(short.status)
    let shortSource = try #require(short.source)
    #expect(shortStatus.width == Typeface.width("自测中", font: Typeface.taskStatus))
    #expect(shortStatus.width < 52)
    #expect(shortStatus.maxX == 478)
    #expect(shortSource.maxX == shortStatus.minX - 11)
    #expect(short.title.maxX == shortSource.minX - 11)

    // Mixed CJK, Latin, digits and parentheses measure by glyphs, not character count.
    for text in ["等新 CI 全绿...", "盯 CI 中 (16/18)", "等新 CI 全绿"] {
        let layout = measured(text, source: "生图")
        let status = try #require(layout.status)
        let expected = Typeface.width(text, font: Typeface.taskStatus)
        #expect(status.width == expected)
        #expect(status.width <= TaskRowLayout.statusLimit)
        let approximated = CGFloat(text.count) * 11
        if approximated > expected + 4 {
            #expect(status.width < approximated)
        }
        let source = try #require(layout.source)
        #expect(source.maxX == status.minX - 11)
        #expect(layout.title.maxX == source.minX - 11)
    }

    // A status beyond the cap is clamped; the label truncates with an ellipsis.
    let long = measured("等待新 CI 全绿后再合并到主分支", source: "生图")
    #expect(long.status?.width == TaskRowLayout.statusLimit)
    let longSource = try #require(long.source)
    let longSourceEnd: CGFloat = 478 - 92 - 11
    #expect(longSource.maxX == longSourceEnd)
    #expect(longSource.width == Typeface.width("生图", font: Typeface.taskSource))

    // An empty status reserves no box and no gap; source sits flush right.
    let empty = measured("", source: "生图")
    #expect(empty.status == nil)
    #expect(empty.source?.maxX == 478)
    #expect(empty.title.maxX == empty.source!.minX - 11)

    // A missing (or blank) source reserves nothing and does not squeeze the status.
    let noSource = measured("自测中", source: nil)
    #expect(noSource.source == nil)
    #expect(noSource.status?.maxX == 478)
    #expect(noSource.title.maxX == noSource.status!.minX - 11)
    #expect(measured("自测中", source: "").source == nil)

    // Neither slot: title spans the full row without dangling gaps.
    let bare = measured("", source: nil)
    #expect(bare.title == CGRect(x: 29, y: 0, width: 449, height: 32))
}
