import Foundation
import OSLog
import StoreKit
import SwiftUI

enum TipTier: String, CaseIterable, Identifiable, Equatable, Codable {
    case water
    case snack
    case milktea
    case coffee
    case feast

    var id: String { productID }

    var productID: String {
        switch self {
        case .water: return "com.cell.xatuapp.tip.water"
        case .snack: return "com.cell.xatuapp.tip.snack"
        case .milktea: return "com.cell.xatuapp.tip.milktea"
        case .coffee: return "com.cell.xatuapp.tip.coffee"
        case .feast: return "com.cell.xatuapp.tip.feast"
        }
    }

    var title: String {
        switch self {
        case .water: return "一瓶水"
        case .snack: return "一包零食"
        case .milktea: return "一杯奶茶"
        case .coffee: return "一杯咖啡"
        case .feast: return "一顿炸鸡"
        }
    }

    var emoji: String {
        switch self {
        case .water: return "💧"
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
        case .water: return "补点水分保持清醒"
        case .snack: return "写代码时解解馋"
        case .milktea: return "续一口甜甜的精力"
        case .coffee: return "熬夜修 Bug 必备"
        case .feast: return "今晚直接加个鸡腿"
        }
    }

    var accentColor: Color {
        switch self {
        case .water: return .cyan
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

struct CompletedTip: Identifiable, Equatable, Codable {
    var id: UInt64 { transactionID }
    let transactionID: UInt64
    let tier: TipTier
    let displayPrice: String?
    let completedAt: Date

    init(
        transactionID: UInt64,
        tier: TipTier,
        displayPrice: String?,
        completedAt: Date = Date()
    ) {
        self.transactionID = transactionID
        self.tier = tier
        self.displayPrice = displayPrice
        self.completedAt = completedAt
    }
}

enum TipPaymentState: Equatable {
    case idle
    case purchasing(TipTier)
    case pending(TipTier)
    case succeeded(CompletedTip)
    case cancelled
    case failed(String)
    case unknown(String)
}

enum TipTransactionSource: String {
    case purchaseResult = "purchase_result"
    case transactionUpdates = "transaction_updates"
    case coldStartUnfinished = "cold_start_unfinished"
    case foregroundUnfinished = "foreground_unfinished"
    case postErrorRecovery = "post_error_recovery"
}

/// 持久化已确认的交易 ID 与待展示的感谢队列，确保冷启动、异常退出与重复投递都不会漏弹或重弹。
struct TipJarLedger {
    private struct Snapshot: Codable {
        var processedTransactionIDs: [UInt64]
        var pendingThankYouTips: [CompletedTip]
    }

    static let defaultStorageKey = "com.cell.xatuapp.tipjar.ledger.v1"
    static let defaultMaxProcessedIDs = 200

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxProcessedIDs: Int

    private(set) var processedTransactionOrder: [UInt64] = []
    private(set) var processedTransactionSet: Set<UInt64> = []
    private(set) var pendingThankYouTips: [CompletedTip] = []

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = TipJarLedger.defaultStorageKey,
        maxProcessedIDs: Int = TipJarLedger.defaultMaxProcessedIDs
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.maxProcessedIDs = max(1, maxProcessedIDs)
        load()
    }

    func hasProcessed(_ transactionID: UInt64) -> Bool {
        processedTransactionSet.contains(transactionID)
    }

    /// 若交易尚未处理，则原子记录已处理 ID 并将感谢条目加入待展示队列后立即落盘。
    /// 返回 `true` 表示本次为首次处理，`false` 表示重复交易。
    @discardableResult
    mutating func recordCompletedTip(_ tip: CompletedTip) -> Bool {
        guard !processedTransactionSet.contains(tip.transactionID) else {
            return false
        }

        processedTransactionSet.insert(tip.transactionID)
        processedTransactionOrder.append(tip.transactionID)
        if processedTransactionOrder.count > maxProcessedIDs {
            let overflow = processedTransactionOrder.count - maxProcessedIDs
            let evicted = processedTransactionOrder.prefix(overflow)
            processedTransactionOrder.removeFirst(overflow)
            for id in evicted {
                processedTransactionSet.remove(id)
            }
        }

        if !pendingThankYouTips.contains(where: { $0.transactionID == tip.transactionID }) {
            pendingThankYouTips.append(tip)
        }

        save()
        return true
    }

    /// 标记对应感谢提示已向用户展示并从持久化队列移除。
    @discardableResult
    mutating func acknowledgeThankYou(transactionID: UInt64) -> Bool {
        let originalCount = pendingThankYouTips.count
        pendingThankYouTips.removeAll { $0.transactionID == transactionID }
        guard pendingThankYouTips.count != originalCount else { return false }
        save()
        return true
    }

    private mutating func load() {
        guard let data = defaults.data(forKey: storageKey),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return
        }
        processedTransactionOrder = snapshot.processedTransactionIDs
        processedTransactionSet = Set(snapshot.processedTransactionIDs)
        pendingThankYouTips = snapshot.pendingThankYouTips
    }

    private func save() {
        let snapshot = Snapshot(
            processedTransactionIDs: processedTransactionOrder,
            pendingThankYouTips: pendingThankYouTips
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

/// 将 StoreKit 购买异常区分为用户取消、明确失败与结果暂未确认（需提示核对账单、避免重复支付）。
enum TipPurchaseErrorClassifier {
    enum Classification: Equatable {
        case cancelled
        case failed(message: String, reason: String)
        case unknown(message: String, reason: String)
    }

    static let unknownStatusGuidance =
        "暂无法确认本次赞助状态。如果你已完成扣款，请稍候或重新打开 App，并先在 Apple 购买记录或支付账单中核实，请勿重复支付。"
    static let networkUnknownGuidance =
        "网络连接异常，暂无法确认本次赞助是否成功。如已扣款，请稍候或重新打开 App，并先在 Apple 购买记录或支付账单中核实，请勿重复支付。"

    static func classify(_ error: Error) -> Classification {
        if error is CancellationError {
            return .cancelled
        }

        if let storeKitError = error as? StoreKitError {
            switch storeKitError {
            case .userCancelled:
                return .cancelled
            case .notAvailableInStorefront:
                return .failed(
                    message: "当前 App Store 地区暂不支持该赞助项目。",
                    reason: "StoreKitError.notAvailableInStorefront"
                )
            case .notEntitled:
                return .failed(
                    message: "当前 Apple 账户暂无法完成此项赞助。",
                    reason: "StoreKitError.notEntitled"
                )
            case .unsupported:
                return .failed(
                    message: "当前系统环境暂不支持此项应用内购买。",
                    reason: "StoreKitError.unsupported"
                )
            case .invalidPresentationContext:
                return .failed(
                    message: "暂时无法弹出支付确认界面，请稍后再试。",
                    reason: "StoreKitError.invalidPresentationContext"
                )
            case .networkError(let urlError):
                return .unknown(
                    message: networkUnknownGuidance,
                    reason: "StoreKitError.networkError(code=\(urlError.code.rawValue))"
                )
            case .systemError(let underlying):
                if isCancelledNSError(underlying) {
                    return .cancelled
                }
                let nsError = underlying as NSError
                if nsError.domain == NSURLErrorDomain {
                    return .unknown(
                        message: networkUnknownGuidance,
                        reason: "StoreKitError.systemError(URLError.\(nsError.code))"
                    )
                }
                return .unknown(
                    message: unknownStatusGuidance,
                    reason: "StoreKitError.systemError(\(nsError.domain):\(nsError.code))"
                )
            case .unknown:
                return .unknown(
                    message: unknownStatusGuidance,
                    reason: "StoreKitError.unknown"
                )
            @unknown default:
                return .unknown(
                    message: unknownStatusGuidance,
                    reason: "StoreKitError.other(\(String(describing: storeKitError)))"
                )
            }
        }

        if let purchaseError = error as? Product.PurchaseError {
            switch purchaseError {
            case .purchaseNotAllowed:
                return .failed(
                    message: "当前设备或账户已限制应用内购买，无法完成赞助。",
                    reason: "Product.PurchaseError.purchaseNotAllowed"
                )
            case .productUnavailable:
                return .failed(
                    message: "该赞助档位当前暂不可用，请稍后再试。",
                    reason: "Product.PurchaseError.productUnavailable"
                )
            case .invalidQuantity,
                 .ineligibleForOffer,
                 .invalidOfferIdentifier,
                 .invalidOfferPrice,
                 .invalidOfferSignature,
                 .missingOfferParameters,
                 .paymentMethodBindingConfigurationRequired:
                return .failed(
                    message: "暂时无法发起赞助，请稍后再试。",
                    reason: "Product.PurchaseError.\(String(describing: purchaseError))"
                )
            @unknown default:
                return .unknown(
                    message: unknownStatusGuidance,
                    reason: "Product.PurchaseError.other(\(String(describing: purchaseError)))"
                )
            }
        }

        if isCancelledNSError(error) {
            return .cancelled
        }

        if let urlError = error as? URLError {
            return .unknown(
                message: networkUnknownGuidance,
                reason: "URLError(code=\(urlError.code.rawValue))"
            )
        }

        let nsError = error as NSError
        return .unknown(
            message: unknownStatusGuidance,
            reason: "\(nsError.domain):\(nsError.code)"
        )
    }

    private static func isCancelledNSError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
            return true
        }
        // SKErrorDomain.paymentCancelled == 2
        if nsError.domain == "SKErrorDomain" && nsError.code == 2 {
            return true
        }
        return false
    }
}

@MainActor
final class TipJarService: ObservableObject {
    static let shared = TipJarService()

    private static let logger = Logger(subsystem: "com.cell.xatuapp", category: "TipJar")

    @Published private(set) var products: [TipTier: Product] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var paymentState: TipPaymentState = .idle
    @Published private(set) var loadErrorMessage: String?
    @Published var alertMessage: String?
    @Published private(set) var latestCompletedTip: CompletedTip?

    var purchasingTier: TipTier? {
        if case .purchasing(let tier) = paymentState {
            return tier
        }
        return nil
    }

    private var ledger: TipJarLedger
    private var updatesTask: Task<Void, Never>?
    private var unfinishedCheckTask: Task<Int, Never>?
    private var finishingTransactionIDs: Set<UInt64> = []
    private var confirmedSequence: UInt64 = 0

    init(ledger: TipJarLedger = TipJarLedger()) {
        self.ledger = ledger
        self.latestCompletedTip = ledger.pendingThankYouTips.first
    }

    func startObservingTransactions() {
        guard updatesTask == nil else { return }
        Self.logger.info("Starting StoreKit transaction observation")

        // 先启动运行时交易更新监听，避免漏接冷启动期间到达的新交易。
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self else { return }
                await self.handleVerificationResult(result, source: .transactionUpdates)
            }
        }

        // 冷启动补查未完成交易，统一走交易确认逻辑而非静默 finish。
        Task { [weak self] in
            guard let self else { return }
            _ = await self.checkUnfinishedTransactions(source: .coldStartUnfinished)
        }
    }

