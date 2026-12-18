import AVFoundation
import ImageIO
import Photos
import SwiftData
import SwiftUI
import UIKit

/// 根容器：系统原生底栏五个页签（扫码 / 创建 / 验证器 / 历史 / 设置）；付费墙是唯一的全局 fullScreenCover 覆盖层。
struct RootTabView: View {

    enum Tab: String, Hashable, CaseIterable, Identifiable {
        case scan
        case create
        case authenticator
        case history
        case settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .scan: return L10n.Tab.scan
            case .create: return L10n.Create.navTemplates
            case .authenticator: return "验证器"
            case .history: return L10n.Tab.history
            case .settings: return L10n.Tab.settings
            }
        }

        var icon: String {
            switch self {
            case .scan: return "qrcode.viewfinder"
            case .create: return "qrcode"
            case .authenticator: return "lock.shield"
            case .history: return "clock.arrow.circlepath"
            case .settings: return "gearshape"
            }
        }
    }

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @AppStorage(AppAppearance.storageKey) private var appearanceRaw: String = AppAppearance.system.rawValue
    @State private var selectedTab: Tab = RootTabView.initialTab
    /// 付费墙全项目只有一处呈现（下面的 fullScreenCover）。
    /// 页面里再挂 sheet 会造成两个 presentation 互相吞掉、结果页消失、相机永久暂停。
    @ObservedObject private var paywallTrigger = PaywallTriggerManager.shared
    @ObservedObject private var proPortal = ProPortal.shared
    @ObservedObject private var language = LanguageManager.shared
    @State private var hasCheckedColdLaunch = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 首次安装盖在 TabView 上的一层：先是引导，最后一步直接切到付费墙（同一层里切换，
    /// 不先露出主页再弹）。这一层在的时候扫码页不启动相机：系统相机权限框要等用户真正看到扫码页才弹。
    @State private var launchOverlay: LaunchOverlay? = RootTabView.shouldShowOnboarding ? .onboarding : nil

    private enum LaunchOverlay {
        case onboarding
        case paywall
    }
    #if DEBUG
    @State private var showLanguagePicker = false
    #endif

    private var currentColorScheme: ColorScheme? {
        AppAppearance(rawValue: appearanceRaw)?.colorScheme
    }

    var body: some View {
        tabContainer
        .preferredColorScheme(currentColorScheme)
        // 引导 + 付费墙盖在 TabView 上（overlay），不用 fullScreenCover：下面已经挂着付费墙的
        // fullScreenCover，同一视图上两个全屏 presentation 会互相吞掉。
        // 引导 → 付费墙：引导轻微缩小淡出，付费墙淡入并播自己的依次入场；
        // 付费墙关掉：整层淡出并轻微放大，这时才露出后面的扫码页。
        .overlay {
            ZStack {
                switch launchOverlay {
                case .onboarding:
                    OnboardingView(onFinish: finishOnboarding)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity,
                                    removal: .opacity.combined(with: .scale(scale: 0.96))
                                )
                        )
                case .paywall:
                    PaywallView(
                        showsCloseButton: true,
                        triggerReason: .onboarding,
                        onClose: closeOnboardingPaywall
                    )
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
                case nil:
                    EmptyView()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToScanTab)) { _ in
            selectedTab = .scan
        }
        // 小组件 / 控制中心通过 `leitorqr://scan` 回到扫码页。
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "leitorqr" else { return }
            switch url.host {
            case "scan":
                selectedTab = .scan
            case "history":
                selectedTab = .history
            default:
                break
            }
        }
        .fullScreenCover(isPresented: $paywallTrigger.isPaywallPresented) {
            NavigationStack {
                PaywallView(showsCloseButton: true, triggerReason: paywallTrigger.triggerReason)
            }
        }
        // 已订阅用户点页签右上角皇冠 → 订阅管理（可取消、可看下次续费日）。
        // 未订阅会走上面的付费墙，所以这里只处理「已订阅」这一支。
        .sheet(isPresented: $proPortal.isSubscriptionPresented) {
            NavigationStack {
                SubscriptionCenterView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(L10n.Common.close) {
                                proPortal.isSubscriptionPresented = false
                            }
                        }
                    }
            }
        }
        // 冷启动付费墙现在要两个前置：订阅刷新完成 + 本进程首次价值时刻（完整扫码/制码）。
        // 这里只登记「刷新完成」这一半；价值时刻由 PaywallTriggerManager 在扫码/制码事件里登记。
        // 不用固定 350ms：Product.products / subscription.status 是网络请求，
        // 固定延时会把尚未确定的 .unknown 当成「未订阅」，已付费用户每次都被弹付费墙。
        .onChange(of: subscriptions.hasCompletedInitialRefresh) { _, ready in
            guard ready, !hasCheckedColdLaunch else { return }
            hasCheckedColdLaunch = true
            #if DEBUG
            // 截图 / 自动化跳过付费墙；强制显示引导（LEITORQR_ONBOARDING=1）时放行，才能验收引导后的付费墙。
            if DebugLaunchOptions.isAutomation, !DebugLaunchOptions.forceOnboarding { return }
            #endif
            paywallTrigger.markSubscriptionRefreshCompleted(isPremium: subscriptions.isPremium)
        }
        .modifier(DebugLaunchModifier())
        #if DEBUG
        .fullScreenCover(isPresented: $showLanguagePicker) {
            NavigationStack { LanguageSelectionView() }
        }
        .onAppear {
            if DebugLaunchOptions.openLanguage { showLanguagePicker = true }
            if DebugLaunchOptions.openCrown {
                ProPortal.shared.openCrown(isPremium: subscriptions.isPremium)
            }
            if DebugLaunchOptions.shortcutWiFi {
                ShortcutRouter.shared.armWiFiScan()
            }
        }
        #endif
        // App 内选了阿拉伯语 / 希伯来语：整页镜像；日期、数字按所选语言格式化。
        // 二维码、条形码图片本身不会被镜像（Image 默认不随书写方向翻转）。
        .environment(\.layoutDirection, language.layoutDirection)
        .environment(\.locale, language.locale)
        // 语言切换后重建整棵视图树：L10n 是计算属性，重建时全部重新读取新 Bundle。
        .id(language.revision)
    }

    // MARK: - 系统原生底部标签栏（扫码 / 创建 / 验证器 / 历史 / 设置）

    /// 使用系统原生 `TabView`，包含 5 个标签：扫码、创建、验证器、历史、设置。
    /// 选中色统一为高级黑白单色（浅色曜石黑，深色纯白）。
    private var tabContainer: some View {
        TabView(selection: $selectedTab) {
            ScannerView(isActive: launchOverlay == nil && selectedTab == .scan)
                .tabItem {
                    Label(Tab.scan.title, systemImage: Tab.scan.icon)
                }
                .tag(Tab.scan)

            CreateLandingView()
                .tabItem {
                    Label(Tab.create.title, systemImage: Tab.create.icon)
                }
                .tag(Tab.create)

            AuthenticatorView(embeddedInTab: true)
                .tabItem {
                    Label(Tab.authenticator.title, systemImage: Tab.authenticator.icon)
                }
                .tag(Tab.authenticator)

            HistoryView()
                .tabItem {
                    Label(Tab.history.title, systemImage: Tab.history.icon)
                }
                .tag(Tab.history)

            SettingsView()
                .tabItem {
                    Label(Tab.settings.title, systemImage: Tab.settings.icon)
                }
                .tag(Tab.settings)
        }
        .environment(\.tabBarInset, 0)
        .tint(Color(light: 0x0D0D0F, dark: 0xFFFFFF))
    }

    private static var shouldShowOnboarding: Bool {
        #if DEBUG
        // LEITORQR_ONBOARDING=1 强制显示（不改 completedKey，不影响线上老用户）。
        if DebugLaunchOptions.forceOnboarding { return true }
        #endif
        return !UserDefaults.standard.bool(forKey: OnboardingView.completedKey)
    }

    /// 引导结束：在同一层直接切到付费墙。只有「已经确认是会员」才跳过，直接进扫码页。
    ///
    /// 11-27 修：上一版要求订阅状态先刷新完才弹——真机上商品 / 权益请求要几秒，
    /// 用户在引导里点「跳过」往往比它快，结果首次安装一次付费墙都看不到。
    /// 现在不等：状态还没回来也先弹；回来发现其实是会员（重装后恢复买断 / 测试环境里买过），
    /// 付费墙原地变成「已解锁」状态，由用户点「继续」离开——不再自己跳走（11-27 用户反馈：
    /// 「啥也没干就跳到首页」就是之前的自动收起）。
    private func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: OnboardingView.completedKey)
        selectedTab = .scan
        dismissLaunchOverlay()
    }

    private func closeOnboardingPaywall(purchased: Bool) {
        if !purchased {
            paywallTrigger.recordOnboardingPaywallDismissed()
        }
        dismissLaunchOverlay()
    }

    private func dismissLaunchOverlay() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.45)) {
            launchOverlay = nil
        }
    }

    private static var initialTab: Tab {
        #if DEBUG
        if let raw = DebugLaunchOptions.startTab, let tab = Tab(rawValue: raw) {
            return tab
        }
        #endif
        return .scan
    }
}

