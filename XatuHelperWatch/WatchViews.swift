import SwiftUI

enum WatchPage: String, Hashable, CaseIterable {
    case today
    case todos
    case exams
    case electricity
    case holiday
}

struct WatchRootView: View {
    @EnvironmentObject private var receiver: WatchReceiver
    @State private var page: WatchPage = .today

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

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = receiver.displayDate(context.date)
            let snapshot = receiver.snapshot
            let pages = visiblePages(for: snapshot)

            Group {
                if snapshot.loggedIn {
                    TabView(selection: $page) {
                        ForEach(pages, id: \.self) { currentPage in
                            pageView(currentPage, snapshot: snapshot, now: now)
                                .tag(currentPage)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .automatic))
                } else {
                    NavigationStack {
                        WatchSignedOutView(waitingForData: receiver.waitingForData)
                            .navigationTitle("XATune")
                            .toolbarTitleDisplayMode(.inline)
                            .watchAmbientBackground(WatchPalette.brandBlue)
                    }
                }
            }
            .onChange(of: pages) { _, nextPages in
                if !nextPages.contains(page) {
                    page = .today
                }
            }
            .onChange(of: receiver.cache.descriptor?.accountID) { _, _ in
                page = .today
            }
            .onOpenURL { url in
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
                    withAnimation { page = nextPage }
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
                Image(systemName: waitingForData ? "arrow.triangle.2.circlepath.circle.fill" : "iphone.and.arrow.forward")
                    .font(.largeTitle)
                    .foregroundStyle(.cyan)
                    .symbolEffect(.pulse, isActive: waitingForData)
                    .padding(.top, 6)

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
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
    }
}
