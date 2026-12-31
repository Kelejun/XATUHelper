import SwiftUI
import UIKit

struct HomeCardSettingsView: View {
    @EnvironmentObject private var app: AppState
    @AppStorage(HomeCardLayoutConfig.orderStorageKey) private var orderRaw = HomeCardLayoutConfig.defaultOrderRaw
    @AppStorage(HomeCardLayoutConfig.hiddenStorageKey) private var hiddenRaw = ""

    @State private var visibleCards: [HomeCardKind] = []
    @State private var draggingCard: HomeCardKind?

    private var hiddenSet: Set<HomeCardKind> {
        HomeCardLayoutConfig.resolvedHidden(from: hiddenRaw)
    }

    private var isCustomized: Bool {
        let defaultVisible = HomeCardKind.allCases.filter { $0.isAvailable(standaloneMode: app.isStandaloneMode) }
        let anyHidden = defaultVisible.contains { hiddenSet.contains($0) }
        return visibleCards != defaultVisible || anyHidden
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(
                            systemName: "square.grid.2x2.fill",
                            tint: .blue,
                            title: "显示与排序",
                            showsChevron: false
                        )

                        VStack(spacing: 0) {
                            ForEach(Array(visibleCards.enumerated()), id: \.element.id) { index, card in
                                cardRow(card, index: index)

                                if index < visibleCards.count - 1 {
                                    Divider()
                                        .opacity(0.65)
                                        .padding(.leading, 44)
                                }
                            }
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(cornerRadius: XRadius.card)
                    .onDrop(of: [.text], isTargeted: nil) { _ in
                        draggingCard = nil
                        return false
                    }

                    Text("可拖动卡片或使用上下箭头调整顺序，关闭后对应内容将从首页隐藏。关闭「当前 / 下一节课」时，对应课程仍会在日程卡片中显示。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }

                if isCustomized {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            orderRaw = HomeCardLayoutConfig.defaultOrderRaw
                            hiddenRaw = ""
                            reloadVisibleCards()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.counterclockwise")
                            Text("恢复默认")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.blue)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .xCard(tint: .blue, tintStrength: 0.05, cornerRadius: XRadius.card)
                    }
                    .buttonStyle(XCardPressStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
            }
        }
        .navigationTitle("首页卡片")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            reloadVisibleCards()
        }
        .onChange(of: app.isStandaloneMode) { _, _ in
            reloadVisibleCards()
        }
    }

    private func cardRow(_ card: HomeCardKind, index: Int) -> some View {
        let isEnabled = !hiddenSet.contains(card)
        let isFirst = index == 0
        let isLast = index == visibleCards.count - 1

        return HStack(spacing: 12) {
            XIconBadge(systemName: card.systemImage, tint: card.tint, size: 32)
                .opacity(isEnabled ? 1 : 0.45)

            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isEnabled ? .primary : .secondary)
                    .lineLimit(1)
                Text(card.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 2) {
                Button {
                    move(from: index, to: index - 1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isFirst ? Color(.quaternaryLabel) : Color.secondary)
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isFirst)
                .accessibilityLabel("上移 \(card.title)")

                Button {
                    move(from: index, to: index + 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isLast ? Color(.quaternaryLabel) : Color.secondary)
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isLast)
                .accessibilityLabel("下移 \(card.title)")
            }

            Toggle(
                card.title,
                isOn: Binding(
                    get: { !hiddenSet.contains(card) },
                    set: { enabled in
                        var next = hiddenSet
                        if enabled {
                            next.remove(card)
                        } else {
                            next.insert(card)
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.snappy(duration: 0.2)) {
                            hiddenRaw = HomeCardLayoutConfig.encodeHidden(next)
                        }
                    }
                )
            )
            .labelsHidden()
        }
        .padding(.vertical, 10)
        .opacity(draggingCard == card ? 0.55 : 1)
        .contentShape(Rectangle())
        .onDrag {
            draggingCard = card
            return NSItemProvider(object: card.rawValue as NSString)
        }
        .onDrop(
            of: [.text],
            delegate: HomeCardDropDelegate(
                target: card,
                items: $visibleCards,
                dragging: $draggingCard,
                onReorder: persistOrder
            )
        )
    }

    private func reloadVisibleCards() {
        let fullOrder = HomeCardLayoutConfig.resolvedOrder(from: orderRaw)
        visibleCards = fullOrder.filter { $0.isAvailable(standaloneMode: app.isStandaloneMode) }
    }

    private func move(from sourceIndex: Int, to destinationIndex: Int) {
        guard visibleCards.indices.contains(sourceIndex),
              visibleCards.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
            let item = visibleCards.remove(at: sourceIndex)
            visibleCards.insert(item, at: destinationIndex)
        }
        persistOrder()
    }

    private func persistOrder() {
        let fullOrder = HomeCardLayoutConfig.resolvedOrder(from: orderRaw)
        let merged = HomeCardLayoutConfig.mergeVisibleOrder(
            fullOrder: fullOrder,
            visibleOrder: visibleCards,
            standaloneMode: app.isStandaloneMode
        )
        orderRaw = HomeCardLayoutConfig.encodeOrder(merged)
    }
}

private struct HomeCardDropDelegate: DropDelegate {
    let target: HomeCardKind
    @Binding var items: [HomeCardKind]
    @Binding var dragging: HomeCardKind?
    let onReorder: () -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging,
              dragging != target,
              let fromIndex = items.firstIndex(of: dragging),
              let toIndex = items.firstIndex(of: target) else {
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
            items.move(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
        onReorder()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}