// MARK: - Debug 启动覆盖页（Release 构建为空实现）

private struct DebugLaunchModifier: ViewModifier {
    #if DEBUG
    @State private var overlay: DebugOverlay?

    private var debugPaywallReason: PaywallTriggerManager.TriggerReason? {
        switch DebugLaunchOptions.paywallReason {
        case "scan": return .postAha
        case "limit": return .usageLimit
        case "feature": return .featureGate("template")
        case "onboarding": return .onboarding
        default: return nil
        }
    }
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        content
            .fullScreenCover(item: $overlay) { screen in
                screenContent(for: screen)
            }
            .onAppear {
                guard let raw = DebugLaunchOptions.overlayScreen,
                      let screen = DebugOverlay(rawValue: raw) else { return }
                overlay = screen
            }
        #else
        content
        #endif
    }

    #if DEBUG
    @ViewBuilder
    private func screenContent(for screen: DebugOverlay) -> some View {
        switch screen {
        case .paywall:
            NavigationStack {
                PaywallView(triggerReason: debugPaywallReason)
            }
        case .subscription:
            NavigationStack { SubscriptionCenterView() }
        case .result:
            NavigationStack {
                ScanResultView(
                    content: ScanContent(
                        rawValue: DebugLaunchOptions.resultPayload,
                        barcodeFormat: .qrCode,
                        source: .camera
                    )
                )
            }
        case .privacy:
            NavigationStack { LegalDocumentView(type: .privacy, isModal: true) }
        case .terms:
            NavigationStack { LegalDocumentView(type: .terms, isModal: true) }
        case .security:
            NavigationStack { SecurityCenterView() }
        case .knownSafe:
            NavigationStack { KnownSafeDomainsView() }
        case .threatFeed:
            NavigationStack { ThreatFeedView() }
        case .riskHistory:
            NavigationStack { RiskHistoryView() }
        case .whitelist:
            NavigationStack { WhitelistView() }
        case .batchRisk:
            NavigationStack { BatchRiskScanView() }
        case .settings:
            SettingsView()
        }
    }
    #endif
}

