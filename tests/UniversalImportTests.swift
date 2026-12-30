import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("Assertion failed: \(message)\n", stderr)
        exit(1)
    }
}

@main
struct UniversalImportTests {
    static func main() throws {
        let rootURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let resourcesURL = rootURL.appendingPathComponent("XatuHelper/Resources", isDirectory: true)

        // 1. Load bundled school index & verify contents
        let indexURL = resourcesURL.appendingPathComponent("school-index.json.zlib")
        let indexDoc = try UniversalImportCatalog.loadIndex(from: indexURL)

        check(indexDoc.metadata.schemaVersion == 2, "index schemaVersion == 2")
        check(indexDoc.metadata.sourceLicense == "MIT", "index sourceLicense == MIT")
        check(indexDoc.metadata.schoolCount >= 180, "expected >= 180 schools, got \(indexDoc.metadata.schoolCount)")
        check(indexDoc.metadata.adapterCount >= 200, "expected >= 200 adapters, got \(indexDoc.metadata.adapterCount)")
        check(indexDoc.schools.count == indexDoc.metadata.schoolCount, "schoolCount matches array count")
        check(!indexDoc.genericTemplates.isEmpty, "genericTemplates preserved")

        for school in indexDoc.schools {
            check(!school.name.isEmpty, "school name non-empty")
            check(!school.pinyin.isEmpty || !school.id.isEmpty, "pinyin/id non-empty for \(school.name)")
            check(!school.adapters.isEmpty, "school has at least one adapter: \(school.name)")
            for adapter in school.adapters {
                check(adapter.url.hasPrefix("http://") || adapter.url.hasPrefix("https://"),
                      "valid URL for \(school.name): \(adapter.url)")
                check(!adapter.maintainer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      "maintainer non-empty for \(school.name)")
                check(!adapter.sourcePath.isEmpty, "sourcePath non-empty")
            }
        }

        // 2. Search tests (Chinese name, pinyin, initials, ID)
        let buptByCN = UniversalImportCatalog.searchSchools(indexDoc.schools, query: "北京邮电")
        check(buptByCN.contains(where: { $0.id == "BUPT" }), "search by Chinese name finds BUPT")

        let buptByPinyin = UniversalImportCatalog.searchSchools(indexDoc.schools, query: "beijingyoudian")
        check(buptByPinyin.contains(where: { $0.id == "BUPT" }), "search by full pinyin finds BUPT")

        let buptByInitials = UniversalImportCatalog.searchSchools(indexDoc.schools, query: "bjyd")
        check(buptByInitials.contains(where: { $0.id == "BUPT" }), "search by pinyin initials finds BUPT")

        let buptByID = UniversalImportCatalog.searchSchools(indexDoc.schools, query: "bupt")
        check(buptByID.contains(where: { $0.id == "BUPT" }), "search by school ID finds BUPT")

        // 3. Contributor aggregation & deduplication
        let contributors = UniversalImportCatalog.aggregatedContributors(from: indexDoc)
        check(!contributors.isEmpty, "contributors list non-empty")
        let namesSet = Set(contributors.map(\.name))
        check(namesSet.count == contributors.count, "contributor names deduplicated")
        for contributor in contributors {
            check(contributor.schools.count <= contributor.adapterCount, "schools deduplicated per contributor")
            check(Set(contributor.schools).count == contributor.schools.count, "unique school list")
        }

        // 4. Upstream MIT license verification
        let licenseURL = resourcesURL.appendingPathComponent("shiguang-warehouse-LICENSE.txt")
        let licenseText = try UniversalImportCatalog.loadUpstreamLicense(from: licenseURL)
        check(licenseText.contains("MIT License"), "LICENSE includes MIT License")
        check(licenseText.contains("Copyright (c) 2025 星河欲转"), "LICENSE preserves original Copyright")

        // 5. Universal engines bundle verification
        let enginesURL = resourcesURL.appendingPathComponent("universal-engines.json.zlib")
        let engineBundle = try UniversalImportCatalog.loadEngines(from: enginesURL)
        check(engineBundle.schemaVersion == 2, "engine bundle schemaVersion == 2")
        check(engineBundle.engines.count == TimetableEngineID.allCases.count, "all 10 engines packed")

        for engineID in TimetableEngineID.allCases {
            check(engineBundle.engines.contains(where: { $0.id == engineID }), "missing engine \(engineID.rawValue)")
            let script = UniversalImportCatalog.buildExtractionScript(
                bundle: engineBundle,
                engine: engineID,
                termId: "2026|3\"quote"
            )
            check(script != nil, "buildExtractionScript succeeds for \(engineID.rawValue)")
            if let script {
                check(!script.contains("AndroidBridge"), "script must not contain AndroidBridge")
                check(script.contains("__XATUNE_EXTRACT__"), "script calls __XATUNE_EXTRACT__")
                check(script.contains("2026|3\\\"quote"), "termId safely JSON-encoded")
            }
        }

        // 5b. Dedicated school scripts bundle & ZCST verification
        let scriptsURL = resourcesURL.appendingPathComponent("school-scripts.json.zlib")
        let scriptsBundle = try UniversalImportCatalog.loadScripts(from: scriptsURL)
        check(scriptsBundle.schemaVersion == 1, "scriptsBundle schemaVersion == 1")
        check(scriptsBundle.scripts.count == 300, "expected 300 bundled school scripts, got \(scriptsBundle.scripts.count)")
        for school in indexDoc.schools {
            for adapter in school.adapters where adapter.hasDedicatedScript == true {
                check(scriptsBundle.scripts[adapter.sourcePath] != nil, "missing script for \(adapter.sourcePath)")
            }
        }

        let zcst = indexDoc.schools.first(where: { $0.id == "ZCST" })
        check(zcst != nil, "ZCST should be included in school index")
        if let zcstAdapter = zcst?.adapters.first {
            check(zcstAdapter.engine == .zfNew, "ZCST adapter uses zf_new engine")
            check(zcstAdapter.hasDedicatedScript == true, "ZCST adapter enables dedicated script")
            check(zcstAdapter.sourcePath == "resources/ZCST/zcst.js", "ZCST sourcePath matches")
            let zcstScript = scriptsBundle.scripts[zcstAdapter.sourcePath]
            check(zcstScript != nil, "ZCST dedicated script must be bundled")
            if let zcstScript {
                check(!zcstScript.contains("AndroidBridge"), "ZCST script must not reference AndroidBridge")
                check(!zcstScript.contains("eval("), "ZCST script must not call eval(")
                check(!zcstScript.contains("new Function"), "ZCST script must not use new Function")
                let wrapped = UniversalImportCatalog.buildDedicatedExtractionScript(
                    bundle: engineBundle,
                    schoolScript: zcstScript
                )
                check(wrapped != nil, "buildDedicatedExtractionScript succeeds for ZCST")
            }
        }

        // 6. UniversalImportResult conversion & StandaloneWorkspace.applyImport integration
        let sampleJSON = """
        {
          "status": "ok",
          "message": "",
          "semesterName": "2026-2027学年 第1学期",
          "weekOneMonday": "2026-09-09",
          "terms": [{ "id": "2026|3", "name": "2026-2027-1", "isCurrent": true }],
          "courses": [
            { "name": "编译原理", "teacher": "张老师", "room": "线上直播", "day": 1, "startPeriod": 1, "endPeriod": 2, "weeks": [1, 2, 3, 2] },
            { "name": "", "teacher": "无效", "room": "", "day": 1, "startPeriod": 1, "endPeriod": 2, "weeks": [1] },
            { "name": "越界课", "teacher": "无效", "room": "", "day": 8, "startPeriod": 1, "endPeriod": 2, "weeks": [1] },
            { "name": "第14节夜课", "teacher": "李老师", "room": "西楼401", "day": 3, "startPeriod": 13, "endPeriod": 14, "weeks": [1, 4] }
          ],
          "timeSlots": [
            { "period": 1, "start": "08:00", "end": "08:45" },
            { "period": 2, "start": "08:55", "end": "09:40" },
            { "period": 3, "start": "10:00", "end": "10:45" },
            { "period": 4, "start": "10:55", "end": "11:40" },
            { "period": 5, "start": "14:00", "end": "14:45" },
            { "period": 6, "start": "14:55", "end": "15:40" }
          ]
        }
        """.data(using: .utf8)!

        let parsed = try JSONDecoder().decode(UniversalImportResult.self, from: sampleJSON)
        check(parsed.status == .ok, "status ok")

        let occurrences = parsed.toCourseOccurrences()
        check(occurrences.count == 4, "2 courses x 2 periods = 4 occurrences (invalid filtered)")
        check(occurrences[0].isRemote == true, "online room marked isRemote")
        check(occurrences[0].weeks == [1, 2, 3], "weeks deduplicated and sorted")

        let blocks = occurrences.courseBlocks()
        check(blocks.count == 2, "courseBlocks merges contiguous periods")
        check(blocks[0].startPeriod == 1 && blocks[0].endPeriod == 2, "block 1 is 1-2")
        check(blocks[1].startPeriod == 13 && blocks[1].endPeriod == 14, "block 2 is 13-14")

        let schedule = parsed.toPeriodScheduleConfig()
        check(schedule != nil, "6 valid slots produce PeriodScheduleConfig")
        check(schedule?.allowsJiaoSanEarly == false, "imported schedule disables jiaoSanEarly")

        let monday = parsed.parsedWeekOneMonday()
        check(monday != nil, "weekOneMonday parsed")
        if let monday {
            let weekday = Calendar(identifier: .gregorian).component(.weekday, from: monday)
            check(weekday == 2, "2026-09-09 aligns to Monday (weekday == 2)")
        }

        var workspace = StandaloneWorkspace.initial()
        let newSemID = workspace.applyImport(
            schoolName: "北京邮电大学",
            semesterName: parsed.semesterName ?? "默认学期",
            mode: .newSemester,
            weekOneMonday: monday ?? Date(),
            occurrences: occurrences,
            periodSchedule: schedule
        )
        check(workspace.schoolName == "北京邮电大学", "workspace records schoolName")
        check(workspace.selectedSemesterID == newSemID, "workspace selects imported semester")
        check(workspace.periodSchedule.periodCount == 14, "periodSchedule auto-expanded to maxImportedPeriod (14)")

        // 7. Portal URL normalization & validation
        check(UniversalImportCatalog.normalizePortalURL("https://jwgl.bupt.edu.cn/jsxsd/")?.absoluteString == "https://jwgl.bupt.edu.cn/jsxsd/", "valid https URL preserved")
        check(UniversalImportCatalog.normalizePortalURL("http://jw.example.edu.cn:8080/login")?.absoluteString == "http://jw.example.edu.cn:8080/login", "valid http URL preserved")
        check(UniversalImportCatalog.normalizePortalURL("  jw.example.edu.cn/eams  ")?.absoluteString == "https://jw.example.edu.cn/eams", "bare host prepends https")
        check(UniversalImportCatalog.normalizePortalURL("") == nil, "empty URL rejected")
        check(UniversalImportCatalog.normalizePortalURL("javascript:alert(1)") == nil, "javascript scheme rejected")
        check(UniversalImportCatalog.normalizePortalURL("file:///etc/passwd") == nil, "file scheme rejected")

        // 8. Last-used school resolution
        let resolvedByID = UniversalImportCatalog.resolveLastUsedSchool(
            in: indexDoc.schools,
            lastSchoolID: "BUPT",
            fallbackSchoolName: "不存在的学校"
        )
        check(resolvedByID?.id == "BUPT", "resolves last used school by ID")

        let resolvedByName = UniversalImportCatalog.resolveLastUsedSchool(
            in: indexDoc.schools,
            lastSchoolID: nil,
            fallbackSchoolName: "北京邮电大学"
        )
        check(resolvedByName?.id == "BUPT", "falls back to standaloneSchoolName")

        let resolvedNone = UniversalImportCatalog.resolveLastUsedSchool(
            in: indexDoc.schools,
            lastSchoolID: "UNKNOWN_ID",
            fallbackSchoolName: "不存在的学校"
        )
        check(resolvedNone == nil, "returns nil when neither matches")

        // 9. AI timetable import parser (xatune-ai-v1, markdown fence, trailing comma, compact fallback)
        let aiJSON = """
        好的，这是为您识别的课表：
        ```json
        {
          "schema": "xatune-ai-v1",
          "school": "示例理工大学",
          "semester": "2026-2027学年第一学期",
          "weekOneMonday": "2026-09-02",
          "timeSlots": [
            {"period": 1, "start": "8:00", "end": "8:45"},
            {"period": 2, "start": "08:55", "end": "09:40"},
            {"period": 3, "start": "10:00", "end": "10:45"},
            {"period": 4, "start": "10:55", "end": "11:40"},
            {"period": 5, "start": "14:00", "end": "14:45"},
            {"period": 6, "start": "14:55", "end": "15:40"},
          ],
          "courses": [
            {"name": "高等数学(上)", "day": 1, "startPeriod": 1, "endPeriod": 2, "weeks": "1-8,10-16", "room": "教A101", "teacher": "张三"},
            {"name": "物理实验", "day": 2, "startPeriod": 5, "endPeriod": 6, "weeks": "1-6单", "room": "实验楼201"},
          ],
        }
        ```
        """
        let aiParsed = try AITimetableImport.parse(aiJSON)
        check(aiParsed.schoolName == "示例理工大学", "AI parser extracts schoolName")
        check(aiParsed.result.semesterName == "2026-2027学年第一学期", "AI parser extracts semesterName")
        check(aiParsed.result.weekOneMonday == "2026-08-31", "AI parser normalizes weekOneMonday to Monday")
        check(aiParsed.result.toPeriodScheduleConfig()?.periodCount == 6, "AI parser parses valid timeSlots into PeriodScheduleConfig")
        check(aiParsed.result.courses.count == 2, "AI parser extracts 2 courses")
        check(aiParsed.result.courses[0].weeks == [1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16], "AI parser parses mixed week ranges")
        check(aiParsed.result.courses[1].weeks == [1, 3, 5], "AI parser parses odd weeks")

        let compactFallback = #"[{"n":"大学英语","d":3,"s":3,"e":4,"w":"2-6双","l":"B202","t":"李四"}]"#
        let compactParsed = try AITimetableImport.parse(compactFallback)
        check(compactParsed.result.courses.count == 1 && compactParsed.result.courses[0].weeks == [2, 4, 6],
              "AI parser supports compact array fallback")

        do {
            _ = try AITimetableImport.parse(#"{"schema":"xatune-ai-v1","courses":[]}"#)
            check(false, "empty courses should throw")
        } catch let error as AITimetableImport.ParseError {
            check(error == .emptyCourses, "empty courses throws .emptyCourses")
        }

        // 10. Supplement AI import with custom clock times and concrete calendar dates
        let supplementJSON = """
        {
          "schema": "xatune-ai-v1",
          "courses": [
            {"name": "雅思口语冲刺", "startTime": "13:30", "endTime": "15:30", "dates": ["2026-09-16", "2026-09-23", "2026-09-19"], "room": "小寨校区302"},
            {"name": "考研数学", "day": 6, "time": "19:00-21:00", "weeks": "2-4", "teacher": "张老师"}
          ]
        }
        """
        var monComps = DateComponents()
        monComps.year = 2026
        monComps.month = 9
        monComps.day = 7
        let termMonday = TimetableDates.calendar.date(from: monComps)!
        let supplementParsed = try AITimetableImport.parse(
            supplementJSON,
            referenceSchedule: PeriodScheduleConfig.xatuDefault,
            weekOneMonday: termMonday
        )
        check(supplementParsed.result.courses.count == 3, "dates grouped by weekday produce 2 drafts + 1 regular draft")
        let wedDraft = supplementParsed.result.courses.first { $0.name == "雅思口语冲刺" && $0.day == 3 }!
        check(wedDraft.customStartTime == "13:30" && wedDraft.customEndTime == "15:30", "custom clock times preserved")
        check(wedDraft.weeks == [2, 3], "wednesday dates map to weeks 2 and 3")
        check(wedDraft.fixedDates == ["2026-09-16", "2026-09-23"], "fixedDates preserved")
        let satDraft = supplementParsed.result.courses.first { $0.name == "雅思口语冲刺" && $0.day == 6 }!
        check(satDraft.weeks == [2], "saturday date maps to week 2")
        let mathDraft = supplementParsed.result.courses.first { $0.name == "考研数学" }!
        check(mathDraft.customStartTime == "19:00" && mathDraft.customEndTime == "21:00", "combined time field parsed")

        print("UniversalImportTests passed")
    }
}
