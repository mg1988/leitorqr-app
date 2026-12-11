import Photos
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

// MARK: - 工作室底部弹出面板类型（与 Telegram 三键布局一一对应）

private enum StudioDockSheet: String, CaseIterable, Identifiable {
    case colors     // 颜色：Telegram 6×5 立体渐变色球（整体颜色风格联动）+ 自定义色
    case emojiLogo  // 表情：Telegram 多选背景漂浮表情（最多 4 个带编号徽标）+ 中心徽章
    case styles     // 样式：保存我的样式 + 预置风格 + Qewie 码点/码眼/瞳孔/圆角边框/矢量导出

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .colors: return "paintpalette.fill"
        case .emojiLogo: return "face.smiling"
        case .styles: return "sparkles"
        }
    }

    var title: String {
        switch self {
        case .colors: return L10n.Create.sheetColors
        case .emojiLogo: return L10n.Create.dockEmoji
        case .styles: return L10n.Create.dockStyle
        }
    }
}

private enum EmojiSheetMode: String, CaseIterable, Identifiable {
    case backdrop
    case centerBadge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backdrop: return L10n.Create.sheetBgEmojis
        case .centerBadge: return L10n.Create.sectionBadgeStyle
        }
    }
}

private enum StyleSubTab: String, CaseIterable, Identifiable {
    case saved
    case dots
    case eyes
    case card
    case templates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saved: return L10n.Create.sheetMyStyles
        case .dots: return L10n.Create.tabDots
        case .eyes: return L10n.Create.tabEyes
        case .card: return L10n.Create.sheetCardStyle
        case .templates: return L10n.Create.tabTemplates
        }
    }
}

/// 一张选项缩略图的渲染任务。`signature` = 样式 JSON + 图标版本，没变就不重画。
private struct StudioThumbJob {
    let key: String
    let style: QRCodeStyle
    let crop: CGRect?
    let signature: String

    init(key: String, style: QRCodeStyle, crop: CGRect? = nil, logoVersion: Int) {
        self.key = key
        self.style = style
        self.crop = crop
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = (try? encoder.encode(style)).map { String(decoding: $0, as: UTF8.self) } ?? key
        signature = "\(json)|\(logoVersion)"
    }
}

private func cropStudioImage(_ image: UIImage, to unit: CGRect) -> UIImage {
    guard let cgImage = image.cgImage else { return image }
    let width = CGFloat(cgImage.width)
    let height = CGFloat(cgImage.height)
    let rect = CGRect(
        x: unit.minX * width,
        y: unit.minY * height,
        width: unit.width * width,
        height: unit.height * height
    ).integral
    guard let cropped = cgImage.cropping(to: rect) else { return image }
    return UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
}

@MainActor
private func presentStudioActivitySheet(_ items: [Any]) {
    let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
    guard let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }),
          let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
    var top = root
    while let presented = top.presentedViewController { top = presented }
    controller.popoverPresentationController?.sourceView = top.view
    controller.popoverPresentationController?.sourceRect = CGRect(
        x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1
    )
    top.present(controller, animated: true)
}

// MARK: - 第 2 步：Telegram + Qewie 融合式二维码工作室

/// 沉浸式二维码设计工作室：
/// - 视觉布局严格对齐 Telegram：全屏氛围底色与自由多选 Emoji 浮纹 + 居中大圆角白卡 + 顶栏关闭/扫描按钮 + 底部悬浮玻璃坞。
/// - 颜色抽屉：6×5 立体渐变色球，一键联动整个背景、二维码、码眼、品牌徽章与抽屉底色。
/// - 表情抽屉：多选最多 4 个背景漂浮表情（带 1-4 蓝色编号徽标 + 底部浮动已选胶囊）+ 中心图标/Emoji/照片切换。
/// - 样式抽屉：支持「保存当前样式」并随时复用 + 完整整合 Qewie 视频中的「随机灵感 (Shuffle)」、码点/码眼/瞳孔、圆角边框与矢量 PDF/SVG 导出。
/// - 布局安全：背景一律放在 `.background { }`，不作为 ZStack 子视图，确保顶栏关闭按钮在所有机型安全区内 100% 可点击。
struct CreateStudioView: View {

    let mode: CreateMode
    let input: CreateStudioInput
    @ObservedObject var design: CreateDesignModel
    var onClose: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var savedStyles = SavedQRStyleStore.shared
    @Namespace private var codeNamespace
    @Namespace private var subTabNamespace

    /// 当前实时内容（支持在工作室里直接点内容胶囊原地编辑，无需退回第一步）。
    @State private var livePayload: String
    @State private var isEditingContent = false
    @State private var draftEditText = ""

    /// 中央卡片展示的码图（无外框，贴合全屏 Telegram 氛围画布）。
    @State private var stageImage: UIImage?
    @State private var imageVersion = 0
    @State private var revealsNextImage = false
    @State private var stageReady = false
    @State private var message: String?

    /// 底部展开的面板；nil = 纯净 Telegram 悬浮工具坞。
    @State private var activeSheet: StudioDockSheet? = nil
    @State private var emojiSheetMode: EmojiSheetMode = .backdrop
    @State private var emojiCategory: QREmojiCategory = .smileys
    @State private var styleSubTab: StyleSubTab = .saved
    @State private var templateCategory: CodeTemplateCategory = .all

    @State private var thumbs: [String: UIImage] = [:]
    @State private var thumbSignatures: [String: String] = [:]
    @State private var thumbTask: Task<Void, Never>?

    /// 撤销栈（最多 30 步）。
    @State private var undoStack: [QRCodeStyle] = []
    @State private var coalesceKey: String?

    /// 随机灵感点击计数。
    @State private var shuffleCount = 0
    @State private var shufflePulse = 0

    @State private var isShowcasing = false
    @State private var savedPulse = false
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showingPicker = false
    @State private var cachedBrandLogo: UIImage?
    @State private var printPDF: Data?

    init(mode: CreateMode, input: CreateStudioInput, design: CreateDesignModel, onClose: (() -> Void)? = nil) {
        self.mode = mode
        self.input = input
        self.design = design
        self.onClose = onClose
        _livePayload = State(initialValue: input.payload)
    }

    private var kind: BarcodeKind { input.kind }
    private var style: QRCodeStyle { design.style }
    private var isPremium: Bool { subscriptions.isPremium }
    private var isLocked: Bool { !isPremium && style.usesPremiumFeatures }
    /// 画布是不是深底。**必须把系统外观算进来**：画布主色来自样式（浅色系的柔和氛围），
    /// 深色模式会被压暗，此时顶栏/底栏本该用白字；只看样式本身会得到「浅底白字」。
    private var isDarkCanvas: Bool {
        kind == .qr && style.canvasIsDark(for: colorScheme)
    }

    private var brandLogoAvailable: Bool {
        if case .type = mode { return true }
        return false
    }

    private var revealAnimation: Animation {
        .timingCurve(0.22, 1, 0.36, 1, duration: 0.42)
    }

    private var dockForeground: Color {
        isDarkCanvas ? .white : Theme.Palette.textPrimary
    }

    private var dockBackdropFill: Color {
        isDarkCanvas ? Color.black.opacity(0.32) : Color.white.opacity(0.72)
    }

    private var dockStrokeColor: Color {
        isDarkCanvas ? Color.white.opacity(0.18) : Color.black.opacity(0.08)
    }

    private var sheetFill: Color {
        kind == .qr ? style.sheetSurfaceColor(for: colorScheme) : Theme.Palette.surface
    }

    var body: some View {
        // 关键修复：绝对不用 ZStack 包裹带 ignoresSafeArea 的背景！
        // 把全屏画布放在 .background { } 里，保证 VStack 与顶栏 ✕ 按钮严守安全区、永远可点击。
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, 8)
                .zIndex(20)

            Spacer(minLength: 6)

            heroStage

            Spacer(minLength: 8)