#if DEBUG
private enum DebugOverlay: String, Identifiable {
    case paywall
    case subscription
    case result
    case privacy
    case terms
    case security
    case knownSafe
    case threatFeed
    case riskHistory
    case whitelist
    case batchRisk
    case settings

    var id: String { rawValue }
}
#endif

#Preview {
    RootTabView()
        .environmentObject(SubscriptionManager())
        .modelContainer(for: ScanRecord.self, inMemory: true)
}

extension Notification.Name {
    static let switchToScanTab = Notification.Name("com.leitorqr.switchToScanTab")
    /// 工作室点「完成」：清掉创建页压着的所有页面，直接回创建首页。
    static let closeCreateFlow = Notification.Name("com.leitorqr.closeCreateFlow")
}

// MARK: - 首次启动引导

/// 首次安装的三页引导（11-27）：扫码 → 生成 → 隐私（顺带为下一步的相机权限做铺垫）。
///
/// - 每页上半部分是用 SwiftUI 现画的插画，用的是 App 自己的渲染器和配色，所见即所得；不用位图。
/// - 插画动画只在第一次翻到那一页时播一次，播完停在终态；不循环。减弱动态效果时直接显示终态。
// MARK: - Monochrome Onboarding Kit（黑白曜石 / 陶瓷白高级风）

enum MonochromePalette {
    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.028, green: 0.028, blue: 0.034) : Color(red: 0.968, green: 0.968, blue: 0.976)
    }

    static func primaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : Color(red: 0.06, green: 0.06, blue: 0.08)
    }

    static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.64) : Color.black.opacity(0.56)
    }

    static func tertiaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.42) : Color.black.opacity(0.40)
    }

    static func surface(_ scheme: ColorScheme, active: Bool = false) -> Color {
        if scheme == .dark {
            return active ? Color.white.opacity(0.12) : Color.white.opacity(0.055)
        } else {
            return active ? Color.white : Color.black.opacity(0.04)
        }
    }

    static func stroke(_ scheme: ColorScheme, active: Bool = false) -> Color {
        if scheme == .dark {
            return active ? Color.white.opacity(0.95) : Color.white.opacity(0.12)
        } else {
            return active ? Color.black.opacity(0.92) : Color.black.opacity(0.10)
        }
    }

    static func ctaBackground(_ scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(colors: [Color.white, Color(white: 0.90)], startPoint: .top, endPoint: .bottom)
        } else {
            return LinearGradient(colors: [Color(white: 0.09), Color(white: 0.02)], startPoint: .top, endPoint: .bottom)
        }
    }

    static func ctaForeground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }

    static func invertedBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : Color(white: 0.07)
    }

    static func invertedFg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }
}

private struct OnboardingGoalOption: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
}

private enum MonochromeOnboardingStep: Int, CaseIterable {
    case heroShowcase = 0
    case matrixWall = 1
    case setupCeremony = 2
    case paywall = 3
    case permissions = 4
}

/// 首次启动 5 步黑白奢华引导流程：
/// 1. 可轻触脉冲模拟的主视觉展台
/// 2. 三列无限视差瀑布墙（使用 App 真实 28 张社交/条码卡片素材）+ 目标选择
/// 3. 专属工作台初始化仪式
/// 4. 黑白风一次性买断付费墙（已解锁自动跳过）
/// 5. 相机 + 相册真实权限就绪页
struct OnboardingView: View {

    static let completedKey = "onboarding.completed.v1"

    let onFinish: () -> Void

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @ObservedObject private var paywallTrigger = PaywallTriggerManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private static let goals: [OnboardingGoalOption] = [
        .init(id: "scan", title: "极速扫码", icon: "qrcode.viewfinder"),
        .init(id: "social", title: "社交名片", icon: "person.2.fill"),
        .init(id: "barcode", title: "商品条码", icon: "barcode"),
        .init(id: "privacy", title: "本地隐私", icon: "lock.shield.fill")
    ]

    @State private var currentStep: MonochromeOnboardingStep = {
        #if DEBUG
        if let raw = DebugLaunchOptions.onboardingPage,
           let step = MonochromeOnboardingStep(rawValue: raw) {
            return step
        }
        #endif
        return .heroShowcase
    }()
    @State private var selectedGoal: OnboardingGoalOption = goals[0]

