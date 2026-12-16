import Foundation

@main
struct ChaoxingTests {
    static func main() {
        testParseRemaining()
        testParseHomework()
        testParseExams()
        testParseCourses()
        testParseTaskPoints()
        testCookieHelper()
        testSyncEngineMerge()
        testDeadlineNoDeadlineBucket()
        testAutoSyncThrottleAndManualDeadlinePreservation()
        testDeadlineRestoreAndAnchorPreservation()
        testSelectiveCourseClassificationAndNormalization()
        testGroupTaskAndTopicDiscussParsingAndMerge()
        print("Passed ChaoxingTests")
    }

    private static func testParseRemaining() {
        precondition(ChaoxingClient.parseRemaining(nil) == nil)
        precondition(ChaoxingClient.parseRemaining("") == nil)
        precondition(ChaoxingClient.parseRemaining("已结束") == nil)
        precondition(ChaoxingClient.parseRemaining("2天3小时15分钟") == TimeInterval(2 * 86_400 + 3 * 3_600 + 15 * 60))
        precondition(ChaoxingClient.parseRemaining("45分钟") == TimeInterval(45 * 60))
        precondition(ChaoxingClient.parseRemaining("5小时") == TimeInterval(5 * 3_600))
    }

    private static func testParseHomework() {
        let html = """
        <ul>
          <li data="https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial?taskrefId=1001&amp;courseId=2001&amp;clazzId=3001">
            <div aria-label="作业名称第3章习题 &amp; 实验作业状态未提交所属课程《高等数学》剩余时间2天3小时"></div>
          </li>
          <li data="https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial?taskrefId=1002&amp;courseId=2002">
            <div aria-label="作业名称阶段测验报告作业状态待批阅所属课程《计算机网络》"></div>
          </li>
        </ul>
        """
        let tasks = ChaoxingClient.parseHomework(html: html)
        precondition(tasks.count == 2)

        precondition(tasks[0].taskRefID == 1001)
        precondition(tasks[0].courseID == 2001)
        precondition(tasks[0].title == "第3章习题 & 实验")
        precondition(tasks[0].courseName == "高等数学")
        precondition(tasks[0].status == .notStarted)
        precondition(!tasks[0].status.isStudentActionDone)
        precondition(tasks[0].remainingSeconds == TimeInterval(2 * 86_400 + 3 * 3_600))
        precondition(tasks[0].sourceURL == "https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial?taskrefId=1001&courseId=2001&clazzId=3001")
        precondition(!tasks[0].isExam)

        precondition(tasks[1].taskRefID == 1002)
        precondition(tasks[1].status == .inProgress)
        precondition(tasks[1].status.isStudentActionDone)
        precondition(tasks[1].remainingSeconds == nil)
    }

    private static func testParseExams() {
        let html = """
        <ul>
          <li data="/exam-ans/exam/phone/task-exam?taskrefId=5001&amp;courseId=2001">
            <div class="tit" aria-label='考试名称：信号与系统期中测试;
              考试状态：未交;
              剩余时间：1天4小时30分钟
            '></div>
          </li>
          <li data="/exam-ans/exam/phone/task-exam?taskrefId=5002&courseId=2002">
            <div class="tit" aria-label='考试名称：大学英语期末; 考试状态：已完成; '></div>
          </li>
        </ul>
        """
        let exams = ChaoxingClient.parseExams(html: html)
        precondition(exams.count == 2)

        precondition(exams[0].taskRefID == 5001)
        precondition(exams[0].courseID == 2001)
        precondition(exams[0].title == "信号与系统期中测试")
        precondition(exams[0].status == .notStarted)
        precondition(exams[0].remainingSeconds == TimeInterval(86_400 + 4 * 3_600 + 30 * 60))
        precondition(exams[0].sourceURL == "https://mooc1-api.chaoxing.com/exam-ans/exam/phone/task-exam?taskrefId=5001&courseId=2001")
        precondition(exams[0].isExam)

        precondition(exams[1].taskRefID == 5002)
        precondition(exams[1].status == .completed)
        precondition(exams[1].status.isStudentActionDone)
        precondition(exams[1].remainingSeconds == nil)
    }

