import SwiftUI

/// 设置页：高级黑白金属 / 曜石工业风格（参考 BenchTap Pro 视觉体系）。
///
/// - 顶部会员卡片使用拉丝黑金属微距背景 + 皇冠标题 + 3 列竖线分隔权益 + 左下纯白胶囊按钮；
///   所有购买/恢复仍统一走全局 `PaywallView`（一次性买断、价格仅来自 StoreKit）。
/// - 列表行图标统一为单色磨砂圆角方块，开关与选中态全部为黑白单色，零蓝零彩虹色。
struct SettingsView: View {

    @AppStorage(AppAppearance.storageKey) private var appearanceRaw = AppAppearance.system.rawValue
    @AppStorage(ScanFeedback.soundEnabledKey) private var scanSoundEnabled = true

    @AppStorage(ScanAutoActionSettings.wifiAutoConnectKey)
    private var wifiAutoConnect = ScanAutoActionSettings.wifiAutoConnectDefault
    @AppStorage(ScanAutoActionSettings.websiteAutoOpenKey)
    private var websiteAutoOpen = ScanAutoActionSettings.websiteAutoOpenDefault
    @AppStorage(ScanAutoActionSettings.linkAutoOpenKey)
    private var linkAutoOpen = ScanAutoActionSettings.linkAutoOpenDefault

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isCardVisible = true