    var body: some View {
        ZStack {
            MonochromePalette.canvas(colorScheme).ignoresSafeArea()

            stepContent
                .id(currentStep)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.985)),
                    removal: .opacity
                ))
        }
        .animation(.easeInOut(duration: 0.36), value: currentStep)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .heroShowcase:
            OnboardingHeroStageView(
                onSkip: { advance(to: .permissions) },
                onNext: { advance(to: .matrixWall) }
            )
        case .matrixWall:
            OnboardingMatrixGoalView(
                goals: Self.goals,
                primaryGoal: $selectedGoal
            ) {
                advance(to: .setupCeremony)
            }
        case .setupCeremony:
            OnboardingSetupCeremonyView(selectedGoal: selectedGoal) {
                let knownPremium = subscriptions.hasCompletedInitialRefresh && subscriptions.isPremium
                if knownPremium {
                    advance(to: .permissions)
                } else {
                    paywallTrigger.noteOnboardingPaywallShown()
                    advance(to: .paywall)
                }
            }
        case .paywall:
            PaywallView(
                showsCloseButton: true,
                triggerReason: .onboarding,
                selectedGoalTitle: selectedGoal.title,
                onClose: { purchased in
                    if !purchased {
                        paywallTrigger.recordOnboardingPaywallDismissed()
                    }
                    advance(to: .permissions)
                }
            )
        case .permissions:
            MonochromePermissionsView {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onFinish()
            }
        }
    }

    private func advance(to next: MonochromeOnboardingStep) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        currentStep = next
    }
}

// MARK: - 第 1 步：可轻触模拟识别脉冲的主视觉引导页

private struct OnboardingHeroStageView: View {
    let onSkip: () -> Void
    let onNext: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var contentVisible = false
    @State private var tapPulseCount = 0
    @State private var showVerifiedToast = false
    @State private var rippleExpanded = false
    @State private var scanLineOffset: CGFloat = -78

    private var canvas: Color { MonochromePalette.canvas(colorScheme) }

    var body: some View {
        ZStack(alignment: .bottom) {
            canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("QR & BARCODE")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(2.0)
                        .foregroundStyle(MonochromePalette.tertiaryText(colorScheme))
                    Spacer()
                    Button(L10n.Onboarding.skip, action: onSkip)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(MonochromePalette.secondaryText(colorScheme))
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .frame(height: 44)

                Spacer(minLength: 8)

                ZStack {
                    heroMediaStage
                        .padding(.horizontal, colorScheme == .dark ? 0 : 24)

                    if tapPulseCount > 0 && !reduceMotion {
                        Circle()
                            .strokeBorder(Color.white.opacity(rippleExpanded ? 0.0 : 0.72), lineWidth: rippleExpanded ? 1.0 : 2.6)
                            .frame(width: rippleExpanded ? 290 : 72, height: rippleExpanded ? 290 : 72)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 6) {
                        Image(systemName: showVerifiedToast ? "checkmark.circle.fill" : "qrcode.viewfinder")
                            .font(.system(size: 11, weight: .bold))
                        Text(showVerifiedToast ? "已识别 · 离线本地安全解析" : "轻触卡片体验极速识别")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(showVerifiedToast ? Color.black : Color.white.opacity(0.92))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(showVerifiedToast ? Color.white : Color.black.opacity(0.56), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(showVerifiedToast ? 1.0 : 0.22), lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                    .animation(.spring(response: 0.32, dampingFraction: 0.76), value: showVerifiedToast)
                    .padding(.bottom, 16)
                }
                .contentShape(Rectangle())
                .onTapGesture { triggerSimulatedTap() }

                Spacer(minLength: 10)

                VStack(spacing: 12) {
                    Text("毫秒级识别 · 零追踪 · 纯本地")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(0.4)
                        .foregroundStyle(MonochromePalette.primaryText(colorScheme).opacity(0.86))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(MonochromePalette.surface(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(MonochromePalette.stroke(colorScheme), lineWidth: 0.6))

                    Text(L10n.Onboarding.scanTitle)
                        .font(.system(size: 31, weight: .light, design: .serif))
                        .tracking(1.1)
                        .foregroundStyle(MonochromePalette.primaryText(colorScheme))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)

                    Text(L10n.Onboarding.scanBody)
                        .font(.system(size: 14.5))
                        .lineSpacing(4)
                        .foregroundStyle(MonochromePalette.secondaryText(colorScheme))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
                .opacity(contentVisible ? 1 : 0)
                .offset(y: contentVisible ? 0 : 14)
                .padding(.horizontal, 28)
                .padding(.bottom, 26)

                MonochromePillButton(title: L10n.Onboarding.next, action: onNext)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)

                OnboardingProgressDots(activeIndex: 0, totalCount: 3)
                    .padding(.bottom, 20)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.55)) { contentVisible = true }
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                    scanLineOffset = 78
                }
            }
        }
    }

    private var heroMediaStage: some View {
        ZStack {
            if NSDataAsset(name: "OnboardingScanHero") != nil {
                AnimatedGIFView(assetName: "OnboardingScanHero", paused: reduceMotion)
            } else if UIImage(named: "TemplateCardRings") != nil {
                Image("TemplateCardRings")
                    .resizable()
                    .scaledToFill()
                    .opacity(0.65)
            } else {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.12, blue: 0.15), Color(red: 0.04, green: 0.04, blue: 0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .background(Color(white: 0.03))
        .aspectRatio(480.0 / 520.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .frame(maxHeight: colorScheme == .dark ? 380 : 345)
        .clipShape(RoundedRectangle(cornerRadius: colorScheme == .dark ? 0 : 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: colorScheme == .dark ? 0 : 28, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0 : 0.14), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0 : 0.16), radius: 24, y: 12)
    }

    private func triggerSimulatedTap() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.85)
        tapPulseCount += 1
        rippleExpanded = false
        withAnimation(.easeOut(duration: 0.65)) { rippleExpanded = true }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) { showVerifiedToast = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(130))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            try? await Task.sleep(for: .milliseconds(2200))
            withAnimation(.easeOut(duration: 0.3)) { showVerifiedToast = false }
        }
    }
}

