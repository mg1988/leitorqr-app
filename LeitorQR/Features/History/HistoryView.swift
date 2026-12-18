import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 历史记录日期分组模型
struct HistoryDateSection: Identifiable {
    let id: String
    let title: String
    let records: [ScanRecord]
}

/// 历史记录视图（与模板页统一：深黑工业卡片堆叠 + 极简浅灰画布 + 游鱼背景）。
///
/// 布局结构：
/// - 顶部导航栏左侧：「历史」（3D 层叠卡片模式，支持左右切卡 + 下滑粒子消散删除）与「全部」（列表模式）切换；
/// - 顶部导航栏右侧：白底胶囊「PRO」按钮 + 圆形「…」菜单按钮（排序 / 来源筛选 / 批量选择 / 导入导出 / 清空）；
/// - 底部自动按 `tabBarInset` 预留悬浮底栏高度，保证卡片与列表均不被遮挡。
struct HistoryView: View {

    private enum DisplayMode: String, Hashable {
        case cards
        case list
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabBarInset) private var tabBarInset
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @ObservedObject private var proPortal = ProPortal.shared

    @Query(sort: \ScanRecord.createdAt, order: .reverse)
    private var records: [ScanRecord]

    @Namespace private var heroNamespace
    @Namespace private var chipNamespace
    @State private var displayMode: DisplayMode = .cards
    @State private var selected: ScanRecord?
    @State private var showClearConfirm = false
    @State private var showAddSheet = false

    // 批量选择：共享 Set<UUID>，卡片只负责渲染勾选态，删除动作集中在页面里。
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []

    // 搜索、排序与过滤状态
    @State private var searchText = ""
    @State private var selectedFilter: HistoryCategoryFilter = .all
    @State private var selectedSort: HistorySortOption = .newest
    @State private var selectedSource: HistorySourceFilter = .all

    // 可撤销删除：先隐藏，计时结束再落库。
    @State private var pendingDeletion: Set<UUID> = []
    @State private var commitTask: Task<Void, Never>?
    @State private var toast: HistoryToast?
    @State private var toastTask: Task<Void, Never>?

    // 导出与导入状态
    @State private var shareURL: URL?
    @State private var showShareSheet = false
    @State private var showFileImporter = false
    #if DEBUG
    /// 仅验收用：把菜单内容单独当 sheet 展示。
    @State private var showDebugMenu = false
    #endif

    private static let textureAssets = [
        "TemplateCardRings",
        "TemplateCardLouvers",
        "TemplateCardWaves"
    ]

    private var canvasBackground: Color {
        colorScheme == .dark ? Theme.Palette.background : Color(hex: 0xF5F5F7)
    }

    /// 来源筛选在菜单里，激活时用指示条提示。
    private var isSourceFiltered: Bool {
        selectedSource != .all
    }

    /// 排除软删除中的记录后的全部记录。
    private var liveRecords: [ScanRecord] {
        pendingDeletion.isEmpty ? records : records.filter { !pendingDeletion.contains($0.id) }
    }

    /// 免费版最多展示 10 条（Premium 不限）
    private var visibleRecords: [ScanRecord] {
        #if DEBUG
        if DebugLaunchOptions.historyEmpty { return [] }
        #endif
        let live = liveRecords
        return subscriptions.isPremium ? live : Array(live.prefix(HistoryStore.freeLimit))
    }

    /// 根据搜索词、来源、分类及排序综合处理后的记录列表
    private var filteredRecords: [ScanRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = visibleRecords.filter { record in
            guard selectedFilter.matches(record) else { return false }
            guard selectedSource.matches(record) else { return false }
            guard !query.isEmpty else { return true }

            return record.rawValue.lowercased().contains(query)
                || (record.note?.lowercased().contains(query) ?? false)
                || record.displayTitle.lowercased().contains(query)
                || record.displaySubtitle.lowercased().contains(query)
                || record.contentType.localizedName.lowercased().contains(query)
                || (record.barcodeFormat?.displayName.lowercased().contains(query) ?? false)
        }

        return filtered.sorted { a, b in
            switch selectedSort {
            case .newest:
                return a.createdAt > b.createdAt
            case .oldest:
                return a.createdAt < b.createdAt
            case .title:
                let titleA = a.trimmedNote ?? a.displayTitle
                let titleB = b.trimmedNote ?? b.displayTitle
                return titleA.localizedCaseInsensitiveCompare(titleB) == .orderedAscending
            case .format:
                let formatA = badgeText(for: a)
                let formatB = badgeText(for: b)
                return formatA.localizedCaseInsensitiveCompare(formatB) == .orderedAscending
            }
        }
    }

