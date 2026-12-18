import SwiftData
import SwiftUI
import UIKit

/// 创建首页（参考深黑工业卡片 + 极简浅灰 UI 风格）。
///
/// 布局结构：
/// - 顶部导航栏左侧：「模板」（卡片堆叠模式）与「全部模板」（列表模式）切换；
/// - 顶部导航栏右侧：系统下拉「筛选」按钮（全部 / 常用 / 社交 / 条形码）与圆形「+」快捷创建按钮；
/// - 点击「+」弹出右侧有机鱼眼液态玻璃灵动岛菜单，快速创建常用二维码与条形码类型。
struct CreateLandingView: View {

    private enum DisplayMode: String, Hashable {
        case cards
        case list
    }

    private enum DeckFilter: String, CaseIterable, Identifiable {
        case all
        case popular
        case social
        case barcode

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return L10n.Templates.all
            case .popular: return L10n.Create.sectionPopular
            case .social: return L10n.Create.sectionSocial
            case .barcode: return L10n.Create.sectionBarcode
            }
        }

        var symbolName: String {
            switch self {
            case .all: return "square.stack.3d.up.fill"
            case .popular: return "star.fill"
            case .social: return "person.2.fill"
            case .barcode: return "barcode"
            }
        }
    }

    private enum ListCategory: String, CaseIterable, Identifiable {
        case all
        case popular
        case social
        case barcode
        case more

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return L10n.Templates.all
            case .popular: return L10n.Create.sectionPopular
            case .social: return L10n.Create.sectionSocial
            case .barcode: return L10n.Create.sectionBarcode
            case .more: return L10n.Create.sectionMoreFormats
            }
        }
    }

    private struct TemplateCardItem: Identifiable, Hashable {
        let id: String
        let mode: CreateMode
        let code: String
        let badgeLabel: String
        let title: String
        let subtitle: String
        let textureAsset: String
        let listCategory: ListCategory

        var sourceID: String { "tpl_card_\(id)" }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabBarInset) private var tabBarInset
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @ObservedObject private var proPortal = ProPortal.shared
    @Namespace private var heroNamespace

    @Query(
        filter: #Predicate<ScanRecord> { $0.sourceRaw == "generator" },
        sort: \.createdAt,
        order: .reverse
    )
    private var generatedRecords: [ScanRecord]

    @State private var displayMode: DisplayMode = .cards
    @State private var deckFilter: DeckFilter = .all
    @State private var deckCards: [LuxuryTagCardModel] = []
    @State private var selectedCategory: ListCategory = .all
    @State private var searchQuery: String = ""

    @State private var destination: CreateMode?
    @State private var selectedRecord: ScanRecord?
    @State private var zoomSourceID: String?
    @State private var isIslandMenuPresented = false
    @State private var showingCustom = false
    @State private var showingAllPlatforms = false
    @State private var didApplyDebugRoute = false

    /// 右侧灵动岛快捷菜单：常用二维码 + 常用一维条形码类型。
    private var quickQRMenuItems: [IslandMenuItem] {
        [
            .init(id: "wifi", title: L10n.Create.typeWiFi, systemImage: "wifi"),
            .init(id: "website", title: L10n.Create.typeWebsite, systemImage: "link"),
            .init(id: "text", title: L10n.Create.typeText, systemImage: "text.alignleft"),
            .init(id: "contact", title: L10n.Create.typeContact, systemImage: "person.crop.square"),
            .init(id: "phone", title: L10n.Create.typePhone, systemImage: "phone"),
            .init(id: "email", title: L10n.Create.typeEmail, systemImage: "envelope"),
            .init(id: "sms", title: L10n.Create.typeSMS, systemImage: "message"),
            .init(id: "location", title: L10n.Create.typeLocation, systemImage: "mappin.and.ellipse"),
            .init(id: "ean13", title: BarcodeKind.ean13.title, systemImage: "barcode.viewfinder"),
            .init(id: "ean8", title: BarcodeKind.ean8.title, systemImage: "barcode"),
            .init(id: "code128", title: BarcodeKind.code128.title, systemImage: "barcode.viewfinder"),
            .init(id: "code39", title: BarcodeKind.code39.title, systemImage: "barcode"),
            .init(id: "custom", title: L10n.Create.customTitle, systemImage: "qrcode")
        ]
    }

    private static let textureAssets = [
        "TemplateCardRings",
        "TemplateCardLouvers",
        "TemplateCardWaves"
    ]

    private func refreshDeckCards() {
        deckCards = Self.buildDeckCards(for: deckFilter)
    }

    /// 构建全部 38 张码卡片：8 常用/内容二维码 + 24 社交平台 + 6 条形码及二维格式。
    private static func buildDeckCards(for filter: DeckFilter) -> [LuxuryTagCardModel] {
        let rawCards: [LuxuryTagCardModel]
        switch filter {
        case .all:
            rawCards = popularDeckCards() + socialDeckCards() + barcodeDeckCards()
        case .popular:
            rawCards = popularDeckCards()
        case .social:
            rawCards = socialDeckCards()
        case .barcode:
            rawCards = barcodeDeckCards()
        }
        let total = rawCards.count
        return rawCards.enumerated().map { idx, card in
            var updated = card
            updated.topMeta = String(format: "%02d / %02d", idx + 1, total)
            return updated
        }
    }

    /// 常用与基础内容二维码（8 张）。
    private static func popularDeckCards() -> [LuxuryTagCardModel] {
        let ordered: [(CreateType, String, String)] = [
            (.wifi, "WIFI", L10n.Create.popularWifiSubtitle),
            (.website, "URL", L10n.Create.popularWebsiteSubtitle),
            (.contact, "VCF", L10n.Create.popularContactSubtitle),
            (.text, "TXT", L10n.Create.popularTextSubtitle),
            (.email, "EML", L10n.Create.subtitleGeneric),
            (.phone, "TEL", L10n.Create.subtitleGeneric),
            (.sms, "SMS", L10n.Create.subtitleGeneric),
            (.location, "GEO", L10n.Create.subtitleGeneric)
        ]
        return ordered.enumerated().map { idx, entry in
            LuxuryTagCardModel(
                id: "popular_\(entry.0.rawValue)",
                badge: entry.1,
                topMeta: "",
                metaLine: entry.1,
                title: entry.0.title,
                summary: entry.2,
                footerText: L10n.Create.cardTapToCreate,
                symbolName: entry.0.symbolName,
                actionIcon: "arrow.up.right",
                background: .imageName(textureAssets[idx % textureAssets.count]),
                brandTypeRaw: entry.0.rawValue
            )
        }
    }

    /// 全部 24 个社交平台，每个平台配独立定制的暗黑品牌光影背景图。
    private static func socialDeckCards() -> [LuxuryTagCardModel] {
        CreateType.social.map { type in
            LuxuryTagCardModel(
                id: "social_\(type.rawValue)",
                badge: socialBadgeCode(for: type),
                topMeta: "",
                metaLine: type.platformDomain,
                title: type.title,
                summary: "\(type.platformDomain) · \(L10n.Create.subtitleSocial)",
                footerText: L10n.Create.cardTapToCreate,
                symbolName: type.symbolName,
                actionIcon: "arrow.up.right",
                background: .imageName("SocialCard_\(type.rawValue)"),
                brandTypeRaw: type.rawValue
            )
        }
    }

    /// 全部非 QR 码制（EAN-13 / EAN-8 / Code 128 / Code 39 / Aztec / PDF417）。
    private static func barcodeDeckCards() -> [LuxuryTagCardModel] {
        let kinds: [BarcodeKind] = [.ean13, .ean8, .code128, .code39, .aztec, .pdf417]
        return kinds.enumerated().map { idx, kind in
            let assetName: String
            switch kind {
            case .ean13, .ean8, .code128, .code39:
                assetName = "BarcodeCard_\(kind.rawValue)"
            default:
                assetName = textureAssets[(idx + 1) % textureAssets.count]
            }
            return LuxuryTagCardModel(
                id: "barcode_\(kind.rawValue)",
                badge: barcodeBadgeCode(for: kind),
                topMeta: "",
                metaLine: kind.title,
                title: kind.title,
                summary: L10n.Create.subtitleBarcode,
                footerText: L10n.Create.cardTapToCreate,
                symbolName: "barcode",
                actionIcon: "arrow.up.right",
                background: .imageName(assetName),
                barcodeKindRaw: kind.rawValue
            )
        }
    }

    private static func barcodeBadgeCode(for kind: BarcodeKind) -> String {
        switch kind {
        case .ean13: return "EAN13"
        case .ean8: return "EAN8"
        case .code128: return "C128"
        case .code39: return "C39"
        case .aztec: return "AZTEC"
        case .pdf417: return "PDF417"
        default: return String(kind.rawValue.prefix(4)).uppercased()
        }
    }

    private static func socialBadgeCode(for type: CreateType) -> String {
        switch type {
        case .instagram: return "IG"
        case .tiktok: return "TIK"
        case .youtube: return "YTB"
        case .facebook: return "FB"
        case .whatsapp: return "WA"
        case .telegram: return "TG"
        case .linkedin: return "IN"
        case .x: return "X"
        case .wechat: return "WX"
        case .xiaohongshu: return "XHS"
        case .threads: return "THR"
        case .reddit: return "RDT"
        case .pinterest: return "PIN"
        case .snapchat: return "SNP"
        case .twitch: return "TWT"
        case .spotify: return "SPT"
        case .soundcloud: return "SCD"
        case .messenger: return "MSG"
        case .medium: return "MDM"
        case .github: return "GIT"
        case .behance: return "BEH"
        case .dribbble: return "DRB"
        case .vimeo: return "VIM"
        case .tumblr: return "TMB"
        default: return String(type.rawValue.prefix(3)).uppercased()
        }
    }

    /// 列表模式完整模板集合：常用 + 全部 24 社交平台 + 更多内容 + 条形码。
    private var allListTemplates: [TemplateCardItem] {
        var items: [TemplateCardItem] = []

        // 常用 4 项
        let popularTypes: [(CreateType, String, String)] = [
            (.wifi, "WSC", L10n.Create.popularWifiSubtitle),
            (.website, "URL", L10n.Create.popularWebsiteSubtitle),
            (.contact, "VCF", L10n.Create.popularContactSubtitle),
            (.text, "TXT", L10n.Create.popularTextSubtitle)
        ]
        for (idx, entry) in popularTypes.enumerated() {
            items.append(
                TemplateCardItem(
                    id: "pop_\(entry.0.rawValue)",
                    mode: .type(entry.0),
                    code: entry.1,
                    badgeLabel: L10n.Create.sectionPopular,
                    title: entry.0.title,
                    subtitle: entry.2,
                    textureAsset: Self.textureAssets[idx % Self.textureAssets.count],
                    listCategory: .popular
                )
            )
        }

        // 全部 24 个社交平台（各自使用专属背景图缩略图）
        for type in CreateType.social {
            items.append(
                TemplateCardItem(
                    id: "soc_\(type.rawValue)",
                    mode: .type(type),
                    code: Self.socialBadgeCode(for: type),
                    badgeLabel: L10n.Create.sectionSocial,
                    title: type.title,
                    subtitle: type.platformDomain,
                    textureAsset: "SocialCard_\(type.rawValue)",
                    listCategory: .social
                )
            )
        }

        // 更多内容格式
        let moreTypes: [(CreateType, String)] = [
            (.email, "EML"),
            (.phone, "TEL"),
            (.sms, "SMS"),
            (.location, "GEO")
        ]
        for (idx, entry) in moreTypes.enumerated() {
            items.append(
                TemplateCardItem(
                    id: "more_\(entry.0.rawValue)",
                    mode: .type(entry.0),
                    code: entry.1,
                    badgeLabel: L10n.Create.sectionMoreFormats,
                    title: entry.0.title,
                    subtitle: L10n.Create.subtitleGeneric,
                    textureAsset: Self.textureAssets[(idx + 2) % Self.textureAssets.count],
                    listCategory: .more
                )
            )
        }

        // 条形码（各自使用专属背景图缩略图）
        for kind in BarcodeKind.oneDimensional {
            items.append(
                TemplateCardItem(
                    id: "bar_\(kind.rawValue)",
                    mode: .barcode(kind),
                    code: Self.barcodeBadgeCode(for: kind),
                    badgeLabel: L10n.Create.sectionBarcode,
                    title: kind.title,
                    subtitle: L10n.Create.subtitleBarcode,
                    textureAsset: "BarcodeCard_\(kind.rawValue)",
                    listCategory: .barcode
                )
            )
        }

        return items
    }

    private var filteredListTemplates: [TemplateCardItem] {
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allListTemplates.filter { item in
            let matchesCategory = selectedCategory == .all || item.listCategory == selectedCategory
            let matchesQuery = needle.isEmpty
                || item.title.lowercased().contains(needle)
                || item.subtitle.lowercased().contains(needle)
                || item.code.lowercased().contains(needle)
            return matchesCategory && matchesQuery
        }
    }

    private var canvasBackground: Color {
        colorScheme == .dark ? Theme.Palette.background : Color(hex: 0xF5F5F7)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                VStack(spacing: 0) {
                    topNavigationBar

                    if displayMode == .cards {
                        cardDeckModeView
                            .transition(.opacity)
                    } else {
                        allTemplatesListView
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(isIslandMenuPresented && !reduceMotion ? 0.955 : 1.0, anchor: .leading)
                .offset(x: isIslandMenuPresented && !reduceMotion ? -10 : 0)
                .animation(
                    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.82),
                    value: isIslandMenuPresented
                )

                RightEdgeIslandMenuOverlay(
                    isPresented: $isIslandMenuPresented,
                    items: quickQRMenuItems,
                    defaultHint: L10n.Create.cardTapToCreate
                ) { selected in
                    handleIslandMenuSelection(selected)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    canvasBackground.ignoresSafeArea()
                    SharkSwarmBackground().ignoresSafeArea()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(item: $destination) { mode in
                destinationView(for: mode)
                    .secondaryPageChrome()
            }
            .navigationDestination(item: $selectedRecord) { record in
                HistoryDetailView(record: record)
                    .secondaryPageChrome()
            }
            .navigationDestination(isPresented: $showingAllPlatforms) {
                CreatePlatformListView()
                    .environment(\.tabBarInset, 0)
                    .secondaryPageChrome()
            }
            .sheet(isPresented: $showingCustom) {
                NavigationStack {
                    CreateFormView(mode: .custom)
                        .environment(\.tabBarInset, 0)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button(L10n.Common.close) { showingCustom = false }
                            }
                        }
                }
            }
            .onAppear {
                if deckCards.isEmpty {
                    refreshDeckCards()
                }
                applyDebugRoute()
            }
            .onChange(of: deckFilter) { _, _ in
                withAnimation(Theme.Motion.snappy) {
                    refreshDeckCards()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .closeCreateFlow)) { _ in
                destination = nil
                showingAllPlatforms = false
                showingCustom = false
                isIslandMenuPresented = false
            }
            .sensoryFeedback(.selection, trigger: displayMode)
        }
    }



    // MARK: - 顶部导航栏（左：模板 / 全部模板；右：系统下拉筛选 + 快捷添加）

    private var topNavigationBar: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                navTabButton(title: L10n.Create.navTemplates, mode: .cards)
                navTabButton(title: L10n.Create.navAllTemplates, mode: .list)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                filterMenuButton
                navAddButton
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    private func navTabButton(title: String, mode: DisplayMode) -> some View {
        let isSelected = displayMode == mode
        return Button {
            withAnimation(Theme.Motion.snappy) {
                displayMode = mode
            }
        } label: {
            Text(title)
                .font(.system(size: isSelected ? 24 : 18, weight: isSelected ? .bold : .semibold))
                .tracking(-0.3)
                .foregroundStyle(isSelected ? Theme.Palette.textPrimary : Theme.Palette.textSecondary.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .contentTransition(.interpolate)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// 导航栏右上角系统下拉筛选菜单：支持全部 / 常用 / 社交 / 条形码筛选。
    private var filterMenuButton: some View {
        let isFiltered = deckFilter != .all
        let monochromeTint = colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F)
        return Menu {
            ForEach(DeckFilter.allCases) { filter in
                Button {
                    withAnimation(Theme.Motion.snappy) {
                        deckFilter = filter
                        if displayMode == .list {
                            switch filter {
                            case .all: selectedCategory = .all
                            case .popular: selectedCategory = .popular
                            case .social: selectedCategory = .social
                            case .barcode: selectedCategory = .barcode
                            }
                        }
                    }
                } label: {
                    Label {
                        Text(filter.title)
                    } icon: {
                        Image(systemName: deckFilter == filter ? "checkmark" : filter.symbolName)
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(monochromeTint)
                    }
                }
                .tint(monochromeTint)
            }
        } label: {
            ZStack {
                Circle()
                    .fill(
                        isFiltered
                            ? (colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                            : (colorScheme == .dark ? Theme.Palette.surfaceElevated : Color.white)
                    )
                    .frame(width: 34, height: 34)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.08), radius: 10, x: 0, y: 3)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isFiltered ? Color.clear : Theme.Palette.border.opacity(0.6),
                                lineWidth: 0.75
                            )
                    )

                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(
                        isFiltered
                            ? (colorScheme == .dark ? Color(hex: 0x0D0D0F) : Color.white)
                            : (colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                    )
            }
            .contentShape(Circle())
        }
        .tint(monochromeTint)
        .symbolRenderingMode(.monochrome)
        .accessibilityLabel(L10n.History.menuFilterTitle)
        .accessibilityValue(deckFilter.title)
    }

    // MARK: - 视图 1：模板（全部 38 张码模板 3D 层叠卡片舞台）

    private var cardDeckModeView: some View {
        LuxuryTagCardDeckView(
            cards: $deckCards,
            enableSwipeDownDelete: false,
            cornerRadius: 34,
            onTapCard: { card in
                openDeckCard(card)
            },
            onTapAction: { card in
                openDeckCard(card)
            }
        )
        .id(deckFilter)
        .padding(.horizontal, 24)
        .padding(.top, 52)
        .padding(.bottom, max(tabBarInset, 62) + 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openDeckCard(_ card: LuxuryTagCardModel) {
        if let raw = card.brandTypeRaw, let type = CreateType(rawValue: raw) {
            open(.type(type))
        } else if let raw = card.barcodeKindRaw, let kind = BarcodeKind(rawValue: raw) {
            open(.barcode(kind))
        }
    }

    // MARK: - 视图 2：全部模板（列表模式）

    private var allTemplatesListView: some View {
        VStack(spacing: 10) {
            // 搜索栏
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)

                TextField(L10n.Create.searchPlatforms, text: $searchQuery)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
            )
            .padding(.horizontal, Theme.Spacing.pageMargin)

            // 分类筛选胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ListCategory.allCases) { category in
                        let isSelected = selectedCategory == category
                        Button {
                            withAnimation(Theme.Motion.snappy) {
                                selectedCategory = category
                            }
                        } label: {
                            Text(category.title)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(
                                    isSelected
                                        ? (colorScheme == .dark ? Color(hex: 0x0D0D0F) : Color.white)
                                        : Theme.Palette.textSecondary
                                )
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(
                                            isSelected
                                                ? Theme.Palette.textPrimary
                                                : Theme.Palette.surfaceElevated
                                        )
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            isSelected ? Color.clear : Theme.Palette.border.opacity(0.75),
                                            lineWidth: 0.75
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
            }

            // 模板列表
            ScrollView {
                LazyVStack(spacing: 10) {
                    if let latest = generatedRecords.first, selectedCategory == .all, searchQuery.isEmpty {
                        recentListRow(record: latest)
                    }

                    ForEach(filteredListTemplates) { item in
                        templateListRow(item: item)
                    }

                    // 完整 24+ 社交平台入口
                    if selectedCategory == .all || selectedCategory == .social {
                        morePlatformsRow
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, 4)
            }
            .contentMargins(.bottom, max(tabBarInset, 62) + 16, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func templateListRow(item: TemplateCardItem) -> some View {
        Button {
            open(item.mode, source: item.sourceID)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Image(item.textureAsset)
                        .resizable()
                        .scaledToFill()
                    Color.black.opacity(0.36)
                    templateIcon(for: item.mode, size: 20)
                        .foregroundStyle(.white)
                }
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(item.title)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .lineLimit(1)

                        Text(item.code)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Theme.Palette.surfaceSunken)
                            )
                    }

                    Text(item.subtitle)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary.opacity(0.6))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.14 : 0.03), radius: 10, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.985))
        .heroTransitionSource(id: item.sourceID, in: heroNamespace)
        .accessibilityLabel(item.title)
    }

    private var morePlatformsRow: some View {
        Button {
            showingAllPlatforms = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Theme.Palette.surfaceSunken)
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                }
                .frame(width: 50, height: 50)

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.Create.sectionSocial)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(L10n.Create.more)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary.opacity(0.6))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.985))
    }

    private func recentListRow(record: ScanRecord) -> some View {
        Button {
            selectedRecord = record
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let image = record.regeneratedImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Image(systemName: "qrcode")
                            .resizable()
                            .scaledToFit()
                            .padding(6)
                            .foregroundStyle(Theme.Palette.textPrimary)
                    }
                }
                .frame(width: 42, height: 42)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Theme.Palette.border.opacity(0.6), lineWidth: 0.75)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Create.sectionRecent)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Text(record.displayTitle)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary.opacity(0.6))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.985))
    }

    // MARK: - 导航栏右上角圆形添加按钮

    private var navAddButton: some View {
        Button {
            openIslandMenu()
        } label: {
            ZStack {
                Circle()
                    .fill(colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                    .frame(width: 34, height: 34)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.12), radius: 8, x: 0, y: 3)

                PlusMark(size: 16)
                    .foregroundStyle(colorScheme == .dark ? Color(hex: 0x0D0D0F) : .white)
            }
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .accessibilityLabel(L10n.Create.add)
    }

    private func openIslandMenu() {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.8)) {
            isIslandMenuPresented = true
        }
    }

    private func handleIslandMenuSelection(_ item: IslandMenuItem) {
        switch item.id {
        case "wifi":
            open(.type(.wifi))
        case "website":
            open(.type(.website))
        case "text":
            open(.type(.text))
        case "contact":
            open(.type(.contact))
        case "phone":
            open(.type(.phone))
        case "email":
            open(.type(.email))
        case "sms":
            open(.type(.sms))
        case "location":
            open(.type(.location))
        case "ean13":
            open(.barcode(.ean13))
        case "ean8":
            open(.barcode(.ean8))
        case "code128":
            open(.barcode(.code128))
        case "code39":
            open(.barcode(.code39))
        case "custom":
            showingCustom = true
        default:
            break
        }
    }

    // MARK: - 图标与路由辅助

    @ViewBuilder
    private func templateIcon(for mode: CreateMode, size: CGFloat) -> some View {
        switch mode {
        case .type(let type):
            BrandMark(type: type, size: size)
        case .barcode(let kind):
            BarcodeMark(kind: kind, size: size)
        case .custom:
            Image(systemName: "qrcode")
                .font(.system(size: size, weight: .semibold))
        }
    }

    @ViewBuilder
    private func destinationView(for mode: CreateMode) -> some View {
        if #available(iOS 18.0, *) {
            CreateFormView(mode: mode)
                .navigationTransition(.zoom(sourceID: zoomSourceID ?? mode.heroID, in: heroNamespace))
        } else {
            CreateFormView(mode: mode)
        }
    }

    private func open(_ mode: CreateMode, source: String? = nil) {
        zoomSourceID = source
        destination = mode
    }

    private func applyDebugRoute() {
        #if DEBUG
        guard !didApplyDebugRoute else { return }
        didApplyDebugRoute = true
        if DebugLaunchOptions.openPlatforms {
            showingAllPlatforms = true
            return
        }
        if let raw = DebugLaunchOptions.createType {
            if let type = CreateType(rawValue: raw) {
                destination = .type(type)
            } else if let kind = BarcodeKind(rawValue: raw) {
                destination = .barcode(kind)
            }
            return
        }
        if DebugLaunchOptions.customForm {
            showingCustom = true
            return
        }
        if DebugLaunchOptions.prefillGenerator != nil {
            destination = .type(.website)
        }
        #endif
    }
}

