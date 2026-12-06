import Compression
import Foundation

/// 离线课表二维码编解码协议：
/// 紧凑 JSON -> Raw Deflate (RFC 1951) -> Base45 (RFC 9285) -> "XATUNE1:" 前缀
/// 所有输出字符均落在 QR Alphanumeric 字符集中，iOS 与 Android 双端字节级互通。
enum TimetableShareCodec {
    static let prefix = "XATUNE1:"
    static let currentVersion = 2
    static let supportedVersions: ClosedRange<Int> = 1...2
    /// QR Version 22 (ECC L) 附近，手机屏幕扫起来轻松迅速
    static let recommendedQRMaxCharacters = 1400
    /// 单个二维码上限保护
    static let hardQRMaxCharacters = 2200
    /// 防止异常压缩包造成内存膨胀
    private static let maxDecompressedBytes = 256 * 1024

    struct Payload: Equatable {
        var version: Int = currentVersion
        var memberID: String
        var nickname: String
        var semesterID: String
        var semesterName: String
        var mode: PeerShareMode
        var occurrences: [CourseOccurrence]
        var weekOneMonday: String? = nil
        var schoolName: String? = nil
        var periodSchedule: PeriodScheduleConfig? = nil
    }

    struct EncodedResult: Equatable {
        var text: String
        var compressedByteCount: Int
        var blockCount: Int

        var characterCount: Int { text.count }
        var isDenseForQR: Bool { characterCount > recommendedQRMaxCharacters }
        var exceedsQRLimit: Bool { characterCount > hardQRMaxCharacters }
    }

    enum ShareError: LocalizedError, Equatable {
        case notXATuneCode
        case unsupportedVersion(Int)
        case invalidEncoding
        case decompressionFailed
        case corruptedPayload
        case emptySchedule
        case payloadTooLarge

        var errorDescription: String? {
            switch self {
            case .notXATuneCode:
                return "这不是 XATune 课表二维码"
            case .unsupportedVersion(let version):
                return "暂不支持该课表二维码版本（v\(version)），请更新应用后重试"
            case .invalidEncoding:
                return "二维码内容格式无效"
            case .decompressionFailed:
                return "二维码数据解压失败"
            case .corruptedPayload:
                return "课表数据不完整或已损坏"
            case .emptySchedule:
                return "当前学期暂无可分享的课程"
            case .payloadTooLarge:
                return "课表内容较多，请关闭部分共享项后再生成二维码"
            }
        }
    }

    private struct WireEnvelope: Codable {
        var v: Int
        var id: String
        var n: String
        var sid: String
        var sn: String
        var m: Int
        /// 完整模式下的课程字典：[[name, teacher, shortRoom]]
        var c: [[String]]?
        /// 完整模式：[[courseIdx, day, start, end, weeksMask]]
        /// 仅忙闲模式：[[day, start, end, weeksMask]]
        var b: [[Int]]
        /// 第 1 周周一日期（yyyy-MM-dd，可选）
        var w: String? = nil
        /// 学校名称（可选）
        var sc: String? = nil
        /// 作息时间表（v2，每项为 [start, end]，格式 HH:mm，按节次顺序排列）
        var ts: [[String]]? = nil
    }

    private struct CourseMetaKey: Hashable {
        var name: String
        var teacher: String
        var room: String
    }

    struct ShareContentOptions: Equatable {
        var includeCourseName: Bool = true
        var includeRoom: Bool = true
        var includeTeacher: Bool = true

        var isBusyOnly: Bool {
            !includeCourseName && !includeRoom && !includeTeacher
        }

        var isFull: Bool {
            includeCourseName && includeRoom && includeTeacher
        }

        var summaryLabel: String {
            if isBusyOnly { return "仅忙闲" }
            if isFull { return "完整课表" }
            var parts: [String] = []
            if includeCourseName { parts.append("课程名") }
            if includeRoom { parts.append("教室") }
            if includeTeacher { parts.append("教师") }
            return "含" + parts.joined(separator: "·")
        }

        static let full = ShareContentOptions(includeCourseName: true, includeRoom: true, includeTeacher: true)
        static let busyOnly = ShareContentOptions(includeCourseName: false, includeRoom: false, includeTeacher: false)
    }

    // MARK: - 编码

