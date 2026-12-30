import Foundation
import Combine
import WatchConnectivity

@MainActor
final class PhoneWatchBridge: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchBridge()
    private weak var app: AppState?
    private var observation: AnyCancellable?
    private var latest: WatchSnapshot?
    private var lastContent: WatchSnapshot?
    private var pendingData: Data?
    private var session: WCSession? { WCSession.isSupported() ? .default : nil }

    func start(app: AppState) {
        guard !app.isDemoMode else { return }
        if self.app !== app {
            self.app = app
            observation = app.objectWillChange
                .debounce(for: .milliseconds(350), scheduler: DispatchQueue.main)
                .sink { [weak self] _ in self?.publish() }
        }
        if let session, session.delegate == nil {
            session.delegate = self
            session.activate()
        }
        publish()
    }

    func publish(force: Bool = false) {
        guard let app, !app.isDemoMode else { return }
        var snapshot = app.makeWatchSnapshot()
        // Ignore transient loading/UI changes when the synchronized content did not change.
        snapshot.generatedAt = .distantPast
        guard force || snapshot != lastContent else { return }
        lastContent = snapshot
        snapshot.generatedAt = Date()
        latest = snapshot
        CourseActivityController.shared.receive(snapshot)
        guard session != nil else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        pendingData = try? encoder.encode(snapshot)
        sendLatest()
    }

    private func sendLatest() {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let snapshot = latest, let data = pendingData else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let descriptor = try? encoder.encode(WatchSyncDescriptor(snapshot)) else { return }
        var context: [String: Any] = ["descriptor": descriptor]
        // Application context has a limited payload; large semesters travel as files.
        if data.count < 48_000 { context["snapshot"] = data }
        do {
            try session.updateApplicationContext(context)
            for transfer in session.outstandingFileTransfers { transfer.cancel() }
            if data.count >= 48_000 {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("watch-sync", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("plist")
                try data.write(to: url, options: .atomic)
                session.transferFile(url, metadata: nil)
            }
        } catch {
            // Keep latest in memory; activation, foreground, and watch requests retry it.
            NSLog("Watch sync pending: %@", error.localizedDescription)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.sendLatest() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sendLatest() }
    }
    private func handleWatchAction(_ message: [String: Any]) {
        guard message["action"] as? String == "setScheduleCompleted",
              let data = message["payload"] as? Data,
              let action = try? PropertyListDecoder().decode(WatchTodoAction.self, from: data) else {
            return
        }
        app?.setScheduleItemCompleted(
            id: action.itemID,
            isCompleted: action.isCompleted,
            accountID: action.accountID,
            at: action.timestamp
        )
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            self.handleWatchAction(message)
            self.publish(force: true)
            var reply: [String: Any] = [:]
            if let latest = self.latest {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                reply["descriptor"] = try? encoder.encode(WatchSyncDescriptor(latest))
            }
            if let data = self.pendingData, data.count < 48_000 { reply["snapshot"] = data }
            replyHandler(reply)
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in
            self.handleWatchAction(userInfo)
            self.publish(force: true)
        }
    }
    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }
}

extension AppState {
    var datedExams: [WatchSnapshot.Exam] {
        let calendar = WatchSnapshot.campusCalendar
        let includeOnline = ScheduleDisplaySettings.includeOnlineExamInNextExam
        let items = ScheduleAggregator.mergedExamItems(
            officialExams: activeOfficialExams,
            scheduleItems: scheduleItems,
            calendar: calendar
        )
        return items.compactMap { item in
            guard includeOnline || !item.isOnline else { return nil }
            let exam = item.exam
            guard let start = item.startDate ?? exam.startDate(in: calendar),
                  let end = item.endDate ?? exam.endDate(in: calendar) else { return nil }
            let knowsStart: Bool
            if let custom = item.scheduleItem {
                knowsStart = custom.kind == .customExam
                    ? (!custom.isAllDay && custom.startDate != nil)
                    : (custom.resolvedDeadline != nil || custom.startDate != nil)
            } else {
                knowsStart = exam.startMinutes != nil
            }
            return .init(
                id: exam.id,
                name: exam.course,
                start: start,
                end: end,
                time: exam.timeWithoutDate,
                room: exam.room,
                seat: exam.seat,
                note: exam.note,
                hasStartTime: knowsStart,
                isOnline: item.isOnline,
                isCustom: item.isCustom
            )
        }
    }