// MARK: - 兼容旧调用点的公共组件

struct CreateEntryTile<Mark: View>: View {

    let title: String
    let tint: Color
    let action: () -> Void
    @ViewBuilder let mark: () -> Mark

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(tint.opacity(0.12))
                    mark()
                        .foregroundStyle(tint)
                }
                .frame(width: 44, height: 44)

                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.66)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(title)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Theme.Motion.snappy, value: configuration.isPressed)
    }
}

extension View {
    @ViewBuilder
    func heroTransitionSource(id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

// MARK: - 独立可复用组件：右侧有机鱼眼液态玻璃灵动岛弹出菜单

public struct IslandMenuItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let hint: String?

    public init(id: String = UUID().uuidString, title: String, systemImage: String, hint: String? = nil) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.hint = hint
    }
}

public struct RightEdgeIslandMenuModifier: ViewModifier {
    public let items: [IslandMenuItem]
    public var buttonSystemImage: String
    public var defaultHint: String
    public var buttonBottomPadding: CGFloat
    public var buttonTrailingPadding: CGFloat
    public var enableCanvasDepthEffect: Bool
    public let onSelect: (IslandMenuItem) -> Void

    @State private var isPresented: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private let haptic = UISelectionFeedbackGenerator()

    public func body(content: Content) -> some View {
        ZStack {
            content
                .scaleEffect(isPresented && enableCanvasDepthEffect && !reduceMotion ? 0.955 : 1.0, anchor: .leading)
                .offset(x: isPresented && enableCanvasDepthEffect && !reduceMotion ? -10 : 0)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: isPresented && enableCanvasDepthEffect && !reduceMotion ? 32 : 0,
                        style: .continuous
                    )
                )
                .animation(
                    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.82),
                    value: isPresented
                )

            HStack {
                Spacer()
                Color.clear
                    .frame(width: 22)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 14)
                            .onEnded { value in
                                if value.translation.width < -24 && !isPresented {
                                    openIsland()
                                }
                            }
                    )
            }
            .allowsHitTesting(!isPresented)

            floatingTriggerButton

            RightEdgeIslandMenuOverlay(
                isPresented: $isPresented,
                items: items,
                defaultHint: defaultHint,
                onSelect: onSelect
            )
        }
    }

    private var floatingTriggerButton: some View {
        let bgColor: Color = colorScheme == .dark ? .white : Color(white: 0.08)
        let fgColor: Color = colorScheme == .dark ? Color(white: 0.08) : .white

        return VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    openIsland()
                } label: {
                    Image(systemName: buttonSystemImage)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(fgColor)
                        .frame(width: 56, height: 56)
                        .background(bgColor, in: Circle())
                        .overlay {
                            Circle()
                                .strokeBorder(fgColor.opacity(0.18), lineWidth: 0.6)
                        }
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.24), radius: 14, y: 6)
                }
                .buttonStyle(IslandSpringPressStyle(pressedScale: 0.86))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onEnded { value in
                            if value.translation.width < -18 {
                                openIsland()
                            }
                        }
                )
                .scaleEffect(isPresented ? 0.65 : 1.0)
                .opacity(isPresented ? 0.0 : 1.0)
                .allowsHitTesting(!isPresented)
                .animation(
                    reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.3, dampingFraction: 0.78),
                    value: isPresented
                )
                .padding(.trailing, buttonTrailingPadding)
                .padding(.bottom, buttonBottomPadding)
            }
        }
    }

    private func openIsland() {
        haptic.selectionChanged()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.8)) {
            isPresented = true
        }
    }
}