// MARK: - 第 2 步：三列视差滚动瀑布墙（多样化实拍与模板素材） + 互动目标选择

private struct OnboardingWallCard: Identifiable, Hashable {
    let id: String
    let imageName: String
    let title: String
    let subtitle: String
    let badge: String

    static let column0: [OnboardingWallCard] = [
        .init(id: "wifi", imageName: "OnboardingSceneWifi", title: "Wi-Fi 直连", subtitle: "咖啡馆一键联网", badge: "WIFI"),
        .init(id: "instagram", imageName: "SocialCard_instagram", title: "Instagram", subtitle: "社交主页卡片", badge: "IG"),
        .init(id: "metal", imageName: "SettingsProCardBg", title: "精密引擎", subtitle: "毫秒级本地解码", badge: "PRO"),
        .init(id: "github", imageName: "SocialCard_github", title: "GitHub", subtitle: "开发者名片", badge: "GIT")
    ]

    static let column1: [OnboardingWallCard] = [
        .init(id: "social", imageName: "OnboardingSceneSocial", title: "电子名片", subtitle: "商务社交展示", badge: "VCF"),
        .init(id: "privacy", imageName: "OnboardingScenePrivacy", title: "离线隐私", subtitle: "密钥仅存本机", badge: "2FA"),
        .init(id: "rings", imageName: "TemplateCardRings", title: "几何模板", subtitle: "高级金属质感", badge: "ART"),
        .init(id: "youtube", imageName: "SocialCard_youtube", title: "YouTube", subtitle: "频道直达卡", badge: "YTB")
    ]

    static let column2: [OnboardingWallCard] = [
        .init(id: "barcode", imageName: "OnboardingSceneBarcode", title: "商品条码", subtitle: "零售包装识别", badge: "EAN"),
        .init(id: "poster", imageName: "PaywallHeroPoster", title: "极速扫码", subtitle: "全格式识别", badge: "QR"),
        .init(id: "louvers", imageName: "TemplateCardLouvers", title: "光影纹理", subtitle: "曜石暗黑风格", badge: "UI"),
        .init(id: "spotify", imageName: "SocialCard_spotify", title: "Spotify", subtitle: "音乐歌单分享", badge: "SPT")
    ]
}

private struct OnboardingWallCardView: View {
    let card: OnboardingWallCard
    let width: CGFloat
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        ZStack(alignment: .bottomLeading) {
            Group {
                if UIImage(named: card.imageName) != nil {
                    Image(card.imageName)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Color(hex: 0x242429), Color(hex: 0x0E0E11)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .frame(width: width, height: height)
            .clipped()

            LinearGradient(
                colors: [
                    .clear,
                    Color.black.opacity(0.18),
                    Color.black.opacity(0.80)
                ],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(card.badge)
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))

                Text(card.title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(card.subtitle)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(8)
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                lineWidth: 0.75
            )
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10),
            radius: 8,
            x: 0,
            y: 3
        )
    }
}

private struct OnboardingMatrixGoalView: View {
    let goals: [OnboardingGoalOption]
    @Binding var primaryGoal: OnboardingGoalOption
    let onNext: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentVisible = false
    @State private var selectedIDs: Set<String> = []

