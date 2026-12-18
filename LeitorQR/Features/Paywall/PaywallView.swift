import StoreKit
import SwiftUI
import UIKit

/// 付费墙 —— **只卖一次性买断**（无订阅、无试用），参考高转化大图 + 居中标题 + 单按钮布局，
/// 视觉严格统一于黑白曜石 / 陶瓷白高级金属风格。
struct PaywallView: View {

    var showsCloseButton: Bool = true
    var triggerReason: PaywallTriggerManager.TriggerReason? = nil
    /// 从引导页进入时透传用户选中的核心场景。
    var selectedGoalTitle: String? = nil
    /// 嵌在别的页面里（首次启动引导）时由外面处理关闭；参数 = 是否刚买完。
    /// nil = 作为 fullScreenCover 呈现，走 PaywallTriggerManager + dismiss。
    var onClose: ((_ purchased: Bool) -> Void)? = nil

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Plan {
        case lifetime
        case weekly
    }

    @State private var heroPage = 0
    @State private var selectedPlan: Plan = .lifetime
    @State private var isRestoring = false
    @State private var presentedLegalDoc: LegalDocumentType? = nil
    @State private var showOfferCodeSheet = false
    @State private var isRetryingProducts = false
    @State private var showUnavailable = false
    @State private var appeared = false

    private var isDark: Bool { colorScheme == .dark }
    private var canvasColor: Color { MonochromePalette.canvas(colorScheme) }
    private var primaryInk: Color { MonochromePalette.primaryText(colorScheme) }
    private var secondaryInk: Color { MonochromePalette.secondaryText(colorScheme) }
    private var tertiaryInk: Color { MonochromePalette.tertiaryText(colorScheme) }

    /// DEBUG 下 `LEITORQR_HIDE_PRICE=1` 时不出价格。
    private var isPriceHidden: Bool {
        #if DEBUG
        return DebugLaunchOptions.hidePrice
        #else
        return false
        #endif
    }

    private var lifetimePrice: String? {
        if isPriceHidden { return nil }
        return subscriptions.product(id: SubscriptionManager.lifetimeProductID)?.displayPrice
    }

    /// 周订阅动态读取：上架了就有值，没上架返回 nil，付费墙自动只显示终身买断。
    private var weeklyPrice: String? {
        if isPriceHidden { return nil }
        return subscriptions.product(id: SubscriptionManager.weeklyProductID)?.displayPrice
    }

    private var hasWeeklyOption: Bool { weeklyPrice != nil }

    private var effectivePlan: Plan {
        hasWeeklyOption ? selectedPlan : .lifetime
    }

    private var selectedProductID: String {
        effectivePlan == .weekly
            ? SubscriptionManager.weeklyProductID
            : SubscriptionManager.lifetimeProductID
    }

    /// 商品没加载出来时不显示虚构的兜底价（Guideline 3.1）。
    private var priceNote: String {
        guard let price = lifetimePrice else { return L10n.Paywall.priceNotePending }
        return String(format: L10n.Paywall.priceNoteLifetime, price)
    }

    private var isPurchasing: Bool { subscriptions.purchaseState == .purchasing }
    private var showsUnlocked: Bool {
        subscriptions.isPremium && subscriptions.purchaseState != .success
    }