    private static func testParseCourses() {
        let json = """
        {
          "result": 1,
          "channelList": [
            {
              "content": {
                "id": 153050293,
                "cpi": 500602665,
                "name": "2026-2027-1-通信",
                "state": 0,
                "isretire": 1,
                "course": {
                  "data": [{ "id": 244459960, "name": "信号与系统", "enddate": 1700000000000 }]
                }
              }
            },
            {
              "content": {
                "id": 888,
                "cpi": 999,
                "name": "已结课班级",
                "state": 1,
                "isretire": 0,
                "course": {
                  "data": [{ "id": 777, "name": "" }]
                }
              }
            },
            {
              "content": {
                "id": 0,
                "cpi": 999,
                "name": "无效三元组",
                "course": { "data": [{ "id": 123, "name": "无效课" }] }
              }
            }
          ]
        }
        """
        let courses = ChaoxingClient.parseCourses(jsonData: Data(json.utf8))
        precondition(courses.count == 2)

        // 三元组不错位：clazzId=content.id, courseId=course.data[0].id, personId=content.cpi
        // state == 0 时即使 isretire == 1 或 course.data[0].enddate 过期，也不应误判为已结课
        precondition(courses[0].clazzID == 153050293)
        precondition(courses[0].courseID == 244459960)
        precondition(courses[0].personID == 500602665)
        precondition(courses[0].courseName == "信号与系统")
        precondition(courses[0].isRetired == false)
        precondition(courses[0].endDate == nil)
        precondition(courses[0].coursePageURL == "https://mooc1-2.chaoxing.com/visit/stucoursemiddle?courseid=244459960&clazzid=153050293&vc=1&cpi=500602665")

        precondition(courses[1].courseName == "已结课班级")
        precondition(courses[1].isRetired == true)
    }

    private static func testParseTaskPoints() {
        // 1. 缺失「待完成任务点」区块 -> 0
        let emptyResult = ChaoxingClient.parseTaskPoints(html: "<html><title>信号与系统-首页</title></html>")
        precondition(emptyResult.pendingTotal == 0 && emptyResult.leaves.isEmpty)

        // 2. 混合结构：
        // - 第2章（父层无计数）下有 2.1（无子，计 2 个）和 2.2（父层汇总 3，跳过；子 2.2.1 计 1，2.2.2 计 2）
        // - 第3章（父层有汇总计数 4，但下面有 3.1/3.2，父层跳过；且 3.1 无 jobCount 不应误吸 3.2 的计数）
        let nestedHTML = """
        <span class="charter">待完成任务点</span>
        <div class="timeline">
          <div class="units">
            <h2 class="levelfirst clearfix">
              <span class="chapterNumber">第2章</span>
              <span class="articlename" title="信号分析"></span>
            </h2>
            <div class="leveltwo">
              <span class="chapterNumber">2.1</span>
              <span class="articlename" title="LTI系统响应"></span>
              <input type="hidden" value="2" class="knowledgeJobCount"/>
            </div>
            <div class="leveltwo">
              <span class="chapterNumber">2.2</span>
              <span class="articlename" title="频域分析"></span>
              <input type="hidden" value="3" class="knowledgeJobCount"/>
              <div class="levelthree">
                <span class="chapterNumber">2.2.1</span>
                <span class="articlename" title="频率响应"></span>
                <input type="hidden" value="1" class="knowledgeJobCount"/>
              </div>
              <div class="levelthree">
                <span class="chapterNumber">2.2.2</span>
                <span class="articlename" title="滤波器"></span>
                <input type="hidden" value="2" class="knowledgeJobCount"/>
              </div>
            </div>
          </div>
          <div class="units">
            <h2 class="levelfirst clearfix">
              <span class="chapterNumber">第3章</span>
              <span class="articlename" title="拉普拉斯变换"></span>
              <input type="hidden" value="4" class="knowledgeJobCount"/>
            </h2>
            <div class="leveltwo">
              <span class="chapterNumber">3.1</span>
              <span class="articlename" title="已完成小节"></span>
            </div>
            <div class="leveltwo">
              <span class="chapterNumber">3.2</span>
              <span class="articlename" title="收敛域"></span>
              <input type="hidden" value="4" class="knowledgeJobCount"/>
            </div>
          </div>
        </div>
        """
        let parsed = ChaoxingClient.parseTaskPoints(html: nestedHTML)
        precondition(parsed.pendingTotal == 2 + 1 + 2 + 4)
        precondition(parsed.leaves.map(\.chapterNumber) == ["2.1", "2.2.1", "2.2.2", "3.2"])
        precondition(parsed.leaves.map(\.pendingCount) == [2, 1, 2, 4])
    }

