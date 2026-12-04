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

        check(indexDoc.metadata.schemaVersion == 1, "index schemaVersion == 1")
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
        check(engineBundle.schemaVersion == 1, "engine bundle schemaVersion == 1")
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

        print("UniversalImportTests passed")
    }
}