    /// App 返回前台或支付状态未明时主动补查未完成交易，返回本次新确认的赞助笔数。
    @discardableResult
    func checkUnfinishedTransactions(source: TipTransactionSource = .foregroundUnfinished) async -> Int {
        if let existingTask = unfinishedCheckTask {
            // 若是出错后的立即恢复检查，等待前一次检查结束后再执行一次最新扫描，避免错过刚刚落地的交易。
            _ = await existingTask.value
            guard source == .postErrorRecovery else { return 0 }
        }

        let task = Task<Int, Never> { [weak self] in
            guard let self else { return 0 }
            var newlyConfirmedCount = 0
            for await result in StoreKit.Transaction.unfinished {
                let confirmed = await self.handleVerificationResult(result, source: source)
                if confirmed {
                    newlyConfirmedCount += 1
                }
            }
            if newlyConfirmedCount > 0 {
                Self.logger.info(
                    "Recovered \(newlyConfirmedCount, privacy: .public) unfinished tip transaction(s) via \(source.rawValue, privacy: .public)"
                )
            }
            return newlyConfirmedCount
        }

        unfinishedCheckTask = task
        let count = await task.value
        if unfinishedCheckTask == task {
            unfinishedCheckTask = nil
        }
        return count
    }

    func acknowledgeCompletedTip(_ transactionID: UInt64) {
        if ledger.acknowledgeThankYou(transactionID: transactionID) {
            Self.logger.info("Acknowledged thank-you UI for transaction \(transactionID, privacy: .public)")
        }
        latestCompletedTip = ledger.pendingThankYouTips.first
    }

