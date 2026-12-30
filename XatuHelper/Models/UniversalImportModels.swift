import Foundation

enum TimetableEngineID: String, Codable, CaseIterable, Hashable, Identifiable {
    case zfNew = "zf_new"
    case qiangzhi
    case wisedu
    case eamsOld = "eams_old"
    case eamsNew = "eams_new"
    case ly
    case urp
    case kingosoft
    case chaoxing
    case zfOld = "zf_old"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zfNew: return "新正方教务"
        case .qiangzhi: return "强智教务"
        case .wisedu: return "金智教务（今日校园）"
        case .eamsOld: return "树维教务（经典版）"
        case .eamsNew: return "新树维教务"
        case .ly: return "联奕教务"
        case .urp: return "URP 综合教务"
        case .kingosoft: return "青果教务"
        case .chaoxing: return "超星教务"
        case .zfOld: return "旧正方教务（WebForms）"
        }
    }

    var shortName: String {
        switch self {
        case .zfNew: return "新正方"
        case .qiangzhi: return "强智"
        case .wisedu: return "金智"
        case .eamsOld: return "树维"
        case .eamsNew: return "新树维"
        case .ly: return "联奕"
        case .urp: return "URP"
        case .kingosoft: return "青果"
        case .chaoxing: return "超星"
        case .zfOld: return "旧正方"
        }
    }
}

enum SchoolAdapterCategory: String, Codable, Hashable {
    case bachelor
    case postgraduate
    case general

    var displayName: String {
        switch self {
        case .bachelor: return "本专科"
        case .postgraduate: return "研究生"
        case .general: return "通用"
        }
    }
}

struct SchoolAdapterEntry: Codable, Hashable, Identifiable {
    var adapterId: String
    var name: String
    var category: SchoolAdapterCategory
    var url: String
    var engine: TimetableEngineID?
    var hasDedicatedScript: Bool?
    var maintainer: String
    var sourcePath: String
    var description: String

    var id: String { adapterId }

    var hasDedicatedAdapter: Bool {
        (hasDedicatedScript ?? !sourcePath.isEmpty) && !sourcePath.isEmpty
    }

    var summaryShortName: String {
        if hasDedicatedAdapter {
            if let engine {
                return "专属适配（\(engine.shortName)）"
            }
            return "专属适配"
        }
        return engine?.shortName ?? "通用教务"
    }

    var summaryDisplayName: String {
        if hasDedicatedAdapter {
            if let engine {
                return "本校专属适配 · \(engine.displayName)"
            }
            return "本校专属适配"
        }
        return engine?.displayName ?? "通用教务"
    }
}

enum UniversalImportMode: Hashable {
    case dedicated(sourcePath: String)
    case universal(TimetableEngineID)

    var shortName: String {
        switch self {
        case .dedicated:
            return "专属适配"
        case .universal(let engine):
            return engine.shortName
        }
    }

    var displayName: String {
        switch self {
        case .dedicated:
            return "本校专属适配"
        case .universal(let engine):
            return engine.displayName
        }
    }
}

struct SchoolEntry: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var initial: String
    var pinyin: String
    var initials: String
    var adapters: [SchoolAdapterEntry]
}

struct GenericTemplateEntry: Codable, Hashable, Identifiable {
    var engine: TimetableEngineID
    var name: String
    var maintainer: String
    var sourcePath: String

    var id: String { sourcePath }
}

struct SchoolIndexMetadata: Codable, Equatable {
    var schemaVersion: Int
    var sourceRepository: String
    var sourceCommit: String
    var sourceLicense: String
    var generatedAt: String
    var schoolCount: Int
    var adapterCount: Int
}

struct SchoolIndexDocument: Codable, Equatable {
    var metadata: SchoolIndexMetadata
    var genericTemplates: [GenericTemplateEntry]
    var schools: [SchoolEntry]
}

struct UniversalEngineEntry: Codable, Equatable, Identifiable {
    var id: TimetableEngineID
    var displayName: String
    var shortName: String
    var script: String
}

struct UniversalEngineBundle: Codable, Equatable {
    var schemaVersion: Int
    var common: String
    var shiguangShim: String?
    var engines: [UniversalEngineEntry]
}