    private static func testCookieHelper() {
        let passportJSESSION = HTTPCookie(properties: [
            .domain: "passport2.chaoxing.com",
            .path: "/",
            .name: "JSESSIONID",
            .value: "passport-session"
        ])!
        let moocJSESSION = HTTPCookie(properties: [
            .domain: "mooc1-api.chaoxing.com",
            .path: "/",
            .name: "JSESSIONID",
            .value: "mooc-session"
        ])!
        let uidCookie = HTTPCookie(properties: [
            .domain: ".chaoxing.com",
            .path: "/",
            .name: "_uid",
            .value: "12345678"
        ])!
        let unrelated = HTTPCookie(properties: [
            .domain: ".example.com",
            .path: "/",
            .name: "other",
            .value: "abc"
        ])!

        let session = ChaoxingCookieHelper.extractSession(from: [passportJSESSION, moocJSESSION, uidCookie, unrelated])
        precondition(session != nil)
        precondition(session?.uid == "12345678")
        precondition(session?.cookieHeader.contains("JSESSIONID=mooc-session") == true)
        precondition(session?.cookieHeader.contains("other=abc") == false)

        let pasted = ChaoxingCookieHelper.parsePastedCookieHeader("Cookie: \"_uid=987654; vc3=xyz\nUID=987654\"")
        precondition(pasted?.uid == "987654")
        precondition(pasted?.cookieHeader == "_uid=987654; vc3=xyz; UID=987654")
        precondition(ChaoxingCookieHelper.parsePastedCookieHeader("vc3=only_no_uid") == nil)
    }

    private static func testSyncEngineMerge() {
        let baseDate = Date(timeIntervalSince1970: 1_797_200_000)
        let manual = ScheduleItem(id: "manual-1", kind: .event, title: "班会", startDate: baseDate)
        let oldManualCompletedHW = ScheduleItem(
            id: "cx-work-1001",
            kind: .homework,
            title: "旧作业",
            courseName: "高等数学",
            note: "我的笔记",
            isCompleted: true,
            manualCompleted: true,
            source: .chaoxing,
            externalID: "work:1001"
        )
        let oldClearedCourse = ScheduleItem(
            id: "cx-course-244-153",
            kind: .onlineStudy,
            title: "概率论 任务点",
            courseName: "概率论",
            remainingTaskCount: 5,
            isCompleted: false,
            source: .chaoxing,
            externalID: "course:244-153"
        )

        let tasks = [
            ChaoxingRawTask(
                taskRefID: 1001, courseID: 2001, title: "第3章习题", courseName: "高等数学",
                rawStatus: "未提交", status: .notStarted, remainingSeconds: 3600 * 5,
                sourceURL: "https://mooc1-api.chaoxing.com/work/1001", isExam: false
            ),
            ChaoxingRawTask(
                taskRefID: 1002, courseID: 2001, title: "第4章习题", courseName: "高等数学",
                rawStatus: "待批阅", status: .inProgress, remainingSeconds: nil,
                sourceURL: "https://mooc1-api.chaoxing.com/work/1002", isExam: false
            )
        ]
        let exams = [
            ChaoxingRawTask(
                taskRefID: 5001, courseID: 244, title: "概率论阶段考", courseName: "概率论阶段考",
                rawStatus: "未交", status: .notStarted, remainingSeconds: 86_400,
                sourceURL: "https://mooc1-api.chaoxing.com/exam/5001", isExam: true
            )
        ]
        let courses = [
            ChaoxingCourseProgress(
                courseID: 244, clazzID: 153, personID: 901, courseName: "概率论",
                clazzName: "2026秋", isRetired: false, pendingTaskPoints: 0, leaves: []
            ),
            ChaoxingCourseProgress(
                courseID: 2001, clazzID: 3001, personID: 902, courseName: "高等数学",
                clazzName: "高数1班", isRetired: false, pendingTaskPoints: 13, leaves: []
            )
        ]

        let merged = ChaoxingSyncEngine.merge(
            existingItems: [manual, oldManualCompletedHW, oldClearedCourse],
            homework: tasks,
            exams: exams,
            courses: courses,
            measuredAt: baseDate,
            tasksSucceeded: true,
            coursesSucceeded: true
        )

        // 手动条目保留
        precondition(merged.contains(where: { $0.id == "manual-1" }))

        // 手动完成不回退，且保留笔记、写入相对基准
        let hw1001 = merged.first(where: { $0.externalID == "work:1001" })!
        precondition(hw1001.isCompleted == true && hw1001.manualCompleted == true)
        precondition(hw1001.note == "我的笔记")
        precondition(hw1001.deadlineAnchor == baseDate)
        precondition(hw1001.remainingSecondsAtSync == 3600 * 5)
        precondition(hw1001.resolvedDeadline == baseDate.addingTimeInterval(3600 * 5))

        // 待批阅视为学生侧完成
        let hw1002 = merged.first(where: { $0.externalID == "work:1002" })!
        precondition(hw1002.isCompleted == true && hw1002.remoteStatusText == "待批阅")

        // 考试通过 courseID 回填课程名
        let exam5001 = merged.first(where: { $0.externalID == "exam:5001" })!
        precondition(exam5001.kind == .onlineExam && exam5001.courseName == "概率论")

        // 课程任务点汇总为 1 条，不拆分叶子
        let mathCourse = merged.first(where: { $0.externalID == "course:2001-3001" })!
        precondition(mathCourse.kind == .onlineStudy && mathCourse.remainingTaskCount == 13 && !mathCourse.isCompleted)

        // 任务点归零后自动标为已完成
        let probCourse = merged.first(where: { $0.externalID == "course:244-153" })!
        precondition(probCourse.isCompleted == true && probCourse.remainingTaskCount == 0)

        // 失败时保留旧缓存
        let keptOnFail = ChaoxingSyncEngine.merge(
            existingItems: merged,
            homework: [],
            exams: [],
            courses: [],
            measuredAt: baseDate.addingTimeInterval(600),
            tasksSucceeded: false,
            coursesSucceeded: false
        )
        precondition(keptOnFail.count == merged.count)
    }

