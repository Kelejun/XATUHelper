import SwiftUI

enum WatchPage: String, Hashable, CaseIterable {
    case today
    case todos
    case exams
    case electricity
    case holiday
}

enum WatchDestination: Hashable {
    case multiDaySchedule
}

struct WatchRootView: View {
    @EnvironmentObject private var receiver: WatchReceiver
    @State private var page: WatchPage = .today
    @State private var navigationPath = NavigationPath()

    init() {
        #if DEBUG
        if WatchPreview.enabled {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--watch-preview-todos-page") {
                _page = State(initialValue: .todos)
            } else if args.contains("--watch-preview-exams-page") {
                _page = State(initialValue: .exams)
            } else if args.contains("--watch-preview-electricity-page") {
                _page = State(initialValue: .electricity)
            } else if args.contains("--watch-preview-holiday-page") {
                _page = State(initialValue: .holiday)
            }
        }
        #endif
    }

    private func visiblePages(for snapshot: WatchSnapshot) -> [WatchPage] {
        var pages: [WatchPage] = [.today, .todos, .exams]
        if snapshot.supportsElectricity {
            pages.append(.electricity)
        }
        if snapshot.supportsHoliday {
            pages.append(.holiday)
        }
        return pages
    }

    private func ambientTint(for target: WatchPage, snapshot: WatchSnapshot, now: Date) -> Color {
        switch target {
        case .today:
            if let lesson = snapshot.currentLesson(at: now) ?? snapshot.nextHomeLesson(at: now) {
                return CampusCourseColors.color(index: lesson.colorIndex)
            }
            if let event = snapshot.currentOrNextTodayEvent(at: now) {
                return event.kind.tint
            }
            return WatchPalette.brandBlue
        case .todos:
            let summary = snapshot.urgentDeadlineSummary(at: now)
            if summary.overdue > 0 { return .red }
            if summary.urgent > 0 { return .orange }
            return snapshot.deadlineBuckets(at: now).isEmpty ? .teal : .orange
        case .exams:
            return WatchPalette.exam
        case .electricity:
            return snapshot.isLowBalance ? .orange : Color(red: 0.92, green: 0.56, blue: 0.10)
        case .holiday:
            return WatchPalette.holiday
        }
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = receiver.displayDate(context.date)
            let snapshot = receiver.snapshot
            let pages = visiblePages(for: snapshot)
            let activeTint = snapshot.loggedIn
                ? ambientTint(for: page, snapshot: snapshot, now: now)
                : WatchPalette.brandBlue

            NavigationStack(path: $navigationPath) {
                ZStack {
                    WatchAmbientBackdrop(tint: activeTint)
                        .ignoresSafeArea()
                        .animation(.easeInOut(duration: 0.42), value: page)
                        .animation(.easeInOut(duration: 0.42), value: activeTint)

                    Group {
                        if snapshot.loggedIn {
                            TabView(selection: $page) {
                                ForEach(pages, id: \.self) { currentPage in
                                    pageView(currentPage, snapshot: snapshot, now: now)
                                        .containerBackground(.clear, for: .tabView)
                                        .tag(currentPage)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .automatic))
                        } else {
                            WatchSignedOutView(waitingForData: receiver.waitingForData)
                        }
                    }
                }
                .toolbar(.hidden)
                .navigationDestination(for: WatchSnapshot.Lesson.self) { lesson in
                    WatchLessonDetailView(lesson: lesson)
                        .toolbar(.visible)
                }
                .navigationDestination(for: WatchSnapshot.ScheduleEntry.self) { entry in
                    WatchScheduleDetailView(entry: entry, now: now)
                        .toolbar(.visible)
                }
                .navigationDestination(for: WatchDestination.self) { destination in
                    switch destination {
                    case .multiDaySchedule:
                        WatchMultiDayScheduleView(snapshot: snapshot, now: now)
                            .toolbar(.visible)
                    }
                }
            }
            .onChange(of: pages) { _, nextPages in
                if !nextPages.contains(page) {
                    page = .today
                }
            }
            .onChange(of: receiver.cache.descriptor?.accountID) { _, _ in
                navigationPath = NavigationPath()
                page = .today
            }
            .onChange(of: snapshot.loggedIn) { _, loggedIn in
                if !loggedIn {
                    navigationPath = NavigationPath()
                }
            }
            .onOpenURL { url in
                navigationPath = NavigationPath()
                let target: WatchPage
                switch url.host {
                case "todos", "deadlines":
                    target = .todos
                case "exams":
                    target = .exams
                case "electricity":
                    target = .electricity
                case "holiday":
                    target = .holiday
                case "courses", "today", "schedule":
                    target = .today
                default:
                    target = .today
                }
                page = pages.contains(target) ? target : .today
            }
            .overlay(alignment: .bottom) {
                if let error = receiver.storageError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.75), in: Capsule())
                        .padding(.bottom, 4)
                }
            }
        }
        .tint(.cyan)
    }

    @ViewBuilder
    private func pageView(_ target: WatchPage, snapshot: WatchSnapshot, now: Date) -> some View {
        switch target {
        case .today:
            WatchTodayTab(snapshot: snapshot, now: now) { nextPage in
                if visiblePages(for: snapshot).contains(nextPage) {
                    withAnimation(.easeInOut(duration: 0.35)) { page = nextPage }
                }
            }
        case .todos:
            WatchTodosTab(snapshot: snapshot, now: now)
        case .exams:
            WatchExamsTab(snapshot: snapshot, now: now)
        case .electricity:
            WatchElectricityTab(snapshot: snapshot)
        case .holiday:
            WatchHolidayTab(snapshot: snapshot, now: now)
        }
    }
}

private struct WatchSignedOutView: View {
    let waitingForData: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                WatchPageHeading(title: "XATune", tint: WatchPalette.titleBlue)

                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: waitingForData ? "arrow.triangle.2.circlepath.circle.fill" : "iphone.and.arrow.forward")
                        .font(.largeTitle)
                        .foregroundStyle(.cyan)
                        .symbolEffect(.pulse, isActive: waitingForData)

                    Text(waitingForData ? "正在同步数据" : "在 iPhone 上开始")
                        .font(.headline)

                    Text(waitingForData
                         ? "课表、日程与待办正在从手机同步，请稍候。"
                         : "打开 XATune 并登录，课程、日程、待办与考试将自动同步。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .watchCard(tint: WatchPalette.brandBlue, emphasis: 0.18)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
    }
}
