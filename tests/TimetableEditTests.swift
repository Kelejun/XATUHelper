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
}
