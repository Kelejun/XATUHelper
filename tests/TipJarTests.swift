import Foundation
import StoreKit

// Run with swiftc XatuHelper/Services/TipJarService.swift tests/TipJarTests.swift -o /tmp/tipjar-tests
@main
struct TipJarTests {
    static func main() async {
        var count = 0
        func check(_ condition: Bool, _ name: String) {
            precondition(condition, "FAILED: \(name)")
            count += 1
        }

        let suiteName = "com.cell.xatuapp.tests.tipjar.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 0. TipTier product catalog includes water first and maps product IDs accurately
        do {
            check(TipTier.allCases.first == .water, "water tier appears first")
            check(TipTier.water.productID == "com.cell.xatuapp.tip.water", "water productID matches convention")
            check(TipTier.water.displayLabel == "一瓶水💧", "water displayLabel matches expected")
            check(TipTier(productID: "com.cell.xatuapp.tip.water") == .water, "water productID resolves to .water")
            check(TipTier.allProductIDs.contains("com.cell.xatuapp.tip.water"), "allProductIDs includes water")
        }

        // 1. Ledger persistence, dedup, queue ordering & acknowledgement across restarts
        do {
            var ledger = TipJarLedger(defaults: defaults, storageKey: "ledger.basic", maxProcessedIDs: 3)
            let tip1 = CompletedTip(transactionID: 1001, tier: .snack, displayPrice: "¥6")
            let tip2 = CompletedTip(transactionID: 1002, tier: .coffee, displayPrice: "¥30")

            check(ledger.recordCompletedTip(tip1), "first record succeeds")
            check(!ledger.recordCompletedTip(tip1), "duplicate transaction rejected")
            check(ledger.recordCompletedTip(tip2), "second distinct record succeeds")
            check(ledger.pendingThankYouTips.map(\.transactionID) == [1001, 1002], "pending thank-you preserves order")

            // Reload from disk to simulate cold restart
            var reloaded = TipJarLedger(defaults: defaults, storageKey: "ledger.basic", maxProcessedIDs: 3)
            check(reloaded.hasProcessed(1001) && reloaded.hasProcessed(1002), "processed IDs persist across restart")
            check(reloaded.pendingThankYouTips.map(\.transactionID) == [1001, 1002], "pending thank-you persists across restart")

            check(reloaded.acknowledgeThankYou(transactionID: 1001), "acknowledge removes first item")
            check(!reloaded.acknowledgeThankYou(transactionID: 1001), "second acknowledge is no-op")

            let afterAck = TipJarLedger(defaults: defaults, storageKey: "ledger.basic", maxProcessedIDs: 3)
            check(afterAck.pendingThankYouTips.map(\.transactionID) == [1002], "acknowledgement persists")
            check(afterAck.hasProcessed(1001), "acknowledged tx remains in processed set")

            // Eviction cap keeps latest maxProcessedIDs
            var capped = afterAck
            check(capped.recordCompletedTip(CompletedTip(transactionID: 1003, tier: .milktea, displayPrice: nil)), "record 3rd")
            check(capped.recordCompletedTip(CompletedTip(transactionID: 1004, tier: .feast, displayPrice: nil)), "record 4th evicts oldest")
            check(!capped.hasProcessed(1001), "oldest ID evicted when exceeding cap")
            check(capped.hasProcessed(1002) && capped.hasProcessed(1003) && capped.hasProcessed(1004), "newest IDs retained")
        }

        // 2. Service unified transaction pipeline: persist before finish, clear stale alert, dedup duplicate & concurrent delivery
        await verifyServiceFlows(defaults: defaults, check: check)

        // 3. Error classification: cancelled vs definite failure vs unknown (do not mislead user to repay)
        do {
            check(TipPurchaseErrorClassifier.classify(StoreKitError.userCancelled) == .cancelled, "StoreKitError.userCancelled")
            check(TipPurchaseErrorClassifier.classify(CancellationError()) == .cancelled, "CancellationError")
            check(
                TipPurchaseErrorClassifier.classify(NSError(domain: "SKErrorDomain", code: 2)) == .cancelled,
                "SKErrorDomain paymentCancelled"
            )

            if case .failed = TipPurchaseErrorClassifier.classify(StoreKitError.notAvailableInStorefront) {
                check(true, "notAvailableInStorefront is definite failure")
            } else {
                check(false, "notAvailableInStorefront should be failed")
            }

            if case .failed = TipPurchaseErrorClassifier.classify(Product.PurchaseError.purchaseNotAllowed) {
                check(true, "purchaseNotAllowed is definite failure")
            } else {
                check(false, "purchaseNotAllowed should be failed")
            }

            if case .unknown(let msg, _) = TipPurchaseErrorClassifier.classify(StoreKitError.networkError(URLError(.timedOut))) {
                check(msg.contains("请勿重复支付"), "networkError warns not to double pay")
            } else {
                check(false, "networkError should be unknown")
            }

            if case .unknown(let msg, _) = TipPurchaseErrorClassifier.classify(StoreKitError.unknown) {
                check(msg.contains("请勿重复支付"), "StoreKitError.unknown warns not to double pay")
            } else {
                check(false, "StoreKitError.unknown should be unknown")
            }

            if case .unknown(let msg, _) = TipPurchaseErrorClassifier.classify(StoreKitError.systemError(NSError(domain: "ASDErrorDomain", code: 500))) {
                check(msg.contains("请勿重复支付"), "systemError warns not to double pay")
            } else {
                check(false, "systemError should be unknown")
            }
        }

        print("TipJarTests passed (\(count) checks)")
    }

