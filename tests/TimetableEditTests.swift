import Foundation

private func fail(_ message: String, line: Int = #line) -> Never {
    fputs("TimetableEditTests failed at line \(line): \(message)\n", stderr)
    exit(1)
}

private func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", line: Int = #line) {
    if actual != expected {
        fail("\(message.isEmpty ? "mismatch" : message): expected \(expected), got \(actual)", line: line)
    }
}

private func assertTrue(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        fail(message, line: line)
    }
}

private func makeMonday() -> Date {
    var comps = DateComponents()
    comps.year = 2026
    comps.month = 9
    comps.day = 7
    return TimetableDates.calendar.date(from: comps)!
}

private func lesson(id: String, courseKey: String = "EN", name: String = "英语",
                    room: String = "教1-101", day: Int = 3, period: Int, weeks: [Int],
                    usesFixedDates: Bool? = nil) -> CourseOccurrence {
    CourseOccurrence(
        id: id,
        courseKey: courseKey,
        name: name,
        teacher: "教师",
        room: room,
        day: day,
        period: period,
        weeks: weeks,
        isRemote: false,
        isPlaceholder: false,
        usesFixedDates: usesFixedDates
    )
}

@main
struct TimetableEditTests {
    static func main() throws {
        try testSingleWeekCrossWeekMove()
        try testMultiWeekShiftForwardAndBackward()
        try testCrossWeekConflictDetection()
        try testLegacyDestinationJSONDecoding()
        try testOutOfRangeTargetWeekMarkedPending()
        try testChainedCrossWeekMovesAndRemoval()
        try testFixedDateCrossWeekMoveFollowsCalibration()
        try testManualCourseDiscreteWeekList()
        try testRelatedCourseBlocksMatching()
        try testBatchMoveSameWeekMultipleSlotsRoomOnly()
        try testBatchMoveSameWeekMultipleSlotsCrossWeekAndPeriod()
        try testBatchRemoveSameWeekMultipleSlotsWithPartialWeekOverlap()
        try testCustomTimeAddMoveAndClear()
        try testManualCourseDateListAndCalibration()
        try testMinuteLevelConflictDetection()
        print("TimetableEditTests: all tests passed")
    }