            if let sheet = activeSheet {
                customizerSheet(for: sheet)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                bottomFloatingDock
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if kind == .qr {
                QRWallpaperCanvasView(style: style, decorEmojis: QRColorOrb.defaultAmbientEmojis)
            } else {
                CreateScreenBackground()
            }
        }
        .overlay(alignment: .top) { toastOverlay }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .fullScreenCover(isPresented: $isShowcasing) { showcase }
        .photosPicker(isPresented: $showingPicker, selection: $pickerItem, matching: .images)
        .sheet(isPresented: $isEditingContent) { quickEditSheet }
        .sheet(item: Binding(
            get: { printPDF.map(StudioPrintPayload.init(data:)) },
            set: { if $0 == nil { printPDF = nil } }
        )) { payload in
            StudioAirPrintView(data: payload.data) { printPDF = nil }
        }
        .onChange(of: pickerItem) { _, item in
            if let item { loadPicked(item) }
        }
        .onChange(of: design.style) { _, _ in
            renderStage(animated: true)
            scheduleThumbnails()
        }
        .onChange(of: design.logoVersion) { _, _ in
            renderStage(animated: true)
            scheduleThumbnails()
        }
        .onChange(of: livePayload) { _, _ in
            renderStage(animated: false)
            thumbs.removeAll()
            thumbSignatures.removeAll()
            scheduleThumbnails()
        }
        .onChange(of: activeSheet) { _, _ in scheduleThumbnails() }
        .onChange(of: styleSubTab) { _, _ in scheduleThumbnails() }
        .sensoryFeedback(.selection, trigger: design.style)
        .sensoryFeedback(.impact(weight: .medium), trigger: shufflePulse)
        .sensoryFeedback(.success, trigger: savedPulse) { _, new in new }
        .task {
            guard !stageReady else {
                scheduleThumbnails()
                return
            }
            renderStage(animated: false)
            scheduleThumbnails()
            #if DEBUG
            if DebugLaunchOptions.autosaveHistory { saveToHistory() }
            if DebugLaunchOptions.exportDump,
               let exported = renderExportImage(),
               let data = exported.pngData(),
               let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? data.write(to: dir.appendingPathComponent("studio_export.png"))
                NSLog("EXPORT DUMP %@", dir.appendingPathComponent("studio_export.png").path)
            }
            if let raw = DebugLaunchOptions.studioSheet {
                switch raw {
                case "themes", "colors": activeSheet = .colors
                case "emojiLogo", "emoji": activeSheet = .emojiLogo
                case "customize", "styles":
                    activeSheet = .styles
                    styleSubTab = .dots
                case "saved":
                    activeSheet = .styles
                    styleSubTab = .saved
                default: break
                }
            }
            if DebugLaunchOptions.studioFinish {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { finishStudio() }
            }
            #endif
            revealsNextImage = !reduceMotion
            withAnimation(reduceMotion ? Theme.Motion.fade : Theme.Motion.reveal.delay(0.18)) {
                stageReady = true
            }
        }
        .onDisappear {
            thumbTask?.cancel()
        }
    }

    // MARK: - 关闭工作室（双保险：清外层 navigationDestination item + dismiss）

    private func closeStudio() {
        // 如果当前设计无需付费解锁，关闭时自动同步进历史记录（避免用户精心做完直接点 ✕ 找不到作品）。
        if !isLocked {
            saveToHistory()
        }
        onClose?()
        dismiss()
    }

    /// 右上角「完成」：先照亮一次成功反馈，再把整条创建链清掉回首页。
    ///
    /// 和 ✕ 的区别：✕ 只关掉当前这一页（退回上一步「填写内容」，可以继续改），
    /// 完成表示「这个码我做完了」，所以直接回创建首页。
    private func finishStudio() {
        guard !isLocked else {
            // 用了 PRO 样式又没解锁：先把他送到付费墙，别让人以为已经保存了。
            _ = requiresUnlock(feature: style.wallpaperID ?? style.templateID ?? "create.style")
            return
        }
        saveToHistory()
        guard message == nil else { return }
        withAnimation(Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion)) {
            savedPulse = true
        }
        let delay = reduceMotion ? 0 : 0.55
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            onClose?()
            NotificationCenter.default.post(name: .closeCreateFlow, object: nil)
        }
    }

    // MARK: - 顶栏（严格复刻 Telegram：左上 ✕ 关闭圆钮 + 撤销，右上「扫描二维码」胶囊）

    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: closeStudio) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(dockForeground)
                    .frame(width: 44, height: 44)
                    .background(dockBackdropFill, in: Circle())
                    .overlay(Circle().strokeBorder(dockStrokeColor, lineWidth: 0.8))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
            .accessibilityLabel(L10n.Common.close)

            if !undoStack.isEmpty {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(dockForeground)
                        .frame(width: 44, height: 44)
                        .background(dockBackdropFill, in: Circle())
                        .overlay(Circle().strokeBorder(dockStrokeColor, lineWidth: 0.8))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.9))
                .transition(.scale(scale: 0.7).combined(with: .opacity))
                .accessibilityLabel(L10n.Create.undo)
            }

            Spacer(minLength: 8)

            // 右上角是主操作「完成」：保存进历史 + 直接回创建首页。
            // 原来的「扫描二维码」没有删掉，挪到卡片长按菜单里（见 `cardContextMenu`）。
            Button(action: finishStudio) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12.5, weight: .bold))
                    Text(L10n.Create.finish)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule(style: .continuous).fill(Theme.Palette.primaryFill))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Theme.Palette.primaryGlow.opacity(0.45), lineWidth: 0.8)
                )
                .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .shadow(color: Theme.Palette.primaryFill.opacity(0.28), radius: 12, y: 5)
            .accessibilityLabel(L10n.Create.finish)
        }
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: undoStack.isEmpty)
    }

    // MARK: - 中央悬浮二维码舞台（Telegram 大圆角白卡 + Qewie 实时内容胶囊）

    private var heroStage: some View {
        let isSheetOpen = activeSheet != nil
        let cardMaxWidth: CGFloat = kind.isOneDimensional ? 340 : (isSheetOpen ? 206 : 292)
        let cardCorner = kind == .qr ? style.resolvedCardCorner.previewRadius * (isSheetOpen ? 0.76 : 1.0) : 20

        return VStack(spacing: isSheetOpen ? 8 : 14) {
            Button {
                if activeSheet != nil {
                    withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
                        activeSheet = nil
                    }
                } else if stageImage != nil {
                    isShowcasing = true
                }
            } label: {
                qrCardSurface(cornerRadius: cardCorner, maxWidth: cardMaxWidth)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.97))
            .contextMenu {
                cardContextMenu
            }
            .heroTransitionSource(id: "studio.code", in: codeNamespace)
            .accessibilityLabel(L10n.Create.present)

            if !isSheetOpen {
                contentEditPill
                    .transition(.opacity)
            }

            if isLocked {
                proUnlockPill
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }

            if let message {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(isDarkCanvas ? .white : Theme.Palette.error)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.Palette.error.opacity(isDarkCanvas ? 0.85 : 0.12), in: Capsule())
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .animation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion), value: activeSheet != nil)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: isLocked)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: style.resolvedCardCorner)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: style.resolvedBorder)
    }

    @ViewBuilder
    private func qrCardSurface(cornerRadius: CGFloat, maxWidth: CGFloat) -> some View {
        let isTemplate = kind == .qr && style.template != nil
        let cardShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            if !isTemplate {
                cardShape
                    .fill(kind == .qr ? style.background : Color(hex: style.backgroundHex))
            }

            if let stageImage, stageReady {
                Image(uiImage: stageImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(isTemplate ? 0 : (kind == .qr ? 16 : 12))
                    .clipShape(cardShape)
                    .id(imageVersion)
                    .transition(revealsNextImage ? .studioReveal : .opacity)
            } else {
                ProgressView()
                    .tint(Theme.Palette.textSecondary)
            }
        }
        .aspectRatio(kind.isOneDimensional ? 2.0 : 1.0, contentMode: .fit)
        .frame(maxWidth: maxWidth)
        .clipShape(cardShape)
        .overlay {
            if !isTemplate && kind == .qr {
                cardBorderOverlay(shape: cardShape)
            }
        }
        // 这张卡上不放任何动态效果：扫光、按压涟漪、边缘游走冷光全部移除。
        // 这里是用户真正的成品位，卡面就是码本身，干干净净最好扫。
        .overlay {
            if savedPulse {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 62, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Theme.Palette.success)
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .shadow(
            color: Color.black.opacity(isDarkCanvas ? 0.26 : 0.13),
            radius: activeSheet == nil ? 28 : 16,
            y: activeSheet == nil ? 16 : 8
        )
        .animation(Theme.Motion.success, value: savedPulse)
    }

    @ViewBuilder
    private func cardBorderOverlay(shape: RoundedRectangle) -> some View {
        switch style.resolvedBorder {
        case .none:
            EmptyView()
        case .subtle:
            shape.strokeBorder(Color(hex: style.resolvedEyeHex).opacity(0.32), lineWidth: 2)
        case .framed:
            shape.strokeBorder(Color(hex: style.resolvedEyeHex).opacity(0.88), lineWidth: 5)
        }
    }

    private var contentEditPill: some View {
        Button {
            draftEditText = livePayload
            isEditingContent = true
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: livePayload.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(dockForeground)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: 280)
            .background(dockBackdropFill, in: Capsule())
            .overlay(Capsule().strokeBorder(dockStrokeColor, lineWidth: 0.8))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
        .accessibilityLabel(L10n.Create.editContent)
    }

    private var proUnlockPill: some View {
        Button {
            _ = requiresUnlock(feature: style.wallpaperID ?? style.templateID ?? "create.style")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                Text(L10n.Create.proSaveBanner)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule(style: .continuous).fill(Theme.Palette.primaryFill))
            .shadow(color: Theme.Palette.primaryFill.opacity(0.32), radius: 10, y: 4)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }

    @ViewBuilder
    private var cardContextMenu: some View {
        Button { copyImageToClipboard() } label: {
            Label(L10n.Create.copyImage, systemImage: "doc.on.doc")
        }
        Button { shareExportedImage() } label: {
            Label(L10n.Result.share, systemImage: "square.and.arrow.up")
        }
        if kind == .qr {
            Divider()
            Button { saveCurrentStylePreset() } label: {
                Label(L10n.Create.sheetSaveCurrentStyle, systemImage: "bookmark")
            }
            Button { exportVector(as: .pdf) } label: {
                Label(
                    isPremium ? L10n.Export.pdf : "\(L10n.Export.pdf) · PRO",
                    systemImage: isPremium ? "doc.richtext" : "lock.fill"
                )
            }
            Button { exportVector(as: .svg) } label: {
                Label(
                    isPremium ? L10n.Export.svg : "\(L10n.Export.svg) · PRO",
                    systemImage: isPremium ? "square.on.circle" : "lock.fill"
                )
            }
            Button { preparePrint() } label: {
                Label(L10n.Print.title, systemImage: "printer")
            }
        }
        Divider()
        Button { isShowcasing = true } label: {
            Label(L10n.Create.present, systemImage: "arrow.up.left.and.arrow.down.right")
        }
        Button {
            NotificationCenter.default.post(name: .switchToScanTab, object: nil)
            closeStudio()
        } label: {
            Label(L10n.Create.scanQR, systemImage: "qrcode.viewfinder")
        }
    }

    // MARK: - 底部悬浮玻璃坞（Telegram 三段圆钮+胶囊 + Qewie 随机灵感键）

    private var bottomFloatingDock: some View {
        HStack(spacing: 12) {
            // 左：分享（轻点直接分享；长按展开复制/保存样式/矢量PDF·SVG/打印）
            Menu {
                Button { shareExportedImage() } label: {
                    Label(L10n.Result.share, systemImage: "square.and.arrow.up")
                }
                Button { copyImageToClipboard() } label: {
                    Label(L10n.Create.copyImage, systemImage: "doc.on.doc")
                }
                if kind == .qr {
                    Divider()
                    Button { saveCurrentStylePreset() } label: {
                        Label(L10n.Create.sheetSaveCurrentStyle, systemImage: "bookmark")
                    }
                    Button { exportVector(as: .pdf) } label: {
                        Label(
                            isPremium ? L10n.Export.pdf : "\(L10n.Export.pdf) · PRO",
                            systemImage: isPremium ? "doc.richtext" : "lock.fill"
                        )
                    }
                    Button { exportVector(as: .svg) } label: {
                        Label(
                            isPremium ? L10n.Export.svg : "\(L10n.Export.svg) · PRO",
                            systemImage: isPremium ? "square.on.circle" : "lock.fill"
                        )
                    }
                    Button { preparePrint() } label: {
                        Label(L10n.Print.title, systemImage: "printer")
                    }
                }
            } label: {
                Image(systemName: isLocked ? "lock.fill" : "square.and.arrow.up")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(dockForeground)
                    .frame(width: 52, height: 52)
                    .background(dockBackdropFill, in: Circle())
                    .overlay(Circle().strokeBorder(dockStrokeColor, lineWidth: 0.8))
                    .contentShape(Circle())
            } primaryAction: {
                shareExportedImage()
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
            .accessibilityLabel(L10n.Result.share)

            Spacer(minLength: 0)

            // 中：Telegram 胶囊工具坞（颜色 / 表情 / 样式 + Qewie 随机灵感键）
            HStack(spacing: 4) {
                if kind == .qr {
                    dockIconButton(.colors)
                    dockIconButton(.emojiLogo)
                    dockIconButton(.styles)

                    Divider()
                        .frame(height: 22)
                        .overlay(dockForeground.opacity(0.22))
                        .padding(.horizontal, 2)

                    Button(action: triggerMagicShuffle) {
                        Image(systemName: "shuffle")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 40)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color(hex: style.resolvedEyeHex))
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.88))
                    .accessibilityLabel(L10n.Create.shuffle)
                } else {
                    dockIconButton(.colors)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(dockBackdropFill, in: Capsule())
            .overlay(Capsule().strokeBorder(dockStrokeColor, lineWidth: 0.8))

            Spacer(minLength: 0)

            // 右：保存到相册
            Button(action: saveToPhotos) {
                Image(systemName: isLocked ? "lock.fill" : "arrow.down")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(dockForeground)
                    .frame(width: 52, height: 52)
                    .background(dockBackdropFill, in: Circle())
                    .overlay(Circle().strokeBorder(dockStrokeColor, lineWidth: 0.8))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
            .accessibilityLabel(L10n.Result.save)
        }
    }

    private func dockIconButton(_ target: StudioDockSheet) -> some View {
        Button {
            withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
                activeSheet = target
            }
        } label: {
            Image(systemName: target.symbolName)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(dockForeground)
                .frame(width: 44, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.9))
        .accessibilityLabel(target.title)
    }

    // MARK: - 底部展开面板（Telegram 主题融合浅雾底色 + Qewie 精调体验）

    private func customizerSheet(for sheet: StudioDockSheet) -> some View {
        VStack(spacing: 12) {
            // 顶部切换条：颜色 / 表情 / 样式 + 随机键 + 完成收起
            HStack(spacing: 8) {
                if kind == .qr {
                    HStack(spacing: 3) {
                        ForEach(StudioDockSheet.allCases) { item in
                            let selected = item == sheet
                            Button {
                                withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
                                    activeSheet = item
                                }
                            } label: {
                                Image(systemName: item.symbolName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(selected ? .white : Theme.Palette.textSecondary)
                                    .frame(width: 40, height: 32)
                                    .background {
                                        if selected {
                                            Capsule(style: .continuous)
                                                .fill(Color(hex: style.resolvedEyeHex))
                                                .matchedGeometryEffect(id: "dock.sheet.tab", in: subTabNamespace)
                                        }
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.title)
                        }
                    }
                    .padding(3)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                    Button(action: triggerMagicShuffle) {
                        HStack(spacing: 4) {
                            Image(systemName: "shuffle")
                                .font(.system(size: 12, weight: .bold))
                            Text(L10n.Create.shuffle)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.93))
                } else {
                    Text(L10n.Create.sheetColors)
                        .font(.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                }

                Spacer(minLength: 4)

                Button {
                    withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
                        activeSheet = nil
                    }
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color(hex: style.resolvedEyeHex)))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.9))
                .accessibilityLabel(L10n.Common.done)
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, 14)

            Group {
                switch sheet {
                case .colors:
                    telegramColorsPanel
                case .emojiLogo:
                    telegramEmojiPanel
                case .styles:
                    stylesAndQewiePanel
                }
            }
            .frame(height: kind == .qr ? 316 : 210)
        }
        .padding(.bottom, 6)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                .fill(sheetFill)
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 24, y: -6)
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion), value: style.studioAmbientHex)
    }

    // MARK: - 面板 1：Telegram 颜色球（6 列立体渐变球 + 卡片底色/自选色）

    private var telegramColorsPanel: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if kind == .qr {
                    // 居中标题「颜色」（严格呼应 Telegram 截图 1）
                    Text(L10n.Create.sheetColors)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)

                    // 6 列立体渐变色球网格（30 色）
                    LazyVGrid(columns: gridColumns(6, spacing: 12), spacing: 14) {
                        ForEach(QRColorOrb.all) { orb in
                            colorOrbButton(orb)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)

                    Divider()
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .opacity(0.5)
                }

                // 进阶微调：自定义码色 / 码眼色 / 卡片底色（保留 Qewie 的柔和糖果底色玩法）
                VStack(alignment: .leading, spacing: 14) {
                    colorRow(
                        title: kind == .qr ? L10n.Create.styleForeground : L10n.Create.styleBars,
                        swatches: QRCodeStyle.foregroundSwatches,
                        selected: style.foregroundHex,
                        custom: Binding(
                            get: { Color(hex: design.style.foregroundHex) },
                            set: { color in mutate(coalescing: "fg") { setForeground(Self.hex(of: color), on: &$0) } }
                        )
                    ) { hex in
                        mutate { setForeground(hex, on: &$0) }
                    }

                    if kind == .qr {
                        eyeColorRow
                    }

                    colorRow(
                        title: L10n.Create.styleBackground,
                        swatches: QRCodeStyle.backgroundSwatches,
                        selected: style.backgroundHex,
                        custom: Binding(
                            get: { Color(hex: design.style.backgroundHex) },
                            set: { color in mutate(coalescing: "bg") { $0.backgroundHex = Self.hex(of: color) } }
                        )
                    ) { hex in
                        mutate {
                            $0.backgroundHex = hex
                            // 选 Qewie 糖果底色时自动取消深色全屏壁纸，让整屏延展成同色系柔光
                            if hex != 0xFFFFFF {
                                $0.ambientCanvasHex = nil
                                $0.wallpaperID = nil
                            }
                        }
                    }

                    if style.isLowContrast {
                        HStack(spacing: 6) {
                            WarningTriangleMark(size: 14)
                            Text(L10n.Create.styleLowContrast)
                                .font(Theme.Typography.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(Theme.Palette.warning)
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
            }
            .padding(.bottom, 18)
        }
    }

    private func colorOrbButton(_ orb: QRColorOrb) -> some View {
        let isSelected = style.resolvedCanvasPair.primary == orb.canvasHex
        return Button {
            mutate { $0 = orb.applying(to: $0) }
        } label: {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: orb.canvasHex), Color(hex: orb.canvasSecondaryHex)],
                            center: UnitPoint(x: 0.35, y: 0.32),
                            startRadius: 2,
                            endRadius: 28
                        )
                    )
                    .aspectRatio(1, contentMode: .fit)
                    .padding(isSelected ? 4 : 0)

                if isSelected {
                    Circle()
                        .strokeBorder(Color(hex: orb.canvasHex), lineWidth: 2.5)
                        .aspectRatio(1, contentMode: .fit)
                }

                if orb.isPremium && !isPremium {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - 面板 2：Telegram 背景表情多选（最多 4 个 + 编号徽标 + 底部浮动已选胶囊）& 中心徽章

    private var telegramEmojiPanel: some View {
        VStack(spacing: 10) {
            // 顶部切换：背景表情（多选 4 个）vs 中心徽章（品牌/单表情/自定义图）
            Picker("", selection: $emojiSheetMode) {
                ForEach(EmojiSheetMode.allCases) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.Spacing.pageMargin)

            if emojiSheetMode == .backdrop {
                backdropEmojiPicker
            } else {
                centerBadgePicker
            }
        }
    }

    private var backdropEmojiPicker: some View {
        let selectedEmojis = style.resolvedBackgroundEmojis

        return ZStack(alignment: .bottom) {
            VStack(spacing: 8) {
                // 表情分类栏 + 提示/清空
                HStack(spacing: 6) {
                    ForEach(QREmojiCategory.allCases) { cat in
                        let active = emojiCategory == cat
                        Button {
                            withAnimation(Theme.Motion.snappy) { emojiCategory = cat }
                        } label: {
                            Image(systemName: cat.symbolName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(active ? .white : Theme.Palette.textSecondary)
                                .frame(width: 34, height: 30)
                                .background(
                                    Capsule().fill(active ? Color(hex: style.resolvedEyeHex) : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 4)

                    if !selectedEmojis.isEmpty {
                        Button {
                            mutate {
                                $0.backgroundEmojis = []
                                if $0.wallpaperID != nil {
                                    // 保留当前颜色，仅清空表情
                                    $0.ambientCanvasHex = $0.resolvedCanvasPair.primary
                                    $0.wallpaperID = nil
                                }
                            }
                        } label: {
                            Text(L10n.Create.sheetClearEmojis)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)

                // 6 列密集表情网格（复刻 Telegram 截图 3：带 1/2/3/4 蓝色圆角编号！）
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        Text(L10n.Create.sheetEmojiLimitHint)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        LazyVGrid(columns: gridColumns(6, spacing: 8), spacing: 10) {
                            ForEach(emojiCategory.emojis, id: \.self) { emoji in
                                let selectedIndex = selectedEmojis.firstIndex(of: emoji)
                                let isProEmoji = !QRColorOrb.freeEmojis.contains(emoji)
                                Button {
                                    toggleBackgroundEmoji(emoji)
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(selectedIndex != nil ? Color.primary.opacity(0.11) : Color.clear)
                                            .frame(width: 44, height: 44)

                                        Text(emoji)
                                            .font(.system(size: 30))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .overlay(alignment: .topTrailing) {
                                        if let idx = selectedIndex {
                                            Text("\(idx + 1)")
                                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                                .foregroundStyle(.white)
                                                .frame(width: 18, height: 18)
                                                .background(Circle().fill(Theme.Palette.primaryFill))
                                                .overlay(Circle().strokeBorder(sheetFill, lineWidth: 1.5))
                                                .offset(x: -2, y: 0)
                                        } else if isProEmoji && !isPremium {
                                            Image(systemName: "lock.fill")
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(Theme.Palette.textSecondary.opacity(0.6))
                                                .offset(x: -4, y: 2)
                                        }
                                    }
                                }
                                .buttonStyle(PressableButtonStyle(scale: 0.88))
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.bottom, selectedEmojis.isEmpty ? 16 : 64)
                }
            }

            // 底部浮动深色已选表情胶囊（严格复刻 Telegram 截图 3 底部浮动托盘！）
            if !selectedEmojis.isEmpty {
                HStack(spacing: 10) {
                    ForEach(selectedEmojis, id: \.self) { emoji in
                        Button {
                            toggleBackgroundEmoji(emoji)
                        } label: {
                            Text(emoji)
                                .font(.system(size: 24))
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.85))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.62), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                .padding(.bottom, 8)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.snappy, value: selectedEmojis)
    }

    private func toggleBackgroundEmoji(_ emoji: String) {
        mutate { s in
            var list = s.resolvedBackgroundEmojis
            if let idx = list.firstIndex(of: emoji) {
                list.remove(at: idx)
            } else {
                if list.count >= 4 {
                    list.removeFirst()
                }
                list.append(emoji)
            }
            // 若还没选全屏背景色，自动配一个和谐氛围色，让漂浮表情立刻有舞台
            if s.ambientCanvasHex == nil && s.wallpaperID == nil && !list.isEmpty {
                s.ambientCanvasHex = QRColorOrb.all.first(where: { $0.id == "amberGold" })?.canvasHex ?? 0xC68816
                s.foregroundHex = 0x8F5A06
                s.eyeHex = 0x8F5A06
                s.eyeBallHex = 0x8F5A06
                s.logoTileHex = 0x8F5A06
                s.backgroundHex = 0xFFFFFF
            }
            s.templateID = nil
            s.wallpaperID = nil
            s.backgroundEmojis = list
        }
    }

    private var centerBadgePicker: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    logoOptionTile(.none)
                    if brandLogoAvailable {
                        logoOptionTile(.brand)
                    }
                    logoOptionTile(.emoji)
                    logoOptionTile(.custom)
                }

                if style.logoSource != .none {
                    HStack(spacing: 10) {
                        ForEach(QRBadgeShape.allCases) { shape in
                            let selected = style.resolvedBadgeShape == shape
                            Button {
                                mutate { $0.badgeShape = shape }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: shape == .circle ? "circle.fill" : "app.fill")
                                        .font(.system(size: 13))
                                    Text(shape.title)
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundStyle(selected ? .white : Theme.Palette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(selected ? Color(hex: style.resolvedEyeHex) : Color.primary.opacity(0.06))
                                )
                            }
                            .buttonStyle(PressableButtonStyle(scale: 0.95))
                        }
                    }
                }

                if style.logoSource == .emoji {
                    LazyVGrid(columns: gridColumns(8, spacing: 8), spacing: 8) {
                        ForEach(QRCodeStyle.curatedEmojis, id: \.self) { emoji in
                            let selected = style.resolvedCenterEmoji == emoji
                            Button {
                                mutate {
                                    $0.logoSource = .emoji
                                    $0.centerEmoji = emoji
                                }
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 24))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(selected ? Theme.Palette.primarySoft : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(selected ? Theme.Palette.primary : .clear, lineWidth: 1.5)
                                    )
                            }
                            .buttonStyle(PressableButtonStyle(scale: 0.9))
                        }
                    }
                }

                if style.logoSource == .custom, design.customLogo != nil {
                    HStack(spacing: 14) {
                        Button(L10n.Create.logoReplace) { showingPicker = true }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.Palette.primary)
                        Button(L10n.Create.logoRemove, action: removeCustomLogo)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.Palette.error)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.bottom, 16)
        }
    }

    private func logoOptionTile(_ option: LogoSource) -> some View {
        let isSelected = style.logoSource == option
        return Button { pickLogo(option) } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.06))

                    switch option {
                    case .none:
                        Image(systemName: "slash.circle")
                            .font(.system(size: 22))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    case .brand:
                        if case .type(let type) = mode {
                            Circle()
                                .fill(Color(hex: style.logoTileHex ?? style.resolvedEyeHex))
                                .frame(width: 34, height: 34)
                                .overlay {
                                    BrandMark(type: type, size: 17)
                                        .foregroundStyle(.white)
                                }
                        }
                    case .emoji:
                        Text(style.resolvedCenterEmoji)
                            .font(.system(size: 24))
                    case .custom:
                        if let logo = design.customLogo {
                            Image(uiImage: logo)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 36, height: 36)
                                .clipShape(Circle())
                        } else {
                            PhotoBadgePlusMark(size: 22)
                                .foregroundStyle(Theme.Palette.primary)
                        }
                    }
                }
                .frame(height: 56)
                .frame(maxWidth: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isSelected ? Theme.Palette.primary : Color.primary.opacity(0.1), lineWidth: isSelected ? 2 : 1)
                )

                tileCaption(option.title, isLocked: option.isPremium && !isPremium, isSelected: isSelected)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
    }

    // MARK: - 面板 3：我的样式（保存/复用）+ Qewie 码点/码眼/卡片/模板

    private var stylesAndQewiePanel: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(StyleSubTab.allCases) { item in
                        let selected = styleSubTab == item
                        Button {
                            withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
                                styleSubTab = item
                            }
                        } label: {
                            Text(item.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selected ? Theme.Palette.background : Theme.Palette.textSecondary)
                                .padding(.horizontal, 13)
                                .frame(height: 30)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? Theme.Palette.textPrimary : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
            }

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch styleSubTab {
                    case .saved:
                        savedAndThemesPanel
                    case .dots:
                        dotsGrid
                    case .eyes:
                        eyesGrid
                    case .card:
                        frameAndExportPanel
                    case .templates:
                        templatesGrid
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    /// 我的样式（保存当前设计一键复用）+ 精选氛围主题套装
    private var savedAndThemesPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            // 保存当前样式按钮
            Button(action: saveCurrentStylePreset) {
                HStack(spacing: 8) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(L10n.Create.sheetSaveCurrentStyle)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if !isPremium && savedStyles.items.count >= SavedQRStyleStore.freeLimit {
                        Text(L10n.Paywall.proBadge)
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.Palette.primaryFill))
                    } else {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 17))
                    }
                }
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.97))
            .padding(.horizontal, Theme.Spacing.pageMargin)

            // 已保存的自定义样式列表
            if !savedStyles.items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    panelTitle(L10n.Create.sheetMyStyles)
                        .padding(.horizontal, Theme.Spacing.pageMargin)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(savedStyles.items) { saved in
                                savedStyleCard(saved)
                            }
                        }
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.vertical, 2)
                    }
                    .scrollClipDisabled()
                }
            }

            // 9 款官方精选 Telegram 氛围套装
            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Create.sectionWallpapers)
                    .padding(.horizontal, Theme.Spacing.pageMargin)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(QRWallpaperTheme.all) { theme in
                            wallpaperTile(theme)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.vertical, 2)
                }
                .scrollClipDisabled()
            }

            // Qewie 柔和糖果纯色套装
            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Create.tabPresets)
                    .padding(.horizontal, Theme.Spacing.pageMargin)

                ScrollView(.horizontal, showsIndicators: false) {
                    let selected = QRStylePreset.all.first { $0.matches(style) }
                    HStack(spacing: 10) {
                        ForEach(QRStylePreset.all) { preset in
                            presetSwatchCard(preset, isSelected: selected?.id == preset.id)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.vertical, 2)
                }
                .scrollClipDisabled()
            }
        }
    }

    private func savedStyleCard(_ item: SavedQRStyle) -> some View {
        let pair = item.style.resolvedCanvasPair
        let emojis = item.style.resolvedBackgroundEmojis
        let isSelected = item.style == style

        return Button {
            mutate { $0 = item.style }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: pair.primary), Color(hex: pair.secondary)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    if let first = emojis.first {
                        Text(first)
                            .font(.system(size: 13))
                            .offset(x: -20, y: -20)
                    }
                    if emojis.count > 1 {
                        Text(emojis[1])
                            .font(.system(size: 12))
                            .offset(x: 20, y: 20)
                    }

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(item.style.background)
                        .frame(width: 32, height: 32)
                        .overlay {
                            Image(systemName: "qrcode")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(item.style.foreground)
                        }
                        .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                }
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isSelected ? Theme.Palette.primary : Color.white.opacity(0.25), lineWidth: isSelected ? 2.5 : 1)
                )

                tileCaption(item.name, isLocked: false, isSelected: isSelected)
            }
            .frame(width: 72)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.93))
        .contextMenu {
            Button(role: .destructive) {
                savedStyles.delete(id: item.id)
            } label: {
                Label(L10n.Common.delete, systemImage: "trash")
            }
        }
    }

    private func saveCurrentStylePreset() {
        if !isPremium && savedStyles.items.count >= SavedQRStyleStore.freeLimit {
            _ = requiresUnlock(feature: "create.saveStyle", forcePro: true)
            return
        }
        savedStyles.save(style)
        if !isLocked {
            saveToHistory()
        }
        celebrateSave(L10n.Create.sheetSavedStyle)
    }

    private func wallpaperTile(_ theme: QRWallpaperTheme) -> some View {
        let isSelected = style.wallpaperID == theme.id
        return Button {
            mutate { $0 = theme.applying(to: $0) }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    LinearGradient(
                        colors: [theme.canvasColor, theme.canvasSecondaryColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Text(theme.emojis.first ?? "✨")
                        .font(.system(size: 13))
                        .offset(x: -20, y: -20)
                    Text(theme.emojis.count > 1 ? theme.emojis[1] : "✨")
                        .font(.system(size: 12))
                        .offset(x: 20, y: 20)

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.cardColor)
                        .frame(width: 32, height: 32)
                        .overlay {
                            Image(systemName: "qrcode")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(theme.foregroundColor)
                        }
                        .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                }
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isSelected ? Theme.Palette.primary : Color.white.opacity(0.25), lineWidth: isSelected ? 2.5 : 1)
                )
                .overlay(alignment: .topTrailing) {
                    if theme.isPremium && !isPremium {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .padding(4)
                    }
                }

                tileCaption(theme.name, isLocked: false, isSelected: isSelected)
            }
            .frame(width: 72)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.93))
    }

    private func presetSwatchCard(_ preset: QRStylePreset, isSelected: Bool) -> some View {
        Button {
            mutate { $0 = preset.applying(to: $0) }
        } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(hex: preset.backgroundHex))
                    .frame(width: 60, height: 60)
                    .overlay {
                        if let thumb = thumbs["preset.\(preset.id)"] {
                            Image(uiImage: thumb)
                                .resizable()
                                .interpolation(.medium)
                                .scaledToFit()
                                .padding(5)
                        } else {
                            Image(systemName: "qrcode")
                                .font(.system(size: 24))
                                .foregroundStyle(Color(hex: preset.foregroundHex))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? Theme.Palette.primary : Color.primary.opacity(0.1), lineWidth: isSelected ? 2.5 : 1)
                    )

                tileCaption(preset.name, isLocked: preset.isPremium && !isPremium, isSelected: isSelected)
            }
            .frame(width: 64)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.93))
    }

    /// Qewie 码点网格（首位为单属性 `🔀` 随机瓷砖）
    private var dotsGrid: some View {
        LazyVGrid(columns: gridColumns(5, spacing: 10), spacing: 12) {
            shuffleAttributeTile {
                mutate {
                    let pool = DotShape.allCases.filter { $0 != style.dotShape }
                    if let next = pool.randomElement() { $0.dotShape = next }
                }
            }
            ForEach(DotShape.allCases) { shape in
                thumbTile(
                    key: "dot.\(shape.rawValue)",
                    title: shape.title,
                    backdrop: Color(hex: style.backgroundHex),
                    isSelected: style.dotShape == shape,
                    isLocked: shape.isPremium && !isPremium,
                    zoomed: true
                ) {
                    mutate { $0.dotShape = shape }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.top, 2)
    }

    /// Qewie 码眼外框 + 瞳孔网格
    private var eyesGrid: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Create.eyeFrame)
                LazyVGrid(columns: gridColumns(5, spacing: 10), spacing: 10) {
                    shuffleAttributeTile {
                        mutate {
                            let pool = EyeShape.allCases.filter { $0 != style.resolvedEyeShape }
                            if let next = pool.randomElement() { $0.eyeShape = next }
                        }
                    }
                    ForEach(EyeShape.allCases) { eye in
                        thumbTile(
                            key: "eye.\(eye.rawValue)",
                            title: eye.title,
                            backdrop: Color(hex: style.backgroundHex),
                            isSelected: style.resolvedEyeShape == eye,
                            isLocked: eye.isPremium && !isPremium,
                            zoomed: true,
                            compact: true
                        ) {
                            mutate { $0.eyeShape = eye }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Create.eyeBall)
                LazyVGrid(columns: gridColumns(5, spacing: 10), spacing: 10) {
                    shuffleAttributeTile {
                        mutate {
                            let pool = EyeShape.allCases.filter { $0 != style.resolvedEyeBallShape }
                            if let next = pool.randomElement() { $0.eyeBallShape = next }
                        }
                    }
                    ForEach(EyeShape.allCases) { eye in
                        thumbTile(
                            key: "ball.\(eye.rawValue)",
                            title: eye.title,
                            backdrop: Color(hex: style.backgroundHex),
                            isSelected: style.resolvedEyeBallShape == eye,
                            isLocked: eye.isPremium && !isPremium,
                            zoomed: true,
                            compact: true
                        ) {
                            mutate { $0.eyeBallShape = eye }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.top, 2)
    }

    /// Qewie 卡片圆角 + 边框 + 矢量 PDF/SVG 导出
    private var frameAndExportPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Create.sectionCorners)
                HStack(spacing: 10) {
                    ForEach(QRCardCornerStyle.allCases) { corner in
                        let selected = style.resolvedCardCorner == corner
                        Button {
                            mutate { $0.cardCornerStyle = corner }
                        } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(
                                    cornerRadius: corner == .sharp ? 2 : (corner == .round ? 7 : 12),
                                    style: .continuous
                                )
                                .strokeBorder(selected ? .white : Theme.Palette.textPrimary, lineWidth: 2)
                                .frame(width: 24, height: 24)
                                Text(corner.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? .white : Theme.Palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(selected ? Color(hex: style.resolvedEyeHex) : Color.primary.opacity(0.06))
                            )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.94))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Create.sectionBorder)
                HStack(spacing: 10) {
                    ForEach(QRBorderStyle.allCases) { border in
                        let selected = style.resolvedBorder == border
                        Button {
                            mutate { $0.borderStyle = border }
                        } label: {
                            Text(border.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selected ? .white : Theme.Palette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(selected ? Color(hex: style.resolvedEyeHex) : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.94))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                panelTitle(L10n.Export.options)
                HStack(spacing: 10) {
                    vectorExportButton(title: L10n.Export.pdf, symbol: "doc.richtext") {
                        exportVector(as: .pdf)
                    }
                    vectorExportButton(title: L10n.Export.svg, symbol: "square.on.circle") {
                        exportVector(as: .svg)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.top, 2)
    }

    private func vectorExportButton(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isPremium ? symbol : "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.Palette.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(Theme.Palette.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }

    private var templatesGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(CodeTemplateCategory.allCases) { item in
                        let selected = templateCategory == item
                        Button {
                            withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
                                templateCategory = item
                            }
                        } label: {
                            Text(item.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(selected ? Theme.Palette.primary : Theme.Palette.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .overlay(
                                    Capsule().strokeBorder(selected ? Theme.Palette.primary : Color.primary.opacity(0.14), lineWidth: selected ? 1.5 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
            }

            LazyVGrid(columns: gridColumns(4, spacing: 10), spacing: 12) {
                if templateCategory == .all {
                    thumbTile(
                        key: "tpl.none",
                        title: L10n.Templates.none,
                        backdrop: Color(hex: style.backgroundHex),
                        isSelected: style.templateID == nil,
                        isLocked: false
                    ) {
                        mutate { $0.templateID = nil }
                    }
                }
                ForEach(CodeTemplate.inCategory(templateCategory)) { template in
                    thumbTile(
                        key: "tpl.\(template.id)",
                        title: template.name,
                        backdrop: template.canvasColor,
                        isSelected: style.templateID == template.id,
                        isLocked: template.isPremium && !isPremium
                    ) {
                        mutate {
                            $0 = template.applying(to: $0)
                            $0.ambientCanvasHex = nil
                            $0.backgroundEmojis = []
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
        }
    }

    // MARK: - 颜色行与通用格子

    private static let eyeAccents: [UInt32] = [
        0x2449E6, 0x0A72B8, 0x1C7A4B, 0xC8441F, 0xA3214A, 0x5B3FE0, 0xE1306C, 0xA36808
    ]

    private func colorRow(
        title: String,
        swatches: [UInt32],
        selected: UInt32,
        custom: Binding<Color>,
        onPick: @escaping (UInt32) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            panelTitle(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(swatches, id: \.self) { hex in
                        colorSwatch(hex: hex, isSelected: selected == hex) { onPick(hex) }
                    }
                    ColorPicker("", selection: custom, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 36, height: 36)
                }
                .padding(.vertical, 3)
            }
            .scrollClipDisabled()
        }
    }

    private var eyeColorRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            panelTitle(L10n.Create.colorEyes)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    let matches = style.eyeHex == nil
                    Button {
                        mutate {
                            $0.eyeHex = nil
                            $0.eyeBallHex = nil
                        }
                    } label: {
                        Text(L10n.Create.colorMatch)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(matches ? Theme.Palette.primary : Theme.Palette.textSecondary)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(matches ? Theme.Palette.primary : Color.primary.opacity(0.14), lineWidth: matches ? 2 : 1)
                            )
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.92))

                    ForEach(Self.eyeAccents, id: \.self) { hex in
                        colorSwatch(hex: hex, isSelected: style.eyeHex == hex) {
                            mutate {
                                $0.eyeHex = hex
                                $0.eyeBallHex = $0.foregroundHex
                            }
                        }
                    }
                }
                .padding(.vertical, 3)
            }
            .scrollClipDisabled()
        }
    }

    private func colorSwatch(hex: UInt32, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard !isSelected else { return }
            action()
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
                .padding(4)
                .overlay(
                    Circle()
                        .strokeBorder(Theme.Palette.primary, lineWidth: 2)
                        .scaleEffect(isSelected ? 1 : 0.7)
                        .opacity(isSelected ? 1 : 0)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
    }

    private func shuffleAttributeTile(action: @escaping () -> Void) -> some View {
        Button {
            shufflePulse += 1
            action()
        } label: {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        Image(systemName: "shuffle")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Theme.Palette.primary)
                    }

                tileCaption(L10n.Create.shuffle, isLocked: false, isSelected: false, compact: true)
            }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
    }

    private func thumbTile(
        key: String,
        title: String,
        backdrop: Color,
        isSelected: Bool,
        isLocked: Bool,
        zoomed: Bool = false,
        compact: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let radius: CGFloat = compact ? 12 : 14
        return Button(action: action) {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(backdrop)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let thumb = thumbs[key] {
                            Image(uiImage: thumb)
                                .resizable()
                                .interpolation(.medium)
                                .scaledToFit()
                                .padding(zoomed ? 0 : 4)
                                .transition(.opacity)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Theme.Palette.textSecondary)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(isSelected ? Theme.Palette.primary : Color.primary.opacity(0.1), lineWidth: isSelected ? 2.5 : 1)
                    )

                tileCaption(title, isLocked: isLocked, isSelected: isSelected, compact: compact)
            }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func tileCaption(_ title: String, isLocked: Bool, isSelected: Bool, compact: Bool = false) -> some View {
        HStack(spacing: 2.5) {
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: compact ? 8 : 8.5, weight: .bold))
            }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.system(size: compact ? 10.5 : 11.5, weight: isSelected ? .semibold : .medium))
        .foregroundStyle(isSelected ? Theme.Palette.primary : Theme.Palette.textSecondary)
    }

    private func panelTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Theme.Palette.textSecondary)
    }

    private func gridColumns(_ count: Int, spacing: CGFloat = 12) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)
    }

    // MARK: - 原地编辑内容弹窗

    private var quickEditSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField(L10n.Create.textPlaceholder, text: $draftEditText, axis: kind.isOneDimensional ? .horizontal : .vertical)
                    .font(.body)
                    .padding(14)
                    .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.Palette.border, lineWidth: 1)
                    )
                    .lineLimit(kind.isOneDimensional ? 1...1 : 3...6)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.pageMargin)
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle(L10n.Create.editContent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel) { isEditingContent = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) {
                        let cleaned = draftEditText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty,
                           cleaned.utf8.count <= QRGeneratorService.maxByteCount,
                           (try? BarcodeImageGenerator.render(value: cleaned, kind: kind)) != nil {
                            livePayload = cleaned
                            isEditingContent = false
                        } else {
                            message = L10n.Create.errorFailed
                            isEditingContent = false
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(240)])
    }

    // MARK: - 交互逻辑

    private func triggerMagicShuffle() {
        guard kind == .qr else { return }
        shuffleCount += 1
        shufflePulse += 1
        let allowPremium = isPremium || shuffleCount >= 2
        mutate {
            $0 = QRCodeStyle.randomHarmonic(preferPremium: allowPremium, preserving: $0)
        }
    }

    private func mutate(coalescing key: String? = nil, _ change: (inout QRCodeStyle) -> Void) {
        var next = design.style
        change(&next)
        guard next != design.style else { return }
        if key == nil || key != coalesceKey {
            undoStack.append(design.style)
            if undoStack.count > 30 { undoStack.removeFirst() }
        }
        coalesceKey = key
        withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
            design.style = next
        }
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        coalesceKey = nil
        withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
            design.style = previous
        }
    }

    private func setForeground(_ hex: UInt32, on style: inout QRCodeStyle) {
        let old = style.foregroundHex
        style.foregroundHex = hex
        if style.eyeHex == old { style.eyeHex = nil }
        if style.eyeBallHex == old { style.eyeBallHex = style.eyeHex == nil ? nil : hex }
    }

    private static func hex(of color: Color) -> UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        _ = UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func channel(_ value: CGFloat) -> UInt32 {
            UInt32(max(0, min(255, (value * 255).rounded())))
        }
        return channel(red) << 16 | channel(green) << 8 | channel(blue)
    }

    private func pickLogo(_ option: LogoSource) {
        if option == .custom, design.customLogo == nil {
            showingPicker = true
            return
        }
        mutate {
            $0.logoSource = option
            if option == .emoji, $0.centerEmoji == nil {
                $0.centerEmoji = $0.wallpaper?.defaultCenterEmoji ?? "✨"
            }
        }
    }

    private func loadPicked(_ item: PhotosPickerItem) {
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            await MainActor.run {
                pickerItem = nil
                guard let data, let picked = UIImage(data: data) else {
                    message = L10n.Create.errorFailed
                    return
                }
                design.customLogo = picked.scaledDown(to: 512)
                design.logoVersion += 1
                mutate { $0.logoSource = .custom }
            }
        }
    }

    private func removeCustomLogo() {
        design.customLogo = nil
        design.logoVersion += 1
        mutate { $0.logoSource = brandLogoAvailable ? .brand : .none }
    }

    // MARK: - 渲染与缩略图

    private func renderStage(animated: Bool) {
        do {
            let includeOuter = (style.template != nil)
            let rendered = try BarcodeImageGenerator.render(
                value: livePayload,
                kind: kind,
                style: style,
                logo: resolveLogo(for: style),
                includeOuterCanvas: includeOuter
            )
            revealsNextImage = animated && !reduceMotion
            if animated {
                withAnimation(revealsNextImage ? revealAnimation : Theme.Motion.fade) {
                    stageImage = rendered
                    imageVersion += 1
                }
            } else {
                stageImage = rendered
                imageVersion += 1
            }
            message = nil
        } catch let error as BarcodeGenerationError {
            message = error.errorDescription
        } catch {
            message = L10n.Create.errorFailed
        }
    }

    private func renderExportImage() -> UIImage? {
        // 出底板只有三种情况：用户自己挑了氛围主题（壁纸 / 颜色球 / 自定义表情）、
        // 用了经典几何模板，或者选了卡片边框（边框是靠 `composeStyledCard` 画的，
        // 走干净底这条分支就没有框了）。默认那层装饰表情不参与——见 `exportsAmbientPoster`。
        let wantsCanvas = style.exportsAmbientPoster
            || style.template != nil
            || style.resolvedBorder != .none
        let rendered = try? BarcodeImageGenerator.render(
            value: livePayload,
            kind: kind,
            style: style,
            logo: resolveLogo(for: style),
            includeOuterCanvas: wantsCanvas
        )
        guard let rendered else { return nil }
        // 交付前先自己扫一遍：扫得出来就直接给，扫不出来退回干净底重出一版。
        // 用户要的是「一张能用的码」，不是「一张好看的图」。
        if BarcodeVerifier.decodes(rendered, value: livePayload, kind: kind) {
            return rendered
        }
        #if DEBUG
        NSLog("EXPORT self-check failed -> falling back to clean card")
        #endif
        return (try? BarcodeImageGenerator.render(
            value: livePayload,
            kind: kind,
            style: style,
            logo: resolveLogo(for: style),
            includeOuterCanvas: false
        )) ?? rendered
    }

    private func resolveLogo(for style: QRCodeStyle) -> UIImage? {
        switch style.logoSource {
        case .none, .emoji:
            return nil
        case .custom:
            return design.customLogo
        case .brand:
            guard case .type(let type) = mode else { return nil }
            if let cachedBrandLogo { return cachedBrandLogo }
            let rendered = BrandMarkRenderer.logo(for: type, side: 84, color: .black)
            cachedBrandLogo = rendered
            return rendered
        }
    }

    private func thumbnailJobs() -> [StudioThumbJob] {
        guard let sheet = activeSheet, sheet == .styles else { return [] }
        let base = style
        let version = design.logoVersion
        let dotCrop = CGRect(x: 0.58, y: 0.58, width: 0.38, height: 0.38)
        let eyeCrop = CGRect(x: 0.04, y: 0.04, width: 0.36, height: 0.36)

        switch styleSubTab {
        case .saved:
            return QRStylePreset.all.map {
                StudioThumbJob(key: "preset.\($0.id)", style: $0.applying(to: base), logoVersion: version)
            }
        case .dots:
            return DotShape.allCases.map { shape in
                var next = base
                next.templateID = nil
                next.wallpaperID = nil
                next.ambientCanvasHex = nil
                next.backgroundEmojis = []
                next.borderStyle = .none
                next.dotShape = shape
                return StudioThumbJob(key: "dot.\(shape.rawValue)", style: next, crop: dotCrop, logoVersion: version)
            }
        case .eyes:
            let frames = EyeShape.allCases.map { eye -> StudioThumbJob in
                var next = base
                next.templateID = nil
                next.wallpaperID = nil
                next.ambientCanvasHex = nil
                next.backgroundEmojis = []
                next.borderStyle = .none
                next.eyeShape = eye
                return StudioThumbJob(key: "eye.\(eye.rawValue)", style: next, crop: eyeCrop, logoVersion: version)
            }
            let balls = EyeShape.allCases.map { eye -> StudioThumbJob in
                var next = base
                next.templateID = nil
                next.wallpaperID = nil
                next.ambientCanvasHex = nil
                next.backgroundEmojis = []
                next.borderStyle = .none
                next.eyeBallShape = eye
                return StudioThumbJob(key: "ball.\(eye.rawValue)", style: next, crop: eyeCrop, logoVersion: version)
            }
            return frames + balls
        case .templates:
            var plain = base
            plain.templateID = nil
            plain.wallpaperID = nil
            plain.ambientCanvasHex = nil
            plain.backgroundEmojis = []
            plain.borderStyle = .none
            return [StudioThumbJob(key: "tpl.none", style: plain, logoVersion: version)]
                + CodeTemplate.all.map {
                    var t = $0.applying(to: base)
                    t.ambientCanvasHex = nil
                    t.backgroundEmojis = []
                    return StudioThumbJob(key: "tpl.\($0.id)", style: t, logoVersion: version)
                }
        case .card:
            return []
        }
    }

    private func scheduleThumbnails() {
        guard kind == .qr else { return }
        let jobs = thumbnailJobs().filter { thumbSignatures[$0.key] != $0.signature }
        guard !jobs.isEmpty else { return }
        thumbTask?.cancel()
        let logo = resolveLogo(for: style)
        let value = livePayload
        thumbTask = Task { @MainActor in
            for job in jobs {
                await Task.yield()
                guard !Task.isCancelled else { return }
                guard let full = try? BarcodeImageGenerator.render(
                    value: value,
                    kind: .qr,
                    style: job.style,
                    logo: logo,
                    scale: job.crop == nil ? 0.75 : 1.4,
                    includeOuterCanvas: job.style.template != nil
                ) else { continue }
                let piece = job.crop.map { cropStudioImage(full, to: $0) } ?? full
                withAnimation(Theme.Motion.fade) {
                    thumbs[job.key] = piece
                }
                thumbSignatures[job.key] = job.signature
            }
        }
    }

    // MARK: - PRO 转化拦截

    private func requiresUnlock(feature: String = "create.style", forcePro: Bool = false) -> Bool {
        guard !isPremium && (isLocked || forcePro) else { return false }
        let preview = renderExportImage()?.scaledDown(to: 540) ?? stageImage
        PaywallTriggerManager.shared.triggerFeatureGate(feature, previewImage: preview)
        return true
    }

    // MARK: - 保存 / 分享 / 复制 / 矢量导出 / 打印

    private func shareExportedImage() {
        guard !requiresUnlock(), let exported = renderExportImage() else { return }
        saveToHistory()
        presentStudioActivitySheet([exported])
    }

    private func copyImageToClipboard() {
        guard !requiresUnlock(), let exported = renderExportImage() else { return }
        UIPasteboard.general.image = exported
        saveToHistory()
        celebrateSave(L10n.Create.copiedImage)
    }

    private func saveToPhotos() {
        guard !requiresUnlock(), let exported = renderExportImage() else { return }
        PhotoLibrary.save(exported) { success in
            if success {
                saveToHistory()
                celebrateSave(L10n.Create.saved)
            } else {
                message = L10n.Create.saveFailed
            }
        }
    }

    private enum VectorKind { case pdf, svg }

    private func exportVector(as format: VectorKind) {
        guard !requiresUnlock(feature: "create.vector.\(format)", forcePro: true) else { return }
        do {
            let url: URL
            switch format {
            case .pdf:
                url = try BarcodeVectorExporter.exportPDF(
                    value: livePayload,
                    style: style,
                    logo: resolveLogo(for: style),
                    label: input.note.isEmpty ? nil : input.note
                )
            case .svg:
                let svg = try BarcodeVectorExporter.exportSVG(value: livePayload, style: style)
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("LeitorQR_\(Int(Date().timeIntervalSince1970)).svg")
                try svg.write(to: tmp, atomically: true, encoding: .utf8)
                url = tmp
            }
            saveToHistory()
            presentStudioActivitySheet([url])
        } catch {
            message = L10n.Create.errorFailed
        }
    }

    private func preparePrint() {
        guard !requiresUnlock() else { return }
        do {
            let item = BarcodePrintService.PrintItem(
                value: livePayload,
                style: style,
                caption: input.note.isEmpty ? livePayload : input.note
            )
            let data = try BarcodePrintService.renderPDF(
                items: [item],
                layout: .a4Single,
                showCaption: true
            )
            saveToHistory()
            printPDF = data
        } catch {
            message = L10n.Create.errorFailed
        }
    }

    private func saveToHistory() {
        if requiresUnlock() { return }
        if let record = design.savedRecord, record.rawValue == livePayload,
           record.barcodeFormat == kind.barcodeFormat {
            HistoryStore.updateNote(input.note, on: record, in: modelContext)
            HistoryStore.updateStyle(style, logo: resolveLogo(for: style), on: record, in: modelContext)
            return
        }
        guard let record = HistoryStore.saveGenerated(
            value: livePayload,
            kind: kind,
            note: input.note,
            style: style,
            logo: resolveLogo(for: style),
            in: modelContext,
            isPremium: isPremium
        ) else {
            message = L10n.Create.saveFailed
            return
        }
        design.savedRecord = record
        PaywallTriggerManager.shared.recordGenerateSuccess(isPremium: isPremium)
    }

    // MARK: - 全屏出示 & 提示

    @ViewBuilder
    private var showcase: some View {
        if let stageImage {
            if #available(iOS 18.0, *) {
                StudioQRShowcaseView(
                    image: stageImage,
                    style: style,
                    kind: kind,
                    caption: livePayload
                )
                .navigationTransition(.zoom(sourceID: "studio.code", in: codeNamespace))
            } else {
                StudioQRShowcaseView(
                    image: stageImage,
                    style: style,
                    kind: kind,
                    caption: livePayload
                )
            }
        }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let toastMessage {
            FeedbackToast(systemImage: "checkmark.circle.fill", message: toastMessage)
                .padding(.top, 56)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func celebrateSave(_ text: String) {
        toastTask?.cancel()
        withAnimation(Theme.Motion.success) {
            savedPulse = true
            toastMessage = text
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) {
                savedPulse = false
                toastMessage = nil
            }
        }
    }
}

