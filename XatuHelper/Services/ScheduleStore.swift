import Foundation

/// 日程、作业、自定义/线上考试与线上学习的本地持久化存储。
/// 按「账号 Key -> 条目数组」归档在 Application Support 下，退出登录保留本地归档。
struct ScheduleStore {
    typealias Accounts = [String: [ScheduleItem]]

    let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("schedule-items.json")
        }
    }

    func loadAll() -> Accounts {
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Accounts.self, from: data)
        } catch {
            return [:]
        }
    }

    func saveAll(_ accounts: Accounts) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(accounts)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // 静默忽略非关键本地归档错误
        }
    }

    func items(account: String) -> [ScheduleItem] {
        guard !account.isEmpty else { return [] }
        return Self.sorted(loadAll()[account] ?? [])
    }

    @discardableResult
    func upsert(_ item: ScheduleItem, account: String) -> [ScheduleItem] {
        guard !account.isEmpty else { return [] }
        var accounts = loadAll()
        var list = accounts[account] ?? []
        var next = item
        next.updatedAt = Date()
        if let index = list.firstIndex(where: { $0.id == next.id }) {
            list[index] = next
        } else {
            list.append(next)
        }
        let sorted = Self.sorted(list)
        accounts[account] = sorted
        saveAll(accounts)
        return sorted
    }

    @discardableResult
    func delete(id: String, account: String) -> [ScheduleItem] {
        guard !account.isEmpty else { return [] }
        var accounts = loadAll()
        var list = accounts[account] ?? []
        list.removeAll { $0.id == id }
        let sorted = Self.sorted(list)
        if sorted.isEmpty {
            accounts.removeValue(forKey: account)
        } else {
            accounts[account] = sorted
        }
        saveAll(accounts)
        return sorted
    }

    @discardableResult
    func toggleCompleted(id: String, account: String, at now: Date = Date()) -> [ScheduleItem] {
        guard !account.isEmpty else { return [] }
        var accounts = loadAll()
        var list = accounts[account] ?? []
        if let index = list.firstIndex(where: { $0.id == id }) {
            let nextState = !list[index].isCompleted
            list[index].isCompleted = nextState
            list[index].completedAt = nextState ? now : nil
            list[index].manualCompleted = nextState
            list[index].updatedAt = now
        }
        let sorted = Self.sorted(list)
        accounts[account] = sorted
        saveAll(accounts)
        return sorted
    }

    @discardableResult
    func replaceItems(_ items: [ScheduleItem], account: String) -> [ScheduleItem] {
        guard !account.isEmpty else { return [] }
        var accounts = loadAll()
        let sorted = Self.sorted(items)
        if sorted.isEmpty {
            accounts.removeValue(forKey: account)
        } else {
            accounts[account] = sorted
        }
        saveAll(accounts)
        return sorted
    }

    static func sorted(_ items: [ScheduleItem]) -> [ScheduleItem] {
        items.sorted { lhs, rhs in
            let lTime = lhs.effectiveDeadline ?? lhs.createdAt
            let rTime = rhs.effectiveDeadline ?? rhs.createdAt
            if lTime != rTime { return lTime < rTime }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }
    }
}
