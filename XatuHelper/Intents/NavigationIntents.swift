import AppIntents
import Foundation

struct OpenCampusPageIntent: AppIntent {
    static var title: LocalizedStringResource = "打开校园功能"
    static var description = IntentDescription("打开 XATune 并直达指定的校园页面，如课程表、宿舍电费、考试安排或每日签到。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "页面", default: .timetable)
    var destination: CampusDestinationOption

    @Dependency
    var app: AppState

    static var parameterSummary: some ParameterSummary {
        Summary("在 XATune 中打开 \(\.$destination)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        app.pendingCampusPage = destination.campusPage
        return .result()
    }
}
