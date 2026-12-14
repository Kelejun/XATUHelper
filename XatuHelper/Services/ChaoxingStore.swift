import Foundation

/// 按账号归档存储学习通课程任务点快照与同步元数据。
struct ChaoxingStore {
    typealias Accounts = [String: ChaoxingAccountSnapshot]

    let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("chaoxing-state.json")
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
            // 静默忽略非关键本地缓存写盘失败
        }
    }

    func snapshot(account: String) -> ChaoxingAccountSnapshot {
        guard !account.isEmpty else { return ChaoxingAccountSnapshot() }
        return loadAll()[account] ?? ChaoxingAccountSnapshot()
    }

    func save(_ snapshot: ChaoxingAccountSnapshot, account: String) {
        guard !account.isEmpty else { return }
        var accounts = loadAll()
        accounts[account] = snapshot
        saveAll(accounts)
    }

    func clear(account: String) {
        guard !account.isEmpty else { return }
        var accounts = loadAll()
        accounts.removeValue(forKey: account)
        saveAll(accounts)
    }
}