public extension View {
    func rightEdgeIslandMenu(
        items: [IslandMenuItem],
        buttonSystemImage: String = "plus",
        defaultHint: String = "轻点新建",
        buttonBottomPadding: CGFloat = 28,
        buttonTrailingPadding: CGFloat = 20,
        enableCanvasDepthEffect: Bool = true,
        onSelect: @escaping (IslandMenuItem) -> Void
    ) -> some View {
        modifier(
            RightEdgeIslandMenuModifier(
                items: items,
                buttonSystemImage: buttonSystemImage,
                defaultHint: defaultHint,
                buttonBottomPadding: buttonBottomPadding,
                buttonTrailingPadding: buttonTrailingPadding,
                enableCanvasDepthEffect: enableCanvasDepthEffect,
                onSelect: onSelect
            )
        )
    }
}

public struct RightEdgeIslandMenuOverlay: View {
    @Binding public var isPresented: Bool
    public let items: [IslandMenuItem]
    public var defaultHint: String
    public var accentColor: Color
    public let onSelect: (IslandMenuItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var glassSelectionNS

    @State private var activeIndex: Int = 0
    @State private var scrubY: CGFloat?
    @State private var isScrubbing: Bool = false

    private let baseRowStride: CGFloat = 42
    private let baseIconSize: CGFloat = 30
    private let baseVerticalInset: CGFloat = 54
    private let islandWidth: CGFloat = 82
    private let haptic = UISelectionFeedbackGenerator()
    @State private var containerHeight: CGFloat = 844

    public init(
        isPresented: Binding<Bool>,
        items: [IslandMenuItem],
        defaultHint: String = "轻点新建",
        accentColor: Color = .accentColor,
        onSelect: @escaping (IslandMenuItem) -> Void
    ) {
        self._isPresented = isPresented
        self.items = items
        self.defaultHint = defaultHint
        self.accentColor = accentColor
        self.onSelect = onSelect
    }

    private var verticalInset: CGFloat {
        items.count > 10 ? 36 : baseVerticalInset
    }

    private var rowStride: CGFloat {
        let count = CGFloat(max(1, items.count))
        let maxUsable = max(320, containerHeight - 130 - verticalInset * 2)
        return min(baseRowStride, max(32, maxUsable / count))
    }

    private var islandHeight: CGFloat {
        CGFloat(max(1, items.count)) * rowStride + verticalInset * 2
    }

    private func centerY(for index: Int) -> CGFloat {
        verticalInset + (CGFloat(index) + 0.5) * rowStride
    }

    private var activeFocalY: CGFloat {
        if let scrubY {
            return max(verticalInset, min(islandHeight - verticalInset, scrubY))
        }
        return centerY(for: safeActiveIndex)
    }

    private var safeActiveIndex: Int {
        guard !items.isEmpty else { return 0 }
        return max(0, min(items.count - 1, activeIndex))
    }

    private func fisheyeScale(for index: Int) -> CGFloat {
        guard !reduceMotion else { return 1.0 }
        let dist = abs(centerY(for: index) - activeFocalY) / rowStride
        if dist >= 1.85 { return 1.0 }
        let factor = cos((dist / 1.85) * (.pi / 2))
        return 1.0 + 0.56 * pow(max(0, factor), 1.4)
    }

    private func fisheyeShiftX(for index: Int) -> CGFloat {
        guard !reduceMotion else { return 0 }
        return -(fisheyeScale(for: index) - 1.0) * 14
    }

    private var glassStrokeColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.08)
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                Color.black.opacity(isPresented ? 0.22 : 0.0)
                    .ignoresSafeArea()
                    .allowsHitTesting(isPresented)
                    .onTapGesture { dismissIsland() }