    private var canvas: Color { MonochromePalette.canvas(colorScheme) }

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                let gap: CGFloat = 9
                let colWidth = (geo.size.width - gap * 2 - 16) / 3.0
                let cardHeight = colWidth * 1.38

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                    let elapsed = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                    HStack(spacing: gap) {
                        scrollingColumn(cards: OnboardingWallCard.column0, width: colWidth, cardHeight: cardHeight, speed: 16, elapsed: elapsed, reversed: false)
                        scrollingColumn(cards: OnboardingWallCard.column1, width: colWidth, cardHeight: cardHeight, speed: 12, elapsed: elapsed, reversed: true)
                        scrollingColumn(cards: OnboardingWallCard.column2, width: colWidth, cardHeight: cardHeight, speed: 18, elapsed: elapsed, reversed: false)
                    }
                    .padding(.horizontal, 8)
                }
            }
            .ignoresSafeArea()

            LinearGradient(
                stops: [
                    .init(color: canvas.opacity(colorScheme == .dark ? 0.08 : 0.10), location: 0.0),
                    .init(color: canvas.opacity(colorScheme == .dark ? 0.48 : 0.56), location: 0.40),
                    .init(color: canvas.opacity(0.95), location: 0.62),
                    .init(color: canvas, location: 0.76)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Text(L10n.Onboarding.createTitle)
                        .font(.system(size: 30, weight: .light, design: .serif))
                        .tracking(1.1)
                        .foregroundStyle(MonochromePalette.primaryText(colorScheme))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)

                    Text("选择你最常用的场景（可多选）")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(MonochromePalette.secondaryText(colorScheme))
                        .multilineTextAlignment(.center)
                }
                .opacity(contentVisible ? 1 : 0)
                .offset(y: contentVisible ? 0 : 16)
                .padding(.horizontal, 28)
                .padding(.bottom, 18)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(goals) { goal in
                        goalChip(goal)
                    }
                }
                .opacity(contentVisible ? 1 : 0)
                .offset(y: contentVisible ? 0 : 14)
                .padding(.horizontal, 24)
                .padding(.bottom, 26)

                MonochromeShimmerButton(title: L10n.Onboarding.next, showChevron: true, action: onNext)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)

                OnboardingProgressDots(activeIndex: 1, totalCount: 3)
                    .padding(.bottom, 20)
            }
        }
        .onAppear {
            if selectedIDs.isEmpty {
                selectedIDs = Set(goals.prefix(2).map(\.id))
            }
            withAnimation(.easeOut(duration: 0.6)) { contentVisible = true }
        }
    }

    private func scrollingColumn(
        cards: [OnboardingWallCard],
        width: CGFloat,
        cardHeight: CGFloat,
        speed: Double,
        elapsed: Double,
        reversed: Bool
    ) -> some View {
        let spacing: CGFloat = 9
        let stride = cardHeight + spacing
        let cycle = max(1, CGFloat(cards.count) * stride)
        let rawOffset = CGFloat(elapsed * speed).truncatingRemainder(dividingBy: cycle)
        let yOffset = reversed ? (-cycle + rawOffset) : -rawOffset

        return VStack(spacing: spacing) {
            ForEach(0..<(cards.count * 2), id: \.self) { index in
                let card = cards[index % cards.count]
                OnboardingWallCardView(card: card, width: width, height: cardHeight)
            }
        }
        .offset(y: yOffset)
        .frame(width: width, alignment: .top)
        .clipped()
    }

    private func goalChip(_ goal: OnboardingGoalOption) -> some View {
        let isSelected = selectedIDs.contains(goal.id)
        let activeBg = MonochromePalette.invertedBg(colorScheme)
        let activeFg = MonochromePalette.invertedFg(colorScheme)
        let idleFg = MonochromePalette.primaryText(colorScheme)

        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                if isSelected && selectedIDs.count > 1 {
                    selectedIDs.remove(goal.id)
                    if primaryGoal.id == goal.id, let fallback = goals.first(where: { selectedIDs.contains($0.id) }) {
                        primaryGoal = fallback
                    }
                } else {
                    selectedIDs.insert(goal.id)
                    primaryGoal = goal
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: goal.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? activeFg : idleFg.opacity(0.82))
                Text(goal.title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? activeFg : idleFg.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? activeFg : idleFg.opacity(0.28))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? activeBg : MonochromePalette.surface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? activeBg : MonochromePalette.stroke(colorScheme), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }
}



// MARK: - 第 3 步：专属工作台初始化仪式

private struct OnboardingSetupCeremonyView: View {
    let selectedGoal: OnboardingGoalOption
    let onNext: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lineStage = 0
    @State private var readyCheckCount = 0

    private let checks = [
        "离线二维码与一维条码引擎就绪",
        "24 款社交平台专属模板已加载",
        "本地安全沙盒存储已启用（零上传）"
    ]