    static func testSingleWeekCrossWeekMove() throws {
        let monday = makeMonday()
        let base = [
            lesson(id: "en-3", period: 3, weeks: [2, 3, 4]),
            lesson(id: "en-4", period: 4, weeks: [2, 3, 4])
        ]
        let source = TimetableEdit.Source(ids: ["en-3", "en-4"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(3)])
        let move = TimetableEdit(change: .move(source, .init(day: 6, startPeriod: 5, room: "教3-201", weekOffset: 1)))

        let encoded = try JSONEncoder().encode([move])
        let decoded = try JSONDecoder().decode([TimetableEdit].self, from: encoded)

        let result = EditedTimetable(base: base, edits: decoded, monday: monday, unitCount: 12)
        assertTrue(result.pending.isEmpty, "expected no pending edits")

        let originalP3 = result.occurrences.first { $0.id == "en-3" }!
        assertEqual(originalP3.weeks, [2, 4], "week 3 should be removed from original")

        let movedBlocks = result.occurrences.courseBlocks().filter { $0.id.hasPrefix(move.prefix) }
        assertEqual(movedBlocks.count, 1, "expected 1 moved block")
        assertEqual(movedBlocks[0].weeks, [4], "moved block should land in week 4")
        assertEqual(movedBlocks[0].day, 6, "moved day")
        assertEqual(movedBlocks[0].startPeriod, 5, "moved startPeriod")
        assertEqual(movedBlocks[0].endPeriod, 6, "moved endPeriod")
        assertEqual(movedBlocks[0].room, "教3-201", "moved room")

        // Moving backward only changing the week (keeping same day/period/room)
        let moveBack = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: ["en-3", "en-4"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(4)]),
            .init(day: 3, startPeriod: 3, room: nil, weekOffset: -3)
        ))
        let backResult = EditedTimetable(base: base, edits: [moveBack], monday: monday, unitCount: 12)
        assertTrue(backResult.pending.isEmpty, "expected no pending edits for backward move")
        let movedBack = backResult.occurrences.courseBlocks().first { $0.id.hasPrefix(moveBack.prefix) }!
        assertEqual(movedBack.weeks, [1], "week 4 shifted by -3 should land in week 1")
        assertEqual(movedBack.room, "教1-101", "nil room override should preserve original room")
    }

    static func testMultiWeekShiftForwardAndBackward() throws {
        let monday = makeMonday()
        let base = [
            lesson(id: "en-3", period: 3, weeks: [3, 4]),
            lesson(id: "en-4", period: 4, weeks: [3, 4])
        ]
        let source = TimetableEdit.Source(
            ids: ["en-3", "en-4"], name: "英语", courseKey: "EN",
            weeks: [.teachingWeek(3), .teachingWeek(4)]
        )

        let forward = TimetableEdit(change: .move(source, .init(day: 3, startPeriod: 3, room: nil, weekOffset: 1)))
        let forwardResult = EditedTimetable(base: base, edits: [forward], monday: monday, unitCount: 12)
        assertTrue(forwardResult.pending.isEmpty, "forward shift should not pend")
        assertTrue(forwardResult.occurrences.allSatisfy { $0.id.hasPrefix(forward.prefix) }, "original should be fully moved")
        let forwardBlocks = forwardResult.occurrences.courseBlocks()
        assertEqual(forwardBlocks.count, 1, "merged into 1 block")
        assertEqual(forwardBlocks[0].weeks, [4, 5], "weeks [3,4] shifted +1 -> [4,5]")
        let forwardConflicts = TimetableConflict.find(
            added: forwardBlocks.filter { $0.id.hasPrefix(forward.prefix) },
            among: forwardBlocks.filter { !$0.id.hasPrefix(forward.prefix) }
        )
        assertTrue(forwardConflicts.isEmpty, "shifting all contiguous weeks forward must not self-conflict")

        let backward = TimetableEdit(change: .move(source, .init(day: 3, startPeriod: 3, room: nil, weekOffset: -1)))
        let backwardResult = EditedTimetable(base: base, edits: [backward], monday: monday, unitCount: 12)
        assertTrue(backwardResult.pending.isEmpty, "backward shift should not pend")
        let backwardBlocks = backwardResult.occurrences.courseBlocks()
        assertEqual(backwardBlocks.count, 1, "merged into 1 block")
        assertEqual(backwardBlocks[0].weeks, [2, 3], "weeks [3,4] shifted -1 -> [2,3]")
    }

    static func testCrossWeekConflictDetection() throws {
        let monday = makeMonday()
        let base = [
            lesson(id: "en-3", period: 3, weeks: [3, 4]),
            lesson(id: "math-3", courseKey: "MATH", name: "高数", day: 5, period: 3, weeks: [4])
        ]

        // Conflict with another course in target week 4
        let moveToMath = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: ["en-3"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(3)]),
            .init(day: 5, startPeriod: 3, room: nil, weekOffset: 1)
        ))
        let res1 = EditedTimetable(base: base, edits: [moveToMath], monday: monday, unitCount: 12)
        let blocks1 = res1.occurrences.courseBlocks()
        let conflicts1 = TimetableConflict.find(
            added: blocks1.filter { $0.id.hasPrefix(moveToMath.prefix) },
            among: blocks1.filter { !$0.id.hasPrefix(moveToMath.prefix) }
        )
        assertEqual(conflicts1.count, 1, "should detect conflict in week 4")
        assertEqual(conflicts1[0].course.name, "高数", "conflicting course")
        assertEqual(conflicts1[0].weeks, [4], "conflict week should be target week 4")

        // Conflict with the same course's untouched occurrence in week 4
        let moveOntoSelf = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: ["en-3"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(3)]),
            .init(day: 3, startPeriod: 3, room: nil, weekOffset: 1)
        ))
        let res2 = EditedTimetable(base: base, edits: [moveOntoSelf], monday: monday, unitCount: 12)
        let blocks2 = res2.occurrences.courseBlocks()
        let conflicts2 = TimetableConflict.find(
            added: blocks2.filter { $0.id.hasPrefix(moveOntoSelf.prefix) },
            among: blocks2.filter { !$0.id.hasPrefix(moveOntoSelf.prefix) }
        )
        assertEqual(conflicts2.count, 1, "should detect overlap with untouched week 4 occurrence")
        assertEqual(conflicts2[0].weeks, [4], "overlap week")
    }

    static func testLegacyDestinationJSONDecoding() throws {
        let json = """
        {"day":4,"startPeriod":5,"room":"教3-201"}
        """
        let destination = try JSONDecoder().decode(TimetableEdit.Destination.self, from: Data(json.utf8))
        assertEqual(destination.day, 4, "legacy day")
        assertEqual(destination.startPeriod, 5, "legacy startPeriod")
        assertEqual(destination.room, "教3-201", "legacy room")
        assertEqual(destination.weekOffset, nil, "legacy weekOffset should be nil")
        assertEqual(destination.effectiveWeekOffset, 0, "effectiveWeekOffset defaults to 0")
    }

    static func testOutOfRangeTargetWeekMarkedPending() throws {
        let monday = makeMonday()
        let base = [lesson(id: "en-3", period: 3, weeks: [1, 30])]

        let tooLate = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: ["en-3"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(30)]),
            .init(day: 3, startPeriod: 3, room: nil, weekOffset: 1)
        ))
        let resLate = EditedTimetable(base: base, edits: [tooLate], monday: monday, unitCount: 12)
        assertEqual(resLate.pending[tooLate.id], [30], "week 31 should be pending")
        assertEqual(resLate.occurrences.first { $0.id == "en-3" }?.weeks, [1, 30], "original should stay intact")

        let tooEarly = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: ["en-3"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(1)]),
            .init(day: 3, startPeriod: 3, room: nil, weekOffset: -1)
        ))
        let resEarly = EditedTimetable(base: base, edits: [tooEarly], monday: monday, unitCount: 12)
        assertEqual(resEarly.pending[tooEarly.id], [1], "week 0 should be pending")
    }

    static func testChainedCrossWeekMovesAndRemoval() throws {
        let monday = makeMonday()
        let base = [lesson(id: "en-3", period: 3, weeks: [10])]
        let move1 = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: ["en-3"], name: "英语", courseKey: "EN", weeks: [.teachingWeek(10)]),
            .init(day: 5, startPeriod: 1, room: "A", weekOffset: 2)
        ))
        let after1 = EditedTimetable(base: base, edits: [move1], monday: monday, unitCount: 12)
        let movedBlock = after1.occurrences.courseBlocks().first!
        assertEqual(movedBlock.weeks, [12], "first move lands in week 12")

        let move2 = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: movedBlock.occurrenceIDs, name: "英语", courseKey: "EN", weeks: [.teachingWeek(12)]),
            .init(day: 2, startPeriod: 7, room: "B", weekOffset: -1)
        ))
        let after2 = EditedTimetable(base: base, edits: [move1, move2], monday: monday, unitCount: 12)
        assertTrue(after2.pending.isEmpty, "chained move should succeed")
        let movedBlock2 = after2.occurrences.courseBlocks().first!
        assertEqual(movedBlock2.weeks, [11], "second move lands in week 11")
        assertEqual(movedBlock2.day, 2, "second move day")
        assertEqual(movedBlock2.room, "B", "second move room")

        let remove = TimetableEdit(change: .remove(
            TimetableEdit.Source(ids: movedBlock2.occurrenceIDs, name: "英语", courseKey: "EN", weeks: [.teachingWeek(11)])
        ))
        let after3 = EditedTimetable(base: base, edits: [move1, move2, remove], monday: monday, unitCount: 12)
        assertTrue(after3.occurrences.isEmpty, "removed moved occurrence leaves empty timetable")
    }

    static func testFixedDateCrossWeekMoveFollowsCalibration() throws {
        let monday = makeMonday()
        let dateWeek2Wed = TimetableDates.date(week: 2, day: 3, monday: monday)
        let add = TimetableEdit(change: .add(ManualCourse(
            name: "实验", teacher: "", room: "实验室", days: [3],
            startPeriod: 3, endPeriod: 4, range: .dates(dateWeek2Wed, dateWeek2Wed)
        )))
        let afterAdd = EditedTimetable(base: [], edits: [add], monday: monday, unitCount: 12)
        let addedBlock = afterAdd.occurrences.courseBlocks().first!
        assertEqual(addedBlock.weeks, [2], "added on week 2")

        let move = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: addedBlock.occurrenceIDs, name: "实验", courseKey: addedBlock.courseKey,
                                 weeks: [.date(dateWeek2Wed)]),
            .init(day: 5, startPeriod: 5, room: nil, weekOffset: 1)
        ))
        let moved = EditedTimetable(base: [], edits: [add, move], monday: monday, unitCount: 12)
        assertEqual(moved.occurrences.courseBlocks().first?.weeks, [3], "moved to week 3")

        // Recalibrate monday forward by 1 week -> fixed date becomes week 1, target becomes week 2
        let shiftedMonday = TimetableDates.date(week: 2, day: 1, monday: monday)
        let recalibrated = EditedTimetable(base: [], edits: [add, move], monday: shiftedMonday, unitCount: 12)
        assertTrue(recalibrated.pending.isEmpty, "recalibrated fixed-date move should remain valid")
        assertEqual(recalibrated.occurrences.courseBlocks().first?.weeks, [2], "target shifts alongside calibration")
    }

    static func testManualCourseDiscreteWeekList() throws {
        let monday = makeMonday()
        let course = ManualCourse(
            name: "单周实验",
            teacher: "王老师",
            room: "实验楼201",
            days: [2],
            startPeriod: 5,
            endPeriod: 6,
            range: .weekList([1, 3, 5, 7, 11])
        )
        let edit = TimetableEdit(change: .add(course))
        let encoded = try JSONEncoder().encode(edit)
        let decoded = try JSONDecoder().decode(TimetableEdit.self, from: encoded)
        let edited = EditedTimetable(base: [], edits: [decoded], monday: monday, unitCount: 12)
        let blocks = edited.occurrences.courseBlocks()
        assertEqual(blocks.count, 1, "discrete weekList creates single merged block")
        assertEqual(blocks[0].weeks, [1, 3, 5, 7, 11], "discrete weeks preserved after JSON round-trip")
    }

    static func testRelatedCourseBlocksMatching() throws {
        let base = [
            lesson(id: "en-mon-1", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 1, weeks: [1, 2, 3]),
            lesson(id: "en-mon-2", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 2, weeks: [1, 2, 3]),
            lesson(id: "en-wed-3", courseKey: "EN01", name: "大学英语", room: "教1-102", day: 3, period: 3, weeks: [1, 2]),
            lesson(id: "en-wed-4", courseKey: "EN01", name: "大学英语", room: "教1-102", day: 3, period: 4, weeks: [1, 2]),
            lesson(id: "math-1", courseKey: "MATH01", name: "高等数学", room: "教2-101", day: 2, period: 1, weeks: [1, 2]),
            lesson(id: "blank-a", courseKey: "  ", name: "体育", room: "操场", day: 4, period: 5, weeks: [1, 2]),
            lesson(id: "blank-b", courseKey: "", name: "体育", room: "体育馆", day: 5, period: 7, weeks: [1, 2])
        ]
        let blocks = base.courseBlocks()
        let monBlock = blocks.first { $0.courseKey == "EN01" && $0.day == 1 }!
        let relatedEN = monBlock.relatedCourseBlocks(in: blocks)
        assertEqual(relatedEN.count, 2, "same courseKey should match both slots")
        assertEqual(relatedEN.map(\.day), [1, 3], "related blocks should be sorted by day/period")

        let blankBlock = blocks.first { $0.name == "体育" && $0.day == 4 }!
        let relatedPE = blankBlock.relatedCourseBlocks(in: blocks)
        assertEqual(relatedPE.count, 2, "blank courseKey should fall back to trimmed name match")
        assertEqual(relatedPE.map(\.day), [4, 5], "fallback matched blocks sorted by day/period")

        let mathBlock = blocks.first { $0.courseKey == "MATH01" }!
        let relatedMath = mathBlock.relatedCourseBlocks(in: blocks)
        assertEqual(relatedMath.count, 1, "unrelated course should only contain itself")
        assertEqual(relatedMath[0].id, mathBlock.id, "self included")
    }

    static func testBatchMoveSameWeekMultipleSlotsRoomOnly() throws {
        let monday = makeMonday()
        let base = [
            lesson(id: "en-mon-1", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 1, weeks: [1, 2, 3]),
            lesson(id: "en-mon-2", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 2, weeks: [1, 2, 3]),
            lesson(id: "en-wed-3", courseKey: "EN01", name: "大学英语", room: "教1-102", day: 3, period: 3, weeks: [1, 2, 3]),
            lesson(id: "en-wed-4", courseKey: "EN01", name: "大学英语", room: "教1-102", day: 3, period: 4, weeks: [1, 2, 3])
        ]
        let blocks = base.courseBlocks()
        let edits = TimetableEdit.makeBatchMove(
            blocks: blocks,
            selectedWeeks: [2],
            spec: .init(roomOverride: "教3-501", weekOffset: 0),
            monday: monday
        )
        assertEqual(edits.count, 2, "expected 2 edits for 2 slots")
        let result = EditedTimetable(base: base, edits: edits, monday: monday, unitCount: 12)
        assertTrue(result.pending.isEmpty, "no pending edits")

        let updatedBlocks = result.occurrences.courseBlocks()
        let monWeek2 = updatedBlocks.first { $0.day == 1 && $0.weeks == [2] }!
        assertEqual(monWeek2.startPeriod, 1, "monday startPeriod preserved")
        assertEqual(monWeek2.endPeriod, 2, "monday endPeriod preserved")
        assertEqual(monWeek2.room, "教3-501", "monday week 2 room updated")

        let wedWeek2 = updatedBlocks.first { $0.day == 3 && $0.weeks == [2] }!
        assertEqual(wedWeek2.startPeriod, 3, "wednesday startPeriod preserved")
        assertEqual(wedWeek2.endPeriod, 4, "wednesday endPeriod preserved")
        assertEqual(wedWeek2.room, "教3-501", "wednesday week 2 room updated")

        let monUntouched = updatedBlocks.first { $0.day == 1 && $0.room == "教1-101" }!
        assertEqual(monUntouched.weeks, [1, 3], "unselected weeks untouched for monday")
        let wedUntouched = updatedBlocks.first { $0.day == 3 && $0.room == "教1-102" }!
        assertEqual(wedUntouched.weeks, [1, 3], "unselected weeks untouched for wednesday")
    }

    static func testBatchMoveSameWeekMultipleSlotsCrossWeekAndPeriod() throws {
        let monday = makeMonday()
        let base = [
            lesson(id: "en-mon-1", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 1, weeks: [3]),
            lesson(id: "en-mon-2", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 2, weeks: [3]),
            lesson(id: "en-wed-3", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 3, period: 3, weeks: [3]),
            lesson(id: "en-wed-4", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 3, period: 4, weeks: [3]),
            lesson(id: "phy-wed-5", courseKey: "PHY", name: "大学物理", room: "教2-202", day: 3, period: 5, weeks: [4])
        ]
        let enBlocks = base.courseBlocks().filter { $0.courseKey == "EN01" }
        let edits = TimetableEdit.makeBatchMove(
            blocks: enBlocks,
            selectedWeeks: [3],
            spec: .init(targetStartPeriod: 5, roomOverride: nil, weekOffset: 1),
            monday: monday
        )
        assertEqual(edits.count, 2, "expected 2 move edits")
        let result = EditedTimetable(base: base, edits: edits, monday: monday, unitCount: 12)
        assertTrue(result.pending.isEmpty, "no pending edits")

        let prefixes = edits.map(\.prefix)
        let allBlocks = result.occurrences.courseBlocks()
        let added = allBlocks.filter { block in prefixes.contains { block.id.hasPrefix($0) } }
        let others = allBlocks.filter { block in !prefixes.contains { block.id.hasPrefix($0) } }

        assertEqual(added.count, 2, "both slots moved")
        assertTrue(added.allSatisfy { $0.weeks == [4] && $0.startPeriod == 5 && $0.endPeriod == 6 }, "both shifted +1 week and to period 5-6")
        assertEqual(added.map(\.day), [1, 3], "original weekdays preserved")

        let conflicts = TimetableConflict.find(added: added, among: others)
        assertEqual(conflicts.count, 1, "should detect conflict with physics in week 4")
        assertEqual(conflicts[0].course.name, "大学物理", "conflict course name")
        assertEqual(conflicts[0].weeks, [4], "conflict week")
    }

    static func testBatchRemoveSameWeekMultipleSlotsWithPartialWeekOverlap() throws {
        let monday = makeMonday()
        let base = [
            lesson(id: "en-mon-1", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 1, weeks: [1, 2]),
            lesson(id: "en-mon-2", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 1, period: 2, weeks: [1, 2]),
            lesson(id: "en-wed-3", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 3, period: 3, weeks: [2, 3]),
            lesson(id: "en-wed-4", courseKey: "EN01", name: "大学英语", room: "教1-101", day: 3, period: 4, weeks: [2, 3])
        ]
        let blocks = base.courseBlocks()
        let edits = TimetableEdit.makeBatchRemove(
            blocks: blocks,
            selectedWeeks: [1, 2],
            monday: monday
        )
        assertEqual(edits.count, 2, "both slots have overlapping weeks with [1, 2]")
        let result = EditedTimetable(base: base, edits: edits, monday: monday, unitCount: 12)
        assertTrue(result.pending.isEmpty, "partial week overlap should not produce pending edits")

        let remaining = result.occurrences.courseBlocks()
        assertEqual(remaining.count, 1, "only wednesday week 3 should remain")
        assertEqual(remaining[0].day, 3, "remaining day is wednesday")
        assertEqual(remaining[0].weeks, [3], "remaining week is [3]")
    }

    static func testCustomTimeAddMoveAndClear() throws {
        let monday = makeMonday()
        let schedule = PeriodScheduleConfig.xatuDefault
        let addCourse = ManualCourse(
            name: "雅思口语",
            teacher: "外教",
            room: "小寨校区302",
            days: [6],
            startPeriod: 5,
            endPeriod: 6,
            range: .weeks(2, 4),
            customStartTime: "13:30",
            customEndTime: "15:30"
        )
        let batchID = UUID()
        let add = TimetableEdit(change: .add(addCourse), batchID: batchID, batchTitle: "AI 批量导入")
        let encoded = try JSONEncoder().encode([add])
        let decoded = try JSONDecoder().decode([TimetableEdit].self, from: encoded)
        assertEqual(decoded[0].batchID, batchID, "batchID preserved after JSON round-trip")

        let afterAdd = EditedTimetable(base: [], edits: decoded, monday: monday, unitCount: 12)
        let addedBlock = afterAdd.occurrences.courseBlocks().first!
        assertEqual(addedBlock.customStartTime, "13:30", "customStartTime preserved")
        assertEqual(addedBlock.customEndTime, "15:30", "customEndTime preserved")
        assertEqual(addedBlock.displayTimeText, "13:30-15:30", "displayTimeText prefers custom range")
        assertEqual(schedule.startMinutes(of: addedBlock), 13 * 60 + 30, "startMinutes uses custom time")
        assertEqual(schedule.endMinutes(of: addedBlock), 15 * 60 + 30, "endMinutes uses custom time")

        // Move week 3 to a new custom time
        let moveCustom = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: addedBlock.occurrenceIDs, name: "雅思口语", courseKey: addedBlock.courseKey, weeks: [.teachingWeek(3)]),
            .init(day: 6, startPeriod: 9, room: nil, weekOffset: 0, customStartTime: "19:00", customEndTime: "21:00")
        ))
        let afterMove = EditedTimetable(base: [], edits: [add, moveCustom], monday: monday, unitCount: 12)
        let movedBlock = afterMove.occurrences.courseBlocks().first { $0.id.hasPrefix(moveCustom.prefix) }!
        assertEqual(movedBlock.customStartTime, "19:00", "moved customStartTime")
        assertEqual(movedBlock.customEndTime, "21:00", "moved customEndTime")

        // Clear custom time back to school periods
        let clearCustom = TimetableEdit(change: .move(
            TimetableEdit.Source(ids: movedBlock.occurrenceIDs, name: "雅思口语", courseKey: movedBlock.courseKey, weeks: [.teachingWeek(3)]),
            .init(day: 6, startPeriod: 9, room: nil, weekOffset: 0, customStartTime: "", customEndTime: "")
        ))
        let afterClear = EditedTimetable(base: [], edits: [add, moveCustom, clearCustom], monday: monday, unitCount: 12)
        let clearedBlock = afterClear.occurrences.courseBlocks().first { $0.id.hasPrefix(clearCustom.prefix) }!
        assertTrue(!clearedBlock.hasCustomTime, "empty customStartTime clears custom time")
        assertEqual(clearedBlock.displayTimeText, clearedBlock.periodText, "displayTimeText falls back to periodText")
    }

    static func testManualCourseDateListAndCalibration() throws {
        let monday = makeMonday() // 2026-09-07 (Mon, week 1)
        let w2Wed = TimetableDates.date(week: 2, day: 3, monday: monday)
        let w4Wed = TimetableDates.date(week: 4, day: 3, monday: monday)
        let w3Sat = TimetableDates.date(week: 3, day: 6, monday: monday)

        let course = ManualCourse(
            name: "机构实验课",
            teacher: "",
            room: "校外中心",
            days: [3, 6],
            startPeriod: 5,
            endPeriod: 6,
            range: .dateList([w2Wed, w4Wed, w3Sat]),
            customStartTime: "13:30",
            customEndTime: "15:30"
        )
        assertTrue(course.usesDates, "dateList uses fixed dates")
        assertEqual(course.weeks(for: 3, monday: monday), [2, 4], "wednesday dates resolve to weeks 2 and 4")
        assertEqual(course.weeks(for: 6, monday: monday), [3], "saturday date resolves to week 3")

        // Shift monday forward by 1 week
        let shiftedMonday = TimetableDates.date(week: 2, day: 1, monday: monday)
        assertEqual(course.weeks(for: 3, monday: shiftedMonday), [1, 3], "dateList follows monday calibration")
    }

    static func testMinuteLevelConflictDetection() throws {
        let schedule = PeriodScheduleConfig.xatuDefault
        let morningCourse = lesson(id: "m1", courseKey: "M1", name: "上午课", day: 1, period: 4, weeks: [2]).withCustom(nil, nil)
        let afternoonCourse = lesson(id: "a1", courseKey: "A1", name: "下午课", day: 1, period: 5, weeks: [2]).withCustom(nil, nil)
        let lunchCourse = CourseOccurrence(
            id: "l1", courseKey: "L1", name: "午间口语", teacher: "", room: "",
            day: 1, period: 4, weeks: [2], isRemote: false, isPlaceholder: false,
            customStartTime: "12:15", customEndTime: "13:45"
        )
        let overlapCourse = CourseOccurrence(
            id: "o1", courseKey: "O1", name: "跨午休课", teacher: "", room: "",
            day: 1, period: 5, weeks: [2], isRemote: false, isPlaceholder: false,
            customStartTime: "13:30", customEndTime: "15:30"
        )

        let baseBlocks = [morningCourse, afternoonCourse].courseBlocks()
        let lunchConflicts = TimetableConflict.find(added: [lunchCourse].courseBlocks(), among: baseBlocks, periodSchedule: schedule)
        assertEqual(lunchConflicts.count, 0, "12:15-13:45 must not conflict with period 4 (11:10-12:00) or period 5 (14:00-14:45)")

        let overlapConflicts = TimetableConflict.find(added: [overlapCourse].courseBlocks(), among: baseBlocks, periodSchedule: schedule)
        assertEqual(overlapConflicts.count, 1, "13:30-15:30 must conflict with period 5 (14:00-14:45)")
        assertEqual(overlapConflicts[0].course.name, "下午课", "conflicting course name")
    }
}

private extension CourseOccurrence {
    func withCustom(_ start: String?, _ end: String?) -> CourseOccurrence {
        var copy = self
        copy.customStartTime = start
        copy.customEndTime = end
        return copy
    }
}
