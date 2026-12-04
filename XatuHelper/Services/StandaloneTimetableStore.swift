import Foundation

/// 外校单课表工作区持久化存储，与西安工大本校缓存物理隔离。
struct StandaloneTimetableStore {
    private let file = LocalJSONFile<StandaloneWorkspace>(name: "standalone-timetable.json", usesISO8601: true)

    func load() -> StandaloneWorkspace? {
        file.load()
    }

    func save(_ workspace: StandaloneWorkspace) {
        file.save(workspace)
    }

    func clear() {
        file.clear()
    }
}