    var body: some View {
        VStack(spacing: 0) {
            // 顶部大圆角实拍海报卡片（直接复用内购第一张主海报 PaywallHeroPoster）
            ZStack(alignment: .bottomLeading) {
                Group {
                    if UIImage(named: "PaywallHeroPoster") != nil {
                        Image("PaywallHeroPoster")
                            .resizable()
                            .scaledToFill()
                    } else if UIImage(named: "OnboardingProPromo") != nil {
                        Image("OnboardingProPromo")
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color(white: 0.08)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 330)
                .clipped()

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.18), Color.black.opacity(0.62)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                Text("已为「\(selectedGoal.title)」定制")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.95), in: Capsule())
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                    .padding(16)
                    .opacity(lineStage >= 1 ? 1 : 0)
                    .scaleEffect(lineStage >= 1 ? 1 : 0.92)
            }
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 330)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(MonochromePalette.stroke(colorScheme), lineWidth: 0.85)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 22, y: 10)
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 22)

            VStack(spacing: 8) {
                Text("你的专属扫描与\n制码工作台已就绪")
                    .font(.system(size: 28, weight: .light, design: .serif))
                    .tracking(1.1)
                    .foregroundStyle(MonochromePalette.primaryText(colorScheme))
                    .multilineTextAlignment(.center)
                    .opacity(lineStage >= 2 ? 1 : 0)
                    .offset(y: lineStage >= 2 ? 0 : 10)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 18)

            VStack(spacing: 9) {
                ForEach(Array(checks.enumerated()), id: \.offset) { idx, text in
                    let done = readyCheckCount > idx
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(done ? MonochromePalette.invertedBg(colorScheme) : MonochromePalette.surface(colorScheme))
                                .frame(width: 22, height: 22)
                            if done {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(MonochromePalette.invertedFg(colorScheme))
                            } else {
                                ProgressView()
                                    .scaleEffect(0.65)
                                    .tint(MonochromePalette.secondaryText(colorScheme))
                            }
                        }
                        Text(text)
                            .font(.system(size: 13.5, weight: done ? .semibold : .regular))
                            .foregroundStyle(done ? MonochromePalette.primaryText(colorScheme) : MonochromePalette.secondaryText(colorScheme))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(MonochromePalette.surface(colorScheme, active: done), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(MonochromePalette.stroke(colorScheme), lineWidth: 0.7)
                    )
                    .animation(.spring(response: 0.34, dampingFraction: 0.8), value: done)
                }
            }
            .padding(.horizontal, 20)

            Spacer(minLength: 14)

            MonochromeShimmerButton(title: "继续", showChevron: true, action: onNext)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)

            OnboardingProgressDots(activeIndex: 2, totalCount: 3)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MonochromePalette.canvas(colorScheme).ignoresSafeArea())
        .onAppear {
            if reduceMotion {
                lineStage = 2
                readyCheckCount = checks.count
                return
            }
            withAnimation(.easeOut(duration: 0.4)) { lineStage = 1 }
            withAnimation(.easeOut(duration: 0.4).delay(0.14)) { lineStage = 2 }
            Task { @MainActor in
                for step in 1...checks.count {
                    try? await Task.sleep(for: .milliseconds(step == 1 ? 260 : 380))
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { readyCheckCount = step }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                }
            }
        }
    }
}


// MARK: - 第 5 步：黑白风真实权限就绪页（相机 + 相册）

private struct MonochromePermissionsView: View {
    let onStart: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cameraEnabled = false
    @State private var photosEnabled = false
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶部简洁导航标题栏
            HStack(alignment: .center) {
                Text("权限设置")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(MonochromePalette.primaryText(colorScheme))

                Spacer()

                Text("最后一步")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(MonochromePalette.secondaryText(colorScheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(MonochromePalette.surface(colorScheme), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(MonochromePalette.stroke(colorScheme), lineWidth: 0.6)
                    )
            }
            .padding(.top, 10)
            .padding(.bottom, 14)

            // 更大的顶图卡片，紧贴导航栏下方
            ZStack(alignment: .bottomLeading) {
                if UIImage(named: "TemplateCardLouvers") != nil {
                    Image("TemplateCardLouvers")
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 204)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(white: 0.16), Color(white: 0.06)]
                            : [Color(white: 0.88), Color(white: 0.78)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 204)
                }

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(MonochromePalette.invertedFg(colorScheme))
                    Text("LOCAL ENGINE · OFFLINE")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(1.6)
                        .foregroundStyle(MonochromePalette.invertedFg(colorScheme))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(MonochromePalette.invertedBg(colorScheme).opacity(0.92), in: Capsule())
                .padding(14)
            }
            .frame(height: 204)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(MonochromePalette.stroke(colorScheme), lineWidth: 0.8))
            .padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 6) {
                Text("开启你的扫码工具")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(MonochromePalette.primaryText(colorScheme))
                Text(L10n.Onboarding.privacyBody)
                    .font(.system(size: 14.5))
                    .foregroundStyle(MonochromePalette.secondaryText(colorScheme))
                    .lineSpacing(3)
            }
            .padding(.bottom, 20)

            VStack(spacing: 14) {
                permissionCard(
                    icon: "camera.viewfinder",
                    title: "相机扫描",
                    subtitle: "实时识别二维码与一维条形码，全程本地离线处理。",
                    isOn: Binding(
                        get: { cameraEnabled },
                        set: { enable in
                            if enable {
                                requestCameraAccess()
                            } else {
                                cameraEnabled = false
                            }
                        }
                    ),
                    index: 0
                )

                permissionCard(
                    icon: "photo.badge.plus",
                    title: "保存到相册",
                    subtitle: "将生成的二维码与条码高清图片直接保存到系统相册。",
                    isOn: Binding(
                        get: { photosEnabled },
                        set: { enable in
                            if enable {
                                requestPhotosAccess()
                            } else {
                                photosEnabled = false
                            }
                        }
                    ),
                    index: 1
                )
            }

            Spacer(minLength: 16)

            MonochromeShimmerButton(title: L10n.Onboarding.start, showChevron: false, action: onStart)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MonochromePalette.canvas(colorScheme).ignoresSafeArea())
        .onAppear {
            cameraEnabled = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            let photoStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            photosEnabled = (photoStatus == .authorized || photoStatus == .limited)
            withAnimation(.easeOut(duration: 0.55)) { appeared = true }
        }
    }

    private func permissionCard(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        index: Int
    ) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(MonochromePalette.primaryText(colorScheme).opacity(0.08))
                    .frame(width: 42, height: 42)
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(MonochromePalette.primaryText(colorScheme))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(MonochromePalette.primaryText(colorScheme))
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(MonochromePalette.secondaryText(colorScheme))
                    .lineSpacing(2)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(colorScheme == .dark ? Color.white.opacity(0.82) : Color.black)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 20)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(MonochromePalette.surface(colorScheme, active: colorScheme == .light))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(MonochromePalette.stroke(colorScheme), lineWidth: 0.75)
        )
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 18)
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.15).delay(Double(index) * 0.08), value: appeared)
    }

    private func requestCameraAccess() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                await MainActor.run { cameraEnabled = granted }
            }
        case .authorized:
            cameraEnabled = true
        case .denied, .restricted:
            cameraEnabled = false
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            cameraEnabled = false
        }
    }

    private func requestPhotosAccess() {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .notDetermined:
            Task {
                let granted = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                await MainActor.run {
                    photosEnabled = (granted == .authorized || granted == .limited)
                }
            }
        case .authorized, .limited:
            photosEnabled = true
        case .denied, .restricted:
            photosEnabled = false
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            photosEnabled = false
        }
    }
}

