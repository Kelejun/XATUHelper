import Foundation

enum UniversalImportCatalogError: Error, LocalizedError {
    case missingResource(String)
    case invalidScriptEncoding

    var errorDescription: String? {
        switch self {
        case .missingResource(let name):
            return "未找到内置资源：\(name)"
        case .invalidScriptEncoding:
            return "无法编码通用解析脚本参数"
        }
    }
}

enum UniversalImportCatalog {
    private static let scriptsCacheLock = NSLock()
    private static var cachedBundledScripts: SchoolScriptsBundle?

    static func decompressRawDeflate(_ data: Data) throws -> Data {
        try (data as NSData).decompressed(using: .zlib) as Data
    }

    static func loadIndex(from url: URL) throws -> SchoolIndexDocument {
        let compressed = try Data(contentsOf: url)
        let raw = try decompressRawDeflate(compressed)
        return try JSONDecoder().decode(SchoolIndexDocument.self, from: raw)
    }

    static func loadBundledIndex(in bundle: Bundle = .main) throws -> SchoolIndexDocument {
        guard let url = bundle.url(forResource: "school-index.json", withExtension: "zlib") else {
            throw UniversalImportCatalogError.missingResource("school-index.json.zlib")
        }
        return try loadIndex(from: url)
    }

    static func loadEngines(from url: URL) throws -> UniversalEngineBundle {
        let compressed = try Data(contentsOf: url)
        let raw = try decompressRawDeflate(compressed)
        return try JSONDecoder().decode(UniversalEngineBundle.self, from: raw)
    }

    static func loadBundledEngines(in bundle: Bundle = .main) throws -> UniversalEngineBundle {
        guard let url = bundle.url(forResource: "universal-engines.json", withExtension: "zlib") else {
            throw UniversalImportCatalogError.missingResource("universal-engines.json.zlib")
        }
        return try loadEngines(from: url)
    }

    static func loadScripts(from url: URL) throws -> SchoolScriptsBundle {
        let compressed = try Data(contentsOf: url)
        let raw = try decompressRawDeflate(compressed)
        return try JSONDecoder().decode(SchoolScriptsBundle.self, from: raw)
    }

    static func loadBundledScripts(in bundle: Bundle = .main) throws -> SchoolScriptsBundle {
        if bundle == .main {
            scriptsCacheLock.lock()
            let existing = cachedBundledScripts
            scriptsCacheLock.unlock()
            if let existing {
                return existing
            }
        }
        guard let url = bundle.url(forResource: "school-scripts.json", withExtension: "zlib") else {
            throw UniversalImportCatalogError.missingResource("school-scripts.json.zlib")
        }
        let decoded = try loadScripts(from: url)
        if bundle == .main {
            scriptsCacheLock.lock()
            cachedBundledScripts = decoded
            scriptsCacheLock.unlock()
        }
        return decoded
    }

    static func loadUpstreamLicense(from url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    static func loadBundledUpstreamLicense(in bundle: Bundle = .main) throws -> String {
        guard let url = bundle.url(forResource: "shiguang-warehouse-LICENSE", withExtension: "txt") else {
            throw UniversalImportCatalogError.missingResource("shiguang-warehouse-LICENSE.txt")
        }
        return try loadUpstreamLicense(from: url)
    }

    static func normalizePortalURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate: String
        if trimmed.contains("://") {
            candidate = trimmed
        } else if trimmed.contains(":") && !trimmed.contains("/") {
            let prefix = trimmed.split(separator: ":").first?.lowercased() ?? ""
            if ["javascript", "file", "data", "about", "tel", "mailto"].contains(prefix) {
                return nil
            }
            candidate = "https://\(trimmed)"
        } else {
            candidate = "https://\(trimmed)"
        }
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        return components.url
    }

    static func resolveLastUsedSchool(
        in schools: [SchoolEntry],
        lastSchoolID: String?,
        fallbackSchoolName: String?
    ) -> SchoolEntry? {
        if let lastSchoolID = lastSchoolID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !lastSchoolID.isEmpty,
           let matched = schools.first(where: { $0.id == lastSchoolID }) {
            return matched
        }
        if let fallback = fallbackSchoolName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fallback.isEmpty,
           let matched = schools.first(where: { $0.name == fallback }) {
            return matched
        }
        return nil
    }

