import StoreKit
import SwiftUI

struct SupportView: View {
    @ObservedObject private var tipJar = TipJarService.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .pink, secondaryColor: .orange, height: 220)

            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        Color(red: 1.0, green: 0.40, blue: 0.58),
                                        Color(red: 0.95, green: 0.18, blue: 0.42)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 64, height: 64)
                            .background {
                                RoundedRectangle(cornerRadius: XRadius.card, style: .continuous)
                                    .fill(Color.pink.opacity(colorScheme == .dark ? 0.20 : 0.11).gradient)
                            }
                            .accessibilityHidden(true)

                        Text("感谢喜欢 XATune")
                            .font(.title3.weight(.bold))

                        Text("XATune 是个用爱发电的非官方个人项目，承诺不添加广告，也不设会员专属功能。除了业余时间与精力，维护与运营也投入了不少经济成本。\n\n如果它帮到了你的校园生活，欢迎随心给开发者回回血；赞助纯属自愿，不影响任何功能与体验。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .xCard(tint: .pink, tintStrength: 0.12)

                    VStack(alignment: .leading, spacing: 10) {
                        XCardHeader(systemName: "gift.fill", tint: .pink, title: "选择一份心意", showsChevron: false)

                        VStack(spacing: 0) {
                            let tiers = Array(TipTier.allCases)
                            ForEach(Array(tiers.enumerated()), id: \.element.id) { index, tier in
                                TipTierRow(
                                    tier: tier,
                                    product: tipJar.products[tier],
                                    isLoadingProducts: tipJar.isLoading,
                                    isPurchasingThis: tipJar.purchasingTier == tier,
                                    isAnyPurchasing: tipJar.purchasingTier != nil
                                ) {
                                    Task { await tipJar.purchase(tier) }
                                }

                                if index < tiers.count - 1 {
                                    Divider()
                                }
                            }
                        }

                        if let error = tipJar.loadErrorMessage, tipJar.products.isEmpty {
                            Divider()
                            VStack(alignment: .leading, spacing: 10) {
                                Text(error)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Button("重新加载") {
                                    Task { await tipJar.loadProducts(force: true) }
                                }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.pink)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(20)
                    .xCard()

                    Text("通过 Apple App Store 安全结算，感谢每一位支持者。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("赞助支持")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await tipJar.loadProducts()
        }
        .alert("赞助提示", isPresented: Binding(
            get: { tipJar.alertMessage != nil },
            set: { if !$0 { tipJar.clearAlert() } }
        )) {
            Button("好", role: .cancel) { tipJar.clearAlert() }
        } message: {
            Text(tipJar.alertMessage ?? "")
        }
    }
}

private struct TipTierRow: View {
    let tier: TipTier
    let product: Product?
    let isLoadingProducts: Bool
    let isPurchasingThis: Bool
    let isAnyPurchasing: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title2) private var badgeSize = 44

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(tier.emoji)
                    .font(.system(size: 24))
                    .frame(width: badgeSize, height: badgeSize)
                    .background {
                        RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                            .fill(tier.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.12))
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(tier.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(tier.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                priceBadge
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isAnyPurchasing || (product == nil && isLoadingProducts))
        .accessibilityLabel("\(tier.title)，\(product?.displayPrice ?? "加载价格中")")
    }

    @ViewBuilder
    private var priceBadge: some View {
        if isPurchasingThis {
            ProgressView()
                .controlSize(.small)
                .frame(minWidth: 68, minHeight: 30)
        } else if let product {
            Text(product.displayPrice)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .frame(minWidth: 68)
                .background(Color.pink.gradient, in: Capsule())
        } else if isLoadingProducts {
            ProgressView()
                .controlSize(.small)
                .frame(minWidth: 68, minHeight: 30)
        } else {
            Text("重试")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.secondary.opacity(0.14), in: Capsule())
        }
    }
}

#Preview("赞助支持") {
    NavigationStack {
        SupportView()
    }
}
