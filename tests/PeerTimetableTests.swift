import Foundation

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

private func makeCourse(
    id: String,
    key: String,
    name: String,
    teacher: String = "张老师",
    room: String = "教1-201(120人)",
    day: Int,
    periods: [Int],
    weeks: [Int],
    isRemote: Bool = false,
    isPlaceholder: Bool = false
) -> [CourseOccurrence] {
    periods.map { period in
        CourseOccurrence(
            id: "\(id)-\(period)",
            courseKey: key,
            name: name,
            teacher: teacher,
            room: room,
            day: day,
            period: period,
            weeks: weeks,
            isRemote: isRemote,
            isPlaceholder: isPlaceholder
        )
    }
}

@main
enum PeerTimetableTests {
    static func main() throws {
        // 1. RFC 9285 Base45 标准向量测试
        do {
    expect(Base45.encode(Data("AB".utf8)) == "BB8", "Base45 RFC vector AB -> BB8")
    expect(Base45.encode(Data("Hello!!".utf8)) == "%69 VD92EX0", "Base45 RFC vector Hello!!")
    expect(Base45.encode(Data("base-45".utf8)) == "UJCLQE7W581", "Base45 RFC vector base-45")
    expect(Base45.decode("QED8WEX0") == Data("ietf!".utf8), "Base45 RFC vector decode ietf!")
    expect(Base45.decode("A") == nil, "Base45 rejects length % 3 == 1")
    expect(Base45.decode("ZZZ") == nil, "Base45 rejects > 65535 overflow")
    expect(Base45.decode("abc") == nil, "Base45 rejects lowercase non-alphabet")
}

// 2. 完整课表与仅忙闲课表往返编解码（含线上课过滤、教室去括号、教师精简与 QR 字符集校验）
do {
    let occurrences =
        makeCourse(id: "c1", key: "k1", name: "高等数学", teacher: "张老师", room: "教1-201(120人)", day: 1, periods: [1, 2], weeks: Array(1...16)) +
        makeCourse(id: "c2", key: "k1", name: "高等数学", teacher: "张老师", room: "教1-201(120人)", day: 3, periods: [3, 4], weeks: Array(1...16)) +
        makeCourse(id: "c3", key: "k2", name: "数据结构", teacher: "李老师", room: "教3-109", day: 2, periods: [5, 6], weeks: [1, 3, 5, 7, 9]) +
        makeCourse(id: "c4", key: "k3", name: "线上选修", teacher: "网课", room: "线上教室", day: 5, periods: [9, 10], weeks: [1, 2], isRemote: true) +
        makeCourse(id: "c5", key: "k4", name: "实践占位", teacher: "", room: "供选课参考", day: 6, periods: [1, 2], weeks: [1], isPlaceholder: true)

    let encodedFull = try TimetableShareCodec.encode(
        memberID: "ab12cd34",
        nickname: "小明",
        semesterID: "2026-2027-1",
        semesterName: "2026-2027学年1学期",
        occurrences: occurrences,
        mode: .full,
        includeTeachers: true
    )

    let qrAlphanumeric = Set("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:")
    expect(encodedFull.text.hasPrefix(TimetableShareCodec.prefix), "encoded string has XATUNE1: prefix")
    expect(encodedFull.text.allSatisfy { qrAlphanumeric.contains($0) }, "all chars fall in QR Alphanumeric set")
    expect(!encodedFull.isDenseForQR, "regular schedule is well under dense QR threshold")

    let decodedFull = try TimetableShareCodec.decode(encodedFull.text)
    expect(decodedFull.memberID == "ab12cd34", "memberID round-trips")
    expect(decodedFull.nickname == "小明", "nickname round-trips")
    expect(decodedFull.semesterID == "2026-2027-1", "semesterID round-trips")
    expect(decodedFull.mode == .full, "full mode round-trips")
    let decodedBlocks = decodedFull.occurrences.courseBlocks()
    expect(decodedBlocks.count == 3, "remote/placeholder excluded, 3 real blocks preserved")
    let mathBlock = decodedBlocks.first { $0.day == 1 && $0.startPeriod == 1 }
    expect(mathBlock?.room == "教1-201", "room normalized to shortRoom")
    expect(mathBlock?.teacher == "张老师", "teacher preserved in full mode")
    expect(mathBlock?.weeks == Array(1...16), "weeks bitmask round-trips accurately")

        // 按项开关：仅共享教室（关闭课程名与教师）
        let encodedRoomOnly = try TimetableShareCodec.encode(
            memberID: "ab12cd34",
            nickname: "小明",
            semesterID: "2026-2027-1",
            semesterName: "2026-2027学年1学期",
            occurrences: occurrences,
            options: .init(includeCourseName: false, includeRoom: true, includeTeacher: false)
        )
        let decodedRoomOnly = try TimetableShareCodec.decode(encodedRoomOnly.text)
        expect(decodedRoomOnly.mode == .full, "partial field selection uses dictionary payload")
        expect(decodedRoomOnly.occurrences.allSatisfy { $0.name == "有课" && $0.teacher.isEmpty && !$0.room.isEmpty },
               "room-only option hides course name and teacher while keeping room")
        expect(PeerTimetable.describeContent(mode: decodedRoomOnly.mode, occurrences: decodedRoomOnly.occurrences) == "含教室",
               "content summary reflects room-only payload")

        // 按项开关：仅共享课程名与教室（关闭教师）
        let encodedNoTeacher = try TimetableShareCodec.encode(
            memberID: "ab12cd34",
            nickname: "小明",
            semesterID: "2026-2027-1",
            semesterName: "2026-2027学年1学期",
            occurrences: occurrences,
            options: .init(includeCourseName: true, includeRoom: true, includeTeacher: false)
        )
        let decodedNoTeacher = try TimetableShareCodec.decode(encodedNoTeacher.text)
        expect(decodedNoTeacher.occurrences.allSatisfy { $0.teacher.isEmpty && !$0.room.isEmpty && $0.name != "有课" },
               "includeTeacher=false omits teachers while keeping name and room")

        // 按项开关：三项全关自动走紧凑仅忙闲模式
        let encodedBusy = try TimetableShareCodec.encode(
            memberID: "ab12cd34",
            nickname: "小明",
            semesterID: "2026-2027-1",
            semesterName: "2026-2027学年1学期",
            occurrences: occurrences,
            options: .busyOnly
        )
    expect(encodedBusy.characterCount < encodedFull.characterCount, "busyOnly payload is smaller than full payload")
    let decodedBusy = try TimetableShareCodec.decode(encodedBusy.text)
    expect(decodedBusy.mode == .busyOnly, "busyOnly mode round-trips")
    expect(decodedBusy.occurrences.allSatisfy { $0.name == "有课" && $0.room.isEmpty && $0.teacher.isEmpty },
           "busyOnly hides course name, room, and teacher")
}

// 3. 非法二维码错误处理
do {
    var threwNotXATune = false
    do {
        _ = try TimetableShareCodec.decode("https://example.com/qr")
    } catch let error as TimetableShareCodec.ShareError {
        threwNotXATune = (error == .notXATuneCode)
    }
    expect(threwNotXATune, "non-XATune QR throws notXATuneCode")

    var threwInvalid = false
    do {
        _ = try TimetableShareCodec.decode("XATUNE1:!!!")
    } catch let error as TimetableShareCodec.ShareError {
        threwInvalid = (error == .invalidEncoding)
    }
    expect(threwInvalid, "bad Base45 throws invalidEncoding")
}

// 4. 双人同屏布局：交错重叠自动左右 50% 分栏，不重叠独占整列
do {
    let p1 = TimetableParticipant(
        id: TimetableMemberID.selfID,
        name: "我",
        badge: "我",
        colorIndex: 0,
        isSelf: true,
        mode: .full,
        blocks: (
            makeCourse(id: "a1", key: "k1", name: "高数", day: 1, periods: [1, 2], weeks: [1]) +
            makeCourse(id: "a2", key: "k2", name: "英语", day: 2, periods: [3, 4], weeks: [1])
        ).courseBlocks()
    )
    let p2 = TimetableParticipant(
        id: "peer-1",
        name: "小明",
        badge: "明",
        colorIndex: 1,
        isSelf: false,
        mode: .full,
        blocks: (
            makeCourse(id: "b1", key: "k3", name: "物理", day: 1, periods: [2, 3], weeks: [1]) +
            makeCourse(id: "b2", key: "k4", name: "体育", day: 2, periods: [5, 6], weeks: [1])
        ).courseBlocks()
    )

    let items = MultiTimetablePlanner.dualLayoutItems(first: p1, second: p2, dayCount: 5)
    let mon1 = items.first { $0.day == 1 && $0.participant.id == TimetableMemberID.selfID }
    let mon2 = items.first { $0.day == 1 && $0.participant.id == "peer-1" }
    expect(mon1?.columnCount == 2 && mon1?.columnIndex == 0, "staggered overlap puts first participant on left column")
    expect(mon2?.columnCount == 2 && mon2?.columnIndex == 1, "staggered overlap puts second participant on right column")

    let tue1 = items.first { $0.day == 2 && $0.participant.id == TimetableMemberID.selfID }
    let tue2 = items.first { $0.day == 2 && $0.participant.id == "peer-1" }
    expect(tue1?.columnCount == 1 && tue2?.columnCount == 1, "non-overlapping blocks span full day column")
}

// 5. 多人（≥3 人）连续忙闲合并与共同空课计算
do {
    let p1 = TimetableParticipant(
        id: TimetableMemberID.selfID, name: "我", badge: "我", colorIndex: 0, isSelf: true, mode: .full,
        blocks: makeCourse(id: "g1", key: "k1", name: "高数", day: 1, periods: [1, 2], weeks: [1]).courseBlocks()
    )
    let p2 = TimetableParticipant(
        id: "p2", name: "小明", badge: "明", colorIndex: 1, isSelf: false, mode: .full,
        blocks: makeCourse(id: "g2", key: "k2", name: "大物", day: 1, periods: [1, 2], weeks: [1]).courseBlocks()
    )
    let p3 = TimetableParticipant(
        id: "p3", name: "小红", badge: "红", colorIndex: 2, isSelf: false, mode: .busyOnly,
        blocks: makeCourse(id: "g3", key: "k3", name: "有课", day: 1, periods: [5, 6], weeks: [1]).courseBlocks()
    )

    let runs = MultiTimetablePlanner.groupGridRuns(participants: [p1, p2, p3], dayCount: 1, periodCount: 8)
    // 周一：1-2节(我+明忙)，3-4节(全员空)，5-6节(红忙)，7-8节(全员空)
    expect(runs.count == 4, "monday merges into 4 contiguous state runs")
    expect(runs[0].startPeriod == 1 && runs[0].endPeriod == 2 && runs[0].busyEntries.count == 2, "periods 1-2 have 2 busy")
    expect(runs[1].startPeriod == 3 && runs[1].endPeriod == 4 && runs[1].isAllFree, "periods 3-4 are all free")
    expect(runs[2].startPeriod == 5 && runs[2].endPeriod == 6 && runs[2].busyEntries.count == 1, "periods 5-6 have 1 busy")
    expect(runs[3].startPeriod == 7 && runs[3].endPeriod == 8 && runs[3].isAllFree, "periods 7-8 are all free")

    let freeSlots = MultiTimetablePlanner.commonFreeSlots(participants: [p1, p2, p3], dayCount: 1, periodCount: 8)
    expect(freeSlots.count == 2, "2 merged common free slots on monday")
    expect(freeSlots[0].periodText == "第 3-4 节" && freeSlots[1].periodText == "第 7-8 节", "free slot labels match")

    let summary = MultiTimetablePlanner.formatCommonFreeSummary(
        week: 5,
        semesterName: "2026-2027学年1学期",
        participantNames: ["我", "小明", "小红"],
        slots: freeSlots
    )
    expect(summary.contains("周一：第 3-4 节、第 7-8 节"), "summary text formats merged day slots")
}

// 6. 手动外校课表：增删改、同名课程复用 courseKey、周次偏移对齐与冲突检测
do {
    var external = PeerTimetable(
        id: "manual-11223344",
        nickname: "小李",
        semesterID: "2026-2027-1",
        semesterName: "2026-2027学年1学期",
        mode: .full,
        colorIndex: 3,
        importedAt: Date(),
        occurrences: [],
        isManual: true,
        schoolName: "外校大学",
        weekOffset: 1
    )
    expect(external.isManualPeer, "manual flag detected")
    external.addManualCourse(
        name: "线性代数", teacher: "赵老师", room: "A楼-301",
        day: 1, startPeriod: 1, endPeriod: 2, weeks: [2, 3, 4]
    )
    external.addManualCourse(
        name: "线性代数", teacher: "赵老师", room: "A楼-301",
        day: 3, startPeriod: 3, endPeriod: 4, weeks: [2, 3, 4]
    )
    expect(external.allCourseBlocks.count == 2, "two distinct manual course blocks created")
    let keys = Set(external.occurrences.map(\.courseKey))
    expect(keys.count == 1, "same-name manual courses reuse identical courseKey")

    // 外校比本校早 1 周（weekOffset = +1）：查看本校第 1 周时应显示对方第 2 周课程
    expect(external.blocks(in: 1).count == 2, "weekOffset +1 maps local week 1 to peer week 2")
    expect(external.blocks(in: 4).isEmpty, "weekOffset +1 maps local week 4 to peer week 5 (no class)")

    // 冲突检测
    let conflicts = external.conflictingBlocks(day: 1, startPeriod: 2, endPeriod: 3, weeks: [3])
    expect(conflicts.count == 1 && conflicts[0].name == "线性代数", "conflict detection finds overlapping block")

    // 编辑替换
    let monBlock = external.allCourseBlocks.first { $0.day == 1 }!
    external.updateManualCourse(
        replacingOccurrenceIDs: monBlock.occurrenceIDs,
        name: "概率论", teacher: "孙老师", room: "B楼-102",
        day: 2, startPeriod: 5, endPeriod: 6, weeks: [5, 6]
    )
    expect(external.blocks(in: 4).count == 1 && external.blocks(in: 4)[0].name == "概率论",
           "updated manual course replaces old block and applies offset")

    // 删除
    let updatedBlock = external.allCourseBlocks.first { $0.name == "概率论" }!
    external.removeManualCourse(occurrenceIDs: updatedBlock.occurrenceIDs)
    expect(external.allCourseBlocks.count == 1 && external.allCourseBlocks[0].day == 3,
           "removing manual course leaves remaining blocks intact")
}

// 7. 跨校二维码携带 weekOneMonday / schoolName、16 节支持、旧版兼容与周次自动对齐
do {
    let extCourses = makeCourse(id: "p15", key: "kp15", name: "晚间实验", teacher: "陈老师", room: "实验楼402", day: 4, periods: [13, 14, 15, 16], weeks: [1, 2, 3])
    let customSchedule = PeriodScheduleConfig.standaloneDefault.resized(to: 16)
    let encodedWithMeta = try TimetableShareCodec.encode(
        memberID: "ext12345",
        nickname: "松田同学",
        semesterID: "2026-2027-1",
        semesterName: "2026-2027-1",
        occurrences: extCourses,
        options: .full,
        weekOneMonday: "2026-09-02",
        schoolName: "  广州松田职业学院  ",
        periodSchedule: customSchedule
    )
    let decodedWithMeta = try TimetableShareCodec.decode(encodedWithMeta.text)
    expect(decodedWithMeta.version == 2, "1.2.0+ QR code encodes as v2")
    expect(decodedWithMeta.weekOneMonday == "2026-08-31", "mid-week weekOneMonday normalizes to Monday 2026-08-31")
    expect(decodedWithMeta.schoolName == "广州松田职业学院", "schoolName round-trips trimmed")
    expect(decodedWithMeta.periodSchedule?.periodCount == 16, "v2 QR code round-trips 16-period schedule")
    expect(decodedWithMeta.periodSchedule?.slots.first?.start == "08:00", "v2 QR code preserves period start time")
    expect(decodedWithMeta.periodSchedule?.allowsJiaoSanEarly == false, "external school schedule does not enable JiaoSan early")
    let decodedBlocks = decodedWithMeta.occurrences.courseBlocks()
    expect(decodedBlocks.count == 1 && decodedBlocks[0].startPeriod == 13 && decodedBlocks[0].endPeriod == 16,
           "periods 13-16 round-trip in QR codec")

    let xatuEncoded = try TimetableShareCodec.encode(
        memberID: "xatu0001",
        nickname: "本校同学",
        semesterID: "2026-2027-1",
        semesterName: "2026-2027-1",
        occurrences: makeCourse(id: "x1", key: "kx1", name: "高等数学", teacher: "张老师", room: "教3-201", day: 1, periods: [1, 2], weeks: [1, 2, 3]),
        options: .full,
        weekOneMonday: "2026-08-31",
        schoolName: "西安工业大学",
        periodSchedule: .xatuDefault
    )
    let xatuDecoded = try TimetableShareCodec.decode(xatuEncoded.text)
    expect(xatuDecoded.version == 2, "campus QR code also encodes as v2")
    expect(xatuDecoded.schoolName == "西安工业大学", "campus QR code includes schoolName")
    expect(xatuDecoded.weekOneMonday == "2026-08-31", "campus QR code includes weekOneMonday")
    expect(xatuDecoded.periodSchedule?.periodCount == 12, "campus QR code includes 12-period schedule")
    expect(xatuDecoded.periodSchedule?.allowsJiaoSanEarly == true, "campus schedule enables JiaoSan early")

    let legacyJson = #"{"v":1,"id":"legacy01","n":"旧版同学","sid":"2026-2027-1","sn":"2026秋","m":1,"b":[[1,1,2,3]]}"#
    let legacyCode = TimetableShareCodec.prefix + Base45.encode(TimetableShareCodec.rawDeflate(Data(legacyJson.utf8))!)
    let decodedLegacy = try TimetableShareCodec.decode(legacyCode)
    expect(decodedLegacy.version == 1, "legacy v1 payload still decodes cleanly")
    expect(decodedLegacy.weekOneMonday == nil && decodedLegacy.schoolName == nil && decodedLegacy.periodSchedule == nil,
           "legacy v1 payload decodes with nil weekOneMonday, schoolName, and periodSchedule")

    let futureJson = #"{"v":3,"id":"future01","n":"未来同学","sid":"2026-2027-1","sn":"2026秋","m":1,"b":[[1,1,2,3]]}"#
    let futureCode = TimetableShareCodec.prefix + Base45.encode(TimetableShareCodec.rawDeflate(Data(futureJson.utf8))!)
    do {
        _ = try TimetableShareCodec.decode(futureCode)
        expect(false, "v3 QR code should throw unsupportedVersion")
    } catch let error as TimetableShareCodec.ShareError {
        expect(error == .unsupportedVersion(3), "v3 QR code throws unsupportedVersion(3)")
    }

    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "2026-09-07") == 0, "same monday -> offset 0")
    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "2026-08-31") == 1, "peer started 1w earlier -> +1")
    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "2026-09-21") == -2, "peer started 2w later -> -2")
    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "2026-07-27") == 6, "+6 weeks boundary preserved")
    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "2026-10-19") == -6, "-6 weeks boundary preserved")
    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "2026-07-20") == nil, ">6 weeks gap returns nil")
    expect(PeerTimetable.alignedWeekOffset(localWeekOneMonday: "2026-09-07", peerWeekOneMonday: "invalid") == nil, "invalid date returns nil")
}

        print("PASS: PeerTimetableTests")
    }
}
