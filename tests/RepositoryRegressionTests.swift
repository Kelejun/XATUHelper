import Foundation

// Standalone parser tests: no campus requests are made.
enum AppError: Error { case badURL, parseFailed, sessionExpired, network(String) }
enum CASService { static var diagnosticDump: String { "" } }
enum Net {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureProtocol.self]
        return URLSession(configuration: configuration)
    }()
    static func describe(_ error: Error) -> String { error.localizedDescription }
    static var redirectTrail: String { "" }
    static func formBody(_ pairs: [(String, String)]) -> String { "" }
}

@main
struct RepositoryRegressionTests {
    static func main() async throws {
        var count = 0
        func check(_ value: Bool, _ name: String) {
            precondition(value, name)
            count += 1
        }
        for text in ["2027-01-12", "2027/1/12", "2027.1.12", "2027年1月12日"] {
            let exam = ExamRecord(id: "e", course: "数学", code: "M", name: "期末",
                                  time: text + " 09:00-11:00", room: "", seat: "", note: "")
            check(exam.dateKey == "2027-01-12", "normalized exam date")
            check(exam.timeWithoutDate == "09:00-11:00", "original date range removed")
        }
        let header = "<tr><th>课程名称</th><th>课程代码</th><th>学分</th><th>总评成绩</th><th>绩点</th></tr>"
        let math = "<tr><td>数学</td><td>M01</td><td>3</td><td>80</td><td>3</td></tr>"
        let english = "<tr><td>英语</td><td>E01</td><td>2</td><td>90</td><td>4</td></tr>"
        let first = EamsService.parseGrades(header + math + english)
        let reordered = EamsService.parseGrades(header + english + math)
        check(first.count == 2, "grade fixture recognized")
        check(Set(first.map(\.id)) == Set(reordered.map(\.id)), "stable row identity")
        check(try GradeRecord.refreshFingerprint(first) == GradeRecord.refreshFingerprint(reordered), "reorder is not a grade change")
        let changed = EamsService.parseGrades(header + math.replacingOccurrences(of: ">80<", with: ">85<") + english)
        check(first[0].id == changed[0].id, "score update preserves course identity")
        check(try GradeRecord.refreshFingerprint(first) != GradeRecord.refreshFingerprint(changed), "score update detected")
        var legacy = first
        legacy[0].id = "old-row-id"
        check(try GradeRecord.refreshFingerprint(first) == GradeRecord.refreshFingerprint(legacy), "legacy IDs do not trigger refresh")

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        func date(_ text: String) -> Date { formatter.date(from: text)! }
        let monday = date("2026-11-09 10:00")
        let tuesday = date("2026-11-10 00:00")
        let wednesday = date("2026-11-11 00:00")
        var snapshot = WidgetSnapshot.empty
        snapshot.generatedAt = monday
        snapshot.loggedIn = true
        snapshot.week = 10
        snapshot.weekday = 1
        snapshot.datedCourses = [
            .init(id: "mon", name: "数学", room: "", startMinutes: 500, endMinutes: 600, day: monday),
            .init(id: "tue", name: "英语", room: "", startMinutes: 600, endMinutes: 700, day: tuesday)
        ]
        snapshot.upcomingBreak = .init(title: "放假", date: wednesday, days: 2)
        let noon = date("2026-11-10 12:00")
        snapshot.nextExam = .init(title: "旧快照考试", date: tuesday, days: 1)
        check(snapshot.resolved(at: noon).nextExam?.days == 0, "legacy exam stays visible on exam day")
        check(snapshot.resolved(at: wednesday).nextExam == nil, "expired legacy exam removed")
        snapshot.upcomingExams = [
            .init(title: "数学", date: date("2026-11-10 10:00"), days: 1, end: noon),
            .init(title: "英语", date: date("2026-11-10 14:00"), days: 1, end: date("2026-11-10 16:00"))
        ]
        check(snapshot.resolved(at: monday).nextExam?.days == 1, "exam counts campus calendar days")
        check(snapshot.resolved(at: tuesday).nextExam?.days == 0, "exam countdown rolls over at midnight")
        check(snapshot.resolved(at: noon).nextExam?.title == "英语", "next exam takes over at previous exam end")
        check(snapshot.resolved(at: noon).upcomingExams?.map(\.title) == ["英语"], "widget list drops the finished exam")
        check(snapshot.resolved(at: wednesday).nextExam == nil, "completed exam schedule is empty")
        let next = snapshot.resolved(at: tuesday)
        check(next.courses.map(\.id) == ["tue"], "midnight selects dated courses")
        check(next.tomorrowCourses?.isEmpty == true, "empty following day")
        check(next.weekday == 2 && next.week == 10, "weekday advances")
        check(next.upcomingBreak?.days == 1, "countdown advances without app launch")
        check(snapshot.resolved(at: date("2026-11-16 00:00")).week == 11, "week rollover")
        check(snapshot.resolved(at: date("2026-11-30 00:00")).courses.isEmpty, "expired horizon never repeats old courses")
        check(snapshot.resolved(at: date("2026-11-12 00:00")).upcomingBreak == nil, "expired holiday removed")
        snapshot.datedCourses = nil
        snapshot.courses = [.init(id: "old", name: "旧课程", room: "", startMinutes: 500, endMinutes: 600)]
        check(snapshot.resolved(at: wednesday).courses.isEmpty, "legacy snapshot does not repeat after two days")
        let payload = GradeStore.Payload(grades: first, fetchedAt: monday, account: "student", context: "semester")
        let decoded = try JSONDecoder().decode(GradeStore.Payload.self, from: JSONEncoder().encode(payload))
        check(decoded.account == "student" && decoded.context == "semester", "cache ownership persists")
        let empty = WidgetSnapshot.empty.resolved(at: monday)
        check(!empty.loggedIn && empty.courses.isEmpty, "logged-out widget stays empty")
        FixtureProtocol.status = 200
        FixtureProtocol.html = "<script>var unitCount = 12;</script>"
        let emptyTable = try await EamsService().fetchTable(kind: .student, ids: "1", semesterID: "1")
        check(emptyTable.occurrences.isEmpty && emptyTable.unitCount == 12, "valid empty semester accepted")
        for (status, html) in [(500, "var unitCount = 12;"), (200, "maintenance"), (200, "loginExt.action")] {
            FixtureProtocol.status = status
            FixtureProtocol.html = html
            do {
                _ = try await EamsService().fetchTable(kind: .student, ids: "1", semesterID: "1")
                check(false, "invalid table response must fail")
            } catch {
                check(true, "invalid table response rejected")
            }
        }

        // 多培养项目（本科 / 微专业）页面适配回归测试
        let normalShellHTML = """
        <input id="semesterBar15145952571Semester" />
        <script>
        bg.form.addInput(form,"ids","10001");
        bg.form.addInput(form,"ids","20002");
        semesterCalendar({value:"102"});
        </script>
        """
        let majorSelectedWrapper = """
        <div class="navmenu">
        <ul>
            <li><a class="selected" href="javascript:void(0);">本科</a></li>
            <li><a onclick="return bg.Go(this,null)" href="/eams/courseTableForStd!index.action?projectId=82">微专业</a></li>
        </ul>
        </div>
        <div id="div1" class="ajax_container"></div>
        <script>bg.Go('/eams/courseTableForStd!innerIndex.action?projectId=1','div1');</script>
        """
        let minorSelectedWrapper = """
        <div class="navmenu">
        <ul>
            <li><a onclick="return bg.Go(this,null)" href="/eams/courseTableForStd!index.action?projectId=1">本科</a></li>
            <li><a class="selected" href="javascript:void(0);">微专业</a></li>
        </ul>
        </div>
        <div id="div1" class="ajax_container"></div>
        <script>bg.Go('/eams/courseTableForStd!innerIndex.action?projectId=82','div1');</script>
        """

        check(EamsService.parseMultiProjectWrapper(normalShellHTML, modulePath: "/eams/courseTableForStd.action") == nil,
              "single-project shell is not treated as multi-project wrapper")
        let parsedMajorWrapper = EamsService.parseMultiProjectWrapper(majorSelectedWrapper, modulePath: "/eams/courseTableForStd.action")
        check(parsedMajorWrapper?.switchHref == nil && parsedMajorWrapper?.innerPath == "/eams/courseTableForStd!innerIndex.action?projectId=1" && parsedMajorWrapper?.projectID == "1",
              "major-selected wrapper resolves directly to innerIndex")
        let parsedMinorWrapper = EamsService.parseMultiProjectWrapper(minorSelectedWrapper, modulePath: "/eams/courseTableForStd.action")
        check(parsedMinorWrapper?.switchHref == "/eams/courseTableForStd!index.action?projectId=1" && parsedMinorWrapper?.projectID == "1",
              "minor-selected wrapper requests switch back to 本科")

        // 1. 本科已选中时的多项目课表外壳加载
        var sessionProject = "1"
        var requestedPaths: [String] = []
        FixtureProtocol.handler = { request in
            let url = request.url!
            let pathWithQuery = url.query.map { "\(url.path)?\($0)" } ?? url.path
            requestedPaths.append(pathWithQuery)
            if url.path == "/eams/courseTableForStd.action" {
                return (200, sessionProject == "1" ? majorSelectedWrapper : minorSelectedWrapper)
            }
            if url.path == "/eams/courseTableForStd!index.action" {
                if url.query?.contains("projectId=1") == true { sessionProject = "1" }
                return (200, majorSelectedWrapper)
            }
            if url.path == "/eams/courseTableForStd!innerIndex.action" {
                return (200, sessionProject == "1" ? normalShellHTML : "<p>empty minor</p>")
            }
            if url.path == "/eams/dataQuery.action" {
                return (200, sessionProject)
            }
            return (404, "")
        }
        let majorShell = try await EamsService().loadShell()
        check(majorShell.studentTableID == "10001" && majorShell.classTableID == "20002"
              && majorShell.currentSemesterID == "102" && majorShell.projectID == "1",
              "loadShell resolves multi-project wrapper when 本科 is selected")
        check(requestedPaths.contains("/eams/courseTableForStd!innerIndex.action?projectId=1"),
              "loadShell fetches innerIndex when 本科 is selected")

        // 2. 服务端会话停留在微专业时，必须先调 !index.action?projectId=1 再进内页
        sessionProject = "82"
        requestedPaths = []
        let switchedShell = try await EamsService().loadShell()
        check(switchedShell.studentTableID == "10001" && switchedShell.projectID == "1",
              "loadShell switches session from 微专业 back to 本科")
        check(requestedPaths.firstIndex(of: "/eams/courseTableForStd!index.action?projectId=1") != nil,
              "loadShell calls !index.action?projectId=1 before innerIndex")
        if let switchIndex = requestedPaths.firstIndex(of: "/eams/courseTableForStd!index.action?projectId=1"),
           let innerIndex = requestedPaths.firstIndex(of: "/eams/courseTableForStd!innerIndex.action?projectId=1") {
            check(switchIndex < innerIndex, "project switch precedes innerIndex fetch")
        } else {
            check(false, "missing switch or innerIndex request")
        }

        // 3. 考试 / 成绩 / 培养计划 / 教学计划的多项目外壳均能透传参数并进入内页
        requestedPaths = []
        FixtureProtocol.handler = { request in
            let url = request.url!
            let pathWithQuery = url.query.map { "\(url.path)?\($0)" } ?? url.path
            requestedPaths.append(pathWithQuery)
            switch url.path {
            case "/eams/stdExamTable.action":
                return (200, """
                <div class="navmenu"><ul>
                <li><a class="selected" href="javascript:void(0);">本科</a></li>
                <li><a href="/eams/stdExamTable!index.action?projectId=82">微专业</a></li>
                </ul></div><script>bg.Go('/eams/stdExamTable!innerIndex.action?projectId=1','d');</script>
                """)
            case "/eams/stdExamTable!innerIndex.action":
                return (200, #"<select name="examBatch.id"><option value="0">全部</option><option value="9">期末</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, "<tr><th>课程名称</th><th>考试时间</th><th>考场</th></tr><tr><td>编译原理</td><td>2027-01-12 09:00-11:00</td><td>教1-101</td></tr>")
            case "/eams/teach/grade/course/person.action":
                return (200, """
                <div class="navmenu"><ul>
                <li><a class="selected" href="javascript:void(0);">本科</a></li>
                <li><a href="/eams/teach/grade/course/person!index.action?projectId=82">微专业</a></li>
                </ul></div><script>bg.Go('/eams/teach/grade/course/person!innerIndex.action?projectId=1','d');</script>
                """)
            case "/eams/teach/grade/course/person!innerIndex.action":
                return (200, #"semesterCalendar({value:"102"})"#)
            case "/eams/teach/grade/course/person!search.action":
                return (200, header + math)
            case "/eams/myPlanCompl.action":
                return (200, """
                <div class="navmenu"><ul>
                <li><a class="selected" href="javascript:void(0);">本科</a></li>
                <li><a href="/eams/myPlanCompl!index.action?projectId=82">微专业</a></li>
                </ul></div><div class="ajax_container"></div>
                """)
            case "/eams/myPlanCompl!innerIndex.action":
                return (200, """
                姓名: 测试 专业/专业方向: 软件工程 要求学分/实修学分: 179 / 20
                <table><tr class="darkColumn"><td colspan="3">一 通识教育</td><td>40</td><td>20</td></tr></table>
                """)
            case "/eams/myPlan.action":
                return (200, """
                <div class="navmenu"><ul>
                <li><a class="selected" href="javascript:void(0);">本科</a></li>
                <li><a href="/eams/myPlan!index.action?projectId=82">微专业</a></li>
                </ul></div><script>bg.Go('/eams/myPlan!innerIndex.action?projectId=1','d');</script>
                """)
            case "/eams/myPlan!innerIndex.action":
                return (200, """
                <table class="planInfoTable"><tr>
                <td>C001</td><td class="course">1 编译原理</td><td>3.0</td><td>48</td>
                <td></td><td></td><td></td><td></td><td></td><td>5</td><td></td><td>是</td>
                </tr></table>
                """)
            default:
                return (404, "")
            }
        }
        let exams = try await EamsService().fetchExams(semesterID: "102")
        check(exams.count == 1 && exams[0].course == "编译原理", "fetchExams resolves multi-project wrapper")
        check(requestedPaths.contains("/eams/stdExamTable!innerIndex.action?projectId=1&semester.id=102"),
              "fetchExams preserves semester.id when loading innerIndex")
        let grades = try await EamsService().fetchGrades(semesterID: "102")
        check(grades.count == 1 && grades[0].course == "数学", "fetchGrades resolves multi-project wrapper")
        check(requestedPaths.contains("/eams/teach/grade/course/person!innerIndex.action?projectId=1&semester.id=102"),
              "fetchGrades preserves semester.id when loading innerIndex")
        let plan = try await EamsService().fetchPlan()
        check(plan.sections.count == 1 && plan.totalRequired == 179, "fetchPlan resolves multi-project wrapper without inline script URL")
        let catalog = try await EamsService().fetchPlanCatalog()
        check(catalog.count == 1 && catalog[0].name == "编译原理", "fetchPlanCatalog resolves multi-project wrapper")
        FixtureProtocol.handler = nil

        // 考试表异常页 / HTTP 500 必须抛错，不能静默返回空数组覆盖本地缓存
        EamsService.sameActionMinInterval = 0
        EamsService.rateLimitRetryDelays = [0, 0]
        EamsService.examBatchPaceDelay = 0
        await EamsService.resetActionPacer()
        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                return (500, "<html>Internal Server Error</html>")
            case "/eams/courseTableForStd.action":
                return (200, "<html>warmed</html>")
            default:
                return (404, "")
            }
        }
        do {
            _ = try await EamsService().fetchExams(semesterID: "102")
            check(false, "fetchExams must fail on HTTP 500 shell")
        } catch {
            check(true, "fetchExams rejects HTTP 500 shell")
        }

        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="0">全部</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, "<html><body>系统维护中</body></html>")
            default:
                return (404, "")
            }
        }
        do {
            _ = try await EamsService().fetchExams(semesterID: "102")
            check(false, "fetchExams must fail on unrecognized non-table HTML")
        } catch {
            check(true, "fetchExams rejects unrecognized HTML instead of returning empty")
        }

        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="0">全部</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, "<table><tr><th>课程名称</th><th>考试时间</th><th>考场</th></tr></table>")
            default:
                return (404, "")
            }
        }
        let validEmptyExams = try await EamsService().fetchExams(semesterID: "102")
        check(validEmptyExams.isEmpty, "fetchExams accepts valid empty exam table")

        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="0">全部</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, "<div>本学期没有考试安排</div>")
            default:
                return (404, "")
            }
        }
        let knownEmptyExams = try await EamsService().fetchExams(semesterID: "102")
        check(knownEmptyExams.isEmpty, "fetchExams accepts known empty exam notice")

        // 下拉框不含 "0" 时不得强行请求 examBatch.id=0
        var requestedExamQueries: [String] = []
        FixtureProtocol.handler = { req in
            let url = req.url!
            if let q = url.query { requestedExamQueries.append("\(url.path)?\(q)") }
            switch url.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="601">期末考试</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, "<tr><th>课程名称</th><th>考试时间</th><th>考场</th></tr><tr><td>操作系统</td><td>2027-01-10 09:00-11:00</td><td>教3-206</td></tr>")
            default:
                return (404, "")
            }
        }
        let explicitBatchExams = try await EamsService().fetchExams(semesterID: "102")
        check(explicitBatchExams.count == 1 && explicitBatchExams[0].course == "操作系统", "fetchExams fetches explicit batch without 0")
        check(!requestedExamQueries.contains { $0.contains("examBatch.id=0") }, "fetchExams does not prepend missing batch 0")
        check(requestedExamQueries.contains { $0.contains("examBatch.id=601") }, "fetchExams requests batch 601 directly")

        // 下拉框不含 "0" 且存在 selected 时优先请求 selected
        let selectedOrder = EamsService.orderedExamBatchIDs(
            from: #"<select name='examBatch.id'><option value='601'>期中</option><option value='602' selected='selected'>期末</option></select>"#
        )
        check(selectedOrder == ["602", "601"], "orderedExamBatchIDs prefers selected option when 0 is absent")

        // "0" 返回 500 且下一批次先触发真实限频 HTML 再返回表格时，自动退避重试成功
        let rateLimitHTML = """
        <div class="ui-widget" id="messages16848928631">
        <div class="actionError">
          <div class="ui-state-error ui-corner-all" style="padding: 0.3em 0.7em;">
            <span class="ui-icon ui-icon-alert" style="float: left; margin-right: 0.3em;"></span>
            <span>请不要过快点击</span>
          </div>
        </div>
        </div>
        """
        check(EamsService.extractActionError(rateLimitHTML) == "请不要过快点击", "extractActionError extracts nested ui-state-error text")
        var batch601Attempts = 0
        FixtureProtocol.handler = { req in
            let url = req.url!
            let query = url.query ?? ""
            switch url.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="0">全部</option><option value="601">期末</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                if query.contains("examBatch.id=0") {
                    return (500, "<html>error</html>")
                }
                batch601Attempts += 1
                if batch601Attempts == 1 {
                    return (200, rateLimitHTML)
                }
                return (200, "<tr><th>课程名称</th><th>考试时间</th><th>考场</th></tr><tr><td>计算机网络</td><td>2027-01-11 14:00-16:00</td><td>教2-101</td></tr>")
            default:
                return (404, "")
            }
        }
        let retriedExams = try await EamsService().fetchExams(semesterID: "102")
        check(retriedExams.count == 1 && retriedExams[0].course == "计算机网络" && batch601Attempts == 2,
              "fetchExams recovers after batch 0 HTTP 500 and single rate-limit response")

        // 持续限频应抛出 AppError.network 而非 AppError.parseFailed
        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="601">期末</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, rateLimitHTML)
            default:
                return (404, "")
            }
        }
        do {
            _ = try await EamsService().fetchExams(semesterID: "102")
            check(false, "fetchExams must fail on persistent rate limit")
        } catch AppError.network(let message) {
            check(message.contains("过快"), "persistent rate limit throws network error, not parseFailed")
        } catch {
            check(false, "persistent rate limit should throw AppError.network, got \(error)")
        }

        // 非限频的 actionError 应抛出 AppError.network 而非 AppError.parseFailed
        let actionErrorHTML = """
        <div class="actionError">
          <div class="ui-state-error ui-corner-all">
            <span class="ui-icon ui-icon-alert"></span>
            <span>当前不在查询时间内</span>
          </div>
        </div>
        """
        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                return (200, #"<select name="examBatch.id"><option value="601">期末</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, actionErrorHTML)
            default:
                return (404, "")
            }
        }
        do {
            _ = try await EamsService().fetchExams(semesterID: "102")
            check(false, "fetchExams must fail on actionError HTML")
        } catch AppError.network(let message) {
            check(message.contains("当前不在查询时间内"), "actionError surfaces server message as network error")
        } catch {
            check(false, "actionError should throw AppError.network, got \(error)")
        }

        // 考试页外壳触发一次限频时自动重试成功
        var shellAttempts = 0
        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action":
                shellAttempts += 1
                if shellAttempts == 1 { return (200, rateLimitHTML) }
                return (200, #"<select name="examBatch.id"><option value="601">期末</option></select>"#)
            case "/eams/stdExamTable!examTable.action":
                return (200, "<tr><th>课程名称</th><th>考试时间</th><th>考场</th></tr><tr><td>数据库</td><td>2027-01-13 09:00-11:00</td><td>教1-202</td></tr>")
            default:
                return (404, "")
            }
        }
        let shellRetriedExams = try await EamsService().fetchExams(semesterID: "102")
        check(shellRetriedExams.count == 1 && shellAttempts == 2, "stdExamTable shell retries after single rate-limit page")

        // 真实 XATU 外壳：<option value="0" selected>...</option> 是占位符，必须跳过 "0" 并合并全部真实批次
        let realXatuShell = """
        <select name="examBatch.id" id ="examBatchId" onchange="bg.form.submit(this.form)">
          <option value="0" selected>...</option>
          <option value="1583" >期末考试课</option>
          <option value="1582" >期末考查课</option>
          <option value="1581" >期中考试</option>
        </select>
        """
        check(EamsService.orderedExamBatchIDs(from: realXatuShell) == ["1583", "1582", "1581"],
              "real XATU shell skips placeholder value=0 option")

        let realXatuEmptyTable = """
        <div class="grid">
        <table id="grid16848928631" class="gridtable">
        <thead class="gridhead"><tr>
          <th>课程序号</th><th>课程名称</th><th>考试类别</th><th>考试日期</th>
          <th>考试安排</th><th>考试地点</th><th>考场座位号</th><th>考试情况</th><th>其它说明</th>
        </tr></thead>
        <tbody id="grid16848928631_data"><tr></tr></tbody>
        </table></div>
        """
        let realXatuRow1 = """
        <table>
        <thead><tr>
          <th>课程序号</th><th>课程名称</th><th>考试类别</th><th>考试日期</th>
          <th>考试安排</th><th>考试地点</th><th>考场座位号</th><th>考试情况</th><th>其它说明</th>
        </tr></thead>
        <tbody>
          <tr><td>060029.14</td><td>操作系统</td><td>期末</td><td>2027-01-10</td><td>09:00-11:00</td><td>教3-206</td><td>12</td><td>正常</td><td></td></tr>
        </tbody></table>
        """
        let realXatuRow2 = """
        <table>
        <thead><tr>
          <th>课程序号</th><th>课程名称</th><th>考试类别</th><th>考试日期</th>
          <th>考试安排</th><th>考试地点</th><th>考场座位号</th><th>考试情况</th><th>其它说明</th>
        </tr></thead>
        <tbody>
          <tr><td>060029.14</td><td>操作系统</td><td>期末</td><td>2027-01-10</td><td>09:00-11:00</td><td>教3-206</td><td>12</td><td>正常</td><td></td></tr>
          <tr><td>3471.06</td><td>战场传感与感知技术</td><td>考查</td><td>2027-01-14</td><td>14:00-16:00</td><td>教1-105</td><td>08</td><td>正常</td><td></td></tr>
        </tbody></table>
        """

        var realBatchQueries: [String] = []
        FixtureProtocol.handler = { req in
            let url = req.url!
            let q = url.query ?? ""
            if url.path == "/eams/stdExamTable!examTable.action" {
                realBatchQueries.append(q)
                if q.contains("examBatch.id=1583") { return (200, realXatuRow1) }
                if q.contains("examBatch.id=1582") { return (200, realXatuRow2) }
                if q.contains("examBatch.id=1581") { return (200, realXatuEmptyTable) }
            }
            if url.path == "/eams/stdExamTable.action" {
                return (200, realXatuShell)
            }
            return (404, "")
        }
        let mergedExams = try await EamsService().fetchExams(semesterID: "102")
        check(!realBatchQueries.contains { $0.contains("examBatch.id=0") }, "real XATU fetch never calls examBatch.id=0")
        check(realBatchQueries.count == 3, "real XATU fetch queries all 3 concrete batches")
        check(mergedExams.count == 2, "real XATU fetch merges and deduplicates concrete batches")
        check(Set(mergedExams.map(\.id)).count == 2, "merged exams have unique IDs")
        check(mergedExams.first(where: { $0.course == "操作系统" })?.room == "教3-206", "room column skips seat number column")
        check(EamsService.lastExamBatchSummary.contains("batch 1583: table(1条"), "batch summary logs batch 1583")
        check(EamsService.lastExamBatchSummary.contains("batch 1582: table(2条"), "batch summary logs batch 1582")
        check(EamsService.lastExamBatchSummary.contains("batch 1581: table(0条"), "batch summary logs batch 1581")

        // 任一真实批次失败且其他批次为空时必须抛错，不能被空批次吞掉错误覆盖缓存
        FixtureProtocol.handler = { req in
            let url = req.url!
            let q = url.query ?? ""
            if url.path == "/eams/stdExamTable.action" { return (200, realXatuShell) }
            if url.path == "/eams/stdExamTable!examTable.action" {
                if q.contains("examBatch.id=1583") { return (500, "<html>error</html>") }
                return (200, realXatuEmptyTable)
            }
            return (404, "")
        }
        do {
            _ = try await EamsService().fetchExams(semesterID: "102")
            check(false, "failed concrete batch must not be masked by empty sibling batch")
        } catch {
            check(true, "failed concrete batch throws instead of returning empty")
        }

        // 所有真实批次均成功返回空表时正常返回 []
        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action": return (200, realXatuShell)
            case "/eams/stdExamTable!examTable.action": return (200, realXatuEmptyTable)
            default: return (404, "")
            }
        }
        let allRealEmpty = try await EamsService().fetchExams(semesterID: "102")
        check(allRealEmpty.isEmpty, "all empty concrete batches return empty array")

        // 真实抓包 HTML：2025-2026学年2学期（batch 1503）9 列结构与缓考状态
        let capturedBatch1503HTML = """
        <div class="grid">
        <table id="grid15429014951" class="gridtable">
        <thead class="gridhead">
        <tr>
        <th width="10%">课程序号</th>
        <th width="23%">课程名称</th>
        <th width="8%">考试类别</th>
        <th width="11%">考试日期</th>
        <th width="13%">考试安排</th>
        <th width="8%">考试地点</th>
        <th width="8%">考场座位号</th>
        <th width="8%">考试情况</th>
        <th width="8%">其它说明</th>
        </tr>
        </thead>
        <tbody id="grid15429014951_data">
        <tr class="griddata-even"><td>0069.07</td><td>复变函数与积分变换</td><td>期末考试</td><td>2026-07-08</td><td>13:40~15:40</td><td><a href="/eams/stdExamTable!downloadExamroomSeat.action?examRoom.id=38160" target="_blank">教1-103</a></td><td>9</td><td>正常</td><td></td></tr>
        <tr class="griddata-odd"><td>0103.01</td><td>数学建模</td><td>期末考试</td><td>2026-06-29</td><td>10:20~12:20</td><td><a href="/eams/stdExamTable!downloadExamroomSeat.action?examRoom.id=38151" target="_blank">教1-301</a></td><td>91</td><td>缓考</td><td></td></tr>
        </tbody>
        </table>
        </div>
        """
        if case .table(let capturedExams) = EamsService.parseExamsStrict(capturedBatch1503HTML) {
            check(capturedExams.count == 2, "captured 1503 HTML parses 2 rows")
            let first = capturedExams[0]
            let second = capturedExams[1]
            check(first.code == "0069.07", "captured 1503 code parsed")
            check(first.course == "复变函数与积分变换", "captured 1503 course parsed")
            check(first.name == "期末考试", "captured 1503 exam category parsed into name")
            check(first.time == "2026-07-08 13:40~15:40", "captured 1503 date and schedule combined")
            check(first.dateKey == "2026-07-08", "captured 1503 dateKey extracted")
            check(first.startMinutes == 820 && first.endMinutes == 940, "captured 1503 start/end minutes parsed")
            check(first.room == "教1-103", "captured 1503 room strips anchor tag")
            check(first.seat == "9", "captured 1503 seat parsed")
            check(first.note == "", "captured 1503 normal status leaves note empty")
            check(second.note == "缓考", "captured 1503 non-normal status merged into note")
        } else {
            check(false, "captured 1503 HTML must parse as table")
        }

        // 真实抓包：2026-2027学年1学期（102）期末考试课/期末考查课均返回 FreeMarker examActivity.startAt 500
        let capturedTemplate500 = """
        <div class="container">
          <span style="font-size: 40px; font-weight: bolder"> 出错了</span>
          <span style="font-size: 30px;">Error happened</span>
        </div>
        <div id="exceptionStack">
          <h4>错误原因: class freemarker.core.InvalidReferenceException</h4>
          <pre>==&gt; examActivity.startAt [in template "com/ekingstar/eams/teach/exam/web/action/stdExamTable/examTable.ftl" at line 15, column 119]</pre>
        </div>
        """
        let capturedContainer500 = """
        <html><body>
        <div class="container">
          <span> 出错了</span>
          <span>Error happened</span>
        </div>
        </body></html>
        """
        var sem102Requests: [(query: String, xhr: String?)] = []
        FixtureProtocol.handler = { req in
            let url = req.url!
            let q = url.query ?? ""
            if url.path == "/eams/stdExamTable.action" {
                return (200, realXatuShell)
            }
            if url.path == "/eams/stdExamTable!examTable.action" {
                sem102Requests.append((query: q, xhr: req.value(forHTTPHeaderField: "X-Requested-With")))
                if q.contains("examBatch.id=1583") { return (500, capturedTemplate500) }
                if q.contains("examBatch.id=1582") { return (500, capturedContainer500) }
                if q.contains("examBatch.id=1581") { return (200, realXatuEmptyTable) }
            }
            return (404, "")
        }
        let sem102Result = try await EamsService().fetchExamsResult(semesterID: "102")
        check(sem102Result.exams.isEmpty, "sem 102 returns empty exams instead of throwing on school template 500")
        check(sem102Result.serverErrorBatches == ["期末考试课", "期末考查课"], "sem 102 records serverErrorBatches")
        check(sem102Result.serverErrorNotice == "学校服务器内部错误（期末考试课、期末考查课）", "sem 102 formats serverErrorNotice")
        check(sem102Requests.count == 3, "sem 102 requests all 3 concrete batches")
        check(sem102Requests.allSatisfy { $0.xhr == "XMLHttpRequest" }, "examTable requests send X-Requested-With header")
        check(sem102Requests.allSatisfy { !$0.query.contains("semester.id=") }, "examTable requests omit semester.id query param")

        // 真实抓包混合场景：2025-2026学年2学期（90）batch 1503 正常 + 1502 FreeMarker 500 + 1541/1481 空表
        let realXatuSem90Shell = """
        <select name="examBatch.id" id="examBatchId" onchange="bg.form.submit(this.form)">
          <option value="0" selected>...</option>
          <option value="1541">补考</option>
          <option value="1503">期末考试课</option>
          <option value="1502">期末考查课</option>
          <option value="1481">期中考试</option>
        </select>
        """
        FixtureProtocol.handler = { req in
            let url = req.url!
            let q = url.query ?? ""
            if url.path == "/eams/stdExamTable.action" {
                return (200, realXatuSem90Shell)
            }
            if url.path == "/eams/stdExamTable!examTable.action" {
                if q.contains("examBatch.id=1503") { return (200, capturedBatch1503HTML) }
                if q.contains("examBatch.id=1502") { return (500, capturedTemplate500) }
                if q.contains("examBatch.id=1541") || q.contains("examBatch.id=1481") { return (200, realXatuEmptyTable) }
            }
            return (404, "")
        }
        let sem90Result = try await EamsService().fetchExamsResult(semesterID: "90")
        check(sem90Result.exams.count == 2, "sem 90 returns valid exams alongside server error batch")
        check(sem90Result.serverErrorBatches == ["期末考查课"], "sem 90 records failed concrete batch name")
        check(sem90Result.serverErrorNotice == "学校服务器内部错误（期末考查课）", "sem 90 formats partial serverErrorNotice")

        // 验证 EamsActionPacer 仅限制同路径间隔，不同路径互不阻塞
        FixtureProtocol.handler = { req in
            switch req.url?.path {
            case "/eams/stdExamTable.action": return (200, #"<select name="examBatch.id"><option value="601">期末</option></select>"#)
            case "/eams/stdExamTable!examTable.action": return (200, realXatuEmptyTable)
            default: return (404, "")
            }
        }
        await EamsService.resetActionPacer()
        EamsService.sameActionMinInterval = 0.08
        let paceStart = Date()
        _ = try await EamsService().fetchExams(semesterID: "102")
        let firstElapsed = Date().timeIntervalSince(paceStart)
        check(firstElapsed < 0.06, "different action paths do not wait on each other")
        _ = try await EamsService().fetchExams(semesterID: "102")
        let totalElapsed = Date().timeIntervalSince(paceStart)
        check(totalElapsed >= 0.06, "same action path enforces minimum interval")

        EamsService.sameActionMinInterval = 3.0
        EamsService.rateLimitRetryDelays = [3_100_000_000, 4_500_000_000]
        EamsService.examBatchPaceDelay = 0
        await EamsService.resetActionPacer()
        FixtureProtocol.handler = nil

        // 线上教室与实践占位课解析保留，由隐藏开关控制课表显示
        let mixedTimetableHTML = """
        <script>
        var unitCount = 12;
        var actTeachers = [{name:"张老师"}];
        activity = new TaskActivity("1","张老师","C101","高等数学(C101)","r1","教3-109","0110");
        index = 0*unitCount+0;
        var actTeachers = [{name:"李老师"}];
        activity = new TaskActivity("2","李老师","C102","形势与政策(C102)","r2","线上教室（平台修读）","0110");
        index = 1*unitCount+2;
        var actTeachers = [{name:"王老师"}];
        activity = new TaskActivity("3","王老师","C103","实践环节选课(C103)","r3","供选课参考","0100");
        index = 2*unitCount+4;
        </script>
        """
        let mixedParsed = TimetableParser.parse(mixedTimetableHTML)
        check(mixedParsed.rawCount == 3 && mixedParsed.occurrences.count == 3, "parser retains remote and placeholder courses")
        let normalCourse = mixedParsed.occurrences.first { $0.courseKey == "C101" }
        let remoteCourse = mixedParsed.occurrences.first { $0.courseKey == "C102" }
        let placeholderCourse = mixedParsed.occurrences.first { $0.courseKey == "C103" }
        check(normalCourse?.isRemote == false && normalCourse?.isPlaceholder == false, "normal course flags stay false")
        check(remoteCourse?.isRemote == true && remoteCourse?.isPlaceholder == false, "remote course marked isRemote")
        check(placeholderCourse?.isRemote == false && placeholderCourse?.isPlaceholder == true, "placeholder course marked isPlaceholder")
        let defaultVisible = mixedParsed.occurrences.filter { TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: true) }
        let allVisible = mixedParsed.occurrences.filter { TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: false) }
        check(defaultVisible.map(\.courseKey) == ["C101"], "hidden switch hides remote and placeholder courses")
        check(Set(allVisible.map(\.courseKey)) == Set(["C101", "C102", "C103"]), "disabling hidden switch reveals remote and placeholder courses")

        // 学期检测与匹配回归测试
        FixtureProtocol.handler = { req in
            if req.url?.path == "/eams/dataQuery.action" {
                return (200, #"{semesters:{y0:[{id:101,schoolYear:"2025-2026",name:"2",startDate:"2026-03-02",endDate:"2026-07-12"},{id:102,schoolYear:"2026-2027",name:"1",startDate:"2026-09-07",endDate:"2027-01-17"},{id:103,schoolYear:"2026-2027",name:"2",startDate:"2027-03-01",endDate:"2027-07-11"}]}}"#)
            }
            return (404, "")
        }
        let fetchedSemesters = await EamsService().fetchSemesters(tagID: "t", current: "102")
        FixtureProtocol.handler = nil
        let sem102 = fetchedSemesters.first { $0.id == "102" }
        check(sem102?.startDate == "2026-09-07" && sem102?.endDate == "2027-01-17", "fetchSemesters parses startDate and endDate")

        let matcherSemesters = [
            Semester(id: "101", name: "2025-2026学年2学期", schoolYear: "2025-2026", termName: "2学期", startDate: "2026-03-02", endDate: "2026-07-12"),
            Semester(id: "102", name: "2026-2027学年1学期", schoolYear: "2026-2027", termName: "1学期", startDate: "2026-09-07", endDate: "2027-01-17"),
            Semester(id: "103", name: "2026-2027学年2学期", schoolYear: "2026-2027", termName: "2学期", startDate: "2027-03-01", endDate: "2027-07-11")
        ]
        // 1. 正在学期中：即使服务端因 Cookie 污染返回历史或未来学期，仍匹配真正当前学期
        let inTerm = SemesterMatcher.parseDate("2026-12-14")!
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: matcherSemesters, serverSemesterID: "101", today: inTerm) == "102",
              "in-term overrides polluted past serverSemesterID")
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: matcherSemesters, serverSemesterID: "103", today: inTerm) == "102",
              "in-term overrides polluted future serverSemesterID")

        // 2. 寒假空档（>21天 vs <=21天）
        let earlyBreak = SemesterMatcher.parseDate("2027-01-25")! // 距 2027-03-01 35天
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: matcherSemesters, serverSemesterID: "102", today: earlyBreak) == "102",
              "vacation >21d respects adjacent past serverSemesterID")
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: matcherSemesters, serverSemesterID: "103", today: earlyBreak) == "103",
              "vacation >21d respects adjacent next serverSemesterID")
        let ancientPolluted = [
            Semester(id: "90", name: "2024-2025学年1学期", startDate: "2024-09-02", endDate: "2025-01-12")
        ] + matcherSemesters
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: ancientPolluted, serverSemesterID: "90", today: earlyBreak) == "102",
              "vacation >21d rejects distant historical serverSemesterID")

        let preTermWindow = SemesterMatcher.parseDate("2027-02-15")! // 距 2027-03-01 14天
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: matcherSemesters, serverSemesterID: "102", today: preTermWindow) == "103",
              "within 21 days before next term switches to next term")

        // 3. 无 startDate 时借助学年学期名与校历推算
        let namelessStartSemesters = [
            Semester(id: "g1", name: "2026-2027秋学期", schoolYear: "2026-2027", termName: "秋学期"),
            Semester(id: "g2", name: "2026-2027春学期", schoolYear: "2026-2027", termName: "春学期")
        ]
        let calSpans = [
            SemesterMatcher.CalendarSpan(start: "2026-09-07", end: "2027-01-17"),
            SemesterMatcher.CalendarSpan(start: "2027-02-22", end: "2027-07-09")
        ]
        check(SemesterMatcher.resolveCurrentSemesterID(semesters: namelessStartSemesters, serverSemesterID: "g1", calendarSpans: calSpans, today: SemesterMatcher.parseDate("2027-04-10")!) == "g2",
              "infers current semester without explicit startDate using calendar spans")

        // 诊断时间线、共享节流等待、fetchSemesters 不覆盖 lastError、fetchTable HTTP 500 记录
        EamsService.clearDiagnosticEvents()
        EamsService.lastError = "之前的真实错误"
        FixtureProtocol.handler = { req in
            if req.url?.path == "/eams/dataQuery.action" {
                return (200, #"{semesters:{y0:[{id:102,schoolYear:"2026-2027",name:"1"}]}}"#)
            }
            return (404, "")
        }
        _ = await EamsService().fetchSemesters(tagID: "t", current: "102")
        check(EamsService.lastError == "之前的真实错误", "successful fetchSemesters preserves existing lastError")
        check(EamsService.recentEventsSummary.contains("dataType=semesterCalendar") && EamsService.recentEventsSummary.contains("OK HTTP 200"),
              "fetchSemesters records diagnostic timeline entry")

        // 共享 waitActionTurn 返回正等待时间
        await EamsService.resetActionPacer()
        EamsService.sameActionMinInterval = 0.08
        let firstWait = try await EamsService.waitActionTurn(forPath: "/eams/classroom/apply/free!search.action")
        await EamsService.recordActionCompleted(forPath: "/eams/classroom/apply/free!search.action")
        let secondWait = try await EamsService.waitActionTurn(forPath: "/eams/classroom/apply/free!search.action")
        check(firstWait == 0, "first waitActionTurn has zero wait")
        check(secondWait > 0, "back-to-back waitActionTurn returns positive wait")

        // fetchHTML 限流重试及 diagnosticDump 覆盖
        EamsService.sameActionMinInterval = 0
        EamsService.rateLimitRetryDelays = [0, 0]
        await EamsService.resetActionPacer()
        EamsService.clearDiagnosticEvents()
        var rlAttempts = 0
        FixtureProtocol.handler = { req in
            if req.url?.path == "/eams/stdExamTable.action" {
                rlAttempts += 1
                if rlAttempts == 1 {
                    return (200, "<html><body>请不要过快点击</body></html>")
                }
                return (200, #"<select name="examBatch.id"><option value="601">期末</option></select>"#)
            }
            if req.url?.path == "/eams/stdExamTable!examTable.action" {
                return (200, realXatuEmptyTable)
            }
            return (404, "")
        }
        _ = try await EamsService().fetchExams(semesterID: "102")
        let eventsAfterRL = EamsService.recentEventsSummary
        let dumpAfterRL = EamsService.diagnosticDump
        check(eventsAfterRL.contains("RATE_LIMITED") && eventsAfterRL.contains("retryIn="), "rate limit retry logged in timeline")
        check(eventsAfterRL.contains("wait=") && eventsAfterRL.contains("OK HTTP 200"), "timeline logs wait and HTTP status")
        check(dumpAfterRL.contains("===== 教务请求时间线 =====") && dumpAfterRL.contains("RATE_LIMITED"), "diagnosticDump includes request timeline")

        // fetchTable 返回 HTTP 500 时抛出并记录 HTTP 500
        FixtureProtocol.handler = { req in
            if req.url?.path == "/eams/courseTableForStd!courseTable.action" {
                return (500, "<html>server error</html>")
            }
            return (404, "")
        }
        do {
            _ = try await EamsService().fetchTable(kind: .student, ids: "1", semesterID: "102")
            check(false, "fetchTable HTTP 500 should throw")
        } catch {
            check("\(error)".contains("HTTP 500") || EamsService.lastError.contains("HTTP 500"), "fetchTable HTTP 500 surfaces status code")
            check(EamsService.recentEventsSummary.contains("courseTableForStd!courseTable.action") && EamsService.recentEventsSummary.contains("HTTP 500"),
                  "fetchTable HTTP 500 recorded in timeline")
        }

        EamsService.sameActionMinInterval = 3.0
        EamsService.rateLimitRetryDelays = [3_100_000_000, 4_500_000_000]
        EamsService.examBatchPaceDelay = 0
        await EamsService.resetActionPacer()
        FixtureProtocol.handler = nil

        print("Passed \(count) repository regression checks")
    }
}

private final class FixtureProtocol: URLProtocol {
    static var status = 200
    static var html = ""
    static var handler: ((URLRequest) -> (Int, String))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (statusCode, body) = Self.handler?(request) ?? (Self.status, Self.html)
        let response = HTTPURLResponse(url: request.url!, statusCode: statusCode,
                                       httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
