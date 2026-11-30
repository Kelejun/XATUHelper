import AppIntents
import Foundation
import SwiftUI

struct GetElectricityIntent: AppIntent {
    static var title: LocalizedStringResource = "查询宿舍电费"
    static var description = IntentDescription("获取已绑定宿舍的电费余额，可选在查询前后台静默联网刷新。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "先联网刷新", default: false)
    var refreshFirst: Bool

    @Dependency
    var app: AppState

    static var parameterSummary: some ParameterSummary {
        When(\.$refreshFirst, .equalTo, true) {
            Summary("联网刷新并查询宿舍电费") {
                \.$refreshFirst
            }
        } otherwise: {
            Summary("查询宿舍电费") {
                \.$refreshFirst
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<ElectricityStatusEntity> & ProvidesDialog & ShowsSnippetView {
        let stateCheck = await MainActor.run { (app.isLoggedIn, app.dorm != nil) }
        guard stateCheck.0 else {
            throw ShortcutError.notLoggedIn
        }
        guard stateCheck.1 else {
            throw ShortcutError.noDormConfigured
        }

        let refreshed = refreshFirst ? await refreshWithTimeout(seconds: 12) : false

        guard let status = await MainActor.run(body: { app.currentElectricityStatusEntity(refreshedNow: refreshed) }) else {
            throw ShortcutError.noDormConfigured
        }

        let dialog: String
        if status.balance != nil {
            let lowHint = status.isLowBalance ? "，余额偏低，记得及时充值" : ""
            if refreshFirst && !refreshed {
                dialog = "联网刷新未完成，返回上次缓存：\(status.roomName) 剩余 \(status.balanceText)\(lowHint)。"
            } else {
                dialog = "\(status.roomName) 当前剩余 \(status.balanceText)\(lowHint)。"
            }
        } else {
            dialog = "\(status.roomName) 暂未获取到电费余额，请稍后重试或打开 App 刷新。"
        }

        return .result(
            value: status,
            dialog: IntentDialog(stringLiteral: dialog),
            view: ElectricitySnippetView(status: status)
        )
    }

    private func refreshWithTimeout(seconds: UInt64) async -> Bool {
        let appState = app
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                await appState.refreshElectricity(source: .shortcut)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
