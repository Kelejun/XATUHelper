import Foundation

struct ReminderPreviewData {
    struct Exam {
        let name: String
        let detail: String
        let startMinutes: Int?
        let simulated: Bool
        var leadDetail: String? = nil
    }
    struct DeadlineInput: Equatable {
        let title: String
        let kindLabel: String
        let courseName: String
        let deadline: Date
        let location: String
        let remainingTaskLabel: String?
    }
    struct EventInput: Equatable {
        let title: String
        let startDate: Date
        let isAllDay: Bool
        let location: String
    }
    struct Deadline {
        let title: String
        let kindLabel: String
        let courseName: String
        let deadlineMinutes: Int
        let location: String
        let remainingTaskLabel: String?
        let simulated: Bool
    }
    struct ScheduleEvent {
        let title: String
        let startMinutes: Int
        let isAllDay: Bool
        let location: String
        let simulated: Bool
    }
    let before: WatchSnapshot.Lesson?
    let beforeSimulated: Bool
    let preparation: CourseActivitySlot?
    let between: CourseActivitySlot?
    let during: CourseActivitySlot?
    let exam: Exam?
    let examActivity: WatchSnapshot.Exam?
    let deadline: Deadline?
    let scheduleEvent: ScheduleEvent?

    func preparationSlot(leadMinutes: Int = CourseActivitySlot.defaultBeforeLeadMinutes) -> CourseActivitySlot? {
        guard let lesson = preparation?.lesson else { return nil }
        var single = WatchSnapshot.empty
        single.loggedIn = true
        single.lessons = [lesson]
        return CourseActivitySlot(snapshot: single, at: lesson.start.addingTimeInterval(-1),
                                  beforeLeadMinutes: leadMinutes)
    }

    func examActivitySlot(leadMinutes: Int = ExamActivitySlot.defaultLeadMinutes) -> ExamActivitySlot? {
        examActivity.flatMap { ExamActivitySlot(exam: $0, leadMinutes: leadMinutes) }
    }