// MARK: - 共享黑白风组件（进度指示器 / 胶囊主按钮 / 流光按钮 / 取景角标）

/// 使用 ImageIO + UIImageView 原生播放 Assets.xcassets 中的 GIF Dataset（零 WebView 开销）。
private struct AnimatedGIFView: UIViewRepresentable {
    let assetName: String
    var paused: Bool = false

    func makeUIView(context: Context) -> UIImageView {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = .clear
        imageView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        imageView.setContentHuggingPriority(.defaultLow, for: .vertical)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        if let animated = Self.loadAnimatedImage(named: assetName, paused: paused) {
            imageView.image = animated
        }
        return imageView
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        if paused {
            uiView.stopAnimating()
        } else {
            uiView.startAnimating()
        }
    }

    private static func loadAnimatedImage(named name: String, paused: Bool) -> UIImage? {
        guard let data = NSDataAsset(name: name)?.data,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        if paused || count == 1 {
            return CGImageSourceCreateImageAtIndex(source, 0, nil).map(UIImage.init(cgImage:))
        }
        var images: [UIImage] = []
        images.reserveCapacity(count)
        var duration: TimeInterval = 0
        for i in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            images.append(UIImage(cgImage: cgImage))
            if let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [String: Any],
               let gifProps = props[kCGImagePropertyGIFDictionary as String] as? [String: Any] {
                let delay = (gifProps[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double)
                    ?? (gifProps[kCGImagePropertyGIFDelayTime as String] as? Double)
                    ?? 0.065
                duration += max(delay, 0.02)
            } else {
                duration += 0.065
            }
        }
        guard !images.isEmpty else { return nil }
        return UIImage.animatedImage(with: images, duration: duration)
    }
}

private struct OnboardingFinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let len: CGFloat = min(rect.width, rect.height) * 0.22
        let r: CGFloat = 14
        var p = Path()

        // Top-left
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))

        // Top-right
        p.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))

        // Bottom-right
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - len))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - len, y: rect.maxY))

        // Bottom-left
        p.move(to: CGPoint(x: rect.minX + len, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - len))

        return p
    }
}

struct OnboardingProgressDots: View {
    let activeIndex: Int
    let totalCount: Int
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<totalCount, id: \.self) { index in
                Capsule()
                    .fill(
                        index == activeIndex
                            ? MonochromePalette.primaryText(colorScheme)
                            : MonochromePalette.primaryText(colorScheme).opacity(0.24)
                    )
                    .frame(width: index == activeIndex ? 26 : 6, height: 4)
                    .animation(.spring(duration: 0.35, bounce: 0.2), value: activeIndex)
            }
        }
    }
}

struct MonochromePillButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 16, weight: .bold)).tracking(0.6)
                Image(systemName: "arrow.right").font(.footnote.weight(.bold))
            }
            .foregroundStyle(MonochromePalette.ctaForeground(colorScheme))
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(MonochromePalette.ctaBackground(colorScheme), in: Capsule())
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 18, y: 8)
        }
        .buttonStyle(.plain)
    }
}

struct MonochromeShimmerButton: View {
    let title: String
    var showChevron: Bool = false
    var isProcessing: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmerPhase: CGFloat = -1.2

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if isProcessing {
                    ProgressView().tint(MonochromePalette.ctaForeground(colorScheme))
                }
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(MonochromePalette.ctaForeground(colorScheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
                if showChevron && !isProcessing {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(MonochromePalette.ctaForeground(colorScheme))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(MonochromePalette.ctaBackground(colorScheme))
            .overlay {
                if !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [
                                .clear,
                                (colorScheme == .dark ? Color.black : Color.white).opacity(0.24),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 0.42)
                        .offset(x: shimmerPhase * geo.size.width)
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipShape(Capsule())
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 18, y: 8)
        }
        .buttonStyle(.plain)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: false)) {
                shimmerPhase = 1.6
            }
        }
    }
}
