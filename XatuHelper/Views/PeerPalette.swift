import SwiftUI

/// 多人课表成员主题色：高辨识度，兼顾浅色与深色模式可读性。
enum PeerPalette {
    static let colors: [Color] = [
        Color(red: 0.16, green: 0.50, blue: 0.90), // 蓝（默认留给「我」）
        Color(red: 0.90, green: 0.34, blue: 0.38), // 珊瑚红
        Color(red: 0.14, green: 0.66, blue: 0.45), // 翠绿
        Color(red: 0.90, green: 0.52, blue: 0.12), // 琥珀橙
        Color(red: 0.54, green: 0.35, blue: 0.86), // 紫罗兰
        Color(red: 0.10, green: 0.62, blue: 0.68), // 青绿
        Color(red: 0.84, green: 0.30, blue: 0.62), // 玫粉
        Color(red: 0.34, green: 0.42, blue: 0.88), // 靛蓝
    ]

    static let selfColorIndex = 0

    static func color(for index: Int) -> Color {
        guard !colors.isEmpty else { return .accentColor }
        let safe = ((index % colors.count) + colors.count) % colors.count
        return colors[safe]
    }

    /// 为新导入的好友挑选一个尽量不与已有成员重复的颜色下标（跳过 0 号「我」的默认色）
    static func suggestedColorIndex(excluding used: Set<Int>) -> Int {
        for index in 1..<colors.count where !used.contains(index) {
            return index
        }
        return max(1, (used.count % (colors.count - 1)) + 1)
    }
}