                if isPresented && !items.isEmpty {
                    HStack(alignment: .center, spacing: 0) {
                        Spacer(minLength: 0)

                        floatingLabelCard
                            .padding(.trailing, 12)

                        islandBody
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .onAppear {
                containerHeight = geo.size.height
                haptic.prepare()
            }
            .onChange(of: geo.size.height) { _, newHeight in
                containerHeight = newHeight
            }
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.8),
            value: isPresented
        )
    }

    private var floatingLabelCard: some View {
        let item = items[safeActiveIndex]
        let yOffset = activeFocalY - islandHeight * 0.5

        let labelContent = VStack(alignment: .trailing, spacing: 3) {
            Text(item.title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .id("island_title_\(item.id)")
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .move(edge: .top).combined(with: .opacity)
                ))

            HStack(spacing: 5) {
                Text(item.hint ?? defaultHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Image(systemName: "plus.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accentColor)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)

        return applyCardGlass(to: labelContent)
            .shadow(color: Color.black.opacity(0.18), radius: 14, y: 6)
            .offset(y: yOffset)
            .animation(reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.24, dampingFraction: 0.82), value: safeActiveIndex)
            .animation(reduceMotion ? .easeInOut(duration: 0.16) : .interactiveSpring(response: 0.20, dampingFraction: 0.84), value: yOffset)
            .onTapGesture { commitSelection(item) }
    }

    private var islandBody: some View {
        let focalRatio = activeFocalY / max(1, islandHeight)
        let bulge: CGFloat = reduceMotion ? 0 : (isScrubbing ? 15 : 10)
        let shape = StandaloneRightEdgeIslandShape(focalYRatio: focalRatio, bulgeDepth: bulge)

        let iconsStack = VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                islandIconNode(item: item, index: idx)
                    .frame(height: rowStride)
            }
        }
        .padding(.vertical, verticalInset)
        .padding(.trailing, 15)
        .frame(width: islandWidth, height: islandHeight, alignment: .trailing)

        return applyIslandGlass(to: iconsStack, shape: shape)
            .shadow(color: Color.black.opacity(0.24), radius: 22, x: -6, y: 8)
            .contentShape(Rectangle())
            .highPriorityGesture(scrubAndTapGesture)
    }

    @ViewBuilder
    private func applyCardGlass<Content: View>(to content: Content) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: cardShape)
                .overlay { cardShape.strokeBorder(glassStrokeColor, lineWidth: 0.6) }
        } else {
            content
                .background(.ultraThinMaterial, in: cardShape)
                .overlay { cardShape.strokeBorder(glassStrokeColor, lineWidth: 0.6) }
        }
    }

    @ViewBuilder
    private func applyIslandGlass<Content: View>(to content: Content, shape: StandaloneRightEdgeIslandShape) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: shape)
                .overlay {
                    shape
                        .stroke(glassStrokeColor, lineWidth: 0.6)
                        .allowsHitTesting(false)
                }
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    shape
                        .stroke(glassStrokeColor, lineWidth: 0.6)
                        .allowsHitTesting(false)
                }
        }
    }

    private func islandIconNode(item: IslandMenuItem, index: Int) -> some View {
        let isFocused = safeActiveIndex == index
        let scale = fisheyeScale(for: index)
        let shiftX = fisheyeShiftX(for: index)

        let lensTop: Color = colorScheme == .dark ? Color.white : Color(white: 0.14)
        let lensBottom: Color = colorScheme == .dark ? Color(white: 0.86) : Color(white: 0.04)
        let focusedFg: Color = colorScheme == .dark ? Color(white: 0.06) : Color.white
        let idleFg: Color = colorScheme == .dark ? Color.white.opacity(0.82) : Color.black.opacity(0.82)
        let idleBg: Color = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)

        return ZStack {
            if isFocused {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [lensTop, lensBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: baseIconSize + 4, height: baseIconSize + 4)
                    .overlay {
                        Circle().strokeBorder(glassStrokeColor, lineWidth: 0.9)
                    }
                    .shadow(color: Color.black.opacity(0.24), radius: 8, y: 2)
                    .matchedGeometryEffect(id: "islandGlassLens", in: glassSelectionNS)
            } else {
                Circle()
                    .fill(idleBg)
                    .frame(width: baseIconSize, height: baseIconSize)
            }

            Image(systemName: item.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isFocused ? focusedFg : idleFg)
        }
        .scaleEffect(scale)
        .offset(x: shiftX)
        .animation(
            reduceMotion ? .easeInOut(duration: 0.14) : .interactiveSpring(response: 0.22, dampingFraction: 0.78),
            value: isFocused
        )
        .animation(
            reduceMotion ? .easeInOut(duration: 0.14) : .interactiveSpring(response: 0.20, dampingFraction: 0.80),
            value: scale
        )
        .accessibilityElement()
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
    }

    private var scrubAndTapGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                isScrubbing = true
                let y = value.location.y
                scrubY = y
                let rawIdx = Int(floor((y - verticalInset) / rowStride))
                let clamped = max(0, min(items.count - 1, rawIdx))
                if activeIndex != clamped {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.12) : .interactiveSpring(response: 0.22, dampingFraction: 0.80)) {
                        activeIndex = clamped
                    }
                    haptic.selectionChanged()
                    haptic.prepare()
                }
            }
            .onEnded { value in
                let y = value.location.y
                let rawIdx = Int(floor((y - verticalInset) / rowStride))
                let clamped = max(0, min(items.count - 1, rawIdx))
                let travel = hypot(value.translation.width, value.translation.height)
                let isTap = travel < 10
                let isInsideBand = value.location.x > -56 && value.location.x <= islandWidth + 28
                    && y >= verticalInset - 24
                    && y <= islandHeight - verticalInset + 24

                withAnimation(reduceMotion ? .easeInOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.82)) {
                    activeIndex = clamped
                    isScrubbing = false
                    scrubY = nil
                }

                if value.location.x < -64 {
                    dismissIsland()
                } else if isTap && isInsideBand && items.indices.contains(clamped) {
                    commitSelection(items[clamped])
                }
            }
    }

    private func commitSelection(_ item: IslandMenuItem) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismissIsland()
        onSelect(item)
    }

    private func dismissIsland() {
        isScrubbing = false
        scrubY = nil
        withAnimation(reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.82)) {
            isPresented = false
        }
    }
}

