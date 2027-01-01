import Intents
import IntentsUI
import SwiftUI

enum SiriVoiceAction: String, CaseIterable, Identifiable {
    case todaySchedule = "com.cell.xatuapp.siri.today-schedule"
    case tomorrowSchedule = "com.cell.xatuapp.siri.tomorrow-schedule"
    case nextExam = "com.cell.xatuapp.siri.next-exam"
    case electricity = "com.cell.xatuapp.siri.electricity"
    case checkin = "com.cell.xatuapp.siri.checkin"
    case grade = "com.cell.xatuapp.siri.grade"

    var id: String { rawValue }
    var activityType: String { rawValue }

    init?(activityType: String) {
        self.init(rawValue: activityType)
    }

    var title: String {
        switch self {
        case .todaySchedule: return "查看今日课表"
        case .tomorrowSchedule: return "查看明天课表"
        case .nextExam: return "查看考试安排"
        case .electricity: return "查询宿舍电费"
        case .checkin: return "打开每日签到"
        case .grade: return "查看成绩"
        }
    }

    var suggestedPhrase: String {
        switch self {
        case .todaySchedule: return "今天有什么课"
        case .tomorrowSchedule: return "明天有什么课"
        case .nextExam: return "下一场考试"
        case .electricity: return "查宿舍电费"
        case .checkin: return "每日签到"
        case .grade: return "查成绩"
        }
    }

    var icon: String {
        switch self {
        case .todaySchedule: return "calendar"
        case .tomorrowSchedule: return "calendar.badge.clock"
        case .nextExam: return "doc.text.magnifyingglass"
        case .electricity: return "bolt.fill"
        case .checkin: return "checkmark.seal.fill"
        case .grade: return "chart.bar.xaxis"
        }
    }

    var tint: Color {
        switch self {
        case .todaySchedule: return .blue
        case .tomorrowSchedule: return .indigo
        case .nextExam: return CampusFeatureColors.exam
        case .electricity: return .orange
        case .checkin: return .pink
        case .grade: return CampusFeatureColors.grade
        }
    }

    var destination: CampusPage {
        switch self {
        case .todaySchedule, .tomorrowSchedule: return .timetable
        case .nextExam: return .exam
        case .electricity: return .electricity
        case .checkin: return .checkin
        case .grade: return .grade
        }
    }

    var requiresCampusAccount: Bool {
        switch self {
        case .todaySchedule, .tomorrowSchedule, .nextExam:
            return false
        case .electricity, .checkin, .grade:
            return true
        }
    }

    func makeUserActivity() -> NSUserActivity {
        let activity = NSUserActivity(activityType: activityType)
        activity.title = title
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        activity.persistentIdentifier = NSUserActivityPersistentIdentifier(activityType)
        activity.suggestedInvocationPhrase = suggestedPhrase
        return activity
    }

    func makeINShortcut() -> INShortcut {
        INShortcut(userActivity: makeUserActivity())
    }
}

@MainActor
final class SiriVoiceShortcutStore: ObservableObject {
    @Published private(set) var shortcutsByActivityType: [String: INVoiceShortcut] = [:]

    func reload() {
        INVoiceShortcutCenter.shared.getAllVoiceShortcuts { [weak self] shortcuts, _ in
            var map: [String: INVoiceShortcut] = [:]
            for shortcut in shortcuts ?? [] {
                if let type = shortcut.shortcut.userActivity?.activityType {
                    map[type] = shortcut
                }
            }
            Task { @MainActor in
                self?.shortcutsByActivityType = map
            }
        }
    }

    func shortcut(for action: SiriVoiceAction) -> INVoiceShortcut? {
        shortcutsByActivityType[action.activityType]
    }
}

struct AddVoiceShortcutSheet: UIViewControllerRepresentable {
    let shortcut: INShortcut
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> INUIAddVoiceShortcutViewController {
        let controller = INUIAddVoiceShortcutViewController(shortcut: shortcut)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: INUIAddVoiceShortcutViewController, context: Context) {}

    final class Coordinator: NSObject, INUIAddVoiceShortcutViewControllerDelegate {
        let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func addVoiceShortcutViewController(
            _ controller: INUIAddVoiceShortcutViewController,
            didFinishWith voiceShortcut: INVoiceShortcut?,
            error: Error?
        ) {
            onFinish()
        }

        func addVoiceShortcutViewControllerDidCancel(_ controller: INUIAddVoiceShortcutViewController) {
            onFinish()
        }
    }
}

struct EditVoiceShortcutSheet: UIViewControllerRepresentable {
    let voiceShortcut: INVoiceShortcut
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> INUIEditVoiceShortcutViewController {
        let controller = INUIEditVoiceShortcutViewController(voiceShortcut: voiceShortcut)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: INUIEditVoiceShortcutViewController, context: Context) {}

    final class Coordinator: NSObject, INUIEditVoiceShortcutViewControllerDelegate {
        let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func editVoiceShortcutViewController(
            _ controller: INUIEditVoiceShortcutViewController,
            didUpdate voiceShortcut: INVoiceShortcut?,
            error: Error?
        ) {
            onFinish()
        }

        func editVoiceShortcutViewController(
            _ controller: INUIEditVoiceShortcutViewController,
            didDeleteVoiceShortcutWithIdentifier deletedVoiceShortcutIdentifier: UUID
        ) {
            onFinish()
        }

        func editVoiceShortcutViewControllerDidCancel(_ controller: INUIEditVoiceShortcutViewController) {
            onFinish()
        }
    }
}

struct EditableVoiceShortcut: Identifiable {
    let shortcut: INVoiceShortcut
    var id: UUID { shortcut.identifier }
}

struct SiriVoiceActivityContinuationModifier: ViewModifier {
    @ObservedObject var app: AppState

    func body(content: Content) -> some View {
        content
            .onContinueUserActivity(SiriVoiceAction.todaySchedule.activityType) { _ in
                app.pendingCampusPage = SiriVoiceAction.todaySchedule.destination
            }
            .onContinueUserActivity(SiriVoiceAction.tomorrowSchedule.activityType) { _ in
                app.pendingCampusPage = SiriVoiceAction.tomorrowSchedule.destination
            }
            .onContinueUserActivity(SiriVoiceAction.nextExam.activityType) { _ in
                app.pendingCampusPage = SiriVoiceAction.nextExam.destination
            }
            .onContinueUserActivity(SiriVoiceAction.electricity.activityType) { _ in
                app.pendingCampusPage = SiriVoiceAction.electricity.destination
            }
            .onContinueUserActivity(SiriVoiceAction.checkin.activityType) { _ in
                app.pendingCampusPage = SiriVoiceAction.checkin.destination
            }
            .onContinueUserActivity(SiriVoiceAction.grade.activityType) { _ in
                app.pendingCampusPage = SiriVoiceAction.grade.destination
            }
    }
}
