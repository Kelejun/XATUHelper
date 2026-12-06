import Foundation

struct CampusNoticeListPage {
    let items: [CampusNoticeItem]
    let nextPageURL: String?
}

enum CampusNoticeParser {
    private static let dateRegex = try! NSRegularExpression(
        pattern: #"(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})日?"#
    )
    private static let liRegex = try! NSRegularExpression(
        pattern: #"<li\b[^>]*>(.*?)</li>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let anchorRegex = try! NSRegularExpression(
        pattern: #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let titleAttrRegex = try! NSRegularExpression(
        pattern: #"\btitle\s*=\s*["']([^"']+)["']"#,
        options: [.caseInsensitive]
    )
    private static let tagStripRegex = try! NSRegularExpression(
        pattern: #"<[^>]+>"#,
        options: [.dotMatchesLineSeparators]
    )
    private static let whitespaceRegex = try! NSRegularExpression(
        pattern: #"\s+"#
    )
    private static let attachmentExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "zip", "rar", "7z", "txt", "csv"
    ]

    // MARK: - List Parsing

    static func parseList(
        html: String,
        baseURL: URL,
        source: CampusNoticeSource
    ) -> [CampusNoticeItem] {
        parseListPage(html: html, baseURL: baseURL, source: source).items
    }

    static func parseListPage(
        html: String,
        baseURL: URL,
        source: CampusNoticeSource
    ) -> CampusNoticeListPage {
        var items = extractItems(
            from: liBlocks(in: html),
            baseURL: baseURL,
            source: source
        )
        if items.isEmpty {
            items = extractDivFallbackItems(html: html, baseURL: baseURL, source: source)
        }
        var seen = Set<String>()
        let uniqueItems = items.filter { seen.insert($0.id).inserted }
        let nextURL = extractNextPageURL(from: html, baseURL: baseURL)
        return CampusNoticeListPage(items: uniqueItems, nextPageURL: nextURL)
    }

    static func extractNextPageURL(from html: String, baseURL: URL) -> String? {
        let ns = html as NSString
        let matches = anchorRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let fullTag = ns.substring(with: match.range)
            let href = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if href.isEmpty || href.hasPrefix("javascript:") || href.hasPrefix("#") { continue }
            let label = normalizeText(ns.substring(with: match.range(at: 2)))
            let isNextText = label == "下页" || label == "下一页" || label.caseInsensitiveCompare("Next") == .orderedSame
            let isNextClass = fullTag.range(of: #"\b(?:Next|p_next)\b"#, options: .regularExpression) != nil
            guard isNextText || isNextClass else { continue }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL.absoluteString else { continue }
            if resolved != baseURL.absoluteString {
                return resolved
            }
        }
        return nil
    }

    private static func liBlocks(in html: String) -> [String] {
        let ns = html as NSString
        let matches = liRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        return matches.map { ns.substring(with: $0.range(at: 1)) }
    }

    private static func extractItems(
        from blocks: [String],
        baseURL: URL,
        source: CampusNoticeSource
    ) -> [CampusNoticeItem] {
        var result: [CampusNoticeItem] = []
        for (index, block) in blocks.enumerated() {
            guard let date = firstNormalizedDate(in: block),
                  let link = firstArticleAnchor(in: block, baseURL: baseURL)
            else { continue }
            result.append(makeItem(
                source: source,
                order: index,
                title: link.title,
                date: date,
                urlString: link.urlString
            ))
        }
        return result
    }

    private static func extractDivFallbackItems(
        html: String,
        baseURL: URL,
        source: CampusNoticeSource
    ) -> [CampusNoticeItem] {
        let ns = html as NSString
        let matches = anchorRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var result: [CampusNoticeItem] = []
        for (index, match) in matches.enumerated() {
            let href = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard href.contains("/info/") || href.contains("content.jsp") else { continue }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL.absoluteString else { continue }

            let anchorTag = ns.substring(with: match.range)
            let inner = ns.substring(with: match.range(at: 2))
            let title = cleanTitle(preferredAttrSource: anchorTag, fallbackHTML: inner)
            guard title.count >= 4 else { continue }

            let contextStart = max(0, match.range.location - 180)
            let contextEnd = min(ns.length, match.range.location + match.range.length + 240)
            let context = ns.substring(with: NSRange(location: contextStart, length: contextEnd - contextStart))
            guard let date = firstNormalizedDate(in: context) else { continue }

            result.append(makeItem(
                source: source,
                order: index,
                title: title,
                date: date,
                urlString: resolved
            ))
        }
        return result
    }

    private static func firstArticleAnchor(in html: String, baseURL: URL) -> (title: String, urlString: String)? {
        let ns = html as NSString
        let matches = anchorRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let href = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if href.isEmpty || href.hasPrefix("javascript:") || href.hasPrefix("#") { continue }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL.absoluteString else { continue }
            let fullTag = ns.substring(with: match.range)
            let inner = ns.substring(with: match.range(at: 2))
            let title = cleanTitle(preferredAttrSource: fullTag, fallbackHTML: inner)
            if title.count >= 4 {
                return (title, resolved)
            }
        }
        return nil
    }

    private static func cleanTitle(preferredAttrSource: String, fallbackHTML: String) -> String {
        let innerText = normalizeText(fallbackHTML)
        let ns = preferredAttrSource as NSString
        if let attrMatch = titleAttrRegex.firstMatch(in: preferredAttrSource, range: NSRange(location: 0, length: ns.length)) {
            let attrTitle = normalizeText(ns.substring(with: attrMatch.range(at: 1)))
            if attrTitle.count >= innerText.count && !attrTitle.isEmpty {
                return attrTitle
            }
        }
        return innerText
    }

    private static func makeItem(
        source: CampusNoticeSource,
        order: Int,
        title: String,
        date: (formatted: String, timestamp: TimeInterval),
        urlString: String
    ) -> CampusNoticeItem {
        CampusNoticeItem(
            id: urlString,
            sourceID: source.id,
            sourceName: source.name,
            sourceShortName: source.shortName,
            sourcePriority: source.sortPriority,
            originalOrder: order,
            title: title,
            publishedDate: date.formatted,
            publishedTimestamp: date.timestamp,
            urlString: urlString
        )
    }

    // MARK: - Detail Parsing

    static func parseDetail(
        html: String,
        pageURL: URL,
        fallbackTitle: String,
        fallbackDate: String,
        sourceName: String
    ) -> CampusNoticeDetail {
        let contentHTML = extractVSBContentHTML(from: html) ?? ""
        var blocks = parseContentBlocks(from: contentHTML, baseURL: pageURL, title: fallbackTitle)

        // Collect attachment links from both content area and trailing attachment list on page
        let attachments = extractAttachments(from: html, baseURL: pageURL)
        var existingAttachmentURLs = Set(blocks.compactMap { block -> String? in
            if case .attachment(_, let url, _) = block { return url }
            return nil
        })
        for att in attachments where existingAttachmentURLs.insert(att.urlString).inserted {
            blocks.append(.attachment(title: att.title, urlString: att.urlString, fileExtension: att.ext))
        }

        let isAccessRestricted = isAccessRestrictedHTML(html, blocks: blocks)
        return CampusNoticeDetail(
            id: pageURL.absoluteString,
            title: fallbackTitle,
            sourceName: sourceName,
            publishedDate: fallbackDate,
            originalURLString: pageURL.absoluteString,
            blocks: isAccessRestricted ? [] : blocks,
            fetchedAt: Date(),
            isAccessRestricted: isAccessRestricted
        )
    }

    static func isAccessRestrictedHTML(_ html: String, blocks: [CampusNoticeBlock] = []) -> Bool {
        guard html.contains("无权访问此页面") else { return false }
        if blocks.isEmpty { return true }
        let hasRichBlock = blocks.contains { block in
            switch block {
            case .image, .table, .attachment:
                return true
            case .paragraph:
                return false
            }
        }
        if hasRichBlock { return false }
        let combinedText = blocks.compactMap { block -> String? in
            if case .paragraph(let text) = block { return text }
            return nil
        }
        .joined(separator: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
        return combinedText.isEmpty || (combinedText.contains("无权访问此页面") && combinedText.count <= 120)
    }

    /// Finds the inner HTML of `id="vsb_content..."` or `class="v_news_content"` using balanced `<div>` depth tracking.
    static func extractVSBContentHTML(from html: String) -> String? {
        let markers = [
            #"<div\b[^>]*class\s*=\s*["'][^"']*v_news_content[^"']*["'][^>]*>"#,
            #"<div\b[^>]*id\s*=\s*["']vsb_content[^"']*["'][^>]*>"#
        ]
        let ns = html as NSString
        for pattern in markers {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length))
            else { continue }

            let startIndex = match.range.location + match.range.length
            guard let divTagRegex = try? NSRegularExpression(pattern: #"</?div\b[^>]*>"#, options: [.caseInsensitive]) else {
                continue
            }
            let tailRange = NSRange(location: startIndex, length: ns.length - startIndex)
            let divMatches = divTagRegex.matches(in: html, range: tailRange)
            var depth = 1
            for divMatch in divMatches {
                let tag = ns.substring(with: divMatch.range).lowercased()
                if tag.hasPrefix("</div") {
                    depth -= 1
                    if depth == 0 {
                        return ns.substring(with: NSRange(location: startIndex, length: divMatch.range.location - startIndex))
                    }
                } else {
                    depth += 1
                }
            }
        }
        return nil
    }

    private static func parseContentBlocks(
        from contentHTML: String,
        baseURL: URL,
        title: String
    ) -> [CampusNoticeBlock] {
        guard !contentHTML.isEmpty else { return [] }
        // Remove <script> and <style>
        var cleaned = replace(pattern: #"<script\b[^>]*>.*?</script>"#, in: contentHTML, with: "")
        cleaned = replace(pattern: #"<style\b[^>]*>.*?</style>"#, in: cleaned, with: "")

        // Walk tables and non-table segments in document order
        let tableRegex = try! NSRegularExpression(
            pattern: #"<table\b[^>]*>.*?</table>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
        let ns = cleaned as NSString
        let tableMatches = tableRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))

        var blocks: [CampusNoticeBlock] = []
        var cursor = 0
        for tm in tableMatches {
            if tm.range.location > cursor {
                let segment = ns.substring(with: NSRange(location: cursor, length: tm.range.location - cursor))
                blocks.append(contentsOf: parseProseSegment(segment, baseURL: baseURL, title: title))
            }
            let tableHTML = ns.substring(with: tm.range)
            blocks.append(contentsOf: parseTable(tableHTML, baseURL: baseURL, title: title))
            cursor = tm.range.location + tm.range.length
        }
        if cursor < ns.length {
            let tail = ns.substring(from: cursor)
            blocks.append(contentsOf: parseProseSegment(tail, baseURL: baseURL, title: title))
        }
        return blocks
    }

    private static func parseProseSegment(
        _ html: String,
        baseURL: URL,
        title: String
    ) -> [CampusNoticeBlock] {
        // Split on block-level tags or <img> tags while preserving order
        let tokenRegex = try! NSRegularExpression(
            pattern: #"<img\b[^>]*>|<(?:p|div|li|h[1-6]|blockquote)\b[^>]*>.*?</(?:p|div|li|h[1-6]|blockquote)>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
        let ns = html as NSString
        let matches = tokenRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))

        var blocks: [CampusNoticeBlock] = []
        if matches.isEmpty {
            let text = normalizeText(html)
            if !text.isEmpty && text != title {
                blocks.append(.paragraph(text))
            }
            return blocks
        }

        for match in matches {
            let chunk = ns.substring(with: match.range)
            if chunk.lowercased().hasPrefix("<img") {
                if let img = parseImageTag(chunk, baseURL: baseURL) {
                    blocks.append(img)
                }
                continue
            }
            // Also extract any nested images inside <p> / <div>
            let imgRegex = try! NSRegularExpression(pattern: #"<img\b[^>]*>"#, options: [.caseInsensitive])
            let chunkNS = chunk as NSString
            for imgMatch in imgRegex.matches(in: chunk, range: NSRange(location: 0, length: chunkNS.length)) {
                if let img = parseImageTag(chunkNS.substring(with: imgMatch.range), baseURL: baseURL) {
                    blocks.append(img)
                }
            }
            let text = normalizeText(chunk)
            if !text.isEmpty && text != title {
                blocks.append(.paragraph(text))
            }
        }
        return blocks
    }

    private static func parseTable(
        _ tableHTML: String,
        baseURL: URL,
        title: String
    ) -> [CampusNoticeBlock] {
        let trRegex = try! NSRegularExpression(pattern: #"<tr\b[^>]*>(.*?)</tr>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
        let cellRegex = try! NSRegularExpression(pattern: #"<t[dh]\b[^>]*>(.*?)</t[dh]>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])

        let ns = tableHTML as NSString
        let trMatches = trRegex.matches(in: tableHTML, range: NSRange(location: 0, length: ns.length))

        var allRows: [[String]] = []
        for tr in trMatches {
            let rowHTML = ns.substring(with: tr.range(at: 1))
            let rowNS = rowHTML as NSString
            let cells = cellRegex.matches(in: rowHTML, range: NSRange(location: 0, length: rowNS.length)).map {
                normalizeText(rowNS.substring(with: $0.range(at: 1)))
            }
            if !cells.isEmpty && cells.contains(where: { !$0.isEmpty }) {
                allRows.append(cells)
            }
        }

        // Handle Excel-exported layout tables where leading single-cell rows hold title/intro paragraphs
        let maxCols = allRows.map(\.count).max() ?? 0
        var blocks: [CampusNoticeBlock] = []
        var tableRows: [[String]] = []

        for row in allRows {
            if maxCols >= 2 && row.count == 1 && tableRows.isEmpty {
                let text = row[0]
                if !text.isEmpty && text != title {
                    blocks.append(.paragraph(text))
                }
            } else {
                tableRows.append(row)
            }
        }

        if !tableRows.isEmpty {
            if maxCols <= 1 {
                for row in tableRows {
                    let text = row.joined(separator: " ")
                    if !text.isEmpty && text != title {
                        blocks.append(.paragraph(text))
                    }
                }
            } else {
                blocks.append(.table(rows: tableRows))
            }
        }

        // Check for images inside the table
        let imgRegex = try! NSRegularExpression(pattern: #"<img\b[^>]*>"#, options: [.caseInsensitive])
        for m in imgRegex.matches(in: tableHTML, range: NSRange(location: 0, length: ns.length)) {
            if let img = parseImageTag(ns.substring(with: m.range), baseURL: baseURL) {
                blocks.append(img)
            }
        }
        return blocks
    }

    private static func parseImageTag(_ tag: String, baseURL: URL) -> CampusNoticeBlock? {
        guard let srcRegex = try? NSRegularExpression(pattern: #"\bsrc\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = tag as NSString
        guard let match = srcRegex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let src = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        if src.isEmpty || src.hasPrefix("data:") { return nil }
        let lower = src.lowercased()
        if lower.contains("spacer") || lower.contains("icon") { return nil }
        guard let resolved = URL(string: src, relativeTo: baseURL)?.absoluteURL.absoluteString else { return nil }
        return .image(urlString: resolved, alt: nil)
    }

    private static func extractAttachments(from html: String, baseURL: URL) -> [(title: String, urlString: String, ext: String?)] {
        let ns = html as NSString
        let matches = anchorRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var results: [(String, String, String?)] = []
        var seen = Set<String>()

        for match in matches {
            let href = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if href.isEmpty || href.hasPrefix("javascript:") || href.hasPrefix("#") { continue }
            let lowerHref = href.lowercased()
            let ext = URL(string: href, relativeTo: baseURL)?.pathExtension.lowercased()
            let isVSBDownload = lowerHref.contains("downloadattachurl") || lowerHref.contains("system/_content/download")
            let isDocFile = ext.map { attachmentExtensions.contains($0) } ?? false
            guard isVSBDownload || isDocFile else { continue }

            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL.absoluteString else { continue }
            guard seen.insert(resolved).inserted else { continue }

            let label = normalizeText(ns.substring(with: match.range(at: 2)))
            let title = label.isEmpty ? "查看附件" : label
            results.append((title, resolved, (ext?.isEmpty == false) ? ext : nil))
        }
        return results
    }

    // MARK: - Helpers

    static func firstNormalizedDate(in text: String) -> (formatted: String, timestamp: TimeInterval)? {
        let ns = text as NSString
        guard let match = dateRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let year = Int(ns.substring(with: match.range(at: 1))),
              let month = Int(ns.substring(with: match.range(at: 2))),
              let day = Int(ns.substring(with: match.range(at: 3)))
        else { return nil }

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.timeZone = TimeZone(identifier: "Asia/Shanghai")
        guard let date = Calendar(identifier: .gregorian).date(from: comps) else { return nil }
        let formatted = String(format: "%04d-%02d-%02d", year, month, day)
        return (formatted, date.timeIntervalSince1970)
    }

    static func normalizeText(_ html: String) -> String {
        var text = replace(pattern: #"<br\s*/?>"#, in: html, with: "\n")
        text = tagStripRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        text = decodeHTMLEntities(text)
        text = text.replacingOccurrences(of: "\u{200B}", with: "")
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        text = whitespaceRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(pattern: String, in input: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return input
        }
        return regex.stringByReplacingMatches(in: input, range: NSRange(location: 0, length: (input as NSString).length), withTemplate: template)
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&hellip;", with: "…")

        if let numRegex = try? NSRegularExpression(pattern: #"&#(x?[0-9a-fA-F]+);"#) {
            let ns = result as NSString
            let matches = numRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let token = ns.substring(with: m.range(at: 1))
                let value: UInt32? = token.lowercased().hasPrefix("x")
                    ? UInt32(token.dropFirst(), radix: 16)
                    : UInt32(token, radix: 10)
                if let code = value, let scalar = UnicodeScalar(code) {
                    result = (result as NSString).replacingCharacters(in: m.range, with: String(scalar))
                }
            }
        }
        return result
    }
}
