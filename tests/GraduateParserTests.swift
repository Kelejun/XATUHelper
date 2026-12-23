import Foundation

// Stubs required by EamsService.swift when compiled standalone in regression tests.
enum AppError: Error { case badURL, parseFailed, sessionExpired, network(String) }
enum CASService { static var diagnosticDump: String { "" } }
enum Net {
    static let session = URLSession(configuration: .ephemeral)
    static func describe(_ error: Error) -> String { error.localizedDescription }
    static var redirectTrail: String { "" }
    static func formBody(_ pairs: [(String, String)]) -> String { "" }
}

@main
struct GraduateParserTests {
    static func main() {
        var passed = 0
        func check(_ cond: Bool, _ label: String) {
            precondition(cond, "FAILED: \(label)")
            passed += 1
        }

        // 1. login.aspx hidden inputs + login page detection + error extraction
        let loginHTML = """
        <form method="post" action="login.aspx" id="Form1">
        <input type="hidden" name="__VIEWSTATE" id="__VIEWSTATE" value="/wEPDwULLTEyMzQ1+abc=" />
        <input type="hidden" value="DEF&amp;123" name="__EVENTVALIDATION" />
        <input name="ctl00$txtusername" type="text" id="ctl00_txtusername" />
        <img id="myCode" src="PageTemplate/NsoftPage/yzm/createyzm.aspx?id=123" />
        </form>
        <script>alert('验证码输入有误！');</script>
        """
        check(GraduateParser.isLoginPage(loginHTML, responseURL: URL(string: "http://yjsy.xatu.edu.cn/pyxx/login.aspx")), "detects login page")
        check(!GraduateParser.isLoginPage("<html><body>Default</body></html>", responseURL: URL(string: "http://yjsy.xatu.edu.cn/pyxx/pygl/kbcx_xs.aspx")), "non-login page passes")

        let hidden = GraduateParser.extractHiddenInputs(from: loginHTML)
        check(hidden.count == 2, "extracts both hidden inputs")
        check(hidden.first(where: { $0.name == "__VIEWSTATE" })?.value == "/wEPDwULLTEyMzQ1+abc=", "viewstate preserved")
        check(hidden.first(where: { $0.name == "__EVENTVALIDATION" })?.value == "DEF&123", "unescapes html entities in reversed attribute order")
        check(GraduateParser.extractLoginError(from: loginHTML) == "验证码输入有误！", "extracts alert error")

        // 2. kbcx_xs.aspx form + stacked courses + multi-period + week parity + unscheduled table ignored
        let timetableHTML = """
        <form method="post" action="kbcx_xs.aspx?xh=2612310392T" id="form1">
        <input type="hidden" name="__VIEWSTATE" value="VS123" />
        <select name="ctl00$MainContent$ddlXQ" id="ddlXQ">
            <option value="2026-2027-1" selected="selected">2026-2027秋学期</option>
            <option value="2026-2027-2">2026-2027春学期</option>
        </select>
        <input type="submit" name="ctl00$MainContent$btnCX" value="查询" />
        <table>
            <tr><th></th><th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
            <tr>
                <td rowspan="4">上午</td><td>1</td>
                <td rowspan="4">课程:AI 辅助创意设计<br/>班级:设计2601<br/>(教2-410)<br/>3-8周:连续周 星期一 1-4节<br/>主讲教师:胡广锐</td>
                <td rowspan="4">课程:设计方法<br/>(教4-312)<br/>2-8周:双周 星期二 1-4节<br/>主讲教师:丁西蓓</td>
                <td rowspan="4">课程:设计概论<br/>(教2-411)<br/>9-12周:连续周 星期三 1-4节<br/>主讲教师:杨华<br/>课程:设计史<br/>(教2-411)<br/>3-6周:连续周 星期三 1-4节<br/>主讲教师:齐江华</td>
                <td></td><td></td><td></td><td></td>
            </tr>
            <tr><td>2</td><td></td><td></td><td></td><td></td></tr>
            <tr><td>3</td><td></td>
                <td rowspan="2">课程:新时代中国特色社会主义理论与实践<br/>班级:1班经管、建工、设计<br/>(教1-401)<br/>1-14周:连续周 星期五 3-4节<br/>主讲教师:陈泊蓉</td>
                <td></td><td></td>
            </tr>
            <tr><td>4</td><td></td><td></td><td></td></tr>
        </table>
        <div>未安排具体时间的课表</div>
        <table>
            <tr><th>班级名称</th><th>课程名称</th><th>主讲教师</th><th>上课地点</th><th>上课时段</th></tr>
            <tr><td>通识写作</td><td>通识写作：怎样进行学术表达</td><td>周晨</td><td></td><td>第1-20周:连续周重复</td></tr>
        </table>
        </form>
        """
        let form = GraduateParser.extractTimetableForm(from: timetableHTML)
        check(form.semesters.count == 2, "extracts 2 semesters")
        check(form.selectedSemesterID == "2026-2027-1", "extracts selected semester")
        check(form.semesters[0].schoolYear == "2026-2027" && form.semesters[0].termName == "秋学期", "parses schoolYear and termName")
        check(form.semesterFieldName == "ctl00$MainContent$ddlXQ", "extracts semester select name")
        check(form.queryButtonName == "ctl00$MainContent$btnCX", "extracts query button name")

        let occurrences = GraduateParser.parseTimetable(from: timetableHTML)
        let aiMon = occurrences.filter { $0.name == "AI 辅助创意设计" }
        check(aiMon.count == 4, "expands 1-4节 into 4 occurrences")
        check(aiMon.allSatisfy { $0.day == 1 && $0.room == "教2-410" && $0.teacher == "胡广锐" && $0.weeks == [3, 4, 5, 6, 7, 8] }, "AI course fields")

        let methodTue = occurrences.filter { $0.name == "设计方法" }
        check(methodTue.count == 4 && methodTue[0].weeks == [2, 4, 6, 8], "parses even week parity")

        let wedIntro = occurrences.filter { $0.name == "设计概论" }
        let wedHistory = occurrences.filter { $0.name == "设计史" }
        check(wedIntro.count == 4 && wedHistory.count == 4, "parses stacked courses in same cell")
        check(wedIntro[0].weeks == [9, 10, 11, 12] && wedHistory[0].weeks == [3, 4, 5, 6], "stacked courses keep separate week ranges")

        let friTheory = occurrences.filter { $0.name == "新时代中国特色社会主义理论与实践" }
        check(friTheory.count == 2 && Set(friTheory.map(\.period)) == [3, 4] && friTheory[0].day == 5 && friTheory[0].room == "教1-401", "Fri 3-4 periods")

        check(!occurrences.contains(where: { $0.name.contains("通识写作") }), "ignores unscheduled table")

        // 3. xskccjcx.aspx empty state and populated two-pane grades
        let emptyGradesHTML = """
        <table>
            <tr><th colspan="4">学位课程</th><th colspan="4">选修课程</th></tr>
            <tr><th>课程</th><th>课程学分</th><th>选修学期</th><th>成绩</th><th>课程</th><th>课程学分</th><th>选修学期</th><th>成绩</th></tr>
            <tr><td colspan="4">没查询到相关内容</td><td colspan="4">没查询到相关内容</td></tr>
            <tr><td colspan="2">学位学分</td><td colspan="2">0.0</td><td colspan="2">选修学分</td><td colspan="2">0.0</td></tr>
            <tr><td colspan="2">已修学分</td><td colspan="2">0.0</td><td colspan="2">应修学分</td><td colspan="2">40.0</td></tr>
        </table>
        """
        let emptyResult = GraduateParser.parseGrades(from: emptyGradesHTML)
        check(emptyResult.grades.isEmpty, "empty grades returns empty array")
        check(emptyResult.summary == nil, "empty grades summary is nil")

        let populatedGradesHTML = """
        <table>
            <tr><th colspan="4">学位课程</th><th colspan="4">选修课程</th></tr>
            <tr><th>课程</th><th>课程学分</th><th>选修学期</th><th>成绩</th><th>课程</th><th>课程学分</th><th>选修学期</th><th>成绩</th></tr>
            <tr><td>综合英语（专硕）</td><td>2.0</td><td>2026-2027秋学期</td><td>88</td><td>设计方法</td><td>2.0</td><td>2026-2027秋学期</td><td>92</td></tr>
            <tr><td>设计史</td><td>2.0</td><td>2026-2027秋学期</td><td>85</td><td colspan="4">没查询到相关内容</td></tr>
            <tr><td colspan="2">已修学分</td><td colspan="2">6.0</td><td colspan="2">应修学分</td><td colspan="2">40.0</td></tr>
        </table>
        """
        let populatedResult = GraduateParser.parseGrades(from: populatedGradesHTML)
        check(populatedResult.grades.count == 3, "parses 3 grade rows across both panes")
        check(populatedResult.grades[0].course == "综合英语（专硕）" && populatedResult.grades[0].code == "学位课程" && populatedResult.grades[0].score == "88", "degree course mapped")
        check(populatedResult.grades[1].course == "设计方法" && populatedResult.grades[1].code == "选修课程" && populatedResult.grades[1].score == "92", "elective course mapped")
        check(populatedResult.summary?.count == 3 && populatedResult.summary?.credits == 6.0, "summary credits extracted")

        check(
            GraduateParser.inferGraduateSemesterMonday(semesterName: "2026-2027秋学期")
                == SemesterMatcher.parseDate("2026-09-07"),
            "infers autumn graduate monday without calendar"
        )
        check(
            GraduateParser.inferGraduateSemesterMonday(semesterName: "2026-2027春学期")
                == SemesterMatcher.parseDate("2027-03-01"),
            "infers spring graduate monday without calendar"
        )
        let spans = [SemesterMatcher.CalendarSpan(start: "2027-02-24", end: "2027-07-10")]
        check(
            GraduateParser.inferGraduateSemesterMonday(semesterName: "2026-2027春学期", calendarSpans: spans)
                == SemesterMatcher.parseDate("2027-02-22"),
            "aligns graduate monday to school calendar span"
        )

        print("GraduateParserTests passed (\(passed) assertions)")
    }
}