    /// 置顶记录：按 pinOrder 升序（越晚置顶越靠前），不进日期分组。
    private var pinnedRecords: [ScanRecord] {
        filteredRecords
            .filter(\.isPinned)
            .sorted { $0.pinOrder < $1.pinOrder }
    }

    /// 非置顶记录：继续按日期分组。
    private var unpinnedRecords: [ScanRecord] {
        filteredRecords.filter { !$0.isPinned }
    }

    /// 卡片堆叠模式顺序：置顶优先，其余按当前排序展示。
    private var deckRecords: [ScanRecord] {
        pinnedRecords + unpinnedRecords
    }

    /// 将历史记录映射为深黑工业卡片模型，供 `LuxuryTagCardDeckView` 展示。
    private var historyDeckCards: [LuxuryTagCardModel] {
        let items = deckRecords
        let total = items.count
        return items.enumerated().map { idx, record in
            LuxuryTagCardModel(
                id: record.id.uuidString,
                badge: badgeText(for: record).uppercased(),
                topMeta: String(format: "%02d / %02d", idx + 1, total),
                metaLine: "\(record.source.localizedName) · \(shortTimeText(for: record))",
                title: record.trimmedNote ?? record.displayTitle,
                summary: record.displaySubtitle,
                footerText: L10n.History.viewDetail,
                symbolName: record.contentType.icon,
                actionIcon: "arrow.up.right",
                background: .imageName(Self.textureAssets[idx % Self.textureAssets.count])
            )
        }
    }

    /// 按时间自然分组（今天、昨天、本周、更早）；若按名称/格式排序则单一平铺。
    private var groupedSections: [HistoryDateSection] {
        guard selectedSort == .newest || selectedSort == .oldest else {
            return [HistoryDateSection(id: "all", title: "", records: unpinnedRecords)]
        }

        let calendar = Calendar.current
        let now = Date()
        var buckets: [String: [ScanRecord]] = [:]
        var order: [String] = []

        for record in unpinnedRecords {
            let key: String
            if calendar.isDateInToday(record.createdAt) {
                key = "today"
            } else if calendar.isDateInYesterday(record.createdAt) {
                key = "yesterday"
            } else if calendar.isDate(record.createdAt, equalTo: now, toGranularity: .weekOfYear) {
                key = "week"
            } else {
                key = "earlier"
            }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(record)
        }

        return order.map { key in
            let title: String
            switch key {
            case "today": title = L10n.History.sectionToday
            case "yesterday": title = L10n.History.sectionYesterday
            case "week": title = L10n.History.sectionThisWeek
            default: title = L10n.History.sectionEarlier
            }
            return HistoryDateSection(id: key, title: title, records: buckets[key] ?? [])
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topNavigationBar

                if visibleRecords.isEmpty {
                    HistoryEmptyPlaceholderView {
                        showAddSheet = true
                    }
                    .padding(.bottom, max(tabBarInset, 62))
                    .transition(.opacity)
                } else if displayMode == .cards && !isSelecting {
                    cardDeckModeView
                        .transition(.opacity)
                } else {
                    allHistoryListView
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    canvasBackground.ignoresSafeArea()
                    SharkSwarmBackground().ignoresSafeArea()
                }
            }
            .overlay(alignment: .bottom) { toastOverlay }
            .toolbar(.hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .animation(motion(Theme.Motion.smooth), value: isSelecting)
            .animation(motion(Theme.Motion.smooth), value: isSourceFiltered)
            .alert(L10n.History.clearTitle, isPresented: $showClearConfirm) {
                Button(L10n.Common.cancel, role: .cancel) {}
                Button(L10n.Common.delete, role: .destructive) {
                    commitPendingDeletion()
                    withAnimation(motion(Theme.Motion.smooth)) {
                        HistoryStore.clearAll(in: modelContext)
                    }
                }
            } message: {
                Text(L10n.History.clearMessage)
            }
            .navigationDestination(item: $selected) { record in
                destinationView(for: record)
            }
            .sheet(isPresented: $showAddSheet) {
                AddHistoryRecordSheet()
            }
            .sheet(isPresented: $showShareSheet) {
                if let shareURL {
                    ShareActivityView(activityItems: [shareURL])
                }
            }
            #if DEBUG
            .sheet(isPresented: $showDebugMenu) {
                NavigationStack {
                    List { historyMenuContent }
                        .listStyle(.insetGrouped)
                        .navigationTitle(L10n.History.sortMenuTitle)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(L10n.Common.done) { showDebugMenu = false }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
            #endif
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.commaSeparatedText, .json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    importRecords(from: url)
                case .failure:
                    showToast(.message(L10n.History.importFailed), duration: 2.5)
                }
            }
            .sensoryFeedback(.selection, trigger: displayMode)
            .sensoryFeedback(.selection, trigger: selectedFilter)
            .onChange(of: records.count) { _, _ in
                openDetailIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { commitPendingDeletion() }
            }
            .onAppear {
                seedIfNeeded()
                seedGeneratedIfNeeded()
                syncPinnedToWidgets()
                openDetailIfNeeded()
                applyDebugOptions()
                #if DEBUG
                if DebugLaunchOptions.openHistoryMenu { showDebugMenu = true }
                #endif
            }
            .onDisappear {
                commitPendingDeletion()
            }
        }
    }