private struct StandaloneRightEdgeIslandShape: Shape {
    var focalYRatio: CGFloat
    var bulgeDepth: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(focalYRatio, bulgeDepth) }
        set {
            focalYRatio = newValue.first
            bulgeDepth = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let shoulderH = min(54, h * 0.14)
        let peakY = max(shoulderH + 24, min(h - shoulderH - 24, h * focalYRatio))
        let baseLeftX = w - 60
        let peakLeftX = max(4, baseLeftX - bulgeDepth)

        var p = Path()
        p.move(to: CGPoint(x: w, y: 0))
        p.addCurve(
            to: CGPoint(x: baseLeftX, y: shoulderH),
            control1: CGPoint(x: w, y: shoulderH * 0.42),
            control2: CGPoint(x: baseLeftX, y: shoulderH * 0.48)
        )
        p.addCurve(
            to: CGPoint(x: peakLeftX, y: peakY),
            control1: CGPoint(x: baseLeftX, y: shoulderH + (peakY - shoulderH) * 0.45),
            control2: CGPoint(x: peakLeftX, y: peakY - (peakY - shoulderH) * 0.36)
        )
        p.addCurve(
            to: CGPoint(x: baseLeftX, y: h - shoulderH),
            control1: CGPoint(x: peakLeftX, y: peakY + (h - shoulderH - peakY) * 0.36),
            control2: CGPoint(x: baseLeftX, y: h - shoulderH - (h - shoulderH - peakY) * 0.45)
        )
        p.addCurve(
            to: CGPoint(x: w, y: h),
            control1: CGPoint(x: baseLeftX, y: h - shoulderH * 0.48),
            control2: CGPoint(x: w, y: h - shoulderH * 0.42)
        )
        p.closeSubpath()
        return p
    }
}

private struct IslandSpringPressStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.66), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
            }
    }
}

// MARK: - 独立可复用组件：全幅大图高级黑白灰标签卡片 + 3D 层叠滑卡舞台 + 下滑细颗粒粒子消散删除

public enum LuxuryCardBackground: Hashable, Sendable {
    case imageName(String)
    case gradient(top: Color, bottom: Color)

    public static let obsidianSilver = LuxuryCardBackground.gradient(
        top: Color(red: 0.24, green: 0.25, blue: 0.28),
        bottom: Color(red: 0.07, green: 0.07, blue: 0.09)
    )
    public static let titaniumSlate = LuxuryCardBackground.gradient(
        top: Color(red: 0.30, green: 0.32, blue: 0.36),
        bottom: Color(red: 0.10, green: 0.11, blue: 0.13)
    )
    public static let graphiteBronze = LuxuryCardBackground.gradient(
        top: Color(red: 0.28, green: 0.25, blue: 0.22),
        bottom: Color(red: 0.08, green: 0.07, blue: 0.07)
    )
}