    static func encode(
        memberID: String,
        nickname: String,
        semesterID: String,
        semesterName: String,
        occurrences: [CourseOccurrence],
        options: ShareContentOptions = .full,
        excludeHiddenCourses: Bool = true,
        weekOneMonday: String? = nil,
        schoolName: String? = nil,
        periodSchedule: PeriodScheduleConfig? = nil
    ) throws -> EncodedResult {
        let maxPeriod = PeriodScheduleConfig.maxPeriodCount
        let filtered = occurrences.filter { item in
            if excludeHiddenCourses && (item.isRemote || item.isPlaceholder) {
                return false
            }
            return (1...7).contains(item.day) && (1...maxPeriod).contains(item.period)
        }
        guard !filtered.isEmpty else { throw ShareError.emptySchedule }

        let cleanNickname = sanitizeText(nickname, maxLength: 24)
        let finalNickname = cleanNickname.isEmpty ? "同学" : cleanNickname
        let cleanMemberID = sanitizeMemberID(memberID)
        let cleanSemesterID = sanitizeText(semesterID, maxLength: 32)
        let cleanSemesterName = sanitizeText(semesterName, maxLength: 40)
        let normalizedWeekOneMonday = PeerTimetable.normalizeWeekOneMonday(weekOneMonday)
        let cleanSchoolName = schoolName.map { sanitizeText($0, maxLength: 24) }.flatMap { $0.isEmpty ? nil : $0 }
        let encodedTimeSlots = encodePeriodSchedule(periodSchedule)

        let envelope: WireEnvelope
        if options.isBusyOnly {
            var wireBlocks: [[Int]] = []
            for day in 1...7 {
                var periodMasks = [UInt32](repeating: 0, count: maxPeriod + 1)
                for item in filtered where item.day == day {
                    periodMasks[item.period] |= weeksBitmask(from: item.weeks)
                }
                var period = 1
                while period <= maxPeriod {
                    let mask = periodMasks[period]
                    guard mask != 0 else {
                        period += 1
                        continue
                    }
                    var end = period
                    while end + 1 <= maxPeriod && periodMasks[end + 1] == mask {
                        end += 1
                    }
                    wireBlocks.append([day, period, end, Int(mask)])
                    period = end + 1
                }
            }
            guard !wireBlocks.isEmpty else { throw ShareError.emptySchedule }
            envelope = WireEnvelope(
                v: currentVersion,
                id: cleanMemberID,
                n: finalNickname,
                sid: cleanSemesterID,
                sn: cleanSemesterName,
                m: PeerShareMode.busyOnly.rawValue,
                c: nil,
                b: wireBlocks,
                w: normalizedWeekOneMonday,
                sc: cleanSchoolName,
                ts: encodedTimeSlots
            )
        } else {
            let blocks = filtered.courseBlocks()
            var dictIndex: [CourseMetaKey: Int] = [:]
            var dict: [[String]] = []
            var wireBlocks: [[Int]] = []
            wireBlocks.reserveCapacity(blocks.count)

            for block in blocks {
                let mask = weeksBitmask(from: block.weeks)
                guard mask != 0 else { continue }
                let meta = CourseMetaKey(
                    name: options.includeCourseName ? sanitizeText(block.name, maxLength: 40) : "",
                    teacher: options.includeTeacher ? sanitizeText(block.teacher, maxLength: 20) : "",
                    room: options.includeRoom ? sanitizeText(block.shortRoom, maxLength: 24) : ""
                )
                let index: Int
                if let existing = dictIndex[meta] {
                    index = existing
                } else {
                    index = dict.count
                    dictIndex[meta] = index
                    dict.append([meta.name, meta.teacher, meta.room])
                }
                wireBlocks.append([index, block.day, block.startPeriod, block.endPeriod, Int(mask)])
            }
            guard !wireBlocks.isEmpty else { throw ShareError.emptySchedule }
            envelope = WireEnvelope(
                v: currentVersion,
                id: cleanMemberID,
                n: finalNickname,
                sid: cleanSemesterID,
                sn: cleanSemesterName,
                m: PeerShareMode.full.rawValue,
                c: dict,
                b: wireBlocks,
                w: normalizedWeekOneMonday,
                sc: cleanSchoolName,
                ts: encodedTimeSlots
            )
        }

        let encoder = JSONEncoder()
        let jsonData = try encoder.encode(envelope)
        guard let compressed = rawDeflate(jsonData) else {
            throw ShareError.corruptedPayload
        }
        let text = prefix + Base45.encode(compressed)
        if text.count > hardQRMaxCharacters {
            throw ShareError.payloadTooLarge
        }
        return EncodedResult(
            text: text,
            compressedByteCount: compressed.count,
            blockCount: envelope.b.count
        )
    }