    private func motion(_ animation: Animation) -> Animation {
        Theme.Motion.resolve(animation, reduceMotion: reduceMotion)
    }

    // MARK: - 顶部导航栏（与模板页同款：左 历史/全部 切换，右 PRO 胶囊 + 圆形菜单）

    private var topNavigationBar: some View {
        HStack(alignment: .center, spacing: 12) {
            if isSelecting {
                Button {
                    exitSelectionMode()
                } label: {
                    Text(L10n.History.selectDone)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Theme.Palette.surfaceElevated)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Theme.Palette.border.opacity(0.6), lineWidth: 0.75)
                        )
                }
                .buttonStyle(PressableButtonStyle(scale: 0.94))

                Spacer(minLength: 8)

                Button {
                    deleteSelected()
                } label: {
                    Text(L10n.History.selectDelete)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(selectedIDs.isEmpty ? Theme.Palette.textSecondary.opacity(0.35) : Theme.Palette.error)
                        )
                }
                .buttonStyle(PressableButtonStyle(scale: 0.94))
                .disabled(selectedIDs.isEmpty)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    navTabButton(title: L10n.History.title, mode: .cards)
                    navTabButton(title: L10n.Templates.all, mode: .list)
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    proPillButton
                    navMenuButton
                }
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

    /// 导航栏右上角 PRO 按钮：与模板页同款白底胶囊 + 皇冠 + PRO 字样。
    private var proPillButton: some View {
        Button {
            proPortal.openCrown(isPremium: subscriptions.isPremium)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 12, weight: .bold))
                Text(L10n.Paywall.proBadge)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(0.8)
            }
            .foregroundStyle(colorScheme == .dark ? .white : Color(hex: 0x0D0D0F))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(colorScheme == .dark ? Theme.Palette.surfaceElevated : Color.white)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.07), radius: 12, x: 0, y: 4)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Theme.Palette.border.opacity(0.6), lineWidth: 0.75)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
        .accessibilityLabel(L10n.Pro.entry)
        .accessibilityValue(subscriptions.isPremium ? L10n.Pro.active : L10n.Pro.inactive)
    }

    /// 导航栏右上角圆形菜单按钮：与模板页 `+` 同尺寸深黑圆钮，收纳排序、筛选、批量、导入导出与清空。
    private var navMenuButton: some View {
        Menu {
            historyMenuContent
        } label: {
            ZStack {
                Circle()
                    .fill(colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                    .frame(width: 34, height: 34)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.12), radius: 8, x: 0, y: 3)

                Image(systemName: isSourceFiltered ? "line.3.horizontal.decrease" : "ellipsis")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(colorScheme == .dark ? Color(hex: 0x0D0D0F) : .white)
            }
            .contentShape(Circle())
        }
        .accessibilityLabel(L10n.History.sortMenuTitle)
    }

    // MARK: - 视图 1：历史卡片模式（3D 层叠深黑工业卡片 + 下滑粒子消散删除）

    private var cardDeckModeView: some View {
        let cardsBinding = Binding<[LuxuryTagCardModel]>(
            get: { historyDeckCards },
            set: { _ in }
        )

        return Group {
            if deckRecords.isEmpty {
                filterEmptyState
                    .padding(.bottom, max(tabBarInset, 62))
            } else {
                LuxuryTagCardDeckView(
                    cards: cardsBinding,
                    enableSwipeDownDelete: true,
                    cornerRadius: 34,
                    onTapCard: { card in
                        openHistoryCard(card)
                    },
                    onTapAction: { card in
                        openHistoryCard(card)
                    },
                    onDelete: { card in
                        deleteHistoryCard(card)
                    }
                )
                .padding(.horizontal, 24)
                .padding(.top, 56)
                .padding(.bottom, max(tabBarInset, 62) + 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func openHistoryCard(_ card: LuxuryTagCardModel) {
        guard let record = deckRecords.first(where: { $0.id.uuidString == card.id }) else { return }
        selected = record
    }

    private func deleteHistoryCard(_ card: LuxuryTagCardModel) {
        guard let record = deckRecords.first(where: { $0.id.uuidString == card.id }) else { return }
        deleteRecord(record)
    }

    // MARK: - 视图 2：全部历史（极简黑白灰列表模式）

    private var allHistoryListView: some View {
        VStack(spacing: 10) {
            if isSourceFiltered {
                activeFilterIndicator
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if isSelecting {
                selectionBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                searchBar
                    .padding(.horizontal, Theme.Spacing.pageMargin)
            }

            filterChips

            if filteredRecords.isEmpty && !searchText.isEmpty {
                SearchEmptyStateView(query: searchText) {
                    searchText = ""
                }
                .padding(.bottom, max(tabBarInset, 62))
            } else {
                cardFeed
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.Palette.textSecondary)

            TextField(L10n.History.searchPrompt, text: $searchText)
                .font(.system(size: 14))
                .foregroundStyle(Theme.Palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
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
    }

    // MARK: - 类型筛选芯片（极简黑白灰，与模板页一致）

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HistoryCategoryFilter.allCases) { filter in
                    let isOn = selectedFilter == filter
                    Button {
                        withAnimation(motion(Theme.Motion.snappy)) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 13, weight: isOn ? .semibold : .medium))
                            .foregroundStyle(
                                isOn
                                    ? (colorScheme == .dark ? Color(hex: 0x0D0D0F) : Color.white)
                                    : Theme.Palette.textSecondary
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background {
                                if isOn {
                                    Capsule(style: .continuous)
                                        .fill(Theme.Palette.textPrimary)
                                        .matchedGeometryEffect(id: "chip.selection", in: chipNamespace)
                                } else {
                                    Capsule(style: .continuous)
                                        .fill(Theme.Palette.surfaceElevated)
                                }
                            }
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        isOn ? Color.clear : Theme.Palette.border.opacity(0.75),
                                        lineWidth: 0.75
                                    )
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
        }
    }

    /// 紧凑单色配额条（替代原浅蓝色 Hero 卡，保持整体极简工业黑白灰风格）。
    private var compactQuotaBanner: some View {
        let used = min(liveRecords.count, HistoryStore.freeLimit)
        let limit = HistoryStore.freeLimit
        let isFull = used >= limit

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(L10n.History.quotaTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(verbatim: "\(used) / \(limit)")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isFull ? Theme.Palette.warning : Theme.Palette.textSecondary)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.Palette.surfaceSunken)
                        Capsule()
                            .fill(isFull ? Theme.Palette.warning : Theme.Palette.textPrimary)
                            .frame(width: proxy.size.width * CGFloat(used) / CGFloat(max(limit, 1)))
                    }
                }
                .frame(height: 5)
            }

            Button {
                PaywallTriggerManager.shared.triggerUsageLimit()
            } label: {
                Text(L10n.History.claimPremium)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(colorScheme == .dark ? Color(hex: 0x0D0D0F) : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Theme.Palette.textPrimary)
                    )
            }
            .buttonStyle(PressableButtonStyle(scale: 0.95))
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.Palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
        )
    }

    private var filterEmptyState: some View {
        EmptyStateView(
            title: L10n.History.searchEmptyTitle,
            message: selectedFilter.title,
            actionTitle: L10n.History.clearFilter,
            action: {
                withAnimation(motion(Theme.Motion.snappy)) {
                    selectedFilter = .all
                    selectedSource = .all
                }
            }
        ) {
            Image(systemName: selectedFilter.icon)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var historyMenuContent: some View {
        Group {
            // 排序选项
            Section(L10n.History.menuSortTitle) {
                Picker(L10n.History.menuSortTitle, selection: $selectedSort.animation(motion(Theme.Motion.smooth))) {
                    ForEach(HistorySortOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            }

            // 来源筛选
            Section(L10n.History.sourceFilterTitle) {
                Picker(L10n.History.sourceFilterTitle, selection: $selectedSource.animation(motion(Theme.Motion.smooth))) {
                    ForEach(HistorySourceFilter.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
            }

            // 批量选择：切到列表模式并展示勾选圈
            if !visibleRecords.isEmpty {
                Section {
                    Button {
                        enterSelectionMode()
                    } label: {
                        Label(L10n.History.selectTitle, systemImage: "checkmark.circle")
                    }
                }
            }

            // 导入与导出
            Section {
                if !visibleRecords.isEmpty {
                    Menu {
                        Button {
                            exportRecords(visibleRecords, as: .csv)
                        } label: {
                            Label(L10n.History.exportCSV, systemImage: "tablecells")
                        }

                        Button {
                            exportRecords(visibleRecords, as: .json)
                        } label: {
                            Label(L10n.History.exportJSON, systemImage: "curlybraces")
                        }

                        Button {
                            exportRecords(visibleRecords, as: .txt)
                        } label: {
                            Label(L10n.History.exportTXT, systemImage: "doc.plaintext")
                        }
                    } label: {
                        Label(L10n.History.exportTitle, systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    showFileImporter = true
                } label: {
                    Label(L10n.History.importTitle, systemImage: "square.and.arrow.down")
                }
            } footer: {
                if !subscriptions.isPremium, liveRecords.count > visibleRecords.count {
                    Text(L10n.History.exportFreeLimitNote(visibleRecords.count, liveRecords.count))
                }
            }

            // 清空全部
            if !visibleRecords.isEmpty {
                Section {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label(L10n.History.clear, systemImage: "trash")
                    }
                }
            }
        }
    }

    // MARK: - 批量选择

    private var selectionBar: some View {
        HStack(spacing: 10) {
            Text(L10n.History.selectCount(selectedIDs.count))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.Palette.textPrimary)
                .contentTransition(.numericText())

            Spacer(minLength: 4)

            if !selectedIDs.isEmpty {
                Menu {
                    Button {
                        let selectedRecords = visibleRecords.filter { selectedIDs.contains($0.id) }
                        exportRecords(selectedRecords, as: .csv)
                    } label: {
                        Label(L10n.History.exportCSV, systemImage: "tablecells")
                    }

                    Button {
                        let selectedRecords = visibleRecords.filter { selectedIDs.contains($0.id) }
                        exportRecords(selectedRecords, as: .json)
                    } label: {
                        Label(L10n.History.exportJSON, systemImage: "curlybraces")
                    }

                    Button {
                        let selectedRecords = visibleRecords.filter { selectedIDs.contains($0.id) }
                        exportRecords(selectedRecords, as: .txt)
                    } label: {
                        Label(L10n.History.exportTXT, systemImage: "doc.plaintext")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                        Text(L10n.History.exportSelected)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                }
                .padding(.trailing, 4)
            }

            Button {
                let allIDs = Set(filteredRecords.map(\.id))
                withAnimation(motion(Theme.Motion.snappy)) {
                    selectedIDs = selectedIDs.count == allIDs.count ? [] : allIDs
                }
            } label: {
                Text(selectedIDs.count == filteredRecords.count && !filteredRecords.isEmpty
                     ? L10n.History.selectNone : L10n.History.selectAll)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.Palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
        )
        .padding(.horizontal, Theme.Spacing.pageMargin)
    }

    private func enterSelectionMode() {
        withAnimation(motion(Theme.Motion.smooth)) {
            displayMode = .list
            isSelecting = true
            selectedIDs = []
        }
    }

    private func exitSelectionMode() {
        withAnimation(motion(Theme.Motion.smooth)) {
            isSelecting = false
            selectedIDs = []
        }
    }

    private func toggleSelection(_ record: ScanRecord) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(motion(Theme.Motion.snappy)) {
            if selectedIDs.contains(record.id) {
                selectedIDs.remove(record.id)
            } else {
                selectedIDs.insert(record.id)
            }
        }
    }

    // MARK: - 可撤销删除

    private func deleteRecord(_ record: ScanRecord) {
        scheduleDeletion([record.id])
    }

    private func deleteSelected() {
        let ids = selectedIDs
        guard !ids.isEmpty else { return }
        scheduleDeletion(ids)
        exitSelectionMode()
    }

    private func scheduleDeletion(_ ids: Set<UUID>) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(motion(Theme.Motion.smooth)) {
            pendingDeletion.formUnion(ids)
        }
        showToast(.deleted(pendingDeletion.count), duration: 4)

        commitTask?.cancel()
        commitTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            commitPendingDeletion()
        }
    }

    private func undoDeletion() {
        commitTask?.cancel()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(motion(Theme.Motion.smooth)) {
            pendingDeletion.removeAll()
        }
        hideToast()
    }

    private func commitPendingDeletion() {
        commitTask?.cancel()
        commitTask = nil
        guard !pendingDeletion.isEmpty else { return }
        let ids = pendingDeletion
        HistoryStore.delete(ids: ids, in: modelContext)
        pendingDeletion.removeAll()
        refreshSharedCodes()
        if case .deleted = toast { hideToast() }
    }

    private func togglePin(_ record: ScanRecord) {
        guard HistoryStore.togglePin(record, in: modelContext) else {
            showToast(.message(L10n.Common.error), duration: 2.0)
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(motion(Theme.Motion.smooth)) { _ = record.isPinned }
        showToast(.message(record.isPinned ? L10n.History.pinnedToast : L10n.History.unpin), duration: 2.2)
        refreshSharedCodes()
    }

    private func toggleFavorite(_ record: ScanRecord) {
        guard HistoryStore.toggleFavorite(record, in: modelContext) else {
            showToast(.message(L10n.Common.error), duration: 2.0)
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showToast(.message(record.isFavorite ? L10n.History.favorite : L10n.History.unfavorite), duration: 1.4)
        refreshSharedCodes()
    }

    private func refreshSharedCodes() {
        let drafts = SharedCodeStore.drafts(from: liveRecords)
        SharedCodeStore.write(drafts)
    }

    private func copyRecord(_ record: ScanRecord) {
        if record.contentType == .wifi {
            SensitivePasteboard.copy(record.rawValue)
        } else {
            UIPasteboard.general.string = record.rawValue
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        showToast(.copied, duration: 1.6)
    }

    // MARK: - 提示

    private func showToast(_ next: HistoryToast, duration: Double) {
        withAnimation(motion(Theme.Motion.success)) {
            toast = next
        }
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            hideToast()
        }
    }

    private func hideToast() {
        toastTask?.cancel()
        withAnimation(motion(Theme.Motion.fade)) {
            toast = nil
        }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let toast {
            Group {
                switch toast {
                case .deleted(let count):
                    FeedbackToast(
                        systemImage: "trash",
                        message: L10n.History.deletedCount(count),
                        tint: Theme.Palette.error,
                        actionTitle: L10n.Common.undo,
                        action: undoDeletion
                    )
                case .copied:
                    FeedbackToast(systemImage: "checkmark.circle.fill", message: L10n.Result.copied)
                case .message(let text):
                    FeedbackToast(systemImage: "checkmark.circle.fill", message: text)
                }
            }
            .padding(.bottom, max(tabBarInset, 62) + 12)
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .transition(.toast)
            .id(toast.kind)
        }
    }

    // MARK: - 导入与导出操作

    private func exportRecords(_ records: [ScanRecord], as format: HistoryTransferService.ExportFormat) {
        do {
            let url = try HistoryTransferService.createExportFile(records: records, format: format)
            shareURL = url
            showShareSheet = true
        } catch {
            showToast(.message(L10n.Common.error), duration: 2.0)
        }
    }

    private func importRecords(from url: URL) {
        Task { @MainActor in
            do {
                let count = try HistoryTransferService.importFile(
                    from: url,
                    into: modelContext
                )
                showToast(.message(L10n.History.importSuccess(count)), duration: 2.5)
            } catch {
                showToast(.message(L10n.History.importFailed), duration: 2.5)
            }
        }
    }

    // MARK: - 来源筛选指示条（单色极简风）

    private var activeFilterIndicator: some View {
        HStack(spacing: 8) {
            Image(systemName: selectedSource.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.Palette.textPrimary)

            Text(selectedSource.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Palette.textPrimary)

            Spacer()

            Button {
                withAnimation(motion(Theme.Motion.snappy)) {
                    selectedSource = .all
                }
            } label: {
                HStack(spacing: 4) {
                    Text(L10n.History.clearFilter)
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                }
                .foregroundStyle(Theme.Palette.textSecondary)
            }
            .sensoryFeedback(.selection, trigger: selectedSource)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.Palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
        )
        .padding(.horizontal, Theme.Spacing.pageMargin)
    }

    // MARK: - 列表

    private var cardFeed: some View {
        let sections = groupedSections
        return List {
            if !subscriptions.isPremium && searchText.isEmpty && !isSelecting {
                compactQuotaBanner
                    .listRowInsets(EdgeInsets(top: 4, leading: Theme.Spacing.pageMargin, bottom: 6, trailing: Theme.Spacing.pageMargin))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            // 已置顶
            if !pinnedRecords.isEmpty {
                Section {
                    ForEach(pinnedRecords) { record in
                        row(for: record)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L10n.History.pinnedSection)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)

                        Text(L10n.History.pinnedHint)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    .textCase(nil)
                    .padding(.leading, Theme.Spacing.xxs)
                    .padding(.bottom, Theme.Spacing.xxs)
                }
                .listSectionSeparator(.hidden)
            }

            if sections.isEmpty && pinnedRecords.isEmpty {
                filterEmptyState
                    .frame(minHeight: 260)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            ForEach(sections) { section in
                Section {
                    ForEach(section.records) { record in
                        row(for: record)
                    }
                } header: {
                    if !section.title.isEmpty {
                        Text(section.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .textCase(nil)
                            .padding(.leading, Theme.Spacing.xxs)
                    }
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, max(tabBarInset, 62) + (toast == nil ? 20 : 76), for: .scrollContent)
    }

    private func row(for record: ScanRecord) -> some View {
        HistoryCardView(
            record: record,
            isSelecting: isSelecting,
            isSelected: selectedIDs.contains(record.id),
            onSelect: {
                if isSelecting {
                    toggleSelection(record)
                } else {
                    selected = record
                }
            },
            onDelete: {
                deleteRecord(record)
            }
        )
        .heroTransitionSource(id: record.id.uuidString, in: heroNamespace)
        .listRowInsets(EdgeInsets(top: 5, leading: Theme.Spacing.pageMargin, bottom: 5, trailing: Theme.Spacing.pageMargin))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !isSelecting {
                Button(role: .destructive) {
                    deleteRecord(record)
                } label: {
                    Label(L10n.Common.delete, systemImage: "trash")
                }

                Button {
                    toggleFavorite(record)
                } label: {
                    Label(record.isFavorite ? L10n.History.unfavorite : L10n.History.favorite,
                          systemImage: record.isFavorite ? "star.slash" : "star")
                }
                .tint(Theme.Palette.warning)

                Button {
                    togglePin(record)
                } label: {
                    Label(record.isPinned ? L10n.History.unpin : L10n.History.pin,
                          systemImage: record.isPinned ? "pin.slash" : "pin")
                }
                .tint(Color(hex: 0x0D0D0F))
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !isSelecting {
                Button {
                    copyRecord(record)
                } label: {
                    Label(L10n.History.copy, systemImage: "doc.on.doc")
                }
                .tint(Color(hex: 0x0D0D0F))
            }
        }
    }

    // MARK: - 目标页面（iOS 18+ Hero 缩放动效）

    @ViewBuilder
    private func destinationView(for record: ScanRecord) -> some View {
        if #available(iOS 18.0, *) {
            HistoryDetailView(record: record)
                .secondaryPageChrome()
                .navigationTransition(.zoom(sourceID: record.id.uuidString, in: heroNamespace))
        } else {
            HistoryDetailView(record: record)
                .secondaryPageChrome()
        }
    }

    // MARK: - 格式化辅助

    private func badgeText(for record: ScanRecord) -> String {
        if let format = record.barcodeFormat {
            return format.displayName
        }
        return record.contentType.localizedName
    }

    private func shortTimeText(for record: ScanRecord) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = calendar.isDateInToday(record.createdAt) ? "HH:mm" : "MM/dd"
        return formatter.string(from: record.createdAt)
    }

    // MARK: - Debug 自动化辅助

    private func applyDebugOptions() {
        #if DEBUG
        if DebugLaunchOptions.historySelectMode {
            displayMode = .list
            isSelecting = true
            selectedIDs = Set(visibleRecords.prefix(DebugLaunchOptions.historySelectCount).map(\.id))
        }
        if let query = DebugLaunchOptions.historySearch {
            displayMode = .list
            searchText = query
        }
        if let sortRaw = DebugLaunchOptions.historySort,
           let sort = HistorySortOption(rawValue: sortRaw) {
            selectedSort = sort
        }
        if let sourceRaw = DebugLaunchOptions.historySource,
           let source = HistorySourceFilter(rawValue: sourceRaw) {
            selectedSource = source
        }
        if let filterRaw = DebugLaunchOptions.historyFilter,
           let filter = HistoryCategoryFilter(rawValue: filterRaw) {
            selectedFilter = filter
        }
        #endif
    }

    private func seedIfNeeded() {
        #if DEBUG
        guard !DebugLaunchOptions.historyEmpty else { return }
        guard DebugLaunchOptions.seedHistory, records.isEmpty else { return }
        let now = Date()
        let samples: [(String, BarcodeFormat, ScanSource, Date)] = [
            ("https://exemplo.pt/menu", .qrCode, .camera, now),
            ("5901234123457", .ean13, .camera, now.addingTimeInterval(-86400)),
            ("Bem-vindo ao Leitor QR", .qrCode, .photos, now.addingTimeInterval(-86400 * 3)),
            ("WIFI:T:WPA;S:Cafe Central;P:cafe2026;;", .qrCode, .camera, now.addingTimeInterval(-3600 * 5)),
            ("tel:+351912345678", .qrCode, .camera, now.addingTimeInterval(-86400 * 2)),
            ("GEO:38.7223,-9.1393", .qrCode, .photos, now.addingTimeInterval(-86400 * 4))
        ]
        for index in 0..<max(1, DebugLaunchOptions.seedHistoryCount) {
            let sample = samples[index % samples.count]
            let record = ScanContent(
                rawValue: sample.0,
                barcodeFormat: sample.1,
                source: sample.2
            )
            HistoryStore.save(record, in: modelContext, isPremium: true, createdAt: sample.3)
        }
        #endif
    }

    private func syncPinnedToWidgets() {
        #if DEBUG
        if DebugLaunchOptions.seedPinned, !records.isEmpty {
            if records.filter(\.isPinned).count < 2 {
                for (index, record) in records.prefix(2).enumerated() {
                    record.isPinned = true
                    record.pinOrder = index
                    record.isFavorite = true
                }
                try? modelContext.save()
            }
        }
        #endif
        guard !records.filter(\.isPinned).isEmpty else { return }
        refreshSharedCodes()
    }

    private func seedGeneratedIfNeeded() {
        #if DEBUG
        guard !DebugLaunchOptions.historyEmpty else { return }
        guard DebugLaunchOptions.seedGenerated, records.isEmpty else { return }

        var navyCircle = QRCodeStyle()
        navyCircle.dotShape = .circle
        navyCircle.foregroundHex = 0x1B2A4A
        navyCircle.backgroundHex = 0xF7F3EA
        navyCircle.logoSource = .brand

        var brandRounded = QRCodeStyle()
        brandRounded.dotShape = .rounded
        brandRounded.foregroundHex = 0x246BCE

        var tintedBars = QRCodeStyle()
        tintedBars.foregroundHex = 0x0E5C55
        tintedBars.backgroundHex = 0xEFF2F6

        let pumpkinStyle = CodeTemplate.withID("holiday-pumpkin")?
            .applying(to: QRCodeStyle()) ?? QRCodeStyle()
        let snowStyle = CodeTemplate.withID("holiday-snow")?
            .applying(to: QRCodeStyle()) ?? QRCodeStyle()

        let brandLogo = BrandMarkRenderer.logo(
            for: .instagram,
            side: 84,
            color: navyCircle.foreground
        )

        let samples: [(String, BarcodeKind, String, QRCodeStyle, UIImage?)] = [
            ("Bem-vindo ao Leitor QR", .qr, "", QRCodeStyle(), nil),
            ("https://exemplo.pt", .aztec, "Cartão de visita", QRCodeStyle(), nil),
            ("5901234123457", .ean13, "Código do produto", tintedBars, nil),
            ("https://leitorqr.app/menu", .qr, "Menu do restaurante", brandRounded, nil),
            ("https://leitorqr.app/festas", .qr, "Convite da festa", pumpkinStyle, nil),
            ("https://leitorqr.app/inverno", .qr, "Cartão de inverno", snowStyle, nil),
            ("WIFI:T:WPA;S:LeitorQR-Office;P:segredo123;;", .qr, "Wi-Fi do escritório", navyCircle, brandLogo)
        ]
        for (value, kind, note, style, logo) in samples {
            HistoryStore.saveGenerated(
                value: value,
                kind: kind,
                note: note,
                style: style,
                logo: logo,
                in: modelContext,
                isPremium: true
            )
        }
        #endif
    }

    private func openDetailIfNeeded() {
        #if DEBUG
        guard DebugLaunchOptions.openDetail, selected == nil else { return }
        for delay in [0.5, 1.0, 1.8, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                if selected == nil, let first = visibleRecords.first {
                    withAnimation(Theme.Motion.smooth) {
                        selected = first
                    }
                }
            }
        }
        #endif
    }
}

/// 历史页底部提示的种类。
private enum HistoryToast: Equatable {
    case deleted(Int)
    case copied
    case message(String)

    var kind: String {
        switch self {
        case .deleted: return "deleted"
        case .copied: return "copied"
        case .message: return "message"
        }
    }
}

#Preview {
    HistoryView()
        .environmentObject(SubscriptionManager())
        .environment(\.tabBarInset, 74)
        .modelContainer(for: ScanRecord.self, inMemory: true)
}