    init(snapshot: WatchSnapshot, exams: [ExamRecord], fallbackCourses: [CourseOccurrence],
         scheduleDeadlines: [DeadlineInput] = [], scheduleEvents: [EventInput] = [],
         sampleIndex: UInt64, now: Date = Date()) {
        let lessons = snapshot.lessons
        let realBefore = snapshot.nextLesson(at: now) ?? snapshot.currentLesson(at: now) ?? lessons.last
        let ordered = lessons.sorted { $0.start < $1.start }
        var preparationSlots = [CourseActivitySlot]()
        var previous: WatchSnapshot.Lesson?
        for lesson in ordered {
            guard lesson.end > lesson.start else { continue }
            defer { if lesson.end > (previous?.end ?? .distantPast) { previous = lesson } }
            var pair = WatchSnapshot.empty
            pair.loggedIn = snapshot.loggedIn
            pair.lessons = [previous, lesson].compactMap { $0 }
            if let slot = CourseActivitySlot(snapshot: pair, at: lesson.start.addingTimeInterval(-1)),
               slot.lesson.id == lesson.id, slot.begins < lesson.start {
                preparationSlots.append(slot)
            }
        }
        func example(betweenClasses: Bool) -> CourseActivitySlot? {
            let matches = preparationSlots.filter { ($0.previousRoom != nil) == betweenClasses }
            return matches.first { $0.lesson.start > now } ?? matches.last
        }

        let sampleCalendar = WatchSnapshot.campusCalendar
        let sampleDay = sampleCalendar.date(bySettingHour: 8, minute: 0, second: 0, of: now) ?? now
        let sampleFirst = WatchSnapshot.Lesson(
            id: "preview-sample-lesson-1",
            name: "高等数学",
            room: "教1-201",
            fullRoom: "教1-201",
            teacher: "示例教师",
            periods: "1-2节",
            start: sampleDay,
            end: sampleDay.addingTimeInterval(100 * 60),
            colorIndex: 0
        )
        let sampleSecond = WatchSnapshot.Lesson(
            id: "preview-sample-lesson-2",
            name: "大学英语",
            room: "教3-105",
            fullRoom: "教3-105",
            teacher: "示例教师",
            periods: "3-4节",
            start: sampleDay.addingTimeInterval(120 * 60),
            end: sampleDay.addingTimeInterval(220 * 60),
            colorIndex: 2
        )
        var sampleSnapshot = WatchSnapshot.empty
        sampleSnapshot.loggedIn = true
        sampleSnapshot.lessons = [sampleFirst, sampleSecond]

        let realPreparation = example(betweenClasses: false)
        let realBetween = example(betweenClasses: true)
        let realDuring: CourseActivitySlot?
        if let lesson = snapshot.currentLesson(at: now) ?? realBefore, lesson.end > lesson.start {
            realDuring = CourseActivitySlot(snapshot: snapshot, at: lesson.start, beforeClass: false)
        } else {
            realDuring = nil
        }

        if let realBefore {
            before = realBefore
            beforeSimulated = false
        } else {
            before = sampleFirst
            beforeSimulated = true
        }
        preparation = realPreparation ?? CourseActivitySlot(
            snapshot: sampleSnapshot,
            at: sampleFirst.start.addingTimeInterval(-1)
        )
        between = realBetween ?? CourseActivitySlot(
            snapshot: sampleSnapshot,
            at: sampleSecond.start.addingTimeInterval(-1)
        )
        during = realDuring ?? CourseActivitySlot(
            snapshot: sampleSnapshot,
            at: sampleFirst.start,
            beforeClass: false
        )

        let scheduled = snapshot.upcomingExams(at: now).first ?? snapshot.exams.max { $0.start < $1.start }
        let timedScheduled = snapshot.upcomingExams(at: now).first(where: \.knowsStartTime)
            ?? snapshot.exams.filter(\.knowsStartTime).max { $0.start < $1.start }
        if let record = exams.first(where: { $0.id == scheduled?.id }) ?? exams.first {
            exam = Exam(name: record.course, detail: record.reminderBody, startMinutes: record.startMinutes,
                        simulated: false, leadDetail: record.leadReminderBody)
            if let timedScheduled {
                examActivity = timedScheduled
            } else {
                let start = record.startMinutes != nil ? (record.startDate() ?? now.addingTimeInterval(3600)) : now.addingTimeInterval(3600)
                let end = record.endMinutes != nil ? (record.endDate() ?? start.addingTimeInterval(7200)) : start.addingTimeInterval(7200)
                examActivity = WatchSnapshot.Exam(id: record.id, name: record.course, start: start, end: end,
                                                  time: record.timeWithoutDate, room: record.room, seat: record.seat,
                                                  note: record.note, hasStartTime: true)
            }
        } else if !lessons.isEmpty {
            let lesson = lessons[Int(sampleIndex % UInt64(lessons.count))]
            exam = Exam(name: lesson.name, detail: "课程教室：\(lesson.displayRoom)",
                        startMinutes: Self.minutes(of: lesson.start), simulated: true)
            examActivity = WatchSnapshot.Exam(id: "preview-\(lesson.id)", name: lesson.name,
                                              start: lesson.start, end: lesson.end,
                                              time: "", room: lesson.displayRoom, seat: "", note: "",
                                              hasStartTime: true)
        } else {
            let courses = fallbackCourses.filter { !$0.isPlaceholder && !$0.isRemote && !$0.name.isEmpty }
            if courses.isEmpty {
                let examStart = sampleCalendar.date(bySettingHour: 14, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(3600)
                let examEnd = examStart.addingTimeInterval(7200)
                exam = Exam(
                    name: "高等数学",
                    detail: "14:00–16:00 · 教2-304 · 座位 12",
                    startMinutes: Self.minutes(of: examStart),
                    simulated: true,
                    leadDetail: "14:00 开考 · 教2-304 · 座位 12"
                )
                examActivity = WatchSnapshot.Exam(
                    id: "preview-sample-exam",
                    name: "高等数学",
                    start: examStart,
                    end: examEnd,
                    time: "14:00-16:00",
                    room: "教2-304",
                    seat: "12",
                    note: "",
                    hasStartTime: true
                )
            } else {
                let course = courses[Int(sampleIndex % UInt64(courses.count))]
                exam = Exam(name: course.name, detail: "考试安排待定", startMinutes: nil, simulated: true)
                let start = now.addingTimeInterval(3600)
                examActivity = WatchSnapshot.Exam(id: "preview-\(course.courseKey)", name: course.name,
                                                  start: start, end: start.addingTimeInterval(7200),
                                                  time: "", room: "", seat: "", note: "", hasStartTime: true)
            }
        }

        if let pickedDDL = scheduleDeadlines.filter({ $0.deadline > now }).min(by: { $0.deadline < $1.deadline }) ?? scheduleDeadlines.first {
            deadline = Deadline(
                title: pickedDDL.title,
                kindLabel: pickedDDL.kindLabel,
                courseName: pickedDDL.courseName,
                deadlineMinutes: Self.minutes(of: pickedDDL.deadline),
                location: pickedDDL.location,
                remainingTaskLabel: pickedDDL.remainingTaskLabel,
                simulated: false
            )
        } else {
            let sampleCourse = lessons.first?.name
                ?? fallbackCourses.first(where: { !$0.isPlaceholder && !$0.isRemote && !$0.name.isEmpty })?.name
                ?? ""
            deadline = Deadline(
                title: sampleCourse.isEmpty ? "第四章作业" : "课程作业",
                kindLabel: "作业",
                courseName: sampleCourse,
                deadlineMinutes: 23 * 60 + 59,
                location: "学习通",
                remainingTaskLabel: nil,
                simulated: true
            )
        }

        if let pickedEvent = scheduleEvents.filter({ $0.startDate > now }).min(by: { $0.startDate < $1.startDate }) ?? scheduleEvents.first {
            scheduleEvent = ScheduleEvent(
                title: pickedEvent.title,
                startMinutes: pickedEvent.isAllDay ? (8 * 60 + 30) : Self.minutes(of: pickedEvent.startDate),
                isAllDay: pickedEvent.isAllDay,
                location: pickedEvent.location,
                simulated: false
            )
        } else {
            scheduleEvent = ScheduleEvent(
                title: "项目例会",
                startMinutes: 14 * 60,
                isAllDay: false,
                location: "教2-102",
                simulated: true
            )
        }
    }

    static func minutes(of date: Date) -> Int {
        let calendar = WatchSnapshot.campusCalendar
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
}