// MARK: - 圆形揭开过渡动画

private struct StudioCircularRevealModifier: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask {
                GeometryReader { proxy in
                    let diameter = hypot(proxy.size.width, proxy.size.height) * progress
                    Circle()
                        .frame(width: diameter, height: diameter)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                }
            }
            .scaleEffect(0.94 + 0.06 * progress)
    }
}

private extension AnyTransition {
    static var studioReveal: AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: StudioCircularRevealModifier(progress: 0.001),
                identity: StudioCircularRevealModifier(progress: 1)
            ),
            removal: .opacity.animation(.easeOut(duration: 0.28).delay(0.22))
        )
    }
}

// MARK: - 全屏出示（工作室与历史详情共用）

struct StudioQRShowcaseView: View {
    let image: UIImage
    let style: QRCodeStyle
    let kind: BarcodeKind
    let caption: String

    @Environment(\.dismiss) private var dismiss
    @State private var originalBrightness: CGFloat?

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            Spacer(minLength: 0)

            let isTemplate = kind == .qr && style.template != nil
            let corner = kind == .qr ? style.resolvedCardCorner.previewRadius : 20
            ZStack {
                if !isTemplate {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(kind == .qr ? style.background : Color(hex: style.backgroundHex))
                }
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(isTemplate ? 0 : 18)
            }
            .aspectRatio(kind.isOneDimensional ? 2 : 1, contentMode: .fit)
            .frame(maxWidth: 340)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .shadow(color: .black.opacity(0.24), radius: 28, y: 14)
            .padding(.horizontal, Theme.Spacing.l)