public struct LuxuryTagCardModel: Identifiable, Hashable, Sendable {
    public let id: String
    public var badge: String
    public var topMeta: String
    public var metaLine: String
    public var title: String
    public var summary: String
    public var footerText: String
    public var symbolName: String
    public var actionIcon: String
    public var background: LuxuryCardBackground
    public var brandTypeRaw: String?
    public var barcodeKindRaw: String?

    public init(
        id: String = UUID().uuidString,
        badge: String,
        topMeta: String,
        metaLine: String,
        title: String,
        summary: String,
        footerText: String,
        symbolName: String = "wave.3.right",
        actionIcon: String = "arrow.up.right",
        background: LuxuryCardBackground = .obsidianSilver,
        brandTypeRaw: String? = nil,
        barcodeKindRaw: String? = nil
    ) {
        self.id = id
        self.badge = badge
        self.topMeta = topMeta
        self.metaLine = metaLine
        self.title = title
        self.summary = summary
        self.footerText = footerText
        self.symbolName = symbolName
        self.actionIcon = actionIcon
        self.background = background
        self.brandTypeRaw = brandTypeRaw
        self.barcodeKindRaw = barcodeKindRaw
    }
}

/// 卡片背景图降采样缓存：限制内存上限并响应系统内存警告，避免 38 张高分卡片同时驻留内存。
private final class CardBackgroundImageCache: @unchecked Sendable {
    static let shared = CardBackgroundImageCache()

    private let cache = NSCache<NSString, UIImage>()
    private var memoryWarningToken: NSObjectProtocol?

    private init() {
        cache.countLimit = 10
        cache.totalCostLimit = 20 * 1024 * 1024
        memoryWarningToken = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.cache.removeAllObjects()
        }
    }

    deinit {
        if let memoryWarningToken {
            NotificationCenter.default.removeObserver(memoryWarningToken)
        }
    }

    func cachedImage(for name: String) -> UIImage? {
        cache.object(forKey: name as NSString)
    }

    func loadImage(named name: String, targetSize: CGSize) async -> UIImage? {
        if let existing = cache.object(forKey: name as NSString) {
            return existing
        }
        return await Task.detached(priority: .utility) { [weak self] in
            guard let raw = UIImage(named: name) else { return nil }
            let safeW = max(120, targetSize.width)
            let safeH = max(160, targetSize.height)
            let thumbnail = raw.preparingThumbnail(of: CGSize(width: safeW, height: safeH)) ?? raw
            let cost = thumbnail.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
            self?.cache.setObject(thumbnail, forKey: name as NSString, cost: cost)
            return thumbnail
        }.value
    }

    func prefetch(names: [String], targetSize: CGSize) {
        for name in names where cache.object(forKey: name as NSString) == nil {
            Task.detached(priority: .background) { [weak self] in
                guard let self else { return }
                _ = await self.loadImage(named: name, targetSize: targetSize)
            }
        }
    }
}

public struct LuxuryTagCardView: View {
    public let card: LuxuryTagCardModel
    public var cornerRadius: CGFloat
    public var isFront: Bool
    public var onTapCard: () -> Void
    public var onTapAction: () -> Void

    @State private var loadedImage: UIImage?

    public init(
        card: LuxuryTagCardModel,
        cornerRadius: CGFloat = 30,
        isFront: Bool = true,
        onTapCard: @escaping () -> Void = {},
        onTapAction: @escaping () -> Void = {}
    ) {
        self.card = card
        self.cornerRadius = cornerRadius
        self.isFront = isFront
        self.onTapCard = onTapCard
        self.onTapAction = onTapAction
    }

    private var imageAssetName: String? {
        if case .imageName(let name) = card.background {
            return name
        }
        return nil
    }

    public var body: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { bgGeo in
                backgroundLayer
                    .frame(width: bgGeo.size.width, height: bgGeo.size.height)
                    .clipped()
                    .task(id: imageAssetName) {
                        guard let name = imageAssetName else {
                            loadedImage = nil
                            return
                        }
                        if let cached = CardBackgroundImageCache.shared.cachedImage(for: name) {
                            loadedImage = cached
                            return
                        }
                        let target = CGSize(
                            width: max(320, bgGeo.size.width * 2.0),
                            height: max(480, bgGeo.size.height * 2.0)
                        )
                        let decoded = await CardBackgroundImageCache.shared.loadImage(named: name, targetSize: target)
                        if !Task.isCancelled {
                            loadedImage = decoded
                        }
                    }
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.52), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 110)

                Spacer(minLength: 0)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: Color.black.opacity(0.62), location: 0.45),
                        .init(color: Color.black.opacity(0.92), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 210)
            }
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                cardTopBar
                Spacer(minLength: 0)
                cardBottomCaption
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
        }
        .shadow(color: Color.black.opacity(isFront ? 0.24 : 0.14), radius: isFront ? 18 : 6, y: isFront ? 8 : 3)
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onTapGesture { onTapCard() }
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        switch card.background {
        case .imageName(let name):
            if let image = loadedImage ?? CardBackgroundImageCache.shared.cachedImage(for: name) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color(white: 0.16), Color(white: 0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        case .gradient(let top, let bottom):
            ZStack {
                LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(
                    colors: [Color.white.opacity(0.16), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 260
                )
            }
        }
    }

    @ViewBuilder
    private func cardSymbol(size: CGFloat) -> some View {
        if let raw = card.brandTypeRaw, let type = CreateType(rawValue: raw) {
            BrandMark(type: type, size: size)
        } else if let raw = card.barcodeKindRaw, let kind = BarcodeKind(rawValue: raw) {
            BarcodeMark(kind: kind, size: size)
        } else {
            Image(systemName: card.symbolName)
                .font(.system(size: size, weight: .medium))
        }
    }

    private var cardTopBar: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color.black.opacity(0.55))
                .frame(width: 40, height: 40)
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8)
                }
                .overlay {
                    cardSymbol(size: 18)
                        .foregroundStyle(.white)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(card.badge)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.white)
                Text(card.topMeta)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            Spacer()

            Button(action: onTapAction) {
                Image(systemName: card.actionIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(white: 0.08))
                    .frame(width: 38, height: 38)
                    .background(Color.white, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var cardBottomCaption: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                cardSymbol(size: 12)
                Text(card.metaLine)
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(Color.white.opacity(0.74))

            Text(card.title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(2)

            Text(card.summary)
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.76))
                .lineSpacing(3)
                .lineLimit(2)

            HStack {
                Text(card.footerText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.84))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.72))
            }
            .padding(.top, 4)
        }
    }
}

private enum StandaloneDeckDragAxis { case undecided, horizontal, verticalDelete }