    func clearAlert() {
        alertMessage = nil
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
                Self.logger.error("StoreKit returned 0 tip products")
            }
        } catch {
            loadErrorMessage = "加载赞助档位失败，请检查网络后重试。"
            let nsError = error as NSError
            Self.logger.error(
                "Failed to load tip products: \(nsError.domain, privacy: .public)(\(nsError.code, privacy: .public)) \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    func purchase(_ tier: TipTier) async {
        guard purchasingTier == nil else { return }

        if products[tier] == nil {
            await loadProducts(force: true)
        }
        guard let product = products[tier] else {
            let message = "暂未获取到该赞助档位，请稍后重试。"
            paymentState = .failed(message)
            alertMessage = message
            return
        }

        alertMessage = nil
        paymentState = .purchasing(tier)
        let sequenceBeforePurchase = confirmedSequence
        Self.logger.info("Starting tip purchase for product \(product.id, privacy: .public)")

        defer {
            if case .purchasing(tier) = paymentState {
                paymentState = .idle
            }
        }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    _ = await processVerifiedTransaction(
                        transactionID: transaction.id,
                        productID: transaction.productID,
                        displayPrice: product.displayPrice,
                        source: .purchaseResult
                    ) {
                        await transaction.finish()
                    }
                case .unverified(let transaction, let verificationError):
                    Self.logger.error(
                        "Unverified purchase result for tx \(transaction.id, privacy: .public) product \(transaction.productID, privacy: .public): \(String(describing: verificationError), privacy: .public)"
                    )
                    let message = "暂无法验证本次赞助凭证。如已扣款，请先在 Apple 购买记录或支付账单中核实，请勿重复支付。"
                    paymentState = .unknown(message)
                    alertMessage = message
                }
            case .userCancelled:
                Self.logger.info("User cancelled tip purchase for product \(product.id, privacy: .public)")
                paymentState = .cancelled
            case .pending:
                Self.logger.info("Tip purchase is pending external confirmation for product \(product.id, privacy: .public)")
                if confirmedSequence == sequenceBeforePurchase {
                    let message = "赞助请求正在等待确认，通过后会自动生效，请勿重复支付。"
                    paymentState = .pending(tier)
                    alertMessage = message
                }
            @unknown default:
                Self.logger.warning("Unknown StoreKit purchase result for product \(product.id, privacy: .public)")
                _ = await checkUnfinishedTransactions(source: .postErrorRecovery)
                if confirmedSequence == sequenceBeforePurchase {
                    paymentState = .unknown(TipPurchaseErrorClassifier.unknownStatusGuidance)
                    alertMessage = TipPurchaseErrorClassifier.unknownStatusGuidance
                }
            }
        } catch {
            let classification = TipPurchaseErrorClassifier.classify(error)
            switch classification {
            case .cancelled:
                Self.logger.info("Tip purchase cancelled for product \(product.id, privacy: .public)")
                if confirmedSequence == sequenceBeforePurchase {
                    paymentState = .cancelled
                }
            case .failed(let message, let reason):
                Self.logger.error(
                    "Tip purchase failed for product \(product.id, privacy: .public): \(reason, privacy: .public) | \(error.localizedDescription, privacy: .public)"
                )
                if confirmedSequence == sequenceBeforePurchase {
                    paymentState = .failed(message)
                    alertMessage = message
                }
            case .unknown(let message, let reason):
                Self.logger.error(
                    "Tip purchase ended with unknown status for product \(product.id, privacy: .public): \(reason, privacy: .public) | \(error.localizedDescription, privacy: .public)"
                )
                // 扣款可能已在外部渠道完成（如八达通/银行验证），先补查未完成交易，若已落地则直接按成功处理。
                _ = await checkUnfinishedTransactions(source: .postErrorRecovery)
                if confirmedSequence == sequenceBeforePurchase {
                    paymentState = .unknown(message)
                    alertMessage = message
                }
            }
        }
    }

    @discardableResult
    private func handleVerificationResult(
        _ result: VerificationResult<StoreKit.Transaction>,
        source: TipTransactionSource
    ) async -> Bool {
        switch result {
        case .verified(let transaction):
            let displayPrice = TipTier(productID: transaction.productID).flatMap { products[$0]?.displayPrice }
            return await processVerifiedTransaction(
                transactionID: transaction.id,
                productID: transaction.productID,
                displayPrice: displayPrice,
                source: source
            ) {
                await transaction.finish()
            }
        case .unverified(let transaction, let verificationError):
            guard TipTier(productID: transaction.productID) != nil else { return false }
            Self.logger.error(
                "Ignored unverified transaction \(transaction.id, privacy: .public) from \(source.rawValue, privacy: .public): \(String(describing: verificationError), privacy: .public)"
            )
            return false
        }
    }

    /// 统一的已验证交易处理入口：先校验与去重、持久化业务状态并清除旧错误提示，最后再调用 StoreKit finish()。
    /// 返回 `true` 表示本次为首次确认的赞助交易。
    @discardableResult
    func processVerifiedTransaction(
        transactionID: UInt64,
        productID: String,
        displayPrice: String?,
        source: TipTransactionSource,
        finishTransaction: @escaping () async -> Void
    ) async -> Bool {
        guard let tier = TipTier(productID: productID) else {
            return false
        }

        let completedTip = CompletedTip(
            transactionID: transactionID,
            tier: tier,
            displayPrice: displayPrice
        )

        let isNewTransaction = ledger.recordCompletedTip(completedTip)
        if isNewTransaction {
            confirmedSequence &+= 1
            // 交易已确认成功，清除此前可能残留的 pending/unknown/failed 弹窗提示。
            alertMessage = nil
            paymentState = .succeeded(completedTip)
            latestCompletedTip = ledger.pendingThankYouTips.first
            Self.logger.info(
                "Confirmed tip transaction \(transactionID, privacy: .public) (\(productID, privacy: .public)) via \(source.rawValue, privacy: .public)"
            )
        } else {
            Self.logger.info(
                "Duplicate tip transaction \(transactionID, privacy: .public) via \(source.rawValue, privacy: .public); ensuring StoreKit finish"
            )
        }

        // 业务状态与待展示感谢均已落盘后，再通知 StoreKit 结束交易；同时避免同一笔交易并发重复 finish。
        guard finishingTransactionIDs.insert(transactionID).inserted else {
            return isNewTransaction
        }
        defer {
            finishingTransactionIDs.remove(transactionID)
        }

        await finishTransaction()
        Self.logger.info("Finished StoreKit transaction \(transactionID, privacy: .public)")
        return isNewTransaction
    }
}