    private static func testDeadlineNoDeadlineBucket() {
        let now = Date(timeIntervalSince1970: 1_797_200_000)
        let studyNoDDL = ScheduleItem(
            id: "cx-course-1-1",
            kind: .onlineStudy,
            title: "信号与系统 任务点",
            courseName: "信号与系统",
            remainingTaskCount: 13,
            source: .chaoxing
        )
        let hwWithDDL = ScheduleItem(
            id: "cx-work-2",
            kind: .homework,
            title: "第1次作业",
            deadline: now.addingTimeInterval(3600),
            source: .chaoxing
        )
        let buckets = ScheduleAggregator.deadlineBuckets(from: [studyNoDDL, hwWithDDL], now: now)
        precondition(buckets.map(\.urgency) == [.today, .noDeadline])
        precondition(buckets.last?.items.map(\.id) == ["cx-course-1-1"])
    }

    private static func testAutoSyncThrottleAndManualDeadlinePreservation() {
        let now = Date(timeIntervalSince1970: 1_797_300_000)
        precondition(ChaoxingSyncEngine.shouldAutoSync(lastSyncedAt: nil, now: now) == true)
        precondition(ChaoxingSyncEngine.shouldAutoSync(lastSyncedAt: now.addingTimeInterval(-59 * 60), now: now) == false)
        precondition(ChaoxingSyncEngine.shouldAutoSync(lastSyncedAt: now.addingTimeInterval(-60 * 60), now: now) == true)

        let customDeadline = now.addingTimeInterval(48 * 3600)
        let manualDDLTask = ScheduleItem(
            id: "cx-work-2001",
            kind: .homework,
            title: "定制截止时间作业",
            courseName: "高等数学",
            deadline: customDeadline,
            manualDeadline: true,
            source: .chaoxing,
            externalID: "work:2001"
        )
        let clearedDDLTask = ScheduleItem(
            id: "cx-work-2002",
            kind: .homework,
            title: "用户主动清空截止时间",
            courseName: "高等数学",
            deadline: nil,
            manualDeadline: true,
            source: .chaoxing,
            externalID: "work:2002"
        )
        let autoDDLTask = ScheduleItem(
            id: "cx-work-2003",
            kind: .homework,
            title: "跟随远端作业",
            courseName: "高等数学",
            deadline: now.addingTimeInterval(3600),
            manualDeadline: false,
            source: .chaoxing,
            externalID: "work:2003"
        )

        let remoteTasks = [
            ChaoxingRawTask(
                taskRefID: 2001, courseID: 1, title: "定制截止时间作业", courseName: "高等数学",
                rawStatus: "未提交", status: .notStarted, remainingSeconds: 7200,
                sourceURL: "https://mooc1-api.chaoxing.com/work/2001", isExam: false
            ),
            ChaoxingRawTask(
                taskRefID: 2002, courseID: 1, title: "用户主动清空截止时间", courseName: "高等数学",
                rawStatus: "未提交", status: .notStarted, remainingSeconds: 7200,
                sourceURL: "https://mooc1-api.chaoxing.com/work/2002", isExam: false
            ),
            ChaoxingRawTask(
                taskRefID: 2003, courseID: 1, title: "跟随远端作业", courseName: "高等数学",
                rawStatus: "未提交", status: .notStarted, remainingSeconds: 10800,
                sourceURL: "https://mooc1-api.chaoxing.com/work/2003", isExam: false
            )
        ]

        let merged = ChaoxingSyncEngine.merge(
            existingItems: [manualDDLTask, clearedDDLTask, autoDDLTask],
            homework: remoteTasks,
            exams: [],
            courses: [],
            measuredAt: now,
            tasksSucceeded: true,
            coursesSucceeded: true
        )

        let item2001 = merged.first(where: { $0.externalID == "work:2001" })!
        precondition(item2001.manualDeadline == true)
        precondition(item2001.resolvedDeadline == customDeadline)

        let item2002 = merged.first(where: { $0.externalID == "work:2002" })!
        precondition(item2002.manualDeadline == true)
        precondition(item2002.resolvedDeadline == nil)

        let item2003 = merged.first(where: { $0.externalID == "work:2003" })!
        precondition(item2003.manualDeadline == false)
        precondition(item2003.resolvedDeadline == now.addingTimeInterval(10800))
    }