    private func makeWatchScheduleEntries(now: Date, calendar: Calendar) -> [WatchSnapshot.ScheduleEntry] {
        let completedCutoff = calendar.date(byAdding: .day, value: -14, to: now) ?? now.addingTimeInterval(-14 * 86400)
        let eventCutoff = calendar.date(byAdding: .day, value: -30, to: now) ?? now.addingTimeInterval(-30 * 86400)

        return scheduleItems.compactMap { item in
            let deadline = item.resolvedDeadline
            if item.kind.supportsCompletion && item.isCompleted {
                let completedRef = item.completedAt ?? item.updatedAt
                guard completedRef >= completedCutoff else { return nil }
            } else if !item.kind.isDeadlineBased {
                let reference = item.endDate ?? item.startDate ?? item.updatedAt
                if reference < eventCutoff { return nil }
            }

            let kind: WatchSnapshot.ScheduleKind
            switch item.kind {
            case .event: kind = .event
            case .homework: kind = .homework
            case .customExam: kind = .customExam
            case .onlineExam: kind = .onlineExam
            case .onlineStudy: kind = .onlineStudy
            }

            return WatchSnapshot.ScheduleEntry(
                id: item.id,
                kind: kind,
                typeLabel: item.displayTypeLabel,
                title: item.title,
                courseName: item.courseName,
                startDate: item.startDate,
                endDate: item.endDate,
                deadline: deadline,
                isAllDay: item.isAllDay,
                location: item.location,
                seat: item.seat,
                durationMinutes: item.durationMinutes,
                remainingTaskCount: item.remainingTaskCount,
                note: item.note,
                isCompleted: item.isCompleted,
                completedAt: item.completedAt,
                isFromChaoxing: item.source == .chaoxing,
                updatedAt: item.updatedAt
            )
        }
    }

    func makeWatchSnapshot() -> WatchSnapshot {
        guard isLoggedIn else {
            var empty = WatchSnapshot.empty
            empty.generatedAt = Date()
            return empty
        }
        let now = Date()
        let calendar = WatchSnapshot.campusCalendar
        let base = calendar.startOfDay(for: reminderMonday)
        var lessons: [WatchSnapshot.Lesson] = []
        let occurrences = reminderOccurrences
        let weeks = Set(occurrences.flatMap(\.weeks)).sorted()
        for week in weeks where week > 0 && week <= 60 {
            for block in occurrences.filter({ $0.weeks.contains(week) }).courseBlocks() where !block.isPlaceholder && !block.isRemote {
                guard (1...7).contains(block.day),
                      let day = calendar.date(byAdding: .day, value: (week - 1) * 7 + block.day - 1, to: base),
                      let start = calendar.date(byAdding: .minute, value: periodSchedule.startMinutes(of: block), to: day),
                      let end = calendar.date(byAdding: .minute, value: periodSchedule.endMinutes(of: block), to: day), end > start else { continue }
                lessons.append(.init(id: "\(week)-\(block.id)", name: block.name, room: block.shortRoom,
                                     fullRoom: block.room, teacher: block.teacher, periods: block.periodText,
                                     start: start, end: end, colorIndex: CoursePalette.index(forCourseKey: block.courseKey)))
            }
        }
        var holidays: [WatchSnapshot.Holiday] = []
        if !isStandaloneMode, let info = CalendarCache.load() {
            for (index, span) in info.semesters.enumerated() {
                if let start = WatchSnapshot.parseDay(span.start) {
                    holidays.append(.init(id: "start-\(span.start)", title: "\(span.label)开学", date: start))
                }
                if let end = WatchSnapshot.parseDay(span.end), let date = calendar.date(byAdding: .day, value: 1, to: end) {
                    holidays.append(.init(id: "break-\(span.end)", title: index == 0 ? "放寒假" : "放暑假", date: date))
                }
            }
        }
        let showElectricity = !isStandaloneMode && canUseCAS
        let accountKey = scheduleAccountKey.isEmpty ? studentID : scheduleAccountKey
        let scheduleEntries = makeWatchScheduleEntries(now: now, calendar: calendar)
        let latestScheduleUpdate = scheduleEntries.map(\.updatedAt).max()
        return WatchSnapshot(
            generatedAt: now,
            accountID: accountKey,
            loggedIn: true,
            isStandaloneMode: isStandaloneMode,
            isGraduateMode: isGraduateMode,
            canUseCAS: canUseCAS,
            semester: homeSemesterName,
            weekOneMonday: base,
            timetableUpdatedAt: homeFetchedAt,
            examsUpdatedAt: isStandaloneMode ? nil : examsFetchedAt,
            scheduleUpdatedAt: latestScheduleUpdate,
            lessons: lessons.sorted { $0.start < $1.start },
            exams: datedExams,
            scheduleEntries: scheduleEntries,
            balance: showElectricity ? electricityBalance : nil,
            balanceUnit: showElectricity ? dorm?.balanceUnit : nil,
            balanceUpdatedAt: showElectricity ? electricityCheckedAt : nil,
            roomName: showElectricity ? dorm?.roomName : nil,
            holidays: holidays.sorted { $0.date < $1.date }
        )
    }
}
