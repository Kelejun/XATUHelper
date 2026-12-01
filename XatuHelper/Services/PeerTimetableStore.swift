import Foundation

/// 好友课表独立本地存储，按「账号 -> 学期 -> 好友列表」归档，
/// 教务刷新与退出登录均不会覆盖或混入个人课表数据。
struct PeerTimetableStore {
    typealias Accounts = [String: [String: [PeerTimetable]]]

    private var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("peer-timetables.json")
    }

    func load() -> Accounts {
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Accounts.self, from: data)
        } catch {
            return [:]
        }
    }

    func save(_ accounts: Accounts) {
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

    func peers(account: String, semesterID: String) -> [PeerTimetable] {
        guard !account.isEmpty, !semesterID.isEmpty else { return [] }
        return load()[account]?[semesterID] ?? []
    }

    @discardableResult
    func upsert(_ peer: PeerTimetable, account: String) -> [PeerTimetable] {
        guard !account.isEmpty, !peer.semesterID.isEmpty else { return [] }
        var accounts = load()
        var bySemester = accounts[account] ?? [:]
        var list = bySemester[peer.semesterID] ?? []
        if let index = list.firstIndex(where: { $0.id == peer.id }) {
            list[index] = peer
        } else {
            list.append(peer)
        }
        bySemester[peer.semesterID] = list
        accounts[account] = bySemester
        save(accounts)
        return list
    }

    @discardableResult
    func delete(peerID: String, account: String, semesterID: String) -> [PeerTimetable] {
        guard !account.isEmpty, !semesterID.isEmpty else { return [] }
        var accounts = load()
        var bySemester = accounts[account] ?? [:]
        var list = bySemester[semesterID] ?? []
        list.removeAll { $0.id == peerID }
        if list.isEmpty {
            bySemester.removeValue(forKey: semesterID)
        } else {
            bySemester[semesterID] = list
        }
        if bySemester.isEmpty {
            accounts.removeValue(forKey: account)
        } else {
            accounts[account] = bySemester
        }
        save(accounts)
        return list
    }
}

/// 为当前账号本地保存一个不关联学号的随机 8 位分享 ID 与默认昵称
enum PeerShareIdentity {
    private static func memberIDKey(for account: String) -> String {
        "peerShare.memberID.\(account)"
    }

    private static func nicknameKey(for account: String) -> String {
        "peerShare.nickname.\(account)"
    }

    static func memberID(for account: String) -> String {
        let normalized = account.isEmpty ? "default" : account
        let key = memberIDKey(for: normalized)
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let generated = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }

    static func nickname(for account: String) -> String {
        let normalized = account.isEmpty ? "default" : account
        return UserDefaults.standard.string(forKey: nicknameKey(for: normalized)) ?? ""
    }

    static func saveNickname(_ nickname: String, for account: String) {
        let normalized = account.isEmpty ? "default" : account
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed, forKey: nicknameKey(for: normalized))
    }
}
