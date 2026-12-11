import SwiftData
import SwiftUI

/// 创建首页（2026-12-11 按 QR Studio Kit 布局重做）。
///
/// 结构对齐参考 Kit：Hero（左文案 + 右动态二维码卡）→ Popular 两列 → Social & Video
/// → More Formats 六列 → 条形码制 → Recent Creations。差异都是项目硬约束：
/// - 不用任何渐变，动态卡的亮弧 / 扫光 / 线框由 `LivingQRCodeView` 纯色实现；
/// - 所有入口沿用项目 `CreateType` / `BarcodeKind`，跳转仍是 iOS 18+ Zoom 转场；
/// - 底部导航、付费皇冠、悬浮添加、本地化、玻璃体系全部保持项目现状；
/// - 最近创建只显示真正生成过的记录，不放 Kit 里的假数据。
struct CreateLandingView: View {

    @Environment(\.tabBarInset) private var tabBarInset
    @Namespace private var heroNamespace

    @Query(
        filter: #Predicate<ScanRecord> { $0.sourceRaw == "generator" },
        sort: \.createdAt,
        order: .reverse
    )
    private var generatedRecords: [ScanRecord]

    @State private var destination: CreateMode?
    @State private var selectedRecord: ScanRecord?
    /// Zoom 转场来源：Hero 卡和下面的磁贴可能是同一个 mode，但来源视图不同。
    @State private var zoomSourceID: String?
    @State private var showingCustom = false
    @State private var showingAllPlatforms = false
    @State private var heroWireframeActive = false
    /// 仅 Debug：截图时直接进某个入口。
    @State private var didApplyDebugRoute = false

    private let heroSourceID = "living_hero"

