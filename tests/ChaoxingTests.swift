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
                "course": {
                  "data": [{ "id": 244459960, "name": "信号与系统" }]
                }
              }
            },
            {
              "content": {
                "id": 888,
                "cpi": 999,
                "name": "已结课班级",
                "isretire": 1,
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
        precondition(courses[0].clazzID == 153050293)
        precondition(courses[0].courseID == 244459960)
        precondition(courses[0].personID == 500602665)
        precondition(courses[0].courseName == "信号与系统")
        precondition(courses[0].isRetired == false)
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
}