public struct LuxuryTagCardDeckView: View {
    @Binding public var cards: [LuxuryTagCardModel]
    public var enableSwipeDownDelete: Bool
    public var swipeDeleteHint: String
    public var releaseDeleteHint: String
    public var cornerRadius: CGFloat
    public var onTapCard: (LuxuryTagCardModel) -> Void
    public var onTapAction: (LuxuryTagCardModel) -> Void
    public var onDelete: ((LuxuryTagCardModel) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var cursor: Int = 0
    @State private var dragOffset: CGSize = .zero
    @State private var dragAxis: StandaloneDeckDragAxis = .undecided
    @State private var isDeleteArmed: Bool = false
    @State private var pendingLastDeleteID: String?
    @State private var disintegratingTasks: [StandaloneDisintegrationTask] = []

    private let stageSpaceName = "luxuryTagCardDeckStage"
    private let deleteThreshold: CGFloat = 94
    private let stackScaleStep: CGFloat = 0.055
    private let stackLift: CGFloat = 16
    private let deleteHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let swipeHaptic = UISelectionFeedbackGenerator()

    public init(
        cards: Binding<[LuxuryTagCardModel]>,
        enableSwipeDownDelete: Bool = true,
        swipeDeleteHint: String = "继续下滑删除",
        releaseDeleteHint: String = "松手删除卡片",
        cornerRadius: CGFloat = 30,
        onTapCard: @escaping (LuxuryTagCardModel) -> Void = { _ in },
        onTapAction: @escaping (LuxuryTagCardModel) -> Void = { _ in },
        onDelete: ((LuxuryTagCardModel) -> Void)? = nil
    ) {
        self._cards = cards
        self.enableSwipeDownDelete = enableSwipeDownDelete
        self.swipeDeleteHint = swipeDeleteHint
        self.releaseDeleteHint = releaseDeleteHint
        self.cornerRadius = cornerRadius
        self.onTapCard = onTapCard
        self.onTapAction = onTapAction
        self.onDelete = onDelete
    }

    private var visibleStack: [(depth: Int, card: LuxuryTagCardModel)] {
        guard !cards.isEmpty else { return [] }
        let safeCursor = ((cursor % cards.count) + cards.count) % cards.count
        return (0..<min(3, cards.count)).compactMap { d in
            let item = cards[(safeCursor + d) % cards.count]
            return item.id == pendingLastDeleteID ? nil : (d, item)
        }
    }

    private var isDownwardDeleteDrag: Bool {
        enableSwipeDownDelete && dragAxis == .verticalDelete && dragOffset.height > 10
    }

    private var deleteProgress: CGFloat {
        isDownwardDeleteDrag ? min(1.0, dragOffset.height / deleteThreshold) : 0
    }

    public var body: some View {
        let dragProgress = isDownwardDeleteDrag ? deleteProgress * 0.85 : min(0.94, abs(dragOffset.width) / 245.0)

        GeometryReader { geo in
            let cardSize = CGSize(width: max(0, geo.size.width), height: max(0, geo.size.height))
            ZStack {
                ForEach(visibleStack.reversed(), id: \.card.id) { entry in
                    let depth = entry.depth
                    let isFront = depth == 0
                    let level = max(0, CGFloat(depth) - dragProgress)
                    let d = hypot(dragOffset.width, 14) - 14
                    let frontArcY = (isFront && !reduceMotion)
                        ? (isDownwardDeleteDrag ? dragOffset.height : d * (d * 0.0011 - 0.42))
                        : 0
                    let frontX = (isFront && !reduceMotion)
                        ? (isDownwardDeleteDrag ? dragOffset.width * 0.16 : (cards.count > 1 ? dragOffset.width : dragOffset.width * 0.22))
                        : 0
                    let frontAngle = (isFront && !reduceMotion && !isDownwardDeleteDrag && cards.count > 1)
                        ? Double(max(-38, min(38, dragOffset.width * 0.075)))
                        : 0
                    let scale = isFront
                        ? (isDownwardDeleteDrag && !reduceMotion ? (1.0 - deleteProgress * 0.05) : 1.0)
                        : (1.0 - stackScaleStep * level)

                    LuxuryTagCardView(
                        card: entry.card,
                        cornerRadius: cornerRadius,
                        isFront: isFront,
                        onTapCard: { if isFront && dragAxis == .undecided { onTapCard(entry.card) } },
                        onTapAction: { if isFront { onTapAction(entry.card) } }
                    )
                    .frame(width: cardSize.width, height: cardSize.height)
                    .scaleEffect(scale, anchor: (isFront && isDownwardDeleteDrag) ? .center : .top)
                    .offset(x: frontX, y: isFront ? frontArcY : (-stackLift * level))
                    .rotationEffect(.degrees(frontAngle))
                    .opacity(isFront && isDownwardDeleteDrag && !reduceMotion ? Double(1.0 - deleteProgress * 0.14) : 1.0)
                    .zIndex(Double(3 - depth))
                    .allowsHitTesting(isFront)
                }

                ForEach(disintegratingTasks) { task in
                    StandaloneCardParticleDisintegrationView(task: task)
                }

                if isDownwardDeleteDrag {
                    deleteHintCapsule
                }
            }
            .frame(width: cardSize.width, height: cardSize.height, alignment: .center)
            .contentShape(Rectangle())
            .coordinateSpace(name: stageSpaceName)
            .simultaneousGesture(flingDragGesture(cardSize: cardSize))
            .onAppear {
                deleteHaptic.prepare()
                swipeHaptic.prepare()
                prefetchVisibleWindow(cardSize: cardSize)
            }
            .onChange(of: cursor) { _, _ in
                prefetchVisibleWindow(cardSize: cardSize)
            }
            .onChange(of: cards.count) { oldCount, newCount in
                if newCount == 0 || newCount > oldCount {
                    cursor = 0; dragOffset = .zero; dragAxis = .undecided; isDeleteArmed = false; pendingLastDeleteID = nil
                } else {
                    cursor = cursor % max(1, newCount)
                }
                prefetchVisibleWindow(cardSize: cardSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func prefetchVisibleWindow(cardSize: CGSize) {
        guard !cards.isEmpty else { return }
        let safeCursor = ((cursor % cards.count) + cards.count) % cards.count
        let windowCount = min(4, cards.count)
        let names: [String] = (0..<windowCount).compactMap { offset in
            if case .imageName(let name) = cards[(safeCursor + offset) % cards.count].background {
                return name
            }
            return nil
        }
        guard !names.isEmpty else { return }
        let target = CGSize(width: max(320, cardSize.width * 2.0), height: max(480, cardSize.height * 2.0))
        CardBackgroundImageCache.shared.prefetch(names: names, targetSize: target)
    }

    private var deleteHintCapsule: some View {
        VStack {
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: isDeleteArmed ? "trash.fill" : "arrow.down")
                    .font(.caption.weight(.semibold))
                Text(isDeleteArmed ? releaseDeleteHint : swipeDeleteHint)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isDeleteArmed ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(isDeleteArmed ? Color.red : Color(.secondarySystemBackground).opacity(0.95), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6) }
            .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
            .scaleEffect(isDeleteArmed ? 1.05 : 0.96)
            .opacity(min(1.0, Double(deleteProgress) * 1.4))
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isDeleteArmed)
        }
        .padding(.bottom, 6)
        .allowsHitTesting(false)
        .zIndex(140)
    }

    private func flingDragGesture(cardSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .named(stageSpaceName))
            .onChanged { val in
                guard visibleStack.first != nil else { return }
                if dragAxis == .undecided && hypot(val.translation.width, val.translation.height) >= 10 {
                    dragAxis = (enableSwipeDownDelete && val.translation.height > 10 && val.translation.height > abs(val.translation.width) * 1.25)
                        ? .verticalDelete
                        : .horizontal
                }
                dragOffset = val.translation
                guard dragAxis == .verticalDelete else { return }
                let armed = val.translation.height >= deleteThreshold
                if armed != isDeleteArmed {
                    isDeleteArmed = armed
                    if armed { deleteHaptic.impactOccurred() }
                }
            }
            .onEnded { val in
                let axis = dragAxis
                dragAxis = .undecided
                guard let card = visibleStack.first?.card else {
                    dragOffset = .zero; isDeleteArmed = false; return
                }
                if axis == .verticalDelete && enableSwipeDownDelete {
                    let downVel = val.predictedEndTranslation.height - val.translation.height
                    if val.translation.height >= deleteThreshold || (downVel > 130 && val.translation.height > 42) {
                        disintegrateCard(card: card, cardSize: cardSize, releaseOffset: val.translation)
                        return
                    }
                }
                isDeleteArmed = false
                guard axis != .verticalDelete, cards.count > 1 else {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) { dragOffset = .zero }
                    return
                }
                let projected = val.predictedEndTranslation.width
                if abs(val.translation.width) > cardSize.width * 0.25 || abs(projected) > 105 {
                    let sign: CGFloat = (val.translation.width + projected) >= 0 ? 1 : -1
                    swipeHaptic.selectionChanged()
                    swipeHaptic.prepare()
                    withAnimation(.easeOut(duration: 0.22)) { dragOffset = CGSize(width: sign * 520, height: 0) }
                    let total = max(1, cards.count)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(190))
                        if sign < 0 {
                            cursor = (cursor + 1) % total
                        } else {
                            cursor = (cursor - 1 + total) % total
                        }
                        dragOffset = .zero
                    }
                } else {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) { dragOffset = .zero }
                }
            }
    }

    private func disintegrateCard(card: LuxuryTagCardModel, cardSize: CGSize, releaseOffset: CGSize) {
        deleteHaptic.impactOccurred(intensity: 0.9)
        deleteHaptic.prepare()
        let snapshotView = LuxuryTagCardView(card: card, cornerRadius: cornerRadius)
            .frame(width: cardSize.width, height: cardSize.height)
        let task = StandaloneDisintegrationTask(
            snapshot: StandaloneCardParticleDisintegrationView.snapshotView(snapshotView, size: cardSize),
            cardSize: cardSize,
            startOffset: releaseOffset,
            cornerRadius: cornerRadius
        )
        disintegratingTasks.append(task)
        let isLast = cards.count <= 1
        let cleanupMs = reduceMotion ? 260 : 980
        dragOffset = .zero
        isDeleteArmed = false

        if isLast {
            pendingLastDeleteID = card.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(cleanupMs))
                disintegratingTasks.removeAll { $0.id == task.id }
                pendingLastDeleteID = nil
                withAnimation(.easeInOut(duration: 0.25)) {
                    cards.removeAll { $0.id == card.id }
                }
                onDelete?(card)
            }
        } else {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.38, dampingFraction: 0.80)) {
                cards.removeAll { $0.id == card.id }
                cursor = cursor % max(1, cards.count)
            }
            onDelete?(card)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(cleanupMs))
                disintegratingTasks.removeAll { $0.id == task.id }
            }
        }
    }
}