    private var heroPayload: String {
        generatedRecords.first?.rawValue ?? "LEITOR QR"
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        heroSection

                        popularSection()

                        socialVideoSection()

                        moreFormatsSection()

                        if let latest = generatedRecords.first {
                            recentSection(record: latest)
                        }
                    }
                    .id("create_bottom")
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.top, Theme.Spacing.xs)
                }
                // 给右下角悬浮按钮留出空间：最后一行能滚到按钮上方，不会一直被盖住。
                .contentMargins(.bottom, 96, for: .scrollContent)
                .background(CreateScreenBackground())
                .scrollDismissesKeyboard(.interactively)
                .onAppear {
                    #if DEBUG
                    if DebugLaunchOptions.createScrollBottom {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            withAnimation(Theme.Motion.smooth) {
                                proxy.scrollTo("create_bottom", anchor: .bottom)
                            }
                        }
                    }
                    #endif
                }
            }
            .navigationTitle(L10n.Create.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ProCrownButton()
                    addButton
                }
            }
            .navigationDestination(item: $destination) { mode in
                destinationView(for: mode)
            }
            .navigationDestination(item: $selectedRecord) { record in
                HistoryDetailView(record: record)
            }
            .navigationDestination(isPresented: $showingAllPlatforms) {
                CreatePlatformListView()
                    .environment(\.tabBarInset, 0)
            }
            .sheet(isPresented: $showingCustom) {
                NavigationStack {
                    CreateFormView(mode: .custom)
                        .environment(\.tabBarInset, 0)
                        .toolbar {
                            // 右上角是「生成」，关闭放左上角。
                            ToolbarItem(placement: .topBarLeading) {
                                Button(L10n.Common.close) { showingCustom = false }
                            }
                        }
                }
            }
            .onAppear(perform: applyDebugRoute)
            // 工作室点「完成」：从这里把整条创建链清掉，用户直接回到首页，
            // 而不是退一步到「填写内容」再把表单留在那儿。
            .onReceive(NotificationCenter.default.publisher(for: .closeCreateFlow)) { _ in
                destination = nil
                showingAllPlatforms = false
                showingCustom = false
            }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
    }

    // MARK: - 目标页面（含 iOS 18+ Zoom 转场）

    @ViewBuilder
    private func destinationView(for mode: CreateMode) -> some View {
        if #available(iOS 18.0, *) {
            CreateFormView(mode: mode)
                .navigationTransition(.zoom(sourceID: zoomSourceID ?? mode.heroID, in: heroNamespace))
        } else {
            CreateFormView(mode: mode)
        }
    }

    // MARK: - Hero

    private var heroSection: some View {
        Button {
            open(.type(.website), source: heroSourceID)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Theme.Palette.ink)

                // 深色面板上唯一的蓝色光晕：纯色圆形 + 模糊，不用渐变。
                Circle()
                    .fill(Theme.Palette.primary.opacity(0.34))
                    .frame(width: 190, height: 190)
                    .blur(radius: 54)
                    .offset(x: 118, y: -18)
                    .allowsHitTesting(false)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(L10n.Create.heroTitle)
                            .font(.system(size: 24, weight: .bold))
                            .tracking(-0.5)
                            .foregroundStyle(.white)
                            .lineLimit(3)
                            .minimumScaleFactor(0.76)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(L10n.Create.heroSubtitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.66))
                            .lineLimit(2)
                            .minimumScaleFactor(0.82)

                        HStack(spacing: 5) {
                            Text(L10n.Create.add)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Palette.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Capsule().fill(.white))
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    LivingQRCodeView(
                        payload: heroPayload,
                        cardSize: 132,
                        qrSize: 120,
                        wireframeActive: $heroWireframeActive
                    )
                    // Hero 是深色面板，二维码卡固定用浅色外观，避免深色模式下糊成一块。
                    .environment(\.colorScheme, .light)
                }
                .padding(20)
            }
            .frame(minHeight: 190)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                // 深色面板上游走的一圈光：Kit 的锥形流光边框，弧线 + 多层模糊拼出来，无渐变。
                // 裁到面板形状内，光只落在墨色底上；往外溢会在浅色页面背景上糊出一圈发白的脏边。
                FlowingGlowBorder(
                    cornerRadius: 28,
                    lineWidth: 2.2,
                    speed: 0.1,
                    intensity: 1,
                    tint: Theme.Palette.primary,
                    sheen: Theme.Palette.primaryGlow
                )
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Theme.Palette.ink.opacity(0.22), radius: 18, y: 10)
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.985))
        .heroTransitionSource(id: heroSourceID, in: heroNamespace)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Popular

    private func popularSection() -> some View {
        let types: [CreateType] = [.wifi, .website, .contact, .text]

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.Create.sectionPopular)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2),
                spacing: 10
            ) {
                ForEach(types) { type in
                    popularCard(for: type)
                }
            }
        }
    }

    private func popularCard(for type: CreateType) -> some View {
        Button {
            open(.type(type), source: type.heroID)
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.Palette.primarySoft)
                        BrandMark(type: type, size: 23)
                            .foregroundStyle(Theme.Palette.primary)
                    }
                    .frame(width: 44, height: 44)

                    Spacer(minLength: 0)

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.Palette.primary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.Palette.primarySoft))
                }

                Text(type.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.035), radius: 10, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .heroTransitionSource(id: type.heroID, in: heroNamespace)
        .accessibilityLabel(type.title)
    }

    // MARK: - Social & Video

    private func socialVideoSection() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 7) {
                    sectionTitle(L10n.Create.sectionSocial)

                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 9))
                        Text(L10n.Create.hot)
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(Theme.Palette.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(Theme.Palette.primary.opacity(0.10))
                    )
                }

                Spacer(minLength: 8)

                Button {
                    showingAllPlatforms = true
                } label: {
                    HStack(spacing: 2) {
                        Text(L10n.Create.more)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Palette.primary)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
                .accessibilityLabel(L10n.Create.more)
            }

            VStack(spacing: 0) {
                socialRow(Array(CreateType.socialFeatured.prefix(4)))
                    .padding(.vertical, 9)

                Divider()
                    .foregroundStyle(Theme.Palette.border)
                    .padding(.horizontal, 8)

                socialRow(Array(CreateType.socialFeatured.suffix(4)))
                    .padding(.vertical, 9)

                Divider()
                    .foregroundStyle(Theme.Palette.border)

                Text(L10n.Create.socialTagline)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .padding(.vertical, 9)
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.035), radius: 10, y: 4)
        }
    }

    private func socialRow(_ types: [CreateType]) -> some View {
        HStack(spacing: 0) {
            ForEach(types) { type in
                socialButton(for: type)
            }
        }
        .padding(.horizontal, 6)
    }

    private func socialButton(for type: CreateType) -> some View {
        Button {
            open(.type(type), source: type.heroID)
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(Theme.Palette.primarySoft)
                    BrandMark(type: type, size: 19)
                        .foregroundStyle(Theme.Palette.primary)
                }
                .frame(width: 30, height: 30)

                Text(type.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .heroTransitionSource(id: type.heroID, in: heroNamespace)
        .accessibilityLabel(type.title)
    }

    // MARK: - More Formats

    private func moreFormatsSection() -> some View {
        let types: [CreateType] = [.email, .phone, .sms, .location, .contact]

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.Create.sectionMoreFormats)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                spacing: 14
            ) {
                ForEach(BarcodeKind.oneDimensional) { kind in
                    moreFormatBarcodeItem(for: kind)
                }

                ForEach(types) { type in
                    moreFormatItem(for: type)
                }
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.035), radius: 10, y: 4)
        }
    }

    private func moreFormatBarcodeItem(for kind: BarcodeKind) -> some View {
        Button {
            open(.barcode(kind), source: kind.heroID)
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Theme.Palette.primarySoft)
                    BarcodeMark(kind: kind, size: 24)
                        .foregroundStyle(Theme.Palette.primary)
                }
                .frame(width: 40, height: 40)

                Text(kind.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .heroTransitionSource(id: kind.heroID, in: heroNamespace)
        .accessibilityLabel(kind.title)
    }

    private func moreFormatItem(for type: CreateType) -> some View {
        Button {
            open(.type(type), source: type.heroID)
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Theme.Palette.primarySoft)
                    BrandMark(type: type, size: 22)
                        .foregroundStyle(Theme.Palette.primary)
                }
                .frame(width: 40, height: 40)

                Text(type.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .heroTransitionSource(id: type.heroID, in: heroNamespace)
        .accessibilityLabel(type.title)
    }

    // MARK: - 最近创建

    private func recentSection(record: ScanRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.Create.sectionRecent)

            Button {
                selectedRecord = record
            } label: {
                HStack(spacing: 11) {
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
                                .foregroundStyle(Theme.Palette.primary)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .padding(5)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.Palette.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.Palette.border, lineWidth: 1)
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(record.displayTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .lineLimit(1)

                        Text("\(record.contentType.localizedName) · \(record.createdAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.Palette.surfaceElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Theme.Palette.border, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.035), radius: 10, y: 4)
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.98))
            .accessibilityLabel(record.displayTitle)
        }
    }

    // MARK: - 分区辅助

    private func sectionTitle(_ title: String) -> some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(Theme.Palette.primary)
                .frame(width: 3, height: 12)

            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(.leading, 2)
    }

    private func sectionHeader(
        title: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            sectionTitle(title)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
            }
        }
    }

    // MARK: - 悬浮添加

    private var addButton: some View {
        Button {
            showingCustom = true
        } label: {
            PlusMark(size: 22)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
        }
        .modifier(FloatingAddStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: showingCustom) { _, new in new }
        .accessibilityLabel(L10n.Create.add)
    }

    // MARK: - 行为

    /// 打开某个创建表单。`source` 指定 Zoom 转场的来源视图，默认是同名磁贴。
    private func open(_ mode: CreateMode, source: String? = nil) {
        zoomSourceID = source
        destination = mode
    }

    /// 仅 Debug：`LEITORQR_CREATE_TYPE=wifi` 直接打开对应表单，方便截图验收。
    private func applyDebugRoute() {
        #if DEBUG
        guard !didApplyDebugRoute else { return }
        didApplyDebugRoute = true
        if DebugLaunchOptions.livingQRWireframe {
            heroWireframeActive = true
        }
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
        // 兼容旧的截图参数：预填内容 + 直接进网站类型。
        if DebugLaunchOptions.prefillGenerator != nil {
            destination = .type(.website)
        }
        #endif
    }
}