    static func encode(
        memberID: String,
        nickname: String,
        semesterID: String,
        semesterName: String,
        occurrences: [CourseOccurrence],
        mode: PeerShareMode,
        includeTeachers: Bool = true,
        excludeHiddenCourses: Bool = true,
        weekOneMonday: String? = nil,
        schoolName: String? = nil,
        periodSchedule: PeriodScheduleConfig? = nil
    ) throws -> EncodedResult {
        let options: ShareContentOptions = mode == .busyOnly
            ? .busyOnly
            : ShareContentOptions(includeCourseName: true, includeRoom: true, includeTeacher: includeTeachers)
        return try encode(
            memberID: memberID,
            nickname: nickname,
            semesterID: semesterID,
            semesterName: semesterName,
            occurrences: occurrences,
            options: options,
            excludeHiddenCourses: excludeHiddenCourses,
            weekOneMonday: weekOneMonday,
            schoolName: schoolName,
            periodSchedule: periodSchedule
        )
    }

    // MARK: - 解码

    static func decode(_ rawString: String) throws -> Payload {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix) else {
            throw ShareError.notXATuneCode
        }
        let body = String(trimmed.dropFirst(prefix.count))
        guard !body.isEmpty else { throw ShareError.invalidEncoding }
        guard let compressed = Base45.decode(body) else {
            throw ShareError.invalidEncoding
        }
        guard let jsonData = rawInflate(compressed) else {
            throw ShareError.decompressionFailed
        }
        guard let envelope = try? JSONDecoder().decode(WireEnvelope.self, from: jsonData) else {
            throw ShareError.corruptedPayload
        }
        guard supportedVersions.contains(envelope.v) else {
            throw ShareError.unsupportedVersion(envelope.v)
        }
        guard let mode = PeerShareMode(rawValue: envelope.m) else {
            throw ShareError.corruptedPayload
        }

        let cleanMemberID = sanitizeMemberID(envelope.id)
        let cleanNickname = sanitizeText(envelope.n, maxLength: 24)
        let cleanSemesterID = sanitizeText(envelope.sid, maxLength: 32)
        let cleanSemesterName = sanitizeText(envelope.sn, maxLength: 40)
        guard !cleanSemesterID.isEmpty else { throw ShareError.corruptedPayload }

        let maxPeriod = PeriodScheduleConfig.maxPeriodCount
        var occurrences: [CourseOccurrence] = []
        switch mode {
        case .full:
            guard let dict = envelope.c, !dict.isEmpty else {
                throw ShareError.corruptedPayload
            }
            for (blockIndex, row) in envelope.b.enumerated() {
                guard row.count == 5 else { throw ShareError.corruptedPayload }
                let courseIdx = row[0]
                let day = row[1]
                let start = row[2]
                let end = row[3]
                let rawMask = row[4]
                guard courseIdx >= 0, courseIdx < dict.count,
                      (1...7).contains(day),
                      (1...maxPeriod).contains(start),
                      (start...maxPeriod).contains(end),
                      rawMask > 0
                else { throw ShareError.corruptedPayload }

                let meta = dict[courseIdx]
                guard !meta.isEmpty else { throw ShareError.corruptedPayload }
                let name = sanitizeText(meta[0], maxLength: 40)
                let teacher = meta.count > 1 ? sanitizeText(meta[1], maxLength: 20) : ""
                let room = meta.count > 2 ? sanitizeText(meta[2], maxLength: 24) : ""
                let weeks = weeksArray(from: UInt32(bitPattern: Int32(truncatingIfNeeded: rawMask)))
                guard !weeks.isEmpty else { continue }

                let courseKey = "peer-\(cleanMemberID)-c\(courseIdx)"
                for period in start...end {
                    occurrences.append(CourseOccurrence(
                        id: "peer-\(cleanMemberID)-\(blockIndex)-\(period)",
                        courseKey: courseKey,
                        name: name.isEmpty ? "有课" : name,
                        teacher: teacher,
                        room: room,
                        day: day,
                        period: period,
                        weeks: weeks,
                        isRemote: false,
                        isPlaceholder: false
                    ))
                }
            }

        case .busyOnly:
            for (blockIndex, row) in envelope.b.enumerated() {
                guard row.count == 4 else { throw ShareError.corruptedPayload }
                let day = row[0]
                let start = row[1]
                let end = row[2]
                let rawMask = row[3]
                guard (1...7).contains(day),
                      (1...maxPeriod).contains(start),
                      (start...maxPeriod).contains(end),
                      rawMask > 0
                else { throw ShareError.corruptedPayload }

                let weeks = weeksArray(from: UInt32(bitPattern: Int32(truncatingIfNeeded: rawMask)))
                guard !weeks.isEmpty else { continue }
                let courseKey = "peer-\(cleanMemberID)-busy-\(blockIndex)"
                for period in start...end {
                    occurrences.append(CourseOccurrence(
                        id: "peer-\(cleanMemberID)-b\(blockIndex)-\(period)",
                        courseKey: courseKey,
                        name: "有课",
                        teacher: "",
                        room: "",
                        day: day,
                        period: period,
                        weeks: weeks,
                        isRemote: false,
                        isPlaceholder: false
                    ))
                }
            }
        }

