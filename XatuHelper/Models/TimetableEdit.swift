import Foundation

enum TimetableWeek: Codable {
    case teachingWeek(Int)
    case date(Date)

    func resolve(monday: Date) -> Int {
        switch self {
        case .teachingWeek(let week): return week
        case .date(let date): return TimetableDates.week(of: date, monday: monday)
        }
    }
}

enum TimetableDates {
    static let weeks = 1...30
    static let calendar = Calendar(identifier: .gregorian)

    static func date(week: Int, day: Int, monday: Date) -> Date {
        calendar.date(byAdding: .day, value: (week - 1) * 7 + day - 1,
                      to: calendar.startOfDay(for: monday)) ?? monday
    }

    static func week(of date: Date, monday: Date) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: monday),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return Int(floor(Double(days) / 7)) + 1
    }
}

struct ManualCourse: Codable {
    enum Range: Codable {
        case weeks(Int, Int)
        case dates(Date, Date)
        case weekList([Int])
        case dateList([Date])
    }

    var name: String
    var teacher: String
    var room: String
    var days: Set<Int>
    var startPeriod: Int
    var endPeriod: Int
    var range: Range
    var customStartTime: String? = nil
    var customEndTime: String? = nil

    var usesDates: Bool {
        switch range {
        case .dates, .dateList: return true
        default: return false
        }
    }

    func weeks(for day: Int, monday: Date) -> [Int] {
        switch range {
        case .dateList(let list):
            let calendar = TimetableDates.calendar
            var result = Set<Int>()
            for date in list {
                let start = calendar.startOfDay(for: date)
                let isoWeekday = (calendar.component(.weekday, from: start) + 5) % 7 + 1
                guard isoWeekday == day else { continue }
                let w = TimetableDates.week(of: start, monday: monday)
                if TimetableDates.weeks.contains(w) {
                    result.insert(w)
                }
            }
            return result.sorted()
        default:
            return TimetableDates.weeks.filter { week in
                switch range {
                case .weeks(let first, let last): return first <= week && week <= last
                case .weekList(let list): return list.contains(week)
                case .dates(let first, let last):
                    let date = TimetableDates.date(week: week, day: day, monday: monday)
                    let calendar = TimetableDates.calendar
                    return calendar.startOfDay(for: first) <= date && date <= calendar.startOfDay(for: last)
                case .dateList:
                    return false
                }
            }
        }
    }
}

struct TimetableEdit: Codable, Identifiable {
    struct Source: Codable {
        var ids: [String]
        var name: String
        var courseKey: String
        var weeks: [TimetableWeek]
        var replacements: [Int: [String]] = [:]
    }

    struct Destination: Codable {
        var day: Int
        var startPeriod: Int
        var room: String? = nil
        var weekOffset: Int? = nil
        var customStartTime: String? = nil
        var customEndTime: String? = nil

        var effectiveWeekOffset: Int { weekOffset ?? 0 }
    }

    enum Change: Codable {
        case add(ManualCourse)
        case move(Source, Destination)
        case remove(Source)
    }

    var id = UUID()
    var change: Change
    var batchID: UUID? = nil
    var batchTitle: String? = nil

    var title: String {
        switch change {
        case .add(let course): return "添加 · \(course.name)"
        case .move(let source, _): return "修改 · \(source.name)"
        case .remove(let source): return "移除 · \(source.name)"
        }
    }

    var source: Source? {
        switch change {
        case .add: return nil
        case .move(let source, _), .remove(let source): return source
        }
    }

    func replacingSource(_ source: Source) -> Self {
        var edit = self
        switch change {
        case .add: break
        case .move(_, let destination): edit.change = .move(source, destination)
        case .remove: edit.change = .remove(source)
        }
        return edit
    }

    var prefix: String { "local-\(id.uuidString)|" }
}

struct EditedTimetable {
    var occurrences: [CourseOccurrence]
    var pending: [UUID: [Int]] = [:]

