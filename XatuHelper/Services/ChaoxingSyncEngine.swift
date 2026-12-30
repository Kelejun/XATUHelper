import Foundation

/// 学习通全量同步与本地 ScheduleItem 合并引擎（纯 Foundation，无 UI 依赖）。
enum ChaoxingSyncEngine {
    /// 自动同步最小间隔：每小时最多自动 1 次。
    static let autoSyncMinimumInterval: TimeInterval = 60 * 60
    /// 找不到任何课表/任务/钉选线索时的安全兜底上限，防止历史数十门课全量轮询。
    static let fallbackCourseLimit = 15
    /// 课程任务点并发抓取上限。
    static let maxConcurrentCourseFetches = 3

    static func shouldAutoSync(lastSyncedAt: Date?, now: Date = Date()) -> Bool {
        guard let lastSyncedAt else { return true }
        return now.timeIntervalSince(lastSyncedAt) >= autoSyncMinimumInterval
    }

    struct SyncResult {
        var homework: [ChaoxingRawTask]
        var exams: [ChaoxingRawTask]
        var courses: [ChaoxingCourseProgress]
        var activities: [ChaoxingRawActivity]
        var warnings: [String]
        var measuredAt: Date
        var activeTaskCourseIDs: Set<Int64>
        var fetchedCourseIDs: Set<String>
        var skippedCourseCount: Int
    }

    // MARK: - 活跃课程智能筛选

    private static let semesterPrefixRegex = try! NSRegularExpression(
        pattern: #"^\s*(?:20\d{2}(?:[-—~]20\d{2})?(?:[-—]?\d)?(?:秋|春|夏|冬|上|下)?[-—_\s·:：]*)+"#
    )
    private static let bracketAnnotationRegex = try! NSRegularExpression(
        pattern: #"(\([^)]*\)|（[^）]*）|\[[^\]]*\]|【[^】]*】)"#
    )
    private static let trailingLevelRegex = try! NSRegularExpression(
        pattern: #"(?:iii|iv|ii|[abc1234iⅠⅡⅢⅣ一二三四])$"#
    )
    private static let punctuationAndSpaceRegex = try! NSRegularExpression(
        pattern: #"[\s\-_·:：/《》]+"#
    )