    var body: some View {
        GeometryReader { geo in
            let heroHeight = max(320, min(geo.size.height * 0.56, 520))

            VStack(spacing: 0) {
                // 1. 顶部全幅双页视觉轮播（延伸到状态栏，右上角悬浮关闭按钮）
                heroCarousel(height: heroHeight)

                // 2. 两点分页指示器（对齐参考图）
                HStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { idx in
                        Circle()
                            .fill(heroPage == idx ? primaryInk : primaryInk.opacity(0.22))
                            .frame(width: 7.5, height: 7.5)
                            .animation(.easeInOut(duration: 0.2), value: heroPage)
                    }
                }
                .padding(.top, 14)
                .padding(.bottom, 16)

                // 3. 居中高冲击力大标题 + 价格/买断说明
                VStack(spacing: 10) {
                    if let goal = selectedGoalTitle, !goal.isEmpty, !showsUnlocked {
                        Text("已为「\(goal)」定制")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(MonochromePalette.invertedFg(colorScheme))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4)
                            .background(MonochromePalette.invertedBg(colorScheme), in: Capsule())
                    }

                    Text(showsUnlocked ? L10n.Paywall.unlockedTitle : heroTitle)
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .tracking(-0.4)
                        .foregroundStyle(primaryInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 26)

                    pricingHeadline
                        .padding(.horizontal, 28)
                }

                Spacer(minLength: 12)

                // 4. 宽幅圆角主按钮（黑白金属流光）
                actionButton
                    .padding(.horizontal, 22)

                // 5. 简洁状态提示（错误 / 加载 / 购买中）
                if showUnavailable || isFailedPurchase || subscriptions.purchaseState == .pending {
                    statusMessage
                        .padding(.top, 8)
                        .padding(.horizontal, 24)
                }

                // 6. 法律链接 + 恢复购买 + 兑换码
                linksRow
                    .padding(.top, 16)

                // 7. 底部极简说明小字（明确一次性买断、无自动续费）
                footnoteBullets
                    .padding(.top, 10)
                    .padding(.bottom, max(geo.safeAreaInsets.bottom, 12))
                    .padding(.horizontal, 24)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background { canvasColor.ignoresSafeArea() }
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarHidden(true)
        .animation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion), value: showsUnlocked)
        .sensoryFeedback(.success, trigger: showsUnlocked) { old, new in !old && new }
        .sensoryFeedback(.success, trigger: subscriptions.purchaseState) { _, new in new == .success }
        .onAppear {
            guard !appeared else { return }
            withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
                appeared = true
            }
        }
        .task {
            if !subscriptions.hasLoadedProduct {
                await subscriptions.refresh()
            }
        }
        .onChange(of: subscriptions.purchaseState) { _, state in
            if state == .success { close(purchased: true) }
        }
        .sheet(item: $presentedLegalDoc) { doc in
            NavigationStack {
                LegalDocumentView(type: doc, isModal: true)
            }
        }
        .offerCodeRedemption(isPresented: $showOfferCodeSheet)
    }

    // MARK: - 顶部全幅双页视觉区

    private func heroCarousel(height: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            TabView(selection: $heroPage) {
                // Slide 1：高冲击宣传主视觉（从工作室定制进入时叠加用户自己的码预览）
                heroSlidePrimary
                    .tag(0)

                // Slide 2：真实生成的高级暗黑社交/条码卡片扇面
                heroSlideTemplates
                    .tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: height)
            .background(Color(hex: 0x070709))
            .clipped()
            .overlay(alignment: .bottom) {
                // 极薄的底部柔化过渡到下方画布色
                LinearGradient(
                    colors: [.clear, canvasColor.opacity(0.28)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 32)
                .allowsHitTesting(false)
            }

            // 右上角半透明圆形关闭按钮（避开状态栏安全区）
            if showsCloseButton {
                Button {
                    close(purchased: false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.46), in: Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7)
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 52)
                .padding(.trailing, 14)
                .accessibilityLabel(L10n.Common.close)
            }
        }
    }

    private var heroSlidePrimary: some View {
        ZStack {
            if let customPreview = PaywallTriggerManager.shared.pendingPreviewImage {
                if UIImage(named: "TemplateCardWaves") != nil {
                    Image("TemplateCardWaves")
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(hex: 0x070709)
                }
                Color.black.opacity(0.42)
                PaywallCustomCodeHero(image: customPreview, isRevealed: appeared, reduceMotion: reduceMotion)
                    .padding(.top, 44)
            } else if UIImage(named: "PaywallHeroPoster") != nil {
                Image("PaywallHeroPoster")
                    .resizable()
                    .scaledToFill()
            } else if UIImage(named: "OnboardingProPromo") != nil {
                Image("OnboardingProPromo")
                    .resizable()
                    .scaledToFill()
            } else {
                PaywallTemplateFan(isRevealed: appeared, reduceMotion: reduceMotion)
                    .padding(.top, 48)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var heroSlideTemplates: some View {
        ZStack {
            if UIImage(named: "PaywallHeroPoster2") != nil {
                Image("PaywallHeroPoster2")
                    .resizable()
                    .scaledToFill()
            } else if UIImage(named: "TemplateCardWaves") != nil {
                Image("TemplateCardWaves")
                    .resizable()
                    .scaledToFill()
                Color.black.opacity(0.32)
                VStack(spacing: 16) {
                    PaywallTemplateFan(isRevealed: true, reduceMotion: reduceMotion)
                        .frame(height: 230)
                        .padding(.top, 48)
                }
                .padding(.horizontal, 16)
            } else {
                LinearGradient(
                    colors: [Color(hex: 0x1A1A20), Color(hex: 0x070709)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func heroBenefitBadge(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .bold))
            Text(text)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
    }

    // MARK: - 标题与价格说明

    private var heroTitle: String {
        guard let triggerReason else { return L10n.Paywall.title }
        switch triggerReason {
        case .postAha:
            return L10n.Paywall.contextScanTitle
        case .usageLimit:
            return L10n.Paywall.contextLimitTitle
        case .featureGate:
            if PaywallTriggerManager.shared.pendingPreviewImage != nil {
                return L10n.Paywall.contextCustomDesignTitle
            }
            return L10n.Paywall.contextFeatureTitle
        case .onboarding:
            return L10n.Paywall.contextOnboardingTitle
        case .coldLaunch, .direct:
            return L10n.Paywall.title
        }
    }

    private var heroSubtitle: String {
        guard let triggerReason else { return L10n.Paywall.subtitle }
        switch triggerReason {
        case .postAha:
            return L10n.Paywall.contextScanSubtitle
        case .usageLimit:
            return L10n.Paywall.contextLimitSubtitle
        case .featureGate:
            if PaywallTriggerManager.shared.pendingPreviewImage != nil {
                return L10n.Paywall.contextCustomDesignSubtitle
            }
            return L10n.Paywall.contextFeatureSubtitle
        case .onboarding:
            return L10n.Paywall.contextOnboardingSubtitle
        case .coldLaunch, .direct:
            return L10n.Paywall.subtitle
        }
    }

    @ViewBuilder
    private var pricingHeadline: some View {
        if showsUnlocked {
            Text(subscriptions.snapshot.isLifetime ? L10n.Settings.cardLifetimeDetail : subscriptions.snapshot.statusText)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(secondaryInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        } else if let weekly = weeklyPrice, let lifetime = lifetimePrice {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    planOptionCard(
                        plan: .lifetime,
                        title: L10n.Paywall.planLifetime,
                        price: lifetime,
                        subtitle: "一次购买 · 永久有效",
                        badge: "最划算"
                    )
                    planOptionCard(
                        plan: .weekly,
                        title: L10n.Paywall.planWeekly,
                        price: "\(weekly) / 周",
                        subtitle: "按周自动续费",
                        badge: nil
                    )
                }

                Text(heroSubtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(tertiaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        } else {
            VStack(spacing: 4) {
                if let price = lifetimePrice {
                    (Text(L10n.Paywall.planLifetime)
                        .foregroundColor(secondaryInk)
                     + Text("  ")
                     + Text(price)
                        .fontWeight(.bold)
                        .foregroundColor(primaryInk))
                    .font(.system(size: 16.5, design: .rounded))
                    .multilineTextAlignment(.center)
                } else {
                    Text(priceNote)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .multilineTextAlignment(.center)
                }

                Text(heroSubtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(tertiaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
    }

    private func planOptionCard(
        plan: Plan,
        title: String,
        price: String,
        subtitle: String,
        badge: String?
    ) -> some View {
        let isSelected = effectivePlan == plan
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                selectedPlan = plan
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? primaryInk : secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Spacer(minLength: 0)

                    if let badge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(MonochromePalette.invertedFg(colorScheme))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(MonochromePalette.invertedBg(colorScheme), in: Capsule())
                    }
                }

                Text(price)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(tertiaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(isSelected
                    ? MonochromePalette.surface(colorScheme, active: true)
                    : MonochromePalette.surface(colorScheme, active: false))
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? primaryInk : MonochromePalette.stroke(colorScheme),
                    lineWidth: isSelected ? 1.5 : 0.75
                )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 主按钮（宽幅圆角矩形，高转化视觉重心）

    private var ctaTitle: String {
        if showsUnlocked { return L10n.Paywall.unlockedContinue }
        if effectivePlan == .weekly, let price = weeklyPrice {
            return "订阅 \(price) / 周"
        }
        return L10n.Paywall.ctaBuy
    }

    private var actionButton: some View {
        Button {
            if showsUnlocked {
                close(purchased: true)
                return
            }
            Task {
                let targetID = selectedProductID
                if subscriptions.product(id: targetID) == nil {
                    isRetryingProducts = true
                    await subscriptions.refresh()
                    isRetryingProducts = false
                }
                guard subscriptions.product(id: targetID) != nil else {
                    withAnimation(Theme.Motion.fade) { showUnavailable = true }
                    return
                }
                showUnavailable = false
                await subscriptions.purchase(id: targetID)
            }
        } label: {
            HStack(spacing: 8) {
                if isPurchasing || isRetryingProducts {
                    ProgressView()
                        .tint(MonochromePalette.ctaForeground(colorScheme))
                }
                Text(ctaTitle)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(MonochromePalette.ctaForeground(colorScheme))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                MonochromePalette.ctaBackground(colorScheme),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: Color.black.opacity(isDark ? 0.34 : 0.16), radius: 14, y: 6)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .allowsHitTesting(!isPurchasing && !isRetryingProducts)
        .sensoryFeedback(.impact(weight: .medium), trigger: isPurchasing) { _, new in new }
    }

    private var isFailedPurchase: Bool {
        if case .failed = subscriptions.purchaseState { return true }
        return false
    }

    private var statusMessage: some View {
        Group {
            if showUnavailable {
                Text(L10n.Subscription.unavailable)
                    .foregroundStyle(Theme.Palette.error)
            } else if isFailedPurchase {
                Text(L10n.Paywall.purchaseFailed)
                    .foregroundStyle(Theme.Palette.error)
            } else if subscriptions.purchaseState == .pending {
                Text(L10n.Paywall.purchasePending)
                    .foregroundStyle(secondaryInk)
            }
        }
        .font(.system(size: 12))
        .multilineTextAlignment(.center)
        .lineLimit(2)
    }

    // MARK: - 法律链接 + 恢复购买 + 底部一次性买断说明

    private var linksRow: some View {
        HStack(spacing: 14) {
            Button { presentedLegalDoc = .terms } label: {
                Text(L10n.Settings.terms)
            }
            Text("|")
                .foregroundStyle(tertiaryInk.opacity(0.6))
            Button { presentedLegalDoc = .privacy } label: {
                Text(L10n.Settings.privacy)
            }
            Text("|")
                .foregroundStyle(tertiaryInk.opacity(0.6))
            Button {
                isRestoring = true
                Task { @MainActor in
                    await subscriptions.restorePurchases()
                    isRestoring = false
                }
            } label: {
                if isRestoring {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(secondaryInk)
                } else {
                    Text(L10n.Settings.restore)
                }
            }
            .disabled(isRestoring)
            Text("|")
                .foregroundStyle(tertiaryInk.opacity(0.6))
            Button { showOfferCodeSheet = true } label: {
                Text(L10n.Paywall.redeemCode)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(secondaryInk)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .buttonStyle(.plain)
    }

    private var footnoteBullets: some View {
        VStack(alignment: .leading, spacing: 2.5) {
            if hasWeeklyOption {
                if effectivePlan == .weekly, let price = weeklyPrice {
                    Text("• 周订阅费用为 \(price)/周，确认购买时将从你的 Apple 账户扣款。")
                    Text("• 除非在当前订阅期结束前至少 24 小时取消，否则将自动续费。")
                    Text("• 可随时前往系统「设置 → Apple 账户 → 订阅」管理或取消。")
                    Text("• 更换设备后可使用同一 Apple 账户随时恢复。")
                } else {
                    Text("• 一次购买永久解锁全部高级扫码与制码功能，不会自动续费。")
                    Text("• 若选择周订阅，将在当前周期结束前 24 小时自动扣费，可随时取消。")
                    Text("• 确认购买时将从你的 Apple 账户扣款。")
                    Text("• 更换设备后可使用同一 Apple 账户随时恢复。")
                }
            } else {
                Text("• 一次购买永久解锁全部高级扫码与制码功能。")
                Text("• 确认购买时将从你的 Apple 账户扣款。")
                Text("• 本商品为一次性买断，不会自动续费。")
                Text("• 更换设备后可使用同一 Apple 账户随时恢复。")
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(tertiaryInk)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func close(purchased: Bool) {
        if let onClose {
            onClose(purchased)
            return
        }
        if purchased {
            PaywallTriggerManager.shared.dismissWithoutCooldown()
        } else {
            PaywallTriggerManager.shared.recordDismiss()
        }
        dismiss()
    }
}

// MARK: - 模板扇面

private struct PaywallTemplateFan: View {
    var isRevealed: Bool
    var reduceMotion: Bool

    /// 左 / 中 / 右：直接使用 App 真实生成的高级暗黑卡片素材，零加载延迟且风格完全统一。
    private static let cardAssets = ["SocialCard_instagram", "BarcodeCard_ean13", "SocialCard_github"]

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height - 8, 210)
            let width = height * 0.72
            ZStack {
                ForEach(Array(Self.cardAssets.enumerated()), id: \.element) { index, assetName in
                    card(assetName: assetName, width: width, height: height, isCenter: index == 1)
                        .rotationEffect(.degrees(isRevealed && !reduceMotion ? angle(index) : 0))
                        .offset(
                            x: isRevealed ? offsetX(index, width: width) : 0,
                            y: isRevealed && index != 1 ? height * 0.06 : 0
                        )
                        .scaleEffect(index == 1 ? 1.04 : 0.93)
                        .zIndex(index == 1 ? 2 : 0)
                        .animation(
                            Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion)
                                .delay(reduceMotion ? 0 : 0.06),
                            value: isRevealed
                        )
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }

    private func angle(_ index: Int) -> Double {
        [-11, 0, 11][index]
    }

    private func offsetX(_ index: Int, width: CGFloat) -> CGFloat {
        [-width * 0.74, 0, width * 0.74][index]
    }

    private func card(assetName: String, width: CGFloat, height: CGFloat, isCenter: Bool) -> some View {
        Group {
            if UIImage(named: assetName) != nil {
                Image(assetName)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                MonochromePalette.surface(colorScheme)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(isCenter ? 0.55 : 0.25),
                    lineWidth: isCenter ? 1.2 : 0.8
                )
        )
        .shadow(
            color: Color.black.opacity(isCenter ? 0.52 : 0.32),
            radius: isCenter ? 22 : 12,
            y: isCenter ? 10 : 6
        )
    }
}

/// 用户亲手设计的专属二维码展台：从制码工作室触发付费墙时直接呈现。
private struct PaywallCustomCodeHero: View {
    let image: UIImage
    var isRevealed: Bool
    var reduceMotion: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.height - 24, 196)
            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: side * 0.18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5)
                    )
                    .shadow(color: Color.black.opacity(0.45), radius: 22, y: 12)
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 3) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .bold))
                            Text(L10n.Paywall.proBadge)
                                .font(.system(size: 10, weight: .heavy))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.white))
                        .shadow(color: Color.black.opacity(0.28), radius: 6, y: 3)
                        .offset(x: 8, y: -8)
                    }
                    .scaleEffect(isRevealed || reduceMotion ? 1 : 0.88)
                    .animation(
                        Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion).delay(0.06),
                        value: isRevealed
                    )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack {
        PaywallView()
            .environmentObject(SubscriptionManager())
    }
}