    init(base: [CourseOccurrence], edits: [TimetableEdit], monday: Date, unitCount: Int) {
        var byID = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func insert(_ occurrence: CourseOccurrence) {
            var item = occurrence
            item.weeks = Set(byID[item.id]?.weeks ?? []).union(item.weeks).sorted()
            byID[item.id] = item
        }

        for edit in edits {
            let source: TimetableEdit.Source
            let destination: TimetableEdit.Destination?
            switch edit.change {
            case .add(let course):
                guard course.startPeriod >= 1, course.startPeriod <= course.endPeriod,
                      course.endPeriod <= unitCount else { continue }
                for day in course.days.sorted() {
                    let weeks = course.weeks(for: day, monday: monday)
                    guard !weeks.isEmpty else { continue }
                    let key = "local-" + edit.id.uuidString
                    for period in course.startPeriod...course.endPeriod {
                        insert(CourseOccurrence(id: "\(edit.prefix)\(day)|\(period)", courseKey: key, name: course.name,
                                                teacher: course.teacher, room: course.room, day: day,
                                                period: period, weeks: weeks, isRemote: false,
                                                isPlaceholder: false, usesFixedDates: course.usesDates,
                                                customStartTime: course.customStartTime,
                                                customEndTime: course.customEndTime))
                    }
                }
                continue
            case .move(let original, let target):
                source = original
                destination = target
            case .remove(let original):
                source = original
                destination = nil
            }

            for (index, anchor) in source.weeks.enumerated() {
                let week = anchor.resolve(monday: monday)
                guard TimetableDates.weeks.contains(week) else { continue }
                let targetWeek = destination.map { week + $0.effectiveWeekOffset } ?? week
                let ids = source.replacements[index] ?? source.ids
                let matches = ids.compactMap { id -> CourseOccurrence? in
                    guard let occurrence = byID[id], occurrence.weeks.contains(week) else { return nil }
                    return occurrence
                }.sorted { $0.period < $1.period }
                guard !matches.isEmpty, matches.count == ids.count,
                      destination.map({
                          TimetableDates.weeks.contains(targetWeek)
                              && (1...7).contains($0.day)
                              && $0.startPeriod >= 1
                              && $0.startPeriod + matches.count - 1 <= unitCount
                      }) ?? true else {
                    pending[edit.id, default: []].append(week)
                    continue
                }

                for (offset, original) in matches.enumerated() {
                    var remaining = original
                    remaining.weeks.removeAll { $0 == week }
                    byID[original.id] = remaining.weeks.isEmpty ? nil : remaining
                    if let destination {
                        var moved = original
                        moved.id = edit.prefix + String(offset)
                        moved.day = destination.day
                        moved.period = destination.startPeriod + offset
                        moved.room = destination.room ?? original.room
                        moved.weeks = [targetWeek]
                        if let customStart = destination.customStartTime, let customEnd = destination.customEndTime,
                           !customStart.isEmpty, !customEnd.isEmpty {
                            moved.customStartTime = customStart
                            moved.customEndTime = customEnd
                        } else if destination.customStartTime == "" {
                            moved.customStartTime = nil
                            moved.customEndTime = nil
                        }
                        insert(moved)
                    }
                }
            }
        }
        occurrences = byID.values.sorted { ($0.day, $0.period, $0.id) < ($1.day, $1.period, $1.id) }
    }
}

struct TimetableConflict: Identifiable {
    let course: CourseBlock
    let weeks: [Int]
    var id: String { course.id }

    static func find(
        added: [CourseBlock],
        among others: [CourseBlock],
        periodSchedule: PeriodScheduleConfig = PeriodSchedule.current
    ) -> [Self] {
        others.compactMap { other in
            let otherStart = periodSchedule.startMinutes(of: other)
            let otherEnd = periodSchedule.endMinutes(of: other)
            var weeks = Set<Int>()
            for block in added where block.day == other.day {
                let blockStart = periodSchedule.startMinutes(of: block)
                let blockEnd = periodSchedule.endMinutes(of: block)
                if blockStart < otherEnd && otherStart < blockEnd {
                    weeks.formUnion(Set(block.weeks).intersection(other.weeks))
                }
            }
            return weeks.isEmpty ? nil : Self(course: other, weeks: weeks.sorted())
        }
    }
}

enum TimetableEditError: LocalizedError {
    case unavailable
    case sourceChanged

    var errorDescription: String? {
        switch self {
        case .unavailable: return "当前课表无法修改。"
        case .sourceChanged: return "课程安排已变化，请关闭编辑后重新选择课程。"
        }
    }
}

extension CourseBlock {
    func isSameCourse(as other: CourseBlock) -> Bool {
        let lhsKey = courseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsKey = other.courseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lhsKey.isEmpty, !rhsKey.isEmpty {
            return lhsKey == rhsKey
        }
        let lhsName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsName = other.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !lhsName.isEmpty && lhsName == rhsName
    }

