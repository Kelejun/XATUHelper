import Foundation

@main
struct FreeClassroomTests {
    static func main() {
        testParseOptions()
        testParseSearchResultFromCapturedHTML()
        testParseEmptySearchResult()
        testDefaultScheduleSelection()
        testBuildingSortRank()
        print("FreeClassroomTests passed")
    }

    private static func testParseOptions() {
        let html = """
        <form id="actionForm" name="actionForm" action="/eams/classroom/apply/free!search.action" method="post">
          <select id="type" name="classroom.type.id">
            <option value="">...</option>
            <option value="1">普通</option>
            <option value="2">多媒体</option>
            <option value="101">多媒体（圣理工国际专用）</option>
          </select>
          <select id="campus" name="classroom.campus.id">
            <option value="">...</option>
            <option value="1">金花</option>
            <option value="4">未央</option>
            <option value="22">XJCL试读</option>
          </select>
          <select id="building" name="classroom.building.id">
            <option value="">...</option>
            <option value="8">教1楼</option>
            <option value="7">教2楼</option>
            <option value="15">工1楼</option>
          </select>
        </form>
        """

        let options = FreeClassroomParser.parseOptions(html: html)
        precondition(options.campuses.count == 3, "Expected 3 campuses")
        precondition(options.campuses[1] == FreeClassroomOption(id: "4", name: "未央"))
        precondition(options.types.count == 3, "Expected 3 types")
        precondition(options.types[2].name == "多媒体（圣理工国际专用）")
        precondition(options.buildings.count == 3, "Expected 3 buildings")
        precondition(options.buildings[1] == FreeClassroomOption(id: "7", name: "教2楼"))
    }

    private static func testParseSearchResultFromCapturedHTML() {
        let html = """
        <div class="grid">
        <div id="grid15320024301_bar1" class="gridbar">
          <div class="toolbar-title"></div>
          <div class="gridbar-items" id="grid15320024301_bar1_items"></div>
          <div id="grid15320024301_bar1_page" class="girdbar-pgbar">
            <span title="点击改变每页数据量" style="padding: 0px 2px;"><strong>1</strong> - <strong>20</strong> of <strong>543</strong></span>
            <a href="javascript:void(0)" style="padding: 0px 2px;">后页›</a>
            <a href="javascript:void(0)" style="padding: 0px 2px;">末页»</a>
          </div>
        </div>
        <table id="grid15320024301" class="gridtable">
        <thead class="gridhead">
        <tr>
        <th width="10%">序号</th>
        <th width="20%" class="gridhead-sortable" id="classroom.name">名称</th>
        <th width="30%" class="gridhead-sortable" id="classroom.building">教学楼</th>
        <th width="15%" class="gridhead-sortable" id="classroom.campus">校区</th>
        <th width="15%" class="gridhead-sortable" id="classroom.type.name">教室设备配置</th>
        <th width="10%" class="gridhead-sortable" id="classroom.capacity">容量</th>
        </tr>
        </thead>
        <tbody id="grid15320024301_data">
        <tr class="griddata-even"><td>1</td><td>中试基础</td><td>中试基地</td><td>未央</td><td>实验室</td><td>        1
        </td></tr>
        <tr class="griddata-odd"><td>2</td><td>教2-101</td><td>教2楼</td><td>未央</td><td>多媒体</td><td>        120
        </td></tr>
        <tr class="griddata-even"><td>3</td><td>教3-205</td><td>教3楼</td><td>未央</td><td>普通</td><td>        64
        </td></tr>
        </tbody>
        </table>
        </div>
        """

        let result = FreeClassroomParser.parseSearchResult(html: html)
        precondition(result.totalCount == 543, "Expected totalCount 543, got \(result.totalCount)")
        precondition(result.items.count == 3, "Expected 3 items, got \(result.items.count)")

        precondition(result.items[0].name == "中试基础")
        precondition(result.items[0].building == "中试基地")
        precondition(result.items[0].campus == "未央")
        precondition(result.items[0].type == "实验室")
        precondition(result.items[0].capacity == 1)

        precondition(result.items[1].name == "教2-101")
        precondition(result.items[1].capacity == 120)
        precondition(result.items[2].name == "教3-205")
        precondition(result.items[2].capacity == 64)
    }

    private static func testParseEmptySearchResult() {
        let html = """
        <div class="grid">
        <table id="grid1" class="gridtable">
        <thead class="gridhead"><tr><th>序号</th><th>名称</th><th>教学楼</th><th>校区</th><th>教室设备配置</th><th>容量</th></tr></thead>
        <tbody id="grid1_data"></tbody>
        </table>
        </div>
        """

        let result = FreeClassroomParser.parseSearchResult(html: html)
        precondition(result.items.isEmpty)
        precondition(result.totalCount == 0)
    }

    private static func testDefaultScheduleSelection() {
        let calendar = FreeClassroomScheduleHelper.beijingCalendar
        func makeDate(year: Int = 2026, month: Int = 12, day: Int = 7, hour: Int, minute: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }

        // 08:30 在第 1 节（08:20-09:05）中 -> 推荐 1-2 节
        let morning = FreeClassroomScheduleHelper.defaultSelection(at: makeDate(hour: 8, minute: 30))
        precondition(calendar.component(.day, from: morning.date) == 7)
        precondition(morning.startPeriod == 1 && morning.endPeriod == 2)

        // 11:30 在第 4 节（11:10-12:00）中 -> 推荐仅查第 4 节
        let period4 = FreeClassroomScheduleHelper.defaultSelection(at: makeDate(hour: 11, minute: 30))
        precondition(calendar.component(.day, from: period4.date) == 7)
        precondition(period4.startPeriod == 4 && period4.endPeriod == 4)

        // 16:18 在第 7 节（16:00-16:45）中 -> 推荐 7-8 节
        let afternoon = FreeClassroomScheduleHelper.defaultSelection(at: makeDate(hour: 16, minute: 18))
        precondition(calendar.component(.day, from: afternoon.date) == 7)
        precondition(afternoon.startPeriod == 7 && afternoon.endPeriod == 8)

        // 22:00 晚于第 12 节结束（21:40） -> 自动滚到次日 1-2 节
        let night = FreeClassroomScheduleHelper.defaultSelection(at: makeDate(hour: 22, minute: 0))
        precondition(calendar.component(.day, from: night.date) == 8)
        precondition(night.startPeriod == 1 && night.endPeriod == 2)
    }

    private static func testBuildingSortRank() {
        let sorted = ["中试基地", "工2楼", "教6楼", "教2楼", "教三楼", "教1楼"].sorted {
            FreeClassroomScheduleHelper.buildingSortRank($0) < FreeClassroomScheduleHelper.buildingSortRank($1)
        }
        precondition(sorted == ["教1楼", "教2楼", "教6楼", "教三楼", "工2楼", "中试基地"])
    }
}