private struct StandaloneDisintegrationTask: Identifiable {
    let id = UUID()
    let snapshot: CGImage?
    let cardSize: CGSize
    let startOffset: CGSize
    var cornerRadius: CGFloat = 30
}

private struct StandaloneDustParticle {
    let originX: CGFloat
    let originY: CGFloat
    let vx: CGFloat
    let vy: CGFloat
    let swirlAmp: CGFloat
    let swirlFreq: CGFloat
    let size: CGFloat
    let releaseTime: Double
    let lifeDuration: Double
    let color: Color
}

private struct StandaloneCardParticleDisintegrationView: View {
    let task: StandaloneDisintegrationTask

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate: Date = .now
    @State private var particles: [StandaloneDustParticle] = []
    @State private var reducedFadeOut: Bool = false

    private let totalDuration: Double = 0.96
    private let wipeDuration: Double = 0.38

    var body: some View {
        Group {
            if reduceMotion {
                if let cgImage = task.snapshot {
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .frame(width: task.cardSize.width, height: task.cardSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: task.cornerRadius, style: .continuous))
                        .offset(x: task.startOffset.width * 0.18, y: task.startOffset.height + (reducedFadeOut ? 24 : 0))
                        .opacity(reducedFadeOut ? 0.0 : 1.0)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
                    let wipeProgress = min(1.0, elapsed / wipeDuration)

                    ZStack {
                        if let cgImage = task.snapshot, wipeProgress < 1.0 {
                            Image(decorative: cgImage, scale: 1.0)
                                .resizable()
                                .frame(width: task.cardSize.width, height: task.cardSize.height)
                                .clipShape(RoundedRectangle(cornerRadius: task.cornerRadius, style: .continuous))
                                .mask {
                                    VStack(spacing: 0) {
                                        Color.black
                                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36)
                                        Color.clear.frame(height: max(0, (task.cardSize.height + 36) * wipeProgress - 36))
                                    }
                                    .frame(width: task.cardSize.width, height: task.cardSize.height, alignment: .bottom)
                                }
                                .offset(y: 18 * wipeProgress)
                        }

                        Canvas(rendersAsynchronously: true) { context, canvasSize in
                            let padX = (canvasSize.width - task.cardSize.width) * 0.5
                            let padTop: CGFloat = 40

                            for p in particles {
                                let age = elapsed - p.releaseTime
                                guard age >= 0, age < p.lifeDuration else { continue }
                                let t = age / p.lifeDuration
                                let easeOut = 1.0 - pow(1.0 - t, 2.2)

                                let px = padX + p.originX + p.vx * easeOut + sin(t * p.swirlFreq) * p.swirlAmp * t
                                let py = padTop + p.originY + p.vy * easeOut + 18 * wipeProgress
                                let currentSize = max(0.55, p.size * (1.0 - t * 0.55))

                                context.opacity = (t < 0.12 ? (t / 0.12) : pow(1.0 - (t - 0.12) / 0.88, 1.4))
                                let rect = CGRect(x: px - currentSize * 0.5, y: py - currentSize * 0.5, width: currentSize, height: currentSize)
                                context.fill(Path(rect), with: .color(p.color))
                            }
                        }
                        .frame(width: task.cardSize.width + 180, height: task.cardSize.height + 240)
                        .offset(y: 80)
                    }
                    .offset(x: task.startOffset.width * 0.18, y: task.startOffset.height)
                    .opacity(elapsed >= totalDuration ? 0 : 1)
                }
            }
        }
        .allowsHitTesting(false)
        .zIndex(120)
        .onAppear {
            startDate = .now
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.22)) { reducedFadeOut = true }
            } else {
                particles = Self.buildFineParticles(from: task.snapshot, cardSize: task.cardSize, wipeDuration: wipeDuration)
            }
        }
    }

    private static func buildFineParticles(from cgImage: CGImage?, cardSize: CGSize, wipeDuration: Double) -> [StandaloneDustParticle] {
        let cols = 38, rows = 50
        let sampleBuffer = cgImage.flatMap { extractRGBABuffer(from: $0, width: cols, height: rows) }
        var rng = StandaloneRNG(seed: UInt64(Date().timeIntervalSinceReferenceDate * 1000))
        var result: [StandaloneDustParticle] = []
        result.reserveCapacity(cols * rows)

        let cellW = cardSize.width / CGFloat(cols)
        let cellH = cardSize.height / CGFloat(rows)

        for row in 0..<rows {
            for col in 0..<cols {
                let u = (CGFloat(col) + 0.5) / CGFloat(cols)
                let v = (CGFloat(row) + 0.5) / CGFloat(rows)
                let ox = u * cardSize.width + (rng.nextUnit() - 0.5) * cellW * 0.92
                let oy = v * cardSize.height + (rng.nextUnit() - 0.5) * cellH * 0.92
                let color = sampleColor(buffer: sampleBuffer, col: col, row: row, cols: cols, rng: &rng)

                result.append(StandaloneDustParticle(
                    originX: ox,
                    originY: oy,
                    vx: (u - 0.5) * 46.0 + (rng.nextUnit() - 0.5) * 62.0,
                    vy: 95.0 + rng.nextUnit() * 145.0,
                    swirlAmp: 5.0 + rng.nextUnit() * 12.0,
                    swirlFreq: 4.0 + rng.nextUnit() * 6.5,
                    size: 1.1 + rng.nextUnit() * 1.1,
                    releaseTime: max(0.0, Double(1.0 - v) * wipeDuration + Double(rng.nextUnit() - 0.5) * 0.075),
                    lifeDuration: 0.42 + Double(rng.nextUnit()) * 0.22,
                    color: color
                ))
            }
        }
        return result
    }

    private static func extractRGBABuffer(from image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = CGInterpolationQuality.medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }

    private static func sampleColor(buffer: [UInt8]?, col: Int, row: Int, cols: Int, rng: inout StandaloneRNG) -> Color {
        guard let buffer else {
            let shade = 0.24 + Double(rng.nextUnit()) * 0.58
            return Color(red: shade, green: shade, blue: shade)
        }
        let idx = (row * cols + col) * 4
        var r = Double(buffer[idx]) / 255.0
        var g = Double(buffer[idx + 1]) / 255.0
        var b = Double(buffer[idx + 2]) / 255.0
        if rng.nextUnit() > 0.86 {
            let boost = 0.24 + Double(rng.nextUnit()) * 0.22
            r = min(1.0, r + boost); g = min(1.0, g + boost); b = min(1.0, b + boost)
        }
        return Color(red: r, green: g, blue: b)
    }

    @MainActor
    static func snapshotView<V: View>(_ view: V, size: CGSize) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = 1.0
        return renderer.cgImage
    }
}

private struct StandaloneRNG {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func nextUnit() -> CGFloat {
        state ^= state >> 12; state ^= state << 25; state ^= state >> 27
        return CGFloat((state &* 2685821657736338717) & 0xFFFF) / 65535.0
    }
}

#Preview {
    CreateLandingView()
        .environmentObject(SubscriptionManager())
        .environment(\.tabBarInset, 74)
        .modelContainer(for: ScanRecord.self, inMemory: true)
}