            Text(verbatim: caption.replacingOccurrences(of: "\n", with: " "))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(style.isAmbientDark ? .white : Theme.Palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    (style.isAmbientDark ? Color.black.opacity(0.35) : Color.white.opacity(0.75)),
                    in: Capsule()
                )
                .padding(.horizontal, Theme.Spacing.xl)

            Spacer(minLength: 0)

            Text(L10n.Create.showcaseHint)
                .font(.footnote.weight(.medium))
                .foregroundStyle(style.isAmbientDark ? .white : Theme.Palette.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    (style.isAmbientDark ? Color.black.opacity(0.35) : Color.white.opacity(0.75)),
                    in: Capsule()
                )
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if kind == .qr {
                QRWallpaperCanvasView(style: style, decorEmojis: QRColorOrb.defaultAmbientEmojis)
            } else {
                Color(hex: style.backgroundHex).ignoresSafeArea()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .statusBarHidden()
        .sensoryFeedback(.impact(weight: .light), trigger: originalBrightness != nil)
        .onAppear(perform: boostBrightness)
        .onDisappear(perform: restoreBrightness)
    }

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .screen
    }

    private func boostBrightness() {
        guard let screen, originalBrightness == nil else { return }
        originalBrightness = screen.brightness
        screen.brightness = 1
    }

    private func restoreBrightness() {
        guard let screen, let originalBrightness else { return }
        screen.brightness = originalBrightness
        self.originalBrightness = nil
    }
}

// MARK: - 打印包装

private struct StudioPrintPayload: Identifiable {
    let id = UUID()
    let data: Data
}

private struct StudioAirPrintView: UIViewControllerRepresentable {
    let data: Data
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        DispatchQueue.main.async {
            let controller = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .general
            info.jobName = "Leitor QR"
            controller.printInfo = info
            controller.printingItem = data
            controller.present(animated: true) { _, _, _ in
                onFinish()
            }
        }
        return host
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
