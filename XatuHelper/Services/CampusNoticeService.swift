import Foundation
import Combine

enum CampusNoticeError: Error {
    case accessRestricted
}

@MainActor
final class CampusNoticeService: ObservableObject {
    static let shared = CampusNoticeService()

    @Published private(set) var sources: [CampusNoticeSource] = []
    @Published private(set) var subscribedSourceIDs: Set<String> = []
    @Published private(set) var items: [CampusNoticeItem] = []
    @Published private(set) var readIDs: Set<String> = []
    @Published private(set) var failures: [CampusNoticeSourceFailure] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var needsSubscriptionOnboarding = false
    @Published private(set) var lastRefreshedAt: Date?

    private let subscriptionsFile = LocalJSONFile<[String]>(name: "campus-notice-subscriptions.json")
    private let itemsFile = LocalJSONFile<[CampusNoticeItem]>(name: "campus-notice-items.json")
    private let readFile = LocalJSONFile<[String]>(name: "campus-notice-read.json")
    private let detailsFile = LocalJSONFile<[String: CampusNoticeDetail]>(name: "campus-notice-details.json", usesISO8601: true)

    private var detailCache: [String: CampusNoticeDetail] = [:]
    private var nextPageURLBySource: [String: String] = [:]
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: config)

        self.sources = Self.loadBundledSources()
        if let savedSubs = subscriptionsFile.load() {
            self.subscribedSourceIDs = Set(savedSubs)
            self.needsSubscriptionOnboarding = false
        } else {
            self.subscribedSourceIDs = []
            self.needsSubscriptionOnboarding = true
        }
        self.items = Self.sortItems(itemsFile.load() ?? [])
        self.readIDs = Set(readFile.load() ?? [])
        self.detailCache = detailsFile.load() ?? [:]
    }

    var subscribedSources: [CampusNoticeSource] {
        sources.filter { subscribedSourceIDs.contains($0.id) }
    }

    func isSubscribed(_ sourceID: String) -> Bool {
        subscribedSourceIDs.contains(sourceID)
    }

    func setSubscribed(_ sourceID: String, subscribed: Bool) {
        if subscribed {
            subscribedSourceIDs.insert(sourceID)
        } else {
            subscribedSourceIDs.remove(sourceID)
        }
        subscriptionsFile.save(Array(subscribedSourceIDs))
    }

    func toggleSubscription(_ sourceID: String) {
        setSubscribed(sourceID, subscribed: !isSubscribed(sourceID))
    }

    func completeSubscriptionOnboarding() {
        guard needsSubscriptionOnboarding else { return }
        needsSubscriptionOnboarding = false
        subscriptionsFile.save(Array(subscribedSourceIDs))
    }

    func canLoadMore(forSourceID sourceID: String? = nil) -> Bool {
        if let sourceID {
            return nextPageURLBySource[sourceID] != nil
        }
        return subscribedSourceIDs.contains { nextPageURLBySource[$0] != nil }
    }

    func markRead(_ itemID: String) {
        guard readIDs.insert(itemID).inserted else { return }
        readFile.save(Array(readIDs))
    }

    func isRead(_ itemID: String) -> Bool {
        readIDs.contains(itemID)
    }

    func refreshIfNeeded() async {
        if let last = lastRefreshedAt, Date().timeIntervalSince(last) < 180, !items.isEmpty {
            return
        }
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        let activeSources = subscribedSources
        guard !activeSources.isEmpty else {
            items = []
            failures = []
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        let session = self.session
        var fetchedItems: [CampusNoticeItem] = []
        var newFailures: [CampusNoticeSourceFailure] = []
        var updatedNextPages = nextPageURLBySource

        // Bounded concurrency (max 5 in flight)
        await withTaskGroup(of: (CampusNoticeSource, Result<CampusNoticeListPage, Error>).self) { group in
            var iterator = activeSources.makeIterator()
            for _ in 0..<min(5, activeSources.count) {
                if let next = iterator.next() {
                    group.addTask {
                        let result = await Self.fetchListPage(for: next, urlString: next.listURL, session: session)
                        return (next, result)
                    }
                }
            }

            while let (source, result) = await group.next() {
                switch result {
                case .success(let page):
                    fetchedItems.append(contentsOf: page.items)
                    updatedNextPages[source.id] = page.nextPageURL
                case .failure(let error):
                    newFailures.append(CampusNoticeSourceFailure(
                        id: source.id,
                        sourceName: source.shortName,
                        message: Self.friendlyErrorMessage(error)
                    ))
                }
                if let next = iterator.next() {
                    group.addTask {
                        let result = await Self.fetchListPage(for: next, urlString: next.listURL, session: session)
                        return (next, result)
                    }
                }
            }
        }

        // Preserve cached items for sources that failed this round so offline/campus-only items remain readable
        let succeededIDs = Set(activeSources.map(\.id)).subtracting(newFailures.map(\.id))
        let retainedFromCache = items.filter {
            subscribedSourceIDs.contains($0.sourceID) && !succeededIDs.contains($0.sourceID)
        }
        let merged = Self.sortItems(Self.deduplicate(fetchedItems + retainedFromCache))

        self.nextPageURLBySource = updatedNextPages
        self.items = merged
        self.failures = newFailures.sorted { $0.sourceName < $1.sourceName }
        self.lastRefreshedAt = Date()
        itemsFile.save(merged)
    }

    func loadMore(forSourceID sourceID: String? = nil) async {
        guard !isRefreshing && !isLoadingMore else { return }
        let targets: [(CampusNoticeSource, String)] = subscribedSources.compactMap { source in
            if let sourceID, source.id != sourceID { return nil }
            guard let nextURL = nextPageURLBySource[source.id] else { return nil }
            return (source, nextURL)
        }
        guard !targets.isEmpty else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        let session = self.session
        var olderItems: [CampusNoticeItem] = []
        var updatedNextPages = nextPageURLBySource

        await withTaskGroup(of: (CampusNoticeSource, Result<CampusNoticeListPage, Error>).self) { group in
            var iterator = targets.makeIterator()
            for _ in 0..<min(5, targets.count) {
                if let (source, nextURL) = iterator.next() {
                    group.addTask {
                        let result = await Self.fetchListPage(for: source, urlString: nextURL, session: session)
                        return (source, result)
                    }
                }
            }

            while let (source, result) = await group.next() {
                switch result {
                case .success(let page):
                    olderItems.append(contentsOf: page.items)
                    updatedNextPages[source.id] = page.nextPageURL
                case .failure:
                    break
                }
                if let (source, nextURL) = iterator.next() {
                    group.addTask {
                        let result = await Self.fetchListPage(for: source, urlString: nextURL, session: session)
                        return (source, result)
                    }
                }
            }
        }

        self.nextPageURLBySource = updatedNextPages
        if !olderItems.isEmpty {
            let merged = Self.sortItems(Self.deduplicate(items + olderItems))
            self.items = merged
            itemsFile.save(merged)
        }
    }

    func loadDetail(for item: CampusNoticeItem, forceRefresh: Bool = false) async throws -> CampusNoticeDetail {
        if !forceRefresh, let cached = detailCache[item.id] {
            return cached
        }
        guard let url = URL(string: item.urlString) else {
            throw URLError(.badURL)
        }
        let html = try await Self.fetchHTML(url: url, session: session)
        let detail = CampusNoticeParser.parseDetail(
            html: html,
            pageURL: url,
            fallbackTitle: item.title,
            fallbackDate: item.publishedDate,
            sourceName: item.sourceName
        )
        if detail.isAccessRestricted {
            return detail
        }
        detailCache[item.id] = detail
        if detailCache.count > 100 {
            let trimmed = detailCache.sorted { $0.value.fetchedAt > $1.value.fetchedAt }.prefix(80)
            detailCache = Dictionary(uniqueKeysWithValues: trimmed.map { ($0.key, $0.value) })
        }
        detailsFile.save(detailCache)
        return detail
    }

    // MARK: - Networking

    private nonisolated static func fetchListPage(
        for source: CampusNoticeSource,
        urlString: String,
        session: URLSession
    ) async -> Result<CampusNoticeListPage, Error> {
        guard let url = URL(string: urlString) else {
            return .failure(URLError(.badURL))
        }
        do {
            let html = try await fetchHTML(url: url, session: session)
            let parsed = CampusNoticeParser.parseListPage(html: html, baseURL: url, source: source)
            if parsed.items.isEmpty && html.contains("无权访问此页面") {
                return .failure(CampusNoticeError.accessRestricted)
            }
            return .success(parsed)
        } catch {
            return .failure(error)
        }
    }

    private nonisolated static func fetchHTML(url: URL, session: URLSession) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<400).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))))
            ?? String(decoding: data, as: UTF8.self)
    }

    private nonisolated static func friendlyErrorMessage(_ error: Error) -> String {
        if let noticeError = error as? CampusNoticeError, noticeError == .accessRestricted {
            return "需校园网或无权访问"
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cannotFindHost, .dnsLookupFailed:
                return "需校园网访问"
            case .timedOut:
                return "请求超时"
            case .notConnectedToInternet:
                return "无网络连接"
            default:
                return "加载失败"
            }
        }
        return "加载失败"
    }

    private static func deduplicate(_ items: [CampusNoticeItem]) -> [CampusNoticeItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    private static func sortItems(_ items: [CampusNoticeItem]) -> [CampusNoticeItem] {
        items.sorted { lhs, rhs in
            if lhs.publishedTimestamp != rhs.publishedTimestamp {
                return lhs.publishedTimestamp > rhs.publishedTimestamp
            }
            if lhs.sourcePriority != rhs.sourcePriority {
                return lhs.sourcePriority > rhs.sourcePriority
            }
            return lhs.originalOrder < rhs.originalOrder
        }
    }

    private static func loadBundledSources() -> [CampusNoticeSource] {
        guard let url = Bundle.main.url(forResource: "campus-notice-sources", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([CampusNoticeSource].self, from: data)
        else { return [] }
        return decoded
    }
}