    static func searchSchools(_ schools: [SchoolEntry], query: String) -> [SchoolEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return schools }
        let compactNeedle = needle.replacingOccurrences(of: " ", with: "")
        return schools.filter { school in
            school.name.lowercased().contains(needle) ||
            school.pinyin.lowercased().contains(compactNeedle) ||
            school.initials.lowercased().contains(compactNeedle) ||
            school.id.lowercased().contains(compactNeedle) ||
            school.initial.lowercased() == compactNeedle
        }
    }

    static func aggregatedContributors(from document: SchoolIndexDocument) -> [ContributorAttribution] {
        struct Bucket {
            var schools: Set<String> = []
            var adapterCount: Int = 0
        }

        let separators = CharacterSet(charactersIn: "、,，;；")
        var buckets: [String: Bucket] = [:]

        func record(maintainer raw: String, schoolName: String) {
            let parts = raw
                .components(separatedBy: separators)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for person in parts {
                var bucket = buckets[person] ?? Bucket()
                bucket.schools.insert(schoolName)
                bucket.adapterCount += 1
                buckets[person] = bucket
            }
        }

        for tpl in document.genericTemplates {
            record(maintainer: tpl.maintainer, schoolName: tpl.name)
        }
        for school in document.schools {
            for adapter in school.adapters {
                record(maintainer: adapter.maintainer, schoolName: school.name)
            }
        }

        return buckets.map { name, bucket in
            ContributorAttribution(
                name: name,
                schools: bucket.schools.sorted(),
                adapterCount: bucket.adapterCount
            )
        }
        .sorted { lhs, rhs in
            if lhs.adapterCount != rhs.adapterCount {
                return lhs.adapterCount > rhs.adapterCount
            }
            return lhs.name.localizedCompare(rhs.name) == .orderedAscending
        }
    }

    static func buildExtractionScript(
        bundle: UniversalEngineBundle,
        engine: TimetableEngineID,
        termId: String? = nil
    ) -> String? {
        guard let target = bundle.engines.first(where: { $0.id == engine }) else {
            return nil
        }
        let optionsPayload: [String: String] = termId.map { ["termId": $0] } ?? [:]
        guard let optionsData = try? JSONSerialization.data(withJSONObject: optionsPayload, options: []),
              let optionsJSON = String(data: optionsData, encoding: .utf8) else {
            return nil
        }

        return """
        return await (async function() {
            \(bundle.common)
            \(target.script)
            const result = await window.__XATUNE_EXTRACT__(\(optionsJSON));
            return JSON.stringify(result);
        })();
        """
    }

    static func extractPromptValidatorNames(from schoolScript: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"showPrompt\s*\([^;]*?,\s*["']([A-Za-z_$][A-Za-z0-9_$]*)["']\s*\)"#,
            options: [.dotMatchesLineSeparators]
        ) else {
            return []
        }
        let nsRange = NSRange(schoolScript.startIndex..<schoolScript.endIndex, in: schoolScript)
        var seen = Set<String>()
        var names: [String] = []
        for match in regex.matches(in: schoolScript, options: [], range: nsRange) {
            if match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: schoolScript) {
                let name = String(schoolScript[range])
                if seen.insert(name).inserted {
                    names.append(name)
                }
            }
        }
        return names
    }

    static func buildDedicatedExtractionScript(
        bundle: UniversalEngineBundle,
        schoolScript: String
    ) -> String? {
        guard let shim = bundle.shiguangShim, !shim.isEmpty else {
            return nil
        }
        let validatorNames = extractPromptValidatorNames(from: schoolScript)
        let validatorExports = validatorNames.map { name in
            "try { if (typeof \(name) === 'function') { window.__xatuneValidators['\(name)'] = \(name); } } catch (_) {}"
        }.joined(separator: "\n")

        return """
        return await (async function() {
            \(bundle.common)
            \(shim)
            window.__xatuneValidators = Object.create(null);
            const result = await window.__XATUNE_SHIGUANG_RUN__(function() {
                \(validatorExports)
                \(schoolScript)
                ;
                \(validatorExports)
            });
            return JSON.stringify(result);
        })();
        """
    }
}
