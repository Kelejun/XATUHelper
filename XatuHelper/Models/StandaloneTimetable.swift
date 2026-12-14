import Foundation

enum AppMode: String, Codable, Equatable {
    case unauthenticated
    case campus
    case standalone
}

enum CampusIdentity: String, Codable, CaseIterable, Identifiable {
    case undergraduate
    case graduate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .undergraduate: return "本科生"
        case .graduate: return "研究生"
        }
    }
}

enum StandaloneImportMode: String, Codable, CaseIterable {
    case newSemester
    case overwriteCurrent
}

struct StandaloneSemester: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var weekOneMonday: Date
    var occurrences: [CourseOccurrence]
    var updatedAt: Date?

    var asSemester: Semester {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Semester(
            id: id,
            name: trimmed.isEmpty ? "当前学期" : trimmed,
            schoolYear: nil,
            termName: nil,
            startDate: Self.formatDayKey(weekOneMonday)
        )
    }

    static func formatDayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct StandaloneWorkspace: Codable, Equatable {
    var schoolName: String?
    var semesters: [StandaloneSemester]
    var selectedSemesterID: String
    var periodSchedule: PeriodScheduleConfig

    static func defaultSemesterName(for date: Date = Date()) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        if month >= 8 {
            return "\(year)-\(year + 1)学年 第1学期"
        } else if month >= 2 {
            return "\(year - 1)-\(year)学年 第2学期"
        } else {
            return "\(year - 1)-\(year)学年 第1学期"
        }
    }

    static func mondayOfWeek(containing date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        let offset = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: start) ?? start
    }

    static func initial(now: Date = Date()) -> StandaloneWorkspace {
        let semester = StandaloneSemester(
            id: "term-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased(),
            name: defaultSemesterName(for: now),
            weekOneMonday: mondayOfWeek(containing: now),
            occurrences: [],
            updatedAt: nil
        )
        return StandaloneWorkspace(
            schoolName: nil,
            semesters: [semester],
            selectedSemesterID: semester.id,
            periodSchedule: .standaloneDefault
        )
    }

    mutating func normalize(now: Date = Date()) {
        periodSchedule = PeriodScheduleConfig(
            slots: periodSchedule.slots,
            allowsJiaoSanEarly: false
        ).normalized()

        if semesters.isEmpty {
            let fallback = Self.initial(now: now)
            semesters = fallback.semesters
            selectedSemesterID = fallback.selectedSemesterID
            return
        }

        for index in semesters.indices {
            let trimmed = semesters[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                semesters[index].name = Self.defaultSemesterName(for: semesters[index].weekOneMonday)
            } else if trimmed != semesters[index].name {
                semesters[index].name = trimmed
            }
            semesters[index].weekOneMonday = Self.mondayOfWeek(containing: semesters[index].weekOneMonday)
        }

        if !semesters.contains(where: { $0.id == selectedSemesterID }) {
            selectedSemesterID = semesters[0].id
        }
    }

    var selectedSemester: StandaloneSemester {
        semesters.first(where: { $0.id == selectedSemesterID }) ?? semesters[0]
    }

    func currentSemester(at today: Date = Date()) -> StandaloneSemester {
        guard semesters.count > 1 else { return selectedSemester }
        let mapped = semesters.map(\.asSemester)
        let resolvedID = SemesterMatcher.resolveCurrentSemesterID(
            semesters: mapped,
            serverSemesterID: selectedSemesterID,
            calendarSpans: [],
            today: today
        )
        return semesters.first(where: { $0.id == resolvedID }) ?? selectedSemester
    }

    @discardableResult
    mutating func selectSemester(id: String) -> Bool {
        guard semesters.contains(where: { $0.id == id }) else { return false }
        selectedSemesterID = id
        return true
    }

    @discardableResult
    mutating func addSemester(
        name: String,
        weekOneMonday: Date,
        occurrences: [CourseOccurrence] = [],
        select: Bool = true,
        updatedAt: Date? = nil
    ) -> StandaloneSemester {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let semester = StandaloneSemester(
            id: "term-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased(),
            name: trimmed.isEmpty ? Self.defaultSemesterName(for: weekOneMonday) : trimmed,
            weekOneMonday: Self.mondayOfWeek(containing: weekOneMonday),
            occurrences: occurrences,
            updatedAt: updatedAt
        )
        semesters.append(semester)
        if select {
            selectedSemesterID = semester.id
        }
        return semester
    }

    mutating func updateSemester(id: String, name: String, weekOneMonday: Date) {
        guard let index = semesters.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            semesters[index].name = trimmed
        }
        semesters[index].weekOneMonday = Self.mondayOfWeek(containing: weekOneMonday)
    }

    @discardableResult
    mutating func deleteSemester(id: String) -> Bool {
        guard semesters.count > 1,
              let index = semesters.firstIndex(where: { $0.id == id }) else {
            return false
        }
        semesters.remove(at: index)
        if selectedSemesterID == id {
            selectedSemesterID = semesters[0].id
        }
        return true
    }

    mutating func setWeekOneMonday(_ monday: Date, for semesterID: String) {
        guard let index = semesters.firstIndex(where: { $0.id == semesterID }) else { return }
        semesters[index].weekOneMonday = Self.mondayOfWeek(containing: monday)
    }

    mutating func updatePeriodSchedule(_ config: PeriodScheduleConfig) {
        periodSchedule = PeriodScheduleConfig(
            slots: config.slots,
            allowsJiaoSanEarly: false
        ).normalized()
    }

    @discardableResult
    mutating func applyImport(
        schoolName: String?,
        semesterName: String,
        mode: StandaloneImportMode,
        weekOneMonday: Date,
        occurrences: [CourseOccurrence],
        periodSchedule: PeriodScheduleConfig?,
        at now: Date = Date()
    ) -> String {
        normalize(now: now)
        let cleanSchool = schoolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanSchool, !cleanSchool.isEmpty {
            self.schoolName = cleanSchool
        }
        if let periodSchedule {
            updatePeriodSchedule(periodSchedule)
        }
        let maxImportedPeriod = occurrences.map(\.period).max() ?? 0
        if maxImportedPeriod > self.periodSchedule.periodCount {
            self.periodSchedule = self.periodSchedule.resized(to: maxImportedPeriod)
        }

        let cleanSemesterName = semesterName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedMonday = Self.mondayOfWeek(containing: weekOneMonday)

        switch mode {
        case .newSemester:
            let created = addSemester(
                name: cleanSemesterName.isEmpty ? Self.defaultSemesterName(for: normalizedMonday) : cleanSemesterName,
                weekOneMonday: normalizedMonday,
                occurrences: occurrences,
                select: true,
                updatedAt: now
            )
            return created.id
        case .overwriteCurrent:
            guard let index = semesters.firstIndex(where: { $0.id == selectedSemesterID }) else {
                let created = addSemester(
                    name: cleanSemesterName.isEmpty ? Self.defaultSemesterName(for: normalizedMonday) : cleanSemesterName,
                    weekOneMonday: normalizedMonday,
                    occurrences: occurrences,
                    select: true,
                    updatedAt: now
                )
                return created.id
            }
            if !cleanSemesterName.isEmpty {
                semesters[index].name = cleanSemesterName
            }
            semesters[index].weekOneMonday = normalizedMonday
            semesters[index].occurrences = occurrences
            semesters[index].updatedAt = now
            return semesters[index].id
        }
    }
}