/// 右下角悬浮添加按钮：iOS 26 用系统 `.glassProminent` 圆形（品牌蓝液态玻璃）；低版本实心圆。
private struct FloatingAddStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(Theme.Palette.primaryFill)
        } else {
            content
                .padding(11)
                .background(Circle().fill(Theme.Palette.primaryFill))
                .shadow(color: Theme.Palette.primaryFill.opacity(0.3), radius: 14, y: 6)
                .buttonStyle(PressableButtonStyle(scale: 0.9))
        }
    }
}

// MARK: - 单个入口

/// 图标 + 名称，没有容器：白底卡片铺开会像一张表格，把图标的重量稀释掉。
/// 靠网格间距分组比靠容器分组更轻。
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
            // 没有容器兜底，点击区域要自己撑满整格，否则只能点中图标。
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(title)
    }
}

/// 按压：轻微缩小，不做花哨效果。保留给旧调用点，新代码用 `PressableButtonStyle`。
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Theme.Motion.snappy, value: configuration.isPressed)
    }
}

// MARK: - Hero 转场辅助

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

#Preview {
    CreateLandingView()
        .environmentObject(SubscriptionManager())
        .environment(\.tabBarInset, 74)
        .modelContainer(for: ScanRecord.self, inMemory: true)
}