    private static func testDeadlineRestoreAndAnchorPreservation() {
        let now = Date(timeIntervalSince1970: 1_797_300_000)
        let remoteDeadline = now.addingTimeInterval(3600 * 6)
        let customDeadline = now.addingTimeInterval(3600 * 48)

        // 1. 手动覆盖后仍保留远端锚点，syncedChaoxingDeadline 保持准确，resolvedDeadline 使用手动时间（含清空为 nil）
        let editedItem = ScheduleItem(
            id: "cx-work-3001",
            kind: .homework,
            title: "可恢复作业",
            courseName: "高等数学",
            deadline: customDeadline,
            deadlineAnchor: now,
            remainingSecondsAtSync: 3600 * 6,
            manualDeadline: true,
            source: .chaoxing,
            externalID: "work:3001"
        )
        precondition(editedItem.resolvedDeadline == customDeadline)
        precondition(editedItem.syncedChaoxingDeadline == remoteDeadline)

        var clearedItem = editedItem
        clearedItem.deadline = nil
        precondition(clearedItem.resolvedDeadline == nil)
        precondition(clearedItem.syncedChaoxingDeadline == remoteDeadline)

        // 2. 后续同步期间即使 manualDeadline == true，仍静默更新远端锚点时间
        let refreshedNow = now.addingTimeInterval(3600)
        let refreshedTasks = [
            ChaoxingRawTask(
                taskRefID: 3001, courseID: 1, title: "可恢复作业", courseName: "高等数学",
                rawStatus: "未提交", status: .notStarted, remainingSeconds: 3600 * 8,
                sourceURL: "https://mooc1-api.chaoxing.com/work/3001", isExam: false
            )
        ]
        let mergedManual = ChaoxingSyncEngine.merge(
            existingItems: [editedItem],
            homework: refreshedTasks,
            exams: [],
            courses: [],
            measuredAt: refreshedNow,
            tasksSucceeded: true,
            coursesSucceeded: true
        )
        let updatedManual = mergedManual.first(where: { $0.externalID == "work:3001" })!
        precondition(updatedManual.manualDeadline == true)
        precondition(updatedManual.resolvedDeadline == customDeadline)
        precondition(updatedManual.syncedChaoxingDeadline == refreshedNow.addingTimeInterval(3600 * 8))

        // 3. 点击恢复后立即回到学习通同步时间
        var restored = updatedManual
        restored.manualDeadline = false
        restored.deadline = restored.syncedChaoxingDeadline
        precondition(restored.resolvedDeadline == refreshedNow.addingTimeInterval(3600 * 8))

        // 4. 课程任务点（onlineStudy）恢复默认会清空手动设置的 deadline 并保持为 nil
        var courseStudy = ScheduleItem(
            id: "cx-course-10-20",
            kind: .onlineStudy,
            title: "概率论 任务点",
            courseName: "概率论",
            deadline: customDeadline,
            remainingTaskCount: 4,
            manualDeadline: true,
            source: .chaoxing,
            externalID: "course:10-20"
        )
        courseStudy.manualDeadline = false
        courseStudy.deadline = courseStudy.syncedChaoxingDeadline
        precondition(courseStudy.resolvedDeadline == nil)

        let mergedStudy = ChaoxingSyncEngine.merge(
            existingItems: [courseStudy],
            homework: [],
            exams: [],
            courses: [ChaoxingCourseProgress(
                courseID: 10, clazzID: 20, personID: 30, courseName: "概率论",
                clazzName: "2026秋", isRetired: false, pendingTaskPoints: 4, leaves: []
            )],
            measuredAt: refreshedNow,
            tasksSucceeded: true,
            coursesSucceeded: true,
            syncedCourseIDs: ["10-20"]
        )
        let syncedStudy = mergedStudy.first(where: { $0.externalID == "course:10-20" })!
        precondition(syncedStudy.manualDeadline == false && syncedStudy.resolvedDeadline == nil)
    }