        guard !occurrences.isEmpty else { throw ShareError.emptySchedule }
        let decodedWeekOneMonday = PeerTimetable.normalizeWeekOneMonday(envelope.w)
        let decodedSchoolName = envelope.sc.map { sanitizeText($0, maxLength: 24) }.flatMap { $0.isEmpty ? nil : $0 }
        let decodedPeriodSchedule = decodePeriodSchedule(envelope.ts, schoolName: decodedSchoolName)
        return Payload(
            version: envelope.v,
            memberID: cleanMemberID,
            nickname: cleanNickname.isEmpty ? "同学" : cleanNickname,
            semesterID: cleanSemesterID,
            semesterName: cleanSemesterName.isEmpty ? cleanSemesterID : cleanSemesterName,
            mode: mode,
            occurrences: occurrences,
            weekOneMonday: decodedWeekOneMonday,
            schoolName: decodedSchoolName,
            periodSchedule: decodedPeriodSchedule
        )
    }

    private static func encodePeriodSchedule(_ config: PeriodScheduleConfig?) -> [[String]]? {
        guard let config else { return nil }
        let sorted = config.slots.sorted { $0.period < $1.period }
        guard (PeriodScheduleConfig.minPeriodCount...PeriodScheduleConfig.maxPeriodCount).contains(sorted.count) else {
            return nil
        }
        var rows: [[String]] = []
        rows.reserveCapacity(sorted.count)
        for slot in sorted {
            guard let startMin = PeriodScheduleConfig.parseMinutes(slot.start),
                  let endMin = PeriodScheduleConfig.parseMinutes(slot.end),
                  endMin > startMin else {
                return nil
            }
            rows.append([
                PeriodScheduleConfig.formatMinutes(startMin),
                PeriodScheduleConfig.formatMinutes(endMin)
            ])
        }
        return rows
    }

    private static func decodePeriodSchedule(_ raw: [[String]]?, schoolName: String?) -> PeriodScheduleConfig? {
        guard let raw,
              (PeriodScheduleConfig.minPeriodCount...PeriodScheduleConfig.maxPeriodCount).contains(raw.count) else {
            return nil
        }
        var slots: [PeriodSlot] = []
        slots.reserveCapacity(raw.count)
        for (index, row) in raw.enumerated() {
            guard row.count == 2,
                  let startMin = PeriodScheduleConfig.parseMinutes(row[0]),
                  let endMin = PeriodScheduleConfig.parseMinutes(row[1]),
                  endMin > startMin else {
                return nil
            }
            slots.append(PeriodSlot(
                period: index + 1,
                start: PeriodScheduleConfig.formatMinutes(startMin),
                end: PeriodScheduleConfig.formatMinutes(endMin)
            ))
        }
        return PeriodScheduleConfig(
            slots: slots,
            allowsJiaoSanEarly: schoolName == "西安工业大学"
        )
    }

    // MARK: - 位图与压缩工具

    static func weeksBitmask(from weeks: [Int]) -> UInt32 {
        var mask: UInt32 = 0
        for week in weeks where (1...30).contains(week) {
            mask |= (UInt32(1) << UInt32(week - 1))
        }
        return mask
    }

    static func weeksArray(from mask: UInt32) -> [Int] {
        var result: [Int] = []
        for week in 1...30 {
            if (mask & (UInt32(1) << UInt32(week - 1))) != 0 {
                result.append(week)
            }
        }
        return result
    }

    private static func sanitizeText(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= maxLength { return trimmed }
        return String(trimmed.prefix(maxLength))
    }

    private static func sanitizeMemberID(_ raw: String) -> String {
        let allowed = raw.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        let cleaned = String(allowed.prefix(16))
        return cleaned.isEmpty ? String(UUID().uuidString.prefix(8)).lowercased() : cleaned
    }

    /// Raw Deflate (RFC 1951)，与 Android `Deflater(level, true)` 字节级兼容
    static func rawDeflate(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        return processStream(input, operation: COMPRESSION_STREAM_ENCODE, maxOutputBytes: max(input.count * 2, 1024))
    }

    /// Raw Inflate (RFC 1951)，与 Android `Inflater(true)` 字节级兼容
    static func rawInflate(_ input: Data) -> Data? {
        guard !input.isEmpty else { return nil }
        return processStream(input, operation: COMPRESSION_STREAM_DECODE, maxOutputBytes: maxDecompressedBytes)
    }

    private static func processStream(
        _ input: Data,
        operation: compression_stream_operation,
        maxOutputBytes: Int
    ) -> Data? {
        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0,
            state: nil
        )
        let initStatus = compression_stream_init(&stream, operation, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 4096
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        return input.withUnsafeBytes { rawBuffer -> Data? in
            guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return nil }
            stream.src_ptr = baseAddress
            stream.src_size = input.count
            let flags = Int32(COMPRESSION_STREAM_FINALIZE.rawValue)

            while true {
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, flags)
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxOutputBytes { return nil }
                    output.append(dstBuffer, count: produced)
                }
                switch status {
                case COMPRESSION_STATUS_OK:
                    continue
                case COMPRESSION_STATUS_END:
                    return output
                default:
                    return nil
                }
            }
        }
    }
}