struct SchoolScriptsBundle: Codable, Equatable {
    var schemaVersion: Int
    var sourceRepository: String?
    var sourceCommit: String?
    var generatedAt: String?
    var scriptCount: Int?
    var scripts: [String: String]
}

struct ContributorAttribution: Hashable, Identifiable {
    var name: String
    var schools: [String]
    var adapterCount: Int

    var id: String { name }
}

enum UniversalImportStatus: String, Codable {
    case ok
    case needTerm = "need_term"
    case error
}

struct ImportedTermOption: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var isCurrent: Bool?
}

struct ImportedCourseDraft: Codable, Hashable {
    var name: String
    var teacher: String
    var room: String
    var day: Int
    var startPeriod: Int
    var endPeriod: Int
    var weeks: [Int]
    var customStartTime: String? = nil
    var customEndTime: String? = nil
    var fixedDates: [String]? = nil
}

struct ImportedTimeSlotDraft: Codable, Hashable {
    var period: Int
    var start: String
    var end: String
}

struct UniversalImportResult: Codable, Hashable {
    var status: UniversalImportStatus
    var message: String
    var semesterName: String?
    var weekOneMonday: String?
    var terms: [ImportedTermOption]
    var courses: [ImportedCourseDraft]
    var timeSlots: [ImportedTimeSlotDraft]

    func toCourseOccurrences() -> [CourseOccurrence] {
        var result: [CourseOccurrence] = []
        var seen = Set<String>()

        for (draftIndex, draft) in courses.enumerated() {
            let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let teacher = draft.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
            let room = draft.room.trimmingCharacters(in: .whitespacesAndNewlines)
            let weeks = Array(Set(draft.weeks.filter { $0 >= 1 && $0 <= 30 })).sorted()
            guard !name.isEmpty,
                  (1...7).contains(draft.day),
                  draft.startPeriod >= 1,
                  draft.endPeriod >= draft.startPeriod,
                  draft.endPeriod <= PeriodScheduleConfig.maxPeriodCount,
                  !weeks.isEmpty else {
                continue
            }

            let courseKey = "imp-\(abs(("\(name)|\(teacher)|\(room)").hashValue))"
            let isRemote = room.contains("线上") || room.contains("网络") || room.contains("网课") || room.contains("雨课堂")

            for period in draft.startPeriod...draft.endPeriod {
                let customKey = "\(draft.customStartTime ?? "")-\(draft.customEndTime ?? "")"
                let dedupeKey = "\(name)|\(teacher)|\(room)|\(draft.day)|\(period)|\(weeks.map(String.init).joined(separator: ","))|\(customKey)"
                guard seen.insert(dedupeKey).inserted else { continue }
                result.append(CourseOccurrence(
                    id: "import-\(draftIndex)-\(draft.day)-\(period)-\(result.count)",
                    courseKey: courseKey,
                    name: name,
                    teacher: teacher,
                    room: room,
                    day: draft.day,
                    period: period,
                    weeks: weeks,
                    isRemote: isRemote,
                    isPlaceholder: false,
                    usesFixedDates: draft.fixedDates?.isEmpty == false ? true : nil,
                    customStartTime: draft.customStartTime,
                    customEndTime: draft.customEndTime
                ))
            }
        }
        return result
    }

    func toPeriodScheduleConfig() -> PeriodScheduleConfig? {
        guard timeSlots.count >= PeriodScheduleConfig.minPeriodCount else { return nil }
        let slots = timeSlots
            .sorted { $0.period < $1.period }
            .prefix(PeriodScheduleConfig.maxPeriodCount)
            .enumerated()
            .map { index, item in
                PeriodSlot(
                    period: index + 1,
                    start: item.start.trimmingCharacters(in: .whitespacesAndNewlines),
                    end: item.end.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
        let config = PeriodScheduleConfig(slots: slots, allowsJiaoSanEarly: false)
        guard config.hasValidRanges else { return nil }
        return config.normalized()
    }

    func parsedWeekOneMonday() -> Date? {
        guard let raw = weekOneMonday?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: raw) else { return nil }
        return StandaloneWorkspace.mondayOfWeek(containing: date)
    }
}
