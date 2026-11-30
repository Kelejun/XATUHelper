import Foundation
import StoreKit
import SwiftUI

enum TipTier: String, CaseIterable, Identifiable, Equatable {
    case snack
    case milktea
    case coffee
    case feast

    var id: String { productID }

    var productID: String {
        switch self {
        case .snack: return "com.cell.xatuapp.tip.snack"
        case .milktea: return "com.cell.xatuapp.tip.milktea"
        case .coffee: return "com.cell.xatuapp.tip.coffee"
        case .feast: return "com.cell.xatuapp.tip.feast"
        }
    }

    var title: String {
        switch self {
        case .snack: return "一包零食"
        case .milktea: return "一杯奶茶"
        case .coffee: return "一杯咖啡"
        case .feast: return "一顿炸鸡"
        }
    }

    var emoji: String {
        switch self {
        case .snack: return "🍟"
        case .milktea: return "🥤"
        case .coffee: return "☕️"
        case .feast: return "🍗"
        }
    }

    var displayLabel: String {
        "\(title)\(emoji)"
    }

    var subtitle: String {
        switch self {
        case .snack: return "写代码时解解馋"
        case .milktea: return "续一口甜甜的精力"
        case .coffee: return "熬夜修 Bug 必备"
        case .feast: return "今晚直接加个鸡腿"
        }
    }

    var accentColor: Color {
        switch self {
        case .snack: return .orange
        case .milktea: return .pink
        case .coffee: return .brown
        case .feast: return .red
        }
    }

    static var allProductIDs: [String] {
        allCases.map(\.productID)
    }

    init?(productID: String) {
        guard let matched = Self.allCases.first(where: { $0.productID == productID }) else {
            return nil
        }
        self = matched
    }
}

struct CompletedTip: Identifiable, Equatable {
    let id = UUID()
    let transactionID: UInt64
    let tier: TipTier
    let displayPrice: String?
}

@MainActor
final class TipJarService: ObservableObject {
    static let shared = TipJarService()

    @Published private(set) var products: [TipTier: Product] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var purchasingTier: TipTier?
    @Published private(set) var loadErrorMessage: String?
    @Published var alertMessage: String?
    @Published private(set) var latestCompletedTip: CompletedTip?

    private var updatesTask: Task<Void, Never>?
    private var handledTransactionIDs: Set<UInt64> = []

    private init() {}

    func startObservingTransactions() {
        guard updatesTask == nil else { return }

        // 冷启动时清理上次异常退出遗留的未完成消耗型交易，避免卡单。
        Task { [weak self] in
            for await result in StoreKit.Transaction.unfinished {
                guard let self else { return }
                if case .verified(let transaction) = result,
                   TipTier(productID: transaction.productID) != nil {
                    self.handledTransactionIDs.insert(transaction.id)
                    await transaction.finish()
                }
            }
        }

        // 监听运行时交易更新（如家长批准后的延迟完成交易）。
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self else { return }
                await self.handleTransactionUpdate(result)
            }
        }
    }

    func loadProducts(force: Bool = false) async {
        if isLoading { return }
        if !force && products.count == TipTier.allCases.count { return }

        isLoading = true
        loadErrorMessage = nil
        defer { isLoading = false }

        do {
            let fetched = try await Product.products(for: TipTier.allProductIDs)
            var mapped: [TipTier: Product] = [:]
            for product in fetched {
                if let tier = TipTier(productID: product.id) {
                    mapped[tier] = product
                }
            }
            products = mapped
            if mapped.isEmpty {
                loadErrorMessage = "暂时无法从 App Store 获取赞助档位，请稍后重试。"
            }
        } catch {
            loadErrorMessage = "加载赞助档位失败，请检查网络后重试。"
        }
    }

    func purchase(_ tier: TipTier) async {
        guard purchasingTier == nil else { return }

        if products[tier] == nil {
            await loadProducts(force: true)
        }
        guard let product = products[tier] else {
            alertMessage = "暂未获取到该赞助档位，请稍后重试。"
            return
        }

        purchasingTier = tier
        defer { purchasingTier = nil }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await completeVerifiedTransaction(transaction, displayPrice: product.displayPrice)
                case .unverified:
                    alertMessage = "未能验证购买凭证，请稍后再试。"
                }
            case .userCancelled:
                break
            case .pending:
                alertMessage = "赞助请求正在等待确认，通过后会自动生效。"
            @unknown default:
                break
            }
        } catch StoreKitError.userCancelled {
            return
        } catch {
            alertMessage = "暂时无法完成赞助：\(error.localizedDescription)"
        }
    }

    private func handleTransactionUpdate(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        guard let tier = TipTier(productID: transaction.productID) else { return }
        let displayPrice = products[tier]?.displayPrice
        await completeVerifiedTransaction(transaction, displayPrice: displayPrice)
    }

    private func completeVerifiedTransaction(
        _ transaction: StoreKit.Transaction,
        displayPrice: String?
    ) async {
        await transaction.finish()
        guard handledTransactionIDs.insert(transaction.id).inserted else { return }
        guard let tier = TipTier(productID: transaction.productID) else { return }
        latestCompletedTip = CompletedTip(
            transactionID: transaction.id,
            tier: tier,
            displayPrice: displayPrice
        )
    }
}