/// RFC 9285 Base45 编解码，全部字符属于 QR Alphanumeric 集
enum Base45 {
    private static let alphabet: [UInt8] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:".utf8)

    private static let decodeTable: [Int8] = {
        var table = [Int8](repeating: -1, count: 128)
        for (index, byte) in alphabet.enumerated() {
            table[Int(byte)] = Int8(index)
        }
        return table
    }()

    static func encode(_ data: Data) -> String {
        let bytes = Array(data)
        var out: [UInt8] = []
        out.reserveCapacity((bytes.count / 2) * 3 + (bytes.count % 2) * 2)

        var index = 0
        while index + 1 < bytes.count {
            let value = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            let c = value % 45
            let rest = value / 45
            let d = rest % 45
            let e = rest / 45
            out.append(alphabet[c])
            out.append(alphabet[d])
            out.append(alphabet[e])
            index += 2
        }

        if index < bytes.count {
            let value = Int(bytes[index])
            let c = value % 45
            let d = value / 45
            out.append(alphabet[c])
            out.append(alphabet[d])
        }

        return String(decoding: out, as: UTF8.self)
    }

    static func decode(_ string: String) -> Data? {
        let bytes = Array(string.utf8)
        if bytes.count % 3 == 1 { return nil }
        var out = Data()
        out.reserveCapacity((bytes.count / 3) * 2 + (bytes.count % 3 == 2 ? 1 : 0))

        func value(of byte: UInt8) -> Int? {
            guard byte < 128 else { return nil }
            let mapped = decodeTable[Int(byte)]
            return mapped >= 0 ? Int(mapped) : nil
        }

        var index = 0
        while index + 2 < bytes.count {
            guard let c = value(of: bytes[index]),
                  let d = value(of: bytes[index + 1]),
                  let e = value(of: bytes[index + 2]) else { return nil }
            let combined = c + d * 45 + e * 45 * 45
            guard combined <= 0xFFFF else { return nil }
            out.append(UInt8((combined >> 8) & 0xFF))
            out.append(UInt8(combined & 0xFF))
            index += 3
        }

        if index + 1 < bytes.count {
            guard let c = value(of: bytes[index]),
                  let d = value(of: bytes[index + 1]) else { return nil }
            let combined = c + d * 45
            guard combined <= 0xFF else { return nil }
            out.append(UInt8(combined))
        }

        return out
    }
}