    func relatedCourseBlocks(in allBlocks: [CourseBlock]) -> [CourseBlock] {
        var matched = allBlocks.filter { $0.id == id || isSameCourse(as: $0) }
        if !matched.contains(where: { $0.id == id }) {
            matched.append(self)
        }
        return matched.sorted {
            ($0.day, $0.startPeriod, $0.endPeriod, $0.id) < ($1.day, $1.startPeriod, $1.endPeriod, $1.id)
        }
    }
}

extension TimetableEdit {
    struct BatchMoveSpec {
        var targetDay: Int? = nil
        var targetStartPeriod: Int? = nil
        var roomOverride: String? = nil
        var weekOffset: Int = 0
        var customStartTime: String? = nil
        var customEndTime: String? = nil
    }

    static func makeBatchMove(
        blocks: [CourseBlock],
        selectedWeeks: Set<Int>,
        spec: BatchMoveSpec,
        monday: Date,
        primaryID: UUID = UUID()
    ) -> [TimetableEdit] {
        let ordered = blocks.sorted {
            ($0.day, $0.startPeriod, $0.endPeriod, $0.id) < ($1.day, $1.startPeriod, $1.endPeriod, $1.id)
        }
        var result: [TimetableEdit] = []
        for block in ordered {
            let weeks = Set(block.weeks)
                .intersection(selectedWeeks)
                .filter(TimetableDates.weeks.contains)
                .sorted()
            guard !weeks.isEmpty else { continue }
            let destinationDay = spec.targetDay ?? block.day
            let destinationStart = spec.targetStartPeriod ?? block.startPeriod
            let roomOverride: String?
            if let override = spec.roomOverride {
                roomOverride = override == block.room ? nil : override
            } else {
                roomOverride = nil
            }
            let changesCustomTime: Bool
            if let customStart = spec.customStartTime {
                if customStart.isEmpty {
                    changesCustomTime = block.hasCustomTime
                } else {
                    changesCustomTime = customStart != block.customStartTime || spec.customEndTime != block.customEndTime
                }
            } else {
                changesCustomTime = false
            }
            let changesBlock = destinationDay != block.day
                || destinationStart != block.startPeriod
                || spec.weekOffset != 0
                || roomOverride != nil
                || changesCustomTime
            guard changesBlock else { continue }
            let source = Source(
                ids: block.occurrenceIDs,
                name: block.name,
                courseKey: block.courseKey,
                weeks: weeks.map { value in
                    block.usesFixedDates
                        ? .date(TimetableDates.date(week: value, day: block.day, monday: monday))
                        : .teachingWeek(value)
                }
            )
            let offsetOverride = spec.weekOffset == 0 ? nil : spec.weekOffset
            let destination = Destination(
                day: destinationDay,
                startPeriod: destinationStart,
                room: roomOverride,
                weekOffset: offsetOverride,
                customStartTime: spec.customStartTime,
                customEndTime: spec.customEndTime
            )
            let editID = result.isEmpty ? primaryID : UUID()
            result.append(TimetableEdit(id: editID, change: .move(source, destination)))
        }
        return result
    }

    static func makeBatchRemove(
        blocks: [CourseBlock],
        selectedWeeks: Set<Int>,
        monday: Date,
        primaryID: UUID = UUID()
    ) -> [TimetableEdit] {
        let ordered = blocks.sorted {
            ($0.day, $0.startPeriod, $0.endPeriod, $0.id) < ($1.day, $1.startPeriod, $1.endPeriod, $1.id)
        }
        var result: [TimetableEdit] = []
        for block in ordered {
            let weeks = Set(block.weeks)
                .intersection(selectedWeeks)
                .filter(TimetableDates.weeks.contains)
                .sorted()
            guard !weeks.isEmpty else { continue }
            let source = Source(
                ids: block.occurrenceIDs,
                name: block.name,
                courseKey: block.courseKey,
                weeks: weeks.map { value in
                    block.usesFixedDates
                        ? .date(TimetableDates.date(week: value, day: block.day, monday: monday))
                        : .teachingWeek(value)
                }
            )
            let editID = result.isEmpty ? primaryID : UUID()
            result.append(TimetableEdit(id: editID, change: .remove(source)))
        }
        return result
    }
}
