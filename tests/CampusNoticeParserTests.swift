import Foundation

@main
struct CampusNoticeParserTests {
    static func main() throws {
        testListParsingVariants()
        testDivFallbackParsing()
        testDetailParsingWithTableImagesAndAttachments()
        testAccessRestrictedDetailDetection()
        try testBundledSourcesCatalog()
        print("CampusNoticeParserTests passed")
    }

    private static func testListParsingVariants() {
        let source = CampusNoticeSource(
            id: "cs_xygg",
            name: "计算机学院 · 学院公告",
            shortName: "计算机学院",
            category: .college,
            listURL: "https://cs.xatu.edu.cn/index/xygg.htm",
            defaultSubscribed: false,
            sortPriority: 50
        )
        let html = """
        <ul>
          <li><span class="fr">2026/12/03</span><a href="../info/13885/196251.htm" title="2026年度筑梦奖学金建议获奖名单公示">2026年度筑梦奖学金</a></li>
          <li><p>2026年10月21日</p><a href="../info/15251/194683.htm">校园网维护通知</a></li>
          <li><span>2026-11-28</span><a href="../../news/content.jsp?urltype=news.NewsContentUrl&wbtreeid=15491&wbnewsid=200260">关于大学体育线上考试的通知</a></li>
        </ul>
        """
        let baseURL = URL(string: source.listURL)!
        let htmlWithNext = html + "\n<a href=\"xygg/16.htm\">下页</a>"
        let page = CampusNoticeParser.parseListPage(html: htmlWithNext, baseURL: baseURL, source: source)
        let items = page.items
        assert(page.nextPageURL == "https://cs.xatu.edu.cn/index/xygg/16.htm", "Expected nextPageURL, got \(String(describing: page.nextPageURL))")
        assert(items.count == 3, "Expected 3 items, got \(items.count)")
        assert(items[0].publishedDate == "2026-12-03")
        assert(items[0].title == "2026年度筑梦奖学金建议获奖名单公示")
        assert(items[0].urlString == "https://cs.xatu.edu.cn/info/13885/196251.htm")
        assert(items[1].publishedDate == "2026-10-21")
        assert(items[2].publishedDate == "2026-11-28")
        assert(items[2].urlString == "https://cs.xatu.edu.cn/news/content.jsp?urltype=news.NewsContentUrl&wbtreeid=15491&wbnewsid=200260")
    }

    private static func testDivFallbackParsing() {
        let source = CampusNoticeSource(
            id: "dwxsgzb_tzgg",
            name: "学工部 · 通知公告",
            shortName: "学工部",
            category: .department,
            listURL: "https://dwxsgzb.xatu.edu.cn/tzgg/tzgg.htm",
            defaultSubscribed: false,
            sortPriority: 88
        )
        let html = """
        <div class="gonggao-con">
          <div class="gonggao-a tver"><a href="../info/1065/4664.htm">关于开展2026年度“筑梦奖学金”评选工作的通知</a></div>
          <div class="gonggao-time">2026-12-01</div>
        </div>
        """
        let items = CampusNoticeParser.parseList(html: html, baseURL: URL(string: source.listURL)!, source: source)
        assert(items.count == 1, "Expected 1 fallback item, got \(items.count)")
        assert(items[0].publishedDate == "2026-12-01")
        assert(items[0].urlString == "https://dwxsgzb.xatu.edu.cn/info/1065/4664.htm")
    }

    private static func testDetailParsingWithTableImagesAndAttachments() {
        let html = """
        <html><body>
        <div id="vsb_content_2"><div class="v_news_content">
          <table>
            <tbody>
              <tr><td colspan="3"><p>2026年度筑梦奖学金建议获奖名单公示</p></td></tr>
              <tr><td colspan="3"><p>计算机学院2025-2026学年筑梦奖学金名单公示如下。</p></td></tr>
              <tr><td>序号</td><td>姓名</td><td>专业</td></tr>
              <tr><td>1</td><td>张三</td><td>计算机科学与技术</td></tr>
            </tbody>
          </table>
          <p>请各位同学核对信息。</p>
          <p><img src="/__local/A/B/test.png" /></p>
        </div></div>
        <ul><li>附件：<a href="/system/_content/download.jsp?urltype=news.DownloadAttachUrl&owner=1&wbfileid=2">名单明细.xlsx</a></li></ul>
        </body></html>
        """
        let pageURL = URL(string: "https://cs.xatu.edu.cn/info/13885/196251.htm")!
        let detail = CampusNoticeParser.parseDetail(
            html: html,
            pageURL: pageURL,
            fallbackTitle: "2026年度筑梦奖学金建议获奖名单公示",
            fallbackDate: "2026-12-03",
            sourceName: "计算机学院 · 学院公告"
        )
        assert(detail.blocks.contains { if case .paragraph(let t) = $0 { return t.contains("名单公示如下") } else { return false } })
        assert(detail.blocks.contains { if case .table(let rows) = $0 { return rows.count == 2 && rows[1][1] == "张三" } else { return false } })
        assert(detail.blocks.contains { if case .image(let u, _) = $0 { return u == "https://cs.xatu.edu.cn/__local/A/B/test.png" } else { return false } })
        assert(detail.blocks.contains { if case .attachment(let t, let u, _) = $0 { return t == "名单明细.xlsx" && u.contains("DownloadAttachUrl") } else { return false } })
    }

    private static func testAccessRestrictedDetailDetection() {
        let pageURL = URL(string: "https://office.xatu.edu.cn/info/1001/1234.htm")!
        let bareDetail = CampusNoticeParser.parseDetail(
            html: "<html><body><div>无权访问此页面</div></body></html>",
            pageURL: pageURL,
            fallbackTitle: "校内通知",
            fallbackDate: "2026-12-06",
            sourceName: "党政办公室"
        )
        assert(bareDetail.isAccessRestricted && bareDetail.blocks.isEmpty)

        let wrappedDetail = CampusNoticeParser.parseDetail(
            html: #"<html><body><div class="v_news_content"><p>无权访问此页面</p></div></body></html>"#,
            pageURL: pageURL,
            fallbackTitle: "校内通知",
            fallbackDate: "2026-12-06",
            sourceName: "党政办公室"
        )
        assert(wrappedDetail.isAccessRestricted && wrappedDetail.blocks.isEmpty)
    }

    private static func testBundledSourcesCatalog() throws {
        let url = URL(fileURLWithPath: "XatuHelper/Resources/campus-notice-sources.json")
        let data = try Data(contentsOf: url)
        let sources = try JSONDecoder().decode([CampusNoticeSource].self, from: data)
        assert(sources.count >= 30, "Expected at least 30 sources, got \(sources.count)")
        let ids = Set(sources.map(\.id))
        assert(ids.count == sources.count, "Duplicate source IDs found")
        assert(sources.contains { $0.defaultSubscribed }, "Expected at least one defaultSubscribed source")
    }
}