    @MainActor
    private static func verifyServiceFlows(
        defaults: UserDefaults,
        check: (Bool, String) -> Void
    ) async {
        let storageKey = "ledger.service.async"
        let service = TipJarService(ledger: TipJarLedger(defaults: defaults, storageKey: storageKey))
        service.alertMessage = "暂无法确认本次赞助状态"

        var finishCount = 0
        var persistedBeforeFinish = false
        var alertClearedBeforeFinish = false

        let firstConfirmed = await service.processVerifiedTransaction(
            transactionID: 3001,
            productID: TipTier.coffee.productID,
            displayPrice: "¥30",
            source: .transactionUpdates
        ) {
            let diskLedger = TipJarLedger(defaults: defaults, storageKey: storageKey)
            persistedBeforeFinish = diskLedger.hasProcessed(3001)
                && diskLedger.pendingThankYouTips.first?.transactionID == 3001
            alertClearedBeforeFinish = (service.alertMessage == nil)
            finishCount += 1
        }

        check(firstConfirmed, "first delivery confirms transaction")
        check(persistedBeforeFinish, "ledger persisted before transaction.finish()")
        check(alertClearedBeforeFinish, "stale alert cleared before transaction.finish()")
        check(finishCount == 1, "finish called once")
        check(service.latestCompletedTip?.transactionID == 3001, "latestCompletedTip populated")
        if case .succeeded(let tip) = service.paymentState {
            check(tip.transactionID == 3001 && tip.tier == .coffee, "paymentState becomes succeeded")
        } else {
            check(false, "paymentState should be succeeded")
        }

        // Simulate crash before finish: a new service instance loads persisted ledger and receives same unfinished tx again
        let restarted = TipJarService(ledger: TipJarLedger(defaults: defaults, storageKey: storageKey))
        check(restarted.latestCompletedTip?.transactionID == 3001, "restarted service restores pending thank-you")

        var duplicateFinishCount = 0
        let duplicateConfirmed = await restarted.processVerifiedTransaction(
            transactionID: 3001,
            productID: TipTier.coffee.productID,
            displayPrice: "¥30",
            source: .foregroundUnfinished
        ) {
            duplicateFinishCount += 1
        }

        check(!duplicateConfirmed, "re-delivered transaction does not re-trigger celebration")
        check(duplicateFinishCount == 1, "re-delivered already-recorded transaction still calls finish() to clear StoreKit")

        restarted.acknowledgeCompletedTip(3001)
        check(restarted.latestCompletedTip == nil, "acknowledging clears latestCompletedTip")

        // Concurrent delivery of the same transaction while finish() is in flight: only one confirm and one finish()
        var concurrentFinishCount = 0
        var resumeFinish: CheckedContinuation<Void, Never>?
        let firstConcurrent = Task { @MainActor in
            await restarted.processVerifiedTransaction(
                transactionID: 4001,
                productID: TipTier.feast.productID,
                displayPrice: "¥50",
                source: .purchaseResult
            ) {
                concurrentFinishCount += 1
                await withCheckedContinuation { continuation in
                    resumeFinish = continuation
                }
            }
        }
        // Yield so firstConcurrent suspends inside finishTransaction()
        await Task.yield()
        await Task.yield()
        let secondConfirmed = await restarted.processVerifiedTransaction(
            transactionID: 4001,
            productID: TipTier.feast.productID,
            displayPrice: "¥50",
            source: .transactionUpdates
        ) {
            concurrentFinishCount += 1
        }
        resumeFinish?.resume()
        let firstConcurrentConfirmed = await firstConcurrent.value
        check(firstConcurrentConfirmed && !secondConfirmed, "concurrent delivery confirms exactly once")
        check(concurrentFinishCount == 1, "concurrent delivery does not call finish() twice simultaneously")

        // Unknown product ID is ignored and never finished
        var unknownFinishCount = 0
        let unknownConfirmed = await restarted.processVerifiedTransaction(
            transactionID: 9999,
            productID: "com.other.product",
            displayPrice: nil,
            source: .transactionUpdates
        ) {
            unknownFinishCount += 1
        }
        check(!unknownConfirmed && unknownFinishCount == 0, "unrelated product ID ignored")
    }
}