    private var isDark: Bool { colorScheme == .dark }
    private var canvasColor: Color { isDark ? Color(hex: 0x070709) : Color(hex: 0xF5F5F7) }
    private var groupSurface: Color { isDark ? Color(hex: 0x131316) : Color.white }
    private var groupStroke: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.065) }
    private var rowTint: Color { isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.065) }
    private var switchTint: Color { isDark ? Color.white.opacity(0.85) : Color(hex: 0x0D0D0F) }

    var body: some View {
        NavigationStack {
            List {
                // MARK: - 0. 金属黑 Pro 会员卡片（付费墙入口）
                Section {
                } header: {
                    VStack(alignment: .leading, spacing: 8) {
                        MembershipCard()
                            .onGeometryChange(for: Bool.self) { proxy in
                                proxy.frame(in: .global).maxY > 120
                            } action: { visible in
                                guard visible != isCardVisible else { return }
                                withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
                                    isCardVisible = visible
                                }
                            }

                        if let disclosure = priceDisclosure {
                            Text(disclosure)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .padding(.horizontal, 4)
                        }
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 10, trailing: 0))
                }

                // MARK: - 1. 安全与扫描防护
                Section {
                    NavigationLink {
                        SecurityCenterView()
                            .secondaryPageChrome()
                    } label: {
                        SettingsRowLabel(
                            title: L10n.Security.title,
                            systemImage: "lock.shield.fill",
                            tint: rowTint
                        )
                    }

                    NavigationLink {
                        AuthenticatorView()
                            .secondaryPageChrome()
                    } label: {
                        SettingsRowLabel(
                            title: L10n.ResultType.otp,
                            systemImage: "lock.rotation",
                            tint: rowTint
                        )
                    }
                } header: {
                    sectionHeader(L10n.Security.sectionTitle)
                } footer: {
                    Text(L10n.Security.settingsFooter)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .listRowBackground(groupSurface)
                .listRowSeparatorTint(groupStroke)

                // MARK: - 2. 扫描后自动处理
                Section {
                    autoToggle(
                        isOn: $wifiAutoConnect,
                        title: L10n.Settings.autoWifi,
                        detail: L10n.Settings.autoWifiDesc,
                        systemImage: "wifi"
                    )
                    autoToggle(
                        isOn: $websiteAutoOpen,
                        title: L10n.Settings.autoWebsite,
                        detail: L10n.Settings.autoWebsiteDesc,
                        systemImage: "safari.fill"
                    )
                    autoToggle(
                        isOn: $linkAutoOpen,
                        title: L10n.Settings.autoLink,
                        detail: L10n.Settings.autoLinkDesc,
                        systemImage: "bolt.fill"
                    )
                } header: {
                    sectionHeader(L10n.Settings.sectionAutoAction)
                } footer: {
                    Text(L10n.Settings.autoActionFooter)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .listRowBackground(groupSurface)
                .listRowSeparatorTint(groupStroke)

                // MARK: - 3. 外观与通用设置
                Section {
                    AppearancePicker(selection: $appearanceRaw)
                        .listRowInsets(EdgeInsets(top: 14, leading: 12, bottom: 14, trailing: 12))
                } header: {
                    sectionHeader(L10n.Settings.sectionAppearance)
                }
                .listRowBackground(groupSurface)

                Section {
                    NavigationLink {
                        LanguageSelectionView()
                            .secondaryPageChrome()
                    } label: {
                        SettingsRowLabel(
                            title: L10n.Settings.language,
                            systemImage: "globe",
                            tint: rowTint,
                            value: LanguageManager.shared.displayName
                        )
                    }

                    Toggle(isOn: $scanSoundEnabled) {
                        SettingsRowLabel(
                            title: L10n.Settings.scanSound,
                            systemImage: scanSoundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                            tint: rowTint
                        )
                    }
                    .tint(switchTint)
                    .sensoryFeedback(.selection, trigger: scanSoundEnabled)
                } header: {
                    sectionHeader(L10n.Settings.sectionGeneral)
                } footer: {
                    Text(L10n.Settings.languageFooter)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .listRowBackground(groupSurface)
                .listRowSeparatorTint(groupStroke)

                // MARK: - 4. 隐私条款与支持
                Section {
                    NavigationLink {
                        LegalDocumentView(type: .privacy, isModal: false)
                            .secondaryPageChrome()
                    } label: {
                        SettingsRowLabel(
                            title: L10n.Settings.privacy,
                            systemImage: "hand.raised.fill",
                            tint: rowTint
                        )
                    }

                    NavigationLink {
                        LegalDocumentView(type: .terms, isModal: false)
                            .secondaryPageChrome()
                    } label: {
                        SettingsRowLabel(
                            title: L10n.Settings.terms,
                            systemImage: "doc.text.fill",
                            tint: rowTint
                        )
                    }

                    Link(destination: SubscriptionManager.supportURL) {
                        HStack {
                            SettingsRowLabel(
                                title: L10n.Settings.support,
                                systemImage: "envelope.fill",
                                tint: rowTint
                            )
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                } header: {
                    sectionHeader(L10n.Settings.sectionLegal)
                }
                .listRowBackground(groupSurface)
                .listRowSeparatorTint(groupStroke)

                // MARK: - 5. 关于
                Section {
                    HStack {
                        SettingsRowLabel(
                            title: L10n.Settings.version,
                            systemImage: "info",
                            tint: rowTint
                        )
                        Spacer()
                        Text(versionText)
                            .font(.system(size: 14, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                } header: {
                    sectionHeader(L10n.Settings.sectionAbout)
                } footer: {
                    Text(
                        [L10n.Settings.heroPrivacy,
                         L10n.Settings.heroNoAds,
                         L10n.Settings.heroOnDevice]
                            .joined(separator: " · ")
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
                .listRowBackground(groupSurface)
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .scrollContentBackground(.hidden)
            .background(canvasColor.ignoresSafeArea())
            .navigationTitle(L10n.Settings.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isCardVisible {
                    ToolbarItem(placement: .topBarTrailing) {
                        ProCrownButton()
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.Palette.textSecondary)
            .textCase(nil)
    }

    private func autoToggle(
        isOn: Binding<Bool>,
        title: String,
        detail: String,
        systemImage: String
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(alignment: .center, spacing: 12) {
                SettingsIcon(systemImage: systemImage, tint: rowTint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(switchTint)
        .sensoryFeedback(.selection, trigger: isOn.wrappedValue)
        .padding(.vertical, 2)
    }

    private var priceDisclosure: String? {
        guard !subscriptions.isPremium else { return nil }
        #if DEBUG
        if DebugLaunchOptions.hidePrice { return nil }
        #endif
        guard let lifetime = subscriptions.product(id: SubscriptionManager.lifetimeProductID)?.displayPrice else {
            return L10n.Paywall.priceNotePending
        }
        return String(format: L10n.Paywall.priceNoteLifetime, lifetime)
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

// MARK: - 拉丝黑金属 Pro 会员卡片（参考 BenchTap Pro 视觉）

private struct MembershipCard: View {

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tapCount = 0

    private static let cornerRadius: CGFloat = 24

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
    }

    private var lifetimePrice: String? {
        #if DEBUG
        if DebugLaunchOptions.hidePrice { return nil }
        #endif
        return subscriptions.product(id: SubscriptionManager.lifetimeProductID)?.displayPrice
    }

    private var isPremium: Bool { subscriptions.isPremium }

    var body: some View {
        Button(action: openDetails) {
            ZStack(alignment: .leading) {
                // 1. 拉丝黑金属精密微距背景
                Group {
                    if UIImage(named: "SettingsProCardBg") != nil {
                        Image("SettingsProCardBg")
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [Color(hex: 0x26262B), Color(hex: 0x0A0A0D)],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                // 2. 左侧深曜石渐隐遮罩，确保白字高对比度同时保留右侧金属纹理
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x0B0B0D).opacity(0.92), location: 0.0),
                        .init(color: Color(hex: 0x0B0B0D).opacity(0.76), location: 0.45),
                        .init(color: Color(hex: 0x0B0B0D).opacity(0.28), location: 0.78),
                        .init(color: Color(hex: 0x0B0B0D).opacity(0.14), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                // 3. 左对齐内容：皇冠标题 + 副标题 + 3 列竖线权益 + 纯白胶囊按钮
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                        Text(verbatim: "Leitor QR Pro")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Text(isPremium ? L10n.Settings.cardLifetimeDetail : L10n.Paywall.planLifetimeNote)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.top, 6)

                    // 3 列图标 + 短文案，中间细竖线分隔
                    HStack(spacing: 0) {
                        benefitColumn(icon: "infinity", title: L10n.Settings.cardPerkHistory)
                        verticalDivider
                        benefitColumn(icon: "bolt.fill", title: L10n.Settings.cardPerkStyles)
                        verticalDivider
                        benefitColumn(icon: "nosign", title: L10n.Settings.heroNoAds)
                    }
                    .frame(maxWidth: 256)
                    .padding(.top, 18)

                    Spacer(minLength: 18)

                    // 左下纯白胶囊按钮（已启用 / 立即解锁）
                    HStack(spacing: 6) {
                        Image(systemName: isPremium ? "checkmark.seal.fill" : "crown.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(statusButtonTitle)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(Color(hex: 0x0D0D0F))
                    .padding(.horizontal, 18)
                    .frame(height: 38)
                    .background(Color.white, in: Capsule())
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 22)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 204)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
            .shadow(color: Color.black.opacity(0.28), radius: 16, y: 8)
            .contentShape(shape)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.985))
        .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
    }

    private var statusButtonTitle: String {
        if isPremium {
            return L10n.Settings.cardLifetimeBadge
        }
        if let price = lifetimePrice {
            return "\(L10n.Paywall.ctaBuy) · \(price)"
        }
        return L10n.Paywall.ctaBuy
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: 1, height: 30)
    }

    private func benefitColumn(icon: String, title: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.84))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func openDetails() {
        tapCount += 1
        if subscriptions.isPremium {
            ProPortal.shared.isSubscriptionPresented = true
        } else {
            PaywallTriggerManager.shared.openFromSettings()
        }
    }
}

// MARK: - 行组件（单色磨砂图标方块）

struct SettingsIcon: View {
    let systemImage: String
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(colorScheme == .dark ? Color.white : Color(hex: 0x1A1A1F))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 30, height: 30)
            .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    let tint: Color
    var value: String?

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(systemImage: systemImage, tint: tint)
            Text(title)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(2)
            if let value {
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 14.5))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 外观选择（单色选中环）

private struct AppearancePicker: View {
    @Binding var selection: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    private let order: [AppAppearance] = [.light, .dark, .system]
    private var ringColor: Color { colorScheme == .dark ? .white : Color(hex: 0x0D0D0F) }

    var body: some View {
        HStack(spacing: 12) {
            ForEach(order) { item in
                let isSelected = selection == item.rawValue
                Button {
                    withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
                        selection = item.rawValue
                    }
                } label: {
                    VStack(spacing: 8) {
                        AppearanceThumbnail(appearance: item)
                            .frame(height: 88)
                            .padding(3)
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(ringColor, lineWidth: 2.2)
                                        .matchedGeometryEffect(id: "appearance.ring", in: namespace)
                                }
                            }

                        HStack(spacing: 4) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(isSelected ? ringColor : Theme.Palette.textSecondary.opacity(0.6))
                                .contentTransition(.symbolEffect(.replace))
                            Text(item.title)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.95))
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

private struct AppearanceThumbnail: View {
    let appearance: AppAppearance

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                switch appearance {
                case .light:
                    MiniScreen(isDark: false)
                case .dark:
                    MiniScreen(isDark: true)
                case .system:
                    HStack(spacing: 0) {
                        MiniScreen(isDark: false)
                            .frame(width: proxy.size.width, alignment: .leading)
                            .frame(width: proxy.size.width / 2, alignment: .leading)
                            .clipped()
                        MiniScreen(isDark: true)
                            .frame(width: proxy.size.width, alignment: .trailing)
                            .frame(width: proxy.size.width / 2, alignment: .trailing)
                            .clipped()
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
            )
        }
    }
}

private struct MiniScreen: View {
    let isDark: Bool

    private var background: Color { Color(hex: isDark ? 0x0A0A0D : 0xF5F5F7) }
    private var surface: Color { Color(hex: isDark ? 0x1A1A1F : 0xFFFFFF) }
    private var line: Color { Color(hex: isDark ? 0x2C2C33 : 0xE2E2E7) }
    private var accent: Color { Color(hex: isDark ? 0xFFFFFF : 0x0D0D0F) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule().fill(line).frame(width: 28, height: 5)
                .padding(.top, 9)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(surface)
                .frame(height: 20)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 10, height: 10).padding(.leading, 5)
                }
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(surface)
                .frame(height: 20)
            Spacer(minLength: 0)
            Capsule()
                .fill(surface)
                .frame(height: 10)
                .overlay(Capsule().fill(accent).frame(width: 10, height: 4))
                .padding(.bottom, 6)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
    }
}

#Preview {
    SettingsView()
        .environmentObject(SubscriptionManager())
        .modelContainer(for: ScanRecord.self, inMemory: true)
}
