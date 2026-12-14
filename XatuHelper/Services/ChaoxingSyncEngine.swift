import Foundation

/// 学习通全量同步与本地 ScheduleItem 合并引擎（纯 Foundation，无 UI 依赖）。
enum ChaoxingSyncEngine {
    /// 自动同步最小间隔：每小时最多自动 1 次。
    static let autoSyncMinimumInterval: TimeInterval = 60 * 60

    static func shouldAutoSync(lastSyncedAt: Date?, now: Date = Date()) -> Bool {
        guard let lastSyncedAt else { return true }
        return now.timeIntervalSince(lastSyncedAt) >= autoSyncMinimumInterval
    }

    struct SyncResult {
        var homework: [ChaoxingRawTask]
        var exams: [ChaoxingRawTask]
        var courses: [ChaoxingCourseProgress]
        var warnings: [String]
        var measuredAt: Date
    }

    /// 串行执行学习通同步：作业列表 -> 考试列表 -> 课程列表 -> 逐课未完成任务点。
    static func syncAll(
        cookieHeader: String,
        previousCourses: [ChaoxingCourseProgress],
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> SyncResult {
        let client = ChaoxingClient(cookieHeader: cookieHeader)

        onProgress?("正在读取学习通作业列表…")
        let homework = try await client.fetchHomework()

        onProgress?("正在读取学习通考试列表…")
        let exams = try await client.fetchExams()

        onProgress?("正在读取学习通课程列表…")
        let courses = try await client.fetchCourses()

        var warnings: [String] = []
        var progressList: [ChaoxingCourseProgress] = []
        progressList.reserveCapacity(courses.count)

        for (index, course) in courses.enumerated() {
            try Task.checkCancellation()
            onProgress?("正在读取课程任务点 \(index + 1)/\(courses.count)：\(course.courseName)")
            do {
                let points = try await client.fetchPendingTaskPoints(
                    courseID: course.courseID,
                    clazzID: course.clazzID,
                    personID: course.personID
                )
                progressList.append(ChaoxingCourseProgress(
                    courseID: course.courseID,
                    clazzID: course.clazzID,
                    personID: course.personID,
                    courseName: course.courseName,
                    clazzName: course.clazzName,
                    isRetired: course.isRetired,
                    pendingTaskPoints: points.pendingTotal,
                    leaves: points.leaves
                ))
            } catch ChaoxingError.authExpired {
                throw ChaoxingError.authExpired
            } catch {
                warnings.append("\(course.courseName)：任务点读取失败（\(error.localizedDescription)）")
                if let cached = previousCourses.first(where: {
                    $0.courseID == course.courseID && $0.clazzID == course.clazzID
                }) {
                    var preserved = cached
                    if preserved.personID <= 0 {
                        preserved.personID = course.personID
                    }
                    progressList.append(preserved)
                }
            }
        }

        return SyncResult(
            homework: homework,
            exams: exams,
            courses: progressList,
            warnings: warnings,
            measuredAt: Date()
        )
    }

    /// 将学习通同步结果与既有日程合并，保留全部手动条目、用户备注和手动完成状态。
    static func merge(
        existingItems: [ScheduleItem],
        homework: [ChaoxingRawTask],
        exams: [ChaoxingRawTask],
        courses: [ChaoxingCourseProgress],
        measuredAt: Date,
        tasksSucceeded: Bool,
        coursesSucceeded: Bool
    ) -> [ScheduleItem] {
        var result: [ScheduleItem] = existingItems.filter { $0.source == .manual }

        var existingByExternalID: [String: ScheduleItem] = [:]
        var oldTaskItems: [ScheduleItem] = []
        var oldCourseItems: [ScheduleItem] = []

        for item in existingItems where item.source == .chaoxing {
            if let extID = item.externalID, !extID.isEmpty {
                existingByExternalID[extID] = item
                if extID.hasPrefix("course:") {
                    oldCourseItems.append(item)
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

        if tasksSucceeded {
            var seenTaskExtIDs = Set<String>()
            for task in homework + exams {
                let prefix = task.isExam ? "exam" : "work"
                let extID = "\(prefix):\(task.taskRefID)"
                guard seenTaskExtIDs.insert(extID).inserted else { continue }

                let existing = existingByExternalID[extID]
                let itemID = existing?.id ?? "cx-\(prefix)-\(task.taskRefID)"
                let resolvedCourseName: String
                if task.isExam {
                    resolvedCourseName = courseNameByID[task.courseID] ?? task.courseName
                } else {
                    resolvedCourseName = task.courseName
                }

                let preserveManualDeadline = existing?.manualDeadline == true
                let computedDeadline: Date?
                let anchor: Date?
                let remaining: TimeInterval?
                if preserveManualDeadline {
                    computedDeadline = existing?.deadline
                    anchor = existing?.deadlineAnchor
                    remaining = existing?.remainingSecondsAtSync
                } else if let left = task.remainingSeconds {
                    computedDeadline = measuredAt.addingTimeInterval(left)
                    anchor = measuredAt
                    remaining = left
                } else {
                    computedDeadline = existing?.deadline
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
                let extID = "course:\(course.courseID)-\(course.clazzID)"
                guard seenCourseExtIDs.insert(extID).inserted else { continue }

                let existing = existingByExternalID[extID]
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
                        deadline: existing?.deadline,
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
                        manualDeadline: existing?.manualDeadline ?? false,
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

        return ScheduleStore.sorted(result)
    }
}