    private static func testSelectiveCourseClassificationAndNormalization() {
        // 1. 课名归一化与模糊匹配
        let normA = ChaoxingSyncEngine.normalizeCourseName("信号与系统A")
        let normPlain = ChaoxingSyncEngine.normalizeCourseName("信号与系统")
        precondition(normA == normPlain)
        precondition(ChaoxingSyncEngine.normalizeCourseName("2026秋-高等数学(上)") == ChaoxingSyncEngine.normalizeCourseName("高等数学"))
        precondition(ChaoxingSyncEngine.normalizeCourseName("大学英语（三）") == ChaoxingSyncEngine.normalizeCourseName("大学英语"))
        precondition(!ChaoxingSyncEngine.matchesTimetable(courseName: "大学物理", normalizedTimetableNames: [ChaoxingSyncEngine.normalizeCourseName("物理化学")]))

        // 2. 74 门历史/活跃课程智能分类
        let now = Date(timeIntervalSince1970: 1_797_300_000)
        var courses: [ChaoxingCourseInfo] = [
            ChaoxingCourseInfo(courseID: 1, clazzID: 101, personID: 1, clazzName: "26秋", courseName: "信号与系统A", isRetired: false, endDate: now.addingTimeInterval(-60 * 86_400)),
            ChaoxingCourseInfo(courseID: 2, clazzID: 102, personID: 1, clazzName: "26秋", courseName: "形式与政策", isRetired: false),
            ChaoxingCourseInfo(courseID: 3, clazzID: 103, personID: 1, clazzName: "24秋", courseName: "军事理论", isRetired: true),
            ChaoxingCourseInfo(courseID: 4, clazzID: 104, personID: 1, clazzName: "25春", courseName: "未结课但带旧截止时间的非课表课", isRetired: false, endDate: now.addingTimeInterval(-60 * 86_400)),
            ChaoxingCourseInfo(courseID: 5, clazzID: 105, personID: 1, clazzName: "26秋", courseName: "被用户关闭的课表课", isRetired: false),
            ChaoxingCourseInfo(courseID: 6, clazzID: 106, personID: 1, clazzName: "24春", courseName: "用户钉选的老课", isRetired: true)
        ]
        for idx in 7...74 {
            courses.append(ChaoxingCourseInfo(
                courseID: Int64(idx), clazzID: Int64(100 + idx), personID: 1,
                clazzName: "历史学期", courseName: "历史课程\(idx)", isRetired: idx % 2 == 0
            ))
        }

        let reasons = ChaoxingSyncEngine.classifyCourses(
            courses,
            activeTaskCourseIDs: [2],
            timetableCourseNames: ["信号与系统", "被用户关闭的课表课"],
            trackedCourseIDs: ["6-106"],
            excludedCourseIDs: ["5-105"],
            now: now
        )

        precondition(reasons["1-101"] == .currentTimetable)
        precondition(reasons["2-102"] == .activeTask)
        precondition(reasons["3-103"] == .retired)
        precondition(reasons["4-104"] == .inactiveHistory)
        precondition(reasons["5-105"] == .excluded)
        precondition(reasons["6-106"] == .pinned)
        precondition(reasons["7-107"] == .inactiveHistory)
        precondition(reasons["8-108"] == .retired)

        let fetchCount = courses.filter { reasons[$0.id]?.shouldFetch == true }.count
        precondition(fetchCount == 3)

        // 3. 无课表、无任务、无钉选时，仅兜底最多 fallbackCourseLimit 门非结课课
        let activeOnlyCourses = (1...30).map { idx in
            ChaoxingCourseInfo(courseID: Int64(idx), clazzID: Int64(idx), personID: 1, clazzName: "", courseName: "课程\(idx)", isRetired: false)
        }
        let fallbackReasons = ChaoxingSyncEngine.classifyCourses(
            activeOnlyCourses,
            activeTaskCourseIDs: [],
            timetableCourseNames: [],
            trackedCourseIDs: [],
            excludedCourseIDs: [],
            now: now
        )
        let fallbackCount = activeOnlyCourses.filter { fallbackReasons[$0.id]?.shouldFetch == true }.count
        precondition(fallbackCount == ChaoxingSyncEngine.fallbackCourseLimit)

        // 4. merge 传入 syncedCourseIDs：考试仍能从全量 74 门课程中回填课程名，但未同步课程不会生成陈旧任务点 DDL
        let skippedCourseProgress = ChaoxingCourseProgress(
            courseID: 50, clazzID: 150, personID: 1, courseName: "大学英语", clazzName: "", isRetired: false, pendingTaskPoints: 0, leaves: []
        )
        let syncedCourseProgress = ChaoxingCourseProgress(
            courseID: 1, clazzID: 101, personID: 1, courseName: "信号与系统A", clazzName: "", isRetired: false, pendingTaskPoints: 3, leaves: []
        )
        let staleItem = ScheduleItem(
            id: "cx-course-50-150", kind: .onlineStudy, title: "大学英语 任务点", courseName: "大学英语",
            remainingTaskCount: 5, source: .chaoxing, externalID: "course:50-150"
        )
        let examFromSkippedCourse = ChaoxingRawTask(
            taskRefID: 8001, courseID: 50, title: "期末机考", courseName: "期末机考",
            rawStatus: "未交", status: .notStarted, remainingSeconds: 3600,
            sourceURL: "https://mooc1-api.chaoxing.com/exam/8001", isExam: true
        )
        let selectiveMerged = ChaoxingSyncEngine.merge(
            existingItems: [staleItem],
            homework: [],
            exams: [examFromSkippedCourse],
            courses: [skippedCourseProgress, syncedCourseProgress],
            measuredAt: now,
            tasksSucceeded: true,
            coursesSucceeded: true,
            syncedCourseIDs: ["1-101"]
        )
        precondition(selectiveMerged.first(where: { $0.externalID == "exam:8001" })?.courseName == "大学英语")
        precondition(selectiveMerged.contains(where: { $0.externalID == "course:1-101" }))
        precondition(!selectiveMerged.contains(where: { $0.externalID == "course:50-150" }))
    }

