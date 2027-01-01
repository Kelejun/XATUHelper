#if os(iOS)
import SwiftUI

struct CourseActivityCard: View {
    let course: CoursePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 10) {
                course.status
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if !course.finished {
                        Text(course.countdownLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(course.foreground.opacity(0.6))
                    }
                    course.timer(width: 58, font: .subheadline, horizontalPadding: 9, verticalPadding: 4)
                }
            }
            CourseDetails(course: course, titleFont: .title3)
            CourseProgressFooter(course: course, height: 5)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background {
            course.surfaceBackground
        }
    }
}

struct CourseDetails: View {
    let course: CoursePresentation
    let titleFont: Font

    var body: some View {
        Group {
            if course.routeOrigin == nil {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        titleText(lineLimit: 1)
                            .fixedSize()
                        Spacer(minLength: 10)
                        venueBadges(multiline: false)
                            .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        titleText(lineLimit: 2)
                        venueBadges(multiline: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                titleText(lineLimit: 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
    }

    private func titleText(lineLimit: Int) -> some View {
        Text(course.state.name)
            .font(titleFont.weight(.bold))
            .foregroundStyle(course.foreground)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func venueBadges(multiline: Bool) -> some View {
        HStack(alignment: multiline ? .top : .firstTextBaseline, spacing: 5) {
            HStack(spacing: 3) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 10, weight: .semibold))
                Text(course.state.room)
                    .multilineTextAlignment(.leading)
                    .lineLimit(multiline ? 3 : 1)
                    .minimumScaleFactor(multiline ? 0.85 : 1)
                    .fixedSize(horizontal: !multiline, vertical: true)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(course.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(course.tint.opacity(0.26), lineWidth: 0.5)
            )
            if let seat = course.examSeat {
                Text(seat)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(course.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(course.tint.opacity(0.26), lineWidth: 0.5)
                    )
                    .layoutPriority(1)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(course.tint)
    }
}

struct CourseProgressFooter: View {
    let course: CoursePresentation
    let height: CGFloat
    var routeFont: Font = .subheadline
    var routeTruncation: Text.TruncationMode = .tail
    var routeLineLimit: Int = 2
    var spacing: CGFloat = 7
    var showsTimeLabels: Bool = true

    var body: some View {
        VStack(spacing: spacing) {
            if let previous = course.routeOrigin {
                HStack(alignment: .center, spacing: 6) {
                    Text(previous)
                        .foregroundStyle(course.foreground.opacity(0.75))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(course.tint)
                    Spacer(minLength: 4)
                    Text(course.state.room)
                        .foregroundStyle(course.tint)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(course.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .font(routeFont.weight(.semibold))
                .monospacedDigit()
                .lineLimit(routeLineLimit)
                .minimumScaleFactor(0.8)
                .truncationMode(routeTruncation)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(course.foreground.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(course.foreground.opacity(0.10), lineWidth: 0.5)
                )
                .privacySensitive()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("从\(previous)到\(course.state.room)"))
            }
            VStack(spacing: 4) {
                course.track(height: height)
                if showsTimeLabels && !course.finished {
                    HStack {
                        Text(course.progressStartText)
                        Spacer()
                        Text(course.progressEndText)
                    }
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(course.foreground.opacity(0.55))
                }
            }
        }
    }
}

struct CoursePresentation {
    let state: CourseActivityAttributes.ContentState
    let preparing: Bool
    let finished: Bool
    let colorScheme: ColorScheme

    init(state: CourseActivityAttributes.ContentState, isStale: Bool = false, colorScheme: ColorScheme, now: Date = Date()) {
        self.colorScheme = colorScheme
        self.state = state
        let hasPreparation = state.begins < state.start
        preparing = hasPreparation && !isStale && now < state.start
        finished = (state.preparationOnly == true && !preparing) || now >= state.end || (!hasPreparation && isStale)
    }

    var isExam: Bool { state.isExam == true }

    var examSeat: String? {
        guard isExam, let seat = state.seat?.trimmingCharacters(in: .whitespacesAndNewlines), !seat.isEmpty else { return nil }
        return "座位 \(seat)"
    }

    var watchVenue: String {
        examSeat.map { "\(state.room) · \($0)" } ?? state.room
    }

    var phase: String {
        if finished {
            if isExam { return "已开考" }
            return state.preparationOnly == true ? "已上课" : "已下课"
        }
        if isExam { return "考前" }
        if !preparing { return "上课中" }
        return state.previousRoom == nil ? "课前" : "课间"
    }

    var routeOrigin: String? {
        guard preparing, let previous = state.previousRoom, previous != state.room else { return nil }
        return previous
    }

    var countdownLabel: String {
        if isExam { return "距开考" }
        return preparing ? "距上课" : "距下课"
    }

    var mark: Image {
        if finished { return Image(systemName: "checkmark") }
        if isExam { return Image(systemName: "pencil.and.list.clipboard") }
        return Image(systemName: preparing ? "figure.walk" : "book.fill")
    }
    var foreground: Color { colorScheme == .dark ? .white : Color(white: 0.12) }

    var background: Color {
        colorScheme == .dark
            ? Color(red: 0.06, green: 0.08, blue: 0.12)
            : Color(red: 0.97, green: 0.98, blue: 1.0)
    }

    var surfaceBackground: some View {
        ZStack {
            background
            RadialGradient(
                stops: [
                    .init(color: tint.opacity(colorScheme == .dark ? 0.22 : 0.10), location: 0),
                    .init(color: .clear, location: 1)
                ],
                center: .topLeading,
                startRadius: 0,
                endRadius: 210
            )
        }
    }

    var tint: Color {
        let color = isExam ? CampusFeatureColors.exam : CampusCourseColors.color(index: state.colorIndex)
        if colorScheme == .light {
            let resolved = color.resolve(in: EnvironmentValues())
            return Color(red: Double(resolved.red) * 0.72,
                         green: Double(resolved.green) * 0.72,
                         blue: Double(resolved.blue) * 0.72)
        }
        if #available(iOS 18, *) { return color.mix(with: .white, by: 0.34) }
        return color
    }
    var interval: ClosedRange<Date> { (preparing || state.preparationOnly == true) ? state.begins...state.start : state.start...state.end }

    var progressStartText: String {
        Self.clockText(for: interval.lowerBound)
    }

    var progressEndText: String {
        Self.clockText(for: interval.upperBound)
    }

    static func clockText(for date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", hour, minute)
    }

    var status: some View {
        HStack(spacing: 5) {
            mark.font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
            Text(phase).font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(tint.opacity(0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
    }

    @ViewBuilder func timer(
        width: CGFloat,
        font: Font,
        horizontalPadding: CGFloat = 8,
        verticalPadding: CGFloat = 4
    ) -> some View {
        if finished {
            completionMark(font: font)
        } else {
            Text(timerInterval: interval, countsDown: true, showsHours: false)
                .font(font.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.center)
                .frame(width: width)
                .foregroundStyle(foreground)
                .accessibilityLabel(Text(countdownLabel))
                .accessibilityValue(Text(timerInterval: interval, countsDown: true))
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(tint.opacity(0.20), in: Capsule())
                .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 0.5))
        }
    }

    func completionMark(font: Font) -> some View {
        mark.font(font.weight(.semibold))
            .foregroundStyle(tint)
            .accessibilityLabel(Text(phase))
    }

    var progressRing: some View {
        progress.progressViewStyle(.circular).tint(tint)
    }

    func track(height: CGFloat) -> some View {
        progress
            .progressViewStyle(.linear)
            .tint(tint)
            .frame(height: height)
            .background(foreground.opacity(0.15), in: Capsule())
            .clipShape(Capsule())
            .accessibilityLabel(Text(isExam ? "考前进度" : (preparing ? "课前进度" : "课程进度")))
    }

    private var progress: ProgressView<EmptyView, EmptyView> {
        ProgressView(timerInterval: interval, countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
    }
}
#endif