    static func normalizeCourseName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return "" }

        text = semesterPrefixRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: ""
        )
        text = bracketAnnotationRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: ""
        )
        text = punctuationAndSpaceRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: ""
        )

        if let match = trailingLevelRegex.firstMatch(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length)
        ) {
            let prefixLength = match.range.location
            if prefixLength >= 2 {
                text = (text as NSString).substring(to: prefixLength)
            }
        }
        return text
    }

    static func matchesTimetable(courseName: String, normalizedTimetableNames: Set<String>) -> Bool {
        let norm = normalizeCourseName(courseName)
        guard !norm.isEmpty else { return false }
        if normalizedTimetableNames.contains(norm) {
            return true
        }
        guard norm.count >= 3 else { return false }
        return normalizedTimetableNames.contains { candidate in
            candidate.count >= 3 && (norm.contains(candidate) || candidate.contains(norm))
        }
    }

    static func activeTaskCourseIDs(from tasks: [ChaoxingRawTask]) -> Set<Int64> {
        Set(tasks.compactMap { task in
            guard task.courseID > 0 else { return nil }
            if !task.status.isStudentActionDone || task.remainingSeconds != nil {
                return task.courseID
            }
            return nil
        })
    }

    static func classifyCourses(
        _ courses: [ChaoxingCourseInfo],
        activeTaskCourseIDs: Set<Int64>,
        timetableCourseNames: [String],
        trackedCourseIDs: Set<String>,
        excludedCourseIDs: Set<String>,
        includeAllActive: Bool = false,
        now: Date = Date()
    ) -> [String: ChaoxingCourseSyncReason] {
        let normalizedTimetable = Set(
            timetableCourseNames
                .map(normalizeCourseName)
                .filter { !$0.isEmpty }
        )

        var reasons: [String: ChaoxingCourseSyncReason] = [:]
        reasons.reserveCapacity(courses.count)
        var hasExplicitAnchor = false

        for course in courses {
            let reason: ChaoxingCourseSyncReason
            if excludedCourseIDs.contains(course.id) {
                reason = .excluded
            } else if trackedCourseIDs.contains(course.id) {
                reason = .pinned
                hasExplicitAnchor = true
            } else if activeTaskCourseIDs.contains(course.courseID) {
                reason = .activeTask
                hasExplicitAnchor = true
            } else if course.isRetired {
                reason = .retired
            } else if includeAllActive {
                reason = .fallbackRecent
            } else if matchesTimetable(courseName: course.courseName, normalizedTimetableNames: normalizedTimetable) {
                reason = .currentTimetable
                hasExplicitAnchor = true
            } else {
                reason = .inactiveHistory
            }
            reasons[course.id] = reason
        }

        if !includeAllActive && !hasExplicitAnchor {
            var promoted = 0
            for course in courses where reasons[course.id] == .inactiveHistory {
                guard promoted < fallbackCourseLimit else { break }
                reasons[course.id] = .fallbackRecent
                promoted += 1
            }
        }

        return reasons
    }

    /// 同步学习通作业、考试与智能筛选后的活跃课程任务点（3 路限流并发）。
    static func syncAll(
        cookieHeader: String,
        previousCourses: [ChaoxingCourseProgress],
        timetableCourseNames: [String] = [],
        trackedCourseIDs: Set<String> = [],
        excludedCourseIDs: Set<String> = [],
        includeAllActive: Bool = false,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> SyncResult {
        let client = ChaoxingClient(cookieHeader: cookieHeader)

        onProgress?("正在读取学习通作业列表…")
        let homework = try await client.fetchHomework()

        onProgress?("正在读取学习通考试列表…")
        let exams = try await client.fetchExams()

        onProgress?("正在读取学习通课程列表…")
        let courses = try await client.fetchCourses()

        let activeIDs = activeTaskCourseIDs(from: homework + exams)
        let reasons = classifyCourses(
            courses,
            activeTaskCourseIDs: activeIDs,
            timetableCourseNames: timetableCourseNames,
            trackedCourseIDs: trackedCourseIDs,
            excludedCourseIDs: excludedCourseIDs,
            includeAllActive: includeAllActive
        )

        let targetIndices = courses.indices.filter { reasons[courses[$0].id]?.shouldFetch == true }
        let fetchedCourseIDs = Set(targetIndices.map { courses[$0].id })
        let skippedCourseCount = max(0, courses.count - targetIndices.count)

        if skippedCourseCount > 0 && !targetIndices.isEmpty {
            onProgress?("已筛选 \(targetIndices.count)/\(courses.count) 门活跃课程…")
        }

        var previousByID: [String: ChaoxingCourseProgress] = [:]
        for item in previousCourses {
            previousByID[item.id] = item
        }

        var fetchedResults: [Int: ChaoxingCourseProgress] = [:]
        var fetchedActivities: [Int: [ChaoxingRawActivity]] = [:]
        var warnings: [String] = []
        let totalTargets = targetIndices.count
        let fid = ChaoxingCookieHelper.cookieValue(named: "fid", in: cookieHeader) ?? "0"
        let uid = ChaoxingCookieHelper.cookieValue(named: "_uid", in: cookieHeader)

        if totalTargets > 0 {
            try await withThrowingTaskGroup(of: (Int, ChaoxingCourseProgress?, [ChaoxingRawActivity], [String]).self) { group in
                var nextOffset = 0
                let initialBatch = min(maxConcurrentCourseFetches, totalTargets)
                for _ in 0..<initialBatch {
                    let index = targetIndices[nextOffset]
                    nextOffset += 1
                    let course = courses[index]
                    let cached = previousByID[course.id]
                    group.addTask {
                        try await fetchSingleCourseProgress(
                            index: index,
                            course: course,
                            cached: cached,
                            fid: fid,
                            uid: uid,
                            client: client
                        )
                    }
                }

                var completed = 0
                while let (index, progress, courseActivities, courseWarnings) = try await group.next() {
                    completed += 1
                    let course = courses[index]
                    onProgress?("正在读取课程任务与活动 \(completed)/\(totalTargets)：\(course.courseName)")
                    if let progress {
                        fetchedResults[index] = progress
                    }
                    if !courseActivities.isEmpty {
                        fetchedActivities[index] = courseActivities
                    }
                    if !courseWarnings.isEmpty {
                        warnings.append(contentsOf: courseWarnings)
                    }

                    if nextOffset < totalTargets {
                        try Task.checkCancellation()
                        let nextIndex = targetIndices[nextOffset]
                        nextOffset += 1
                        let nextCourse = courses[nextIndex]
                        let nextCached = previousByID[nextCourse.id]
                        group.addTask {
                            try await fetchSingleCourseProgress(
                                index: nextIndex,
                                course: nextCourse,
                                cached: nextCached,
                                fid: fid,
                                uid: uid,
                                client: client
                            )
                        }
                    }
                }
            }
        }

        let measuredAt = Date()
        var progressList: [ChaoxingCourseProgress] = []
        progressList.reserveCapacity(courses.count)
        var allActivities: [ChaoxingRawActivity] = []

        for (index, course) in courses.enumerated() {
            if let courseActivities = fetchedActivities[index] {
                allActivities.append(contentsOf: courseActivities)
            }
            if let fetched = fetchedResults[index] {
                var stamped = fetched
                stamped.lastCheckedAt = measuredAt
                progressList.append(stamped)
            } else {
                let cached = previousByID[course.id]
                progressList.append(ChaoxingCourseProgress(
                    courseID: course.courseID,
                    clazzID: course.clazzID,
                    personID: course.personID,
                    courseName: course.courseName,
                    clazzName: course.clazzName,
                    isRetired: course.isRetired,
                    pendingTaskPoints: 0,
                    leaves: [],
                    lastCheckedAt: cached?.lastCheckedAt
                ))
            }
        }

        return SyncResult(
            homework: homework,
            exams: exams,
            courses: progressList,
            activities: allActivities,
            warnings: warnings,
            measuredAt: measuredAt,
            activeTaskCourseIDs: activeIDs,
            fetchedCourseIDs: fetchedCourseIDs,
            skippedCourseCount: skippedCourseCount
        )
    }

    private static func fetchSingleCourseProgress(
        index: Int,
        course: ChaoxingCourseInfo,
        cached: ChaoxingCourseProgress?,
        fid: String,
        uid: String?,
        client: ChaoxingClient
    ) async throws -> (Int, ChaoxingCourseProgress?, [ChaoxingRawActivity], [String]) {
        try Task.checkCancellation()
        var warnings: [String] = []
        var resolvedProgress: ChaoxingCourseProgress?

        do {
            let points = try await client.fetchPendingTaskPoints(
                courseID: course.courseID,
                clazzID: course.clazzID,
                personID: course.personID
            )
            resolvedProgress = ChaoxingCourseProgress(
                courseID: course.courseID,
                clazzID: course.clazzID,
                personID: course.personID,
                courseName: course.courseName,
                clazzName: course.clazzName,
                isRetired: course.isRetired,
                pendingTaskPoints: points.pendingTotal,
                leaves: points.leaves
            )
        } catch ChaoxingError.authExpired {
            throw ChaoxingError.authExpired
        } catch {
            warnings.append("\(course.courseName)：任务点读取失败（\(error.localizedDescription)）")
            if var preserved = cached {
                if preserved.personID <= 0 {
                    preserved.personID = course.personID
                }
                preserved.courseName = course.courseName
                preserved.clazzName = course.clazzName
                preserved.isRetired = course.isRetired
                resolvedProgress = preserved
            }
        }

        var activities: [ChaoxingRawActivity] = []
        do {
            activities = try await client.fetchCourseActivities(
                courseID: course.courseID,
                clazzID: course.clazzID,
                personID: course.personID,
                courseName: course.courseName,
                fid: fid,
                uid: uid
            )
        } catch ChaoxingError.authExpired {
            throw ChaoxingError.authExpired
        } catch {
            warnings.append("\(course.courseName)：分组/讨论读取失败（\(error.localizedDescription)）")
        }

        return (index, resolvedProgress, activities, warnings)
    }

    /// 判断课程名是否为超星作业页返回的截断文案（末尾带 `...` 或 `…`）。
    static func isTruncatedCourseName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasSuffix("...") || trimmed.hasSuffix("…")
    }

    private static func normalizedPrefixKey(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    private static func truncatedPrefix(of rawName: String) -> String {
        var prefix = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if prefix.hasSuffix("...") {
            prefix.removeLast(3)
        } else if prefix.hasSuffix("…") {
            prefix.removeLast(1)
        }
        return prefix.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matchesTruncatedPrefix(rawName: String, candidate: String) -> Bool {
        let trimmedCandidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = truncatedPrefix(of: rawName)
        guard prefix.count >= 2,
              !isTruncatedCourseName(trimmedCandidate),
              trimmedCandidate.count > prefix.count else {
            return false
        }
        if trimmedCandidate.hasPrefix(prefix) {
            return true
        }
        return normalizedPrefixKey(trimmedCandidate).hasPrefix(normalizedPrefixKey(prefix))
    }

    /// 优先通过 `courseID` 从完整课程列表回填，其次复用未截断的旧值或按前缀匹配候选课程名。
    static func resolveCourseName(
        _ rawName: String,
        courseID: Int64?,
        courseNameByID: [Int64: String],
        candidateNames: [String],
        existingName: String? = nil
    ) -> String {
        if let id = courseID,
           id > 0,
           let mapped = courseNameByID[id]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !mapped.isEmpty,
           !isTruncatedCourseName(mapped) {
            return mapped
        }

        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !isTruncatedCourseName(trimmed) {
            return trimmed
        }

        if let existing = existingName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty,
           !isTruncatedCourseName(existing),
           trimmed.isEmpty || matchesTruncatedPrefix(rawName: trimmed, candidate: existing) {
            return existing
        }

        if isTruncatedCourseName(trimmed) {
            let prefix = truncatedPrefix(of: trimmed)
            let matches = candidateNames
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && matchesTruncatedPrefix(rawName: trimmed, candidate: $0) }
            if let best = matches.min(by: { lhs, rhs in
                let lhsExact = lhs.hasPrefix(prefix)
                let rhsExact = rhs.hasPrefix(prefix)
                if lhsExact != rhsExact { return lhsExact }
                return lhs.count < rhs.count
            }) {
                return best
            }
        }

        return trimmed
    }

    /// 启动加载缓存时直接修复历史已保存的超星截断课程名，无需等待下次同步。
    static func repairTruncatedCourseNames(
        in items: [ScheduleItem],
        courses: [ChaoxingCourseProgress],
        fallbackCourseNames: [String] = []
    ) -> (items: [ScheduleItem], changed: Bool) {
        var courseNameByID: [Int64: String] = [:]
        for course in courses where !course.courseName.isEmpty {
            courseNameByID[course.courseID] = course.courseName
        }
        let candidates = courses.map(\.courseName) + fallbackCourseNames
        var changed = false
        let repaired = items.map { original -> ScheduleItem in
            guard original.source == .chaoxing, isTruncatedCourseName(original.courseName) else {
                return original
            }
            let parsedCourseID: Int64? = original.sourceURL.flatMap { url in
                let id = ChaoxingClient.queryInt64(url: url, key: "courseId")
                return id > 0 ? id : nil
            }
            let resolved = resolveCourseName(
                original.courseName,
                courseID: parsedCourseID,
                courseNameByID: courseNameByID,
                candidateNames: candidates
            )
            guard resolved != original.courseName else { return original }
            var copy = original
            copy.courseName = resolved
            changed = true
            return copy
        }
        return (repaired, changed)
    }

    /// 将学习通同步结果与既有日程合并，保留全部手动条目、用户备注和手动完成状态。
    static func merge(
        existingItems: [ScheduleItem],
        homework: [ChaoxingRawTask],
        exams: [ChaoxingRawTask],
        courses: [ChaoxingCourseProgress],
        measuredAt: Date,
        tasksSucceeded: Bool,
        coursesSucceeded: Bool,
        syncedCourseIDs: Set<String>? = nil,
        activities: [ChaoxingRawActivity] = [],
        activitiesSucceeded: Bool = true,
        fallbackCourseNames: [String] = []
    ) -> [ScheduleItem] {
        var result: [ScheduleItem] = existingItems.filter { $0.source == .manual }

        var existingByExternalID: [String: ScheduleItem] = [:]
        var oldTaskItems: [ScheduleItem] = []
        var oldCourseItems: [ScheduleItem] = []
        var oldActivityItems: [ScheduleItem] = []

        for item in existingItems where item.source == .chaoxing {
            if let extID = item.externalID, !extID.isEmpty {
                existingByExternalID[extID] = item
                if extID.hasPrefix("course:") {
                    oldCourseItems.append(item)
                } else if extID.hasPrefix("group:") || extID.hasPrefix("discuss:") {
                    oldActivityItems.append(item)
                } else {
                    oldTaskItems.append(item)
                }
            } else {
                oldTaskItems.append(item)
            }
        }

        var courseNameByID: [Int64: String] = [:]
        for course in courses where !course.courseName.isEmpty {
            courseNameByID[course.courseID] = course.courseName
        }
        let allCandidateNames = courses.map(\.courseName) + fallbackCourseNames

        if tasksSucceeded {
            var seenTaskExtIDs = Set<String>()
            for task in homework + exams {
                let prefix = task.isExam ? "exam" : "work"
                let extID = "\(prefix):\(task.taskRefID)"
                guard seenTaskExtIDs.insert(extID).inserted else { continue }

                let existing = existingByExternalID[extID]
                let itemID = existing?.id ?? "cx-\(prefix)-\(task.taskRefID)"
                let resolvedCourseName = Self.resolveCourseName(
                    task.courseName,
                    courseID: task.courseID,
                    courseNameByID: courseNameByID,
                    candidateNames: allCandidateNames,
                    existingName: existing?.courseName
                )

                let preserveManualDeadline = existing?.manualDeadline == true
                let computedDeadline: Date?
                let anchor: Date?
                let remaining: TimeInterval?

                if preserveManualDeadline {
                    computedDeadline = existing?.deadline
                    if let left = task.remainingSeconds {
                        anchor = measuredAt
                        remaining = left
                    } else if task.status.isStudentActionDone {
                        anchor = existing?.deadlineAnchor
                        remaining = existing?.remainingSecondsAtSync
                    } else {
                        anchor = nil
                        remaining = nil
                    }
                } else if let left = task.remainingSeconds {
                    computedDeadline = measuredAt.addingTimeInterval(left)
                    anchor = measuredAt
                    remaining = left
                } else if task.status.isStudentActionDone {
                    computedDeadline = existing?.deadline
                    anchor = existing?.deadlineAnchor
                    remaining = existing?.remainingSecondsAtSync
                } else {
                    computedDeadline = nil
                    anchor = nil
                    remaining = nil
                }

                let remoteDone = task.status.isStudentActionDone
                let manualDone = existing?.manualCompleted ?? false
                let isCompleted = manualDone ? true : remoteDone
                let completedAt: Date? = isCompleted ? (existing?.completedAt ?? measuredAt) : nil

                result.append(ScheduleItem(
                    id: itemID,
                    kind: task.isExam ? .onlineExam : .homework,
                    title: task.title,
                    courseName: resolvedCourseName,
                    startDate: existing?.startDate,
                    endDate: existing?.endDate,
                    deadline: computedDeadline,
                    deadlineAnchor: anchor,
                    remainingSecondsAtSync: remaining,
                    remoteStatusText: task.rawStatus,
                    isAllDay: false,
                    location: "学习通",
                    seat: "",
                    durationMinutes: existing?.durationMinutes,
                    remainingTaskCount: nil,
                    note: existing?.note ?? "",
                    isCompleted: isCompleted,
                    completedAt: completedAt,
                    manualCompleted: manualDone,
                    manualDeadline: preserveManualDeadline,
                    source: .chaoxing,
                    externalID: extID,
                    sourceURL: task.sourceURL,
                    createdAt: existing?.createdAt ?? measuredAt,
                    updatedAt: measuredAt
                ))
            }
        } else {
            result.append(contentsOf: oldTaskItems)
        }

        if coursesSucceeded {
            var seenCourseExtIDs = Set<String>()
            for course in courses {
                if let syncedCourseIDs, !syncedCourseIDs.contains(course.id) {
                    continue
                }
                let extID = "course:\(course.courseID)-\(course.clazzID)"
                guard seenCourseExtIDs.insert(extID).inserted else { continue }

                let existing = existingByExternalID[extID]
                let preserveManualDeadline = existing?.manualDeadline == true
                if course.pendingTaskPoints > 0 {
                    let manualDone = existing?.manualCompleted ?? false
                    let completedAt: Date? = manualDone ? (existing?.completedAt ?? measuredAt) : nil
                    result.append(ScheduleItem(
                        id: existing?.id ?? "cx-course-\(course.courseID)-\(course.clazzID)",
                        kind: .onlineStudy,
                        title: "\(course.courseName) 任务点",
                        courseName: course.courseName,
                        startDate: nil,
                        endDate: nil,
                        deadline: preserveManualDeadline ? existing?.deadline : nil,
                        deadlineAnchor: nil,
                        remainingSecondsAtSync: nil,
                        remoteStatusText: "待完成任务点",
                        isAllDay: false,
                        location: "学习通",
                        seat: "",
                        durationMinutes: nil,
                        remainingTaskCount: course.pendingTaskPoints,
                        note: existing?.note ?? "",
                        isCompleted: manualDone,
                        completedAt: completedAt,
                        manualCompleted: manualDone,
                        manualDeadline: preserveManualDeadline,
                        source: .chaoxing,
                        externalID: extID,
                        sourceURL: course.coursePageURL ?? existing?.sourceURL,
                        createdAt: existing?.createdAt ?? measuredAt,
                        updatedAt: measuredAt
                    ))
                } else if var existing {
                    existing.title = "\(course.courseName) 任务点"
                    existing.courseName = course.courseName
                    existing.location = "学习通"
                    existing.remainingTaskCount = 0
                    existing.remoteStatusText = "已完成"
                    existing.isCompleted = true
                    existing.completedAt = existing.completedAt ?? measuredAt
                    existing.sourceURL = course.coursePageURL ?? existing.sourceURL
                    existing.updatedAt = measuredAt
                    result.append(existing)
                }
            }
        } else {
            result.append(contentsOf: oldCourseItems)
        }

        if activitiesSucceeded {
            let recentEndedCutoff = measuredAt.addingTimeInterval(-7 * 86_400)
            var seenActivityExtIDs = Set<String>()
            for activity in activities {
                let prefix = activity.kind.externalIDPrefix
                let extID = "\(prefix):\(activity.activeID)"
                guard seenActivityExtIDs.insert(extID).inserted else { continue }

                let existing = existingByExternalID[extID]
                if existing == nil && activity.status == .completed {
                    if let endDate = activity.endDate, endDate < recentEndedCutoff {
                        continue
                    }
                    if activity.endDate == nil {
                        continue
                    }
                }

                let remoteDeadline = activity.endDate ?? activity.remainingSeconds.map { measuredAt.addingTimeInterval($0) }
                let remoteRemaining = remoteDeadline.map { $0.timeIntervalSince(measuredAt) }
                let preserveManualDeadline = existing?.manualDeadline == true
                let computedDeadline: Date?
                let anchor: Date?
                let remaining: TimeInterval?

                if preserveManualDeadline {
                    computedDeadline = existing?.deadline
                    if let remoteRemaining {
                        anchor = measuredAt
                        remaining = remoteRemaining
                    } else if activity.status.isStudentActionDone {
                        anchor = existing?.deadlineAnchor
                        remaining = existing?.remainingSecondsAtSync
                    } else {
                        anchor = nil
                        remaining = nil
                    }
                } else if let remoteDeadline, let remoteRemaining {
                    computedDeadline = remoteDeadline
                    anchor = measuredAt
                    remaining = remoteRemaining
                } else if activity.status.isStudentActionDone {
                    computedDeadline = existing?.deadline
                    anchor = existing?.deadlineAnchor
                    remaining = existing?.remainingSecondsAtSync
                } else {
                    computedDeadline = nil
                    anchor = nil
                    remaining = nil
                }

                let remoteDone = activity.status.isStudentActionDone
                let manualDone = existing?.manualCompleted ?? false
                let isCompleted = manualDone ? true : remoteDone
                let completedAt: Date? = isCompleted ? (existing?.completedAt ?? measuredAt) : nil

                result.append(ScheduleItem(
                    id: existing?.id ?? "cx-\(prefix)-\(activity.activeID)",
                    kind: .homework,
                    title: activity.title,
                    courseName: activity.courseName,
                    startDate: existing?.startDate ?? activity.startDate,
                    endDate: existing?.endDate,
                    deadline: computedDeadline,
                    deadlineAnchor: anchor,
                    remainingSecondsAtSync: remaining,
                    remoteStatusText: activity.rawStatus,
                    isAllDay: false,
                    location: "学习通",
                    seat: "",
                    durationMinutes: existing?.durationMinutes,
                    remainingTaskCount: nil,
                    note: existing?.note ?? "",
                    isCompleted: isCompleted,
                    completedAt: completedAt,
                    manualCompleted: manualDone,
                    manualDeadline: preserveManualDeadline,
                    source: .chaoxing,
                    externalID: extID,
                    sourceURL: activity.sourceURL,
                    createdAt: existing?.createdAt ?? measuredAt,
                    updatedAt: measuredAt
                ))
            }
        } else {
            result.append(contentsOf: oldActivityItems)
        }

        return ScheduleStore.sorted(result)
    }
}