    private static func testGroupTaskAndTopicDiscussParsingAndMerge() {
        let now = Date(timeIntervalSince1970: 1_797_300_000)
        let activeEndMs = Int64((now.timeIntervalSince1970 + 17 * 3600) * 1000)
        let recentEndedMs = Int64((now.timeIntervalSince1970 - 2 * 86_400) * 1000)
        let ancientEndedMs = Int64((now.timeIntervalSince1970 - 30 * 86_400) * 1000)

        let activeListJSON = """
        {
          "result": 1,
          "data": {
            "activeList": [
              {
                "id": 5000188911406,
                "activeType": 35,
                "nameOne": "虚拟仿真实验",
                "nameFour": "剩余:17小时",
                "status": 1,
                "userStatus": 1,
                "startTime": 1796281303000,
                "endTime": \(activeEndMs)
              },
              {
                "id": 5000186264003,
                "activeType": 5,
                "nameOne": "分页基本地址变化过程讨论",
                "nameFour": "12-14 16:39",
                "status": 2,
                "startTime": 1796027969000,
                "endTime": \(recentEndedMs)
              },
              {
                "id": 5000100000001,
                "activeType": 5,
                "nameOne": "很久以前的主题讨论",
                "status": 2,
                "startTime": 1790000000000,
                "endTime": \(ancientEndedMs)
              },
              {
                "id": 5000199999999,
                "activeType": 2,
                "nameOne": "课堂签到",
                "status": 1
              }
            ]
          }
        }
        """

        let parsed = ChaoxingClient.parseCourseActivities(
            jsonData: Data(activeListJSON.utf8),
            courseID: 266002740,
            clazzID: 151703822,
            courseName: "操作系统",
            fid: "18328",
            personID: 998877
        )
        // 仅提取分组任务(35)和主题讨论(5)，忽略签到(2)
        precondition(parsed.count == 3)
        precondition(parsed[0].kind == .groupTask)
        precondition(parsed[0].status == .notStarted)
        precondition(parsed[0].sourceURL.contains("taskDetailStuForAnswer_new?activeId=5000188911406"))
        precondition(parsed[1].kind == .topicDiscuss)
        precondition(parsed[1].status == .completed)

        // 分组任务真实提交状态解析
        let unsubmittedGroupJSON = """
        {
          "result": 1,
          "data": {
            "taskGroupInfo": { "submitStatus": 0, "stusubnum": 0, "submitTime": null, "ifMark": 0 },
            "pptUserAttend": { "status": 0, "submittime": null }
          }
        }
        """
        let unsubmittedCheck = ChaoxingClient.parseGroupTaskSubmissionStatus(jsonData: Data(unsubmittedGroupJSON.utf8))
        precondition(unsubmittedCheck.submitted == false && unsubmittedCheck.isMarked == false)

        let submittedGroupJSON = """
        {
          "result": 1,
          "data": {
            "taskGroupInfo": { "submitStatus": 1, "stusubnum": 1, "submitTime": 1797300100000, "ifMark": 1 },
            "pptUserAttend": { "status": 0, "submittime": null }
          }
        }
        """
        let submittedCheck = ChaoxingClient.parseGroupTaskSubmissionStatus(jsonData: Data(submittedGroupJSON.utf8))
        precondition(submittedCheck.submitted == true && submittedCheck.isMarked == true)

        // 主题讨论跳转 URL 解析并回填 cpi
        let topicInfoJSON = """
        {
          "result": 1,
          "data": {
            "topicV3Url": "https://groupweb.chaoxing.com/course/topic/v3/bbs/abc/def_topicDiscuss/replysList?courseId=266002740&classId=151703822&isLearnSilver=0&cpi=&knowledgeEnc="
          }
        }
        """
        let topicURL = ChaoxingClient.parseTopicDiscussURL(jsonData: Data(topicInfoJSON.utf8), personID: 998877)
        precondition(topicURL?.contains("cpi=998877&") == true)

        // merge 合并：保留近期活动、过滤超 7 天的远古已结束活动、支持 displayTypeLabel 与 manualDeadline
        let merged = ChaoxingSyncEngine.merge(
            existingItems: [],
            homework: [],
            exams: [],
            courses: [],
            measuredAt: now,
            tasksSucceeded: true,
            coursesSucceeded: true,
            activities: parsed,
            activitiesSucceeded: true
        )
        let groupItem = merged.first(where: { $0.externalID == "group:5000188911406" })!
        precondition(groupItem.displayTypeLabel == "分组任务")
        precondition(groupItem.courseName == "操作系统")
        precondition(!groupItem.isCompleted)
        precondition(groupItem.resolvedDeadline != nil)

        let recentDiscuss = merged.first(where: { $0.externalID == "discuss:5000186264003" })!
        precondition(recentDiscuss.displayTypeLabel == "主题讨论")
        precondition(recentDiscuss.isCompleted)

        precondition(!merged.contains(where: { $0.externalID == "discuss:5000100000001" }))
    }
}
