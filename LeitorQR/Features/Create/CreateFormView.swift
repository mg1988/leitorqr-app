import Photos
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// 创建表单（11-27 第五版）：两步。
///
/// ```
///  第 1 步「填写内容」 CreateFormView        第 2 步「设计样式」 CreateStudioView
///  ┌──────────────────────┐              ┌──────────────────────┐
///  │ 〈  填写内容 ▬▬   [生成] │              │ 〈  设计样式 ▬▬    [↶] │  ↶ = 撤销
///  │ [图标] 大标题 / 说明     │    生成 →     │       [  QR  ]        │  轻点全屏出示
///  │ 输入框…                │              │   内容摘要 / PRO 提示    │
///  │ 备注                   │              ╭──────────────────────╮
///  │                        │              │ 精选 码点 码眼 颜色 图标 模板 │  左右滑也能切
///  │                        │              │ 选项网格（实时缩略图）      │  点一下立刻生效
///  └──────────────────────┘              │ ═ 保存 ═   ═ 分享 ═      │
///                                        ╰──────────────────────╯
/// ```
/// - 样式放在 `CreateDesignModel`（ObservableObject）里，两步共用：返回改内容再进来，样式还在。
///   第 2 步**不能**直接读第 1 步的 @State：navigationDestination 推出来的页面不会随之刷新，
///   11-27「切换样式预览不生效」就是这个原因。
/// - 没有「应用」按钮、没有二级面板：每个选项点下去预览立刻换（圆形揭开），不满意点右上角撤销。
/// - 选项缩略图用用户自己的内容在后台渲染，只重画变了的那几张。
/// - PRO 样式可以随便试，只在保存 / 分享时弹付费墙。

/// 两步共用的样式状态。
final class CreateDesignModel: ObservableObject {
    @Published var style: QRCodeStyle
    /// 用户自己导入的中心图标（方形照片，渲染时按圆角方块裁剪）。
    @Published var customLogo: UIImage?
    /// 换图时自增：`UIImage` 判等不可靠，靠这个计数器驱动重画。
    @Published var logoVersion = 0
    /// 本次表单已经写进历史的那条记录。再点分享 / 保存时更新它，而不是又插一条。
    var savedRecord: ScanRecord?

    init(style: QRCodeStyle) {
        self.style = style
    }
}

/// 推入第 2 步时带过去的内容（推入那一刻就定下来，第 2 步里不会变）。
struct CreateStudioInput: Hashable, Identifiable {
    let payload: String
    let kind: BarcodeKind
    let note: String

    var id: String { "\(kind.rawValue)|\(payload)" }
}

// MARK: - 第 1 步：填写内容

struct CreateFormView: View {

    let mode: CreateMode

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var design: CreateDesignModel

    @State private var draft = CreateDraft()
    @State private var kind: BarcodeKind
    @State private var message: String?
    /// 表单备注，保存到历史时一起落盘。
    @State private var note = ""
    @State private var didApplyDebug = false
    @State private var didDebugRoute = false
    @FocusState private var focusedField: String?
    @State private var studioInput: CreateStudioInput?
    /// 各区块的入场（只播一次）。
    @State private var appeared = false
    /// 内容不完整时点「生成」：按钮左右抖一下。
    @State private var shakeCount: CGFloat = 0
    /// 点过一次「生成」之后才实时显示校验错误：边打字边报「网址无效」很烦。
    @State private var hasAttempted = false
    /// Qewie 风格实时迷你预览图：边输入边显影，轻点即可直接进入工作室精调。
    @State private var livePreviewImage: UIImage?
    @State private var livePreviewTask: Task<Void, Never>?

    init(mode: CreateMode) {
        self.mode = mode
        _kind = State(initialValue: mode.fixedKind ?? .qr)
        // 从首页品牌 / 类型入口进来：默认圆形品牌徽章 + 大圆角白卡（Telegram 风格起手式）。
        var initial = QRCodeStyle()
        initial.cardCornerStyle = .extraRound
        initial.badgeShape = .circle
        if case .type(let type) = mode {
            initial.logoSource = .brand
            initial.logoTileHex = type.brandHex
        }
        // 注意：**不要**在这里往 `initial.backgroundEmojis` 塞默认表情。
        // 那层氛围装饰只活在工作室画布上（见 `QRWallpaperCanvasView.decorEmojis`）：
        // 一旦写进样式，每条记录都会被当成「氛围海报」，历史缩略图全变成同一张海报底，
        // 导出图也会被塞进一张四边留白 46% 的海报里 —— 码只占一半宽，转手就扫不出来。
        _design = StateObject(wrappedValue: CreateDesignModel(style: initial))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                inputHeader
                    .modifier(Entrance(isVisible: appeared, order: 0, reduceMotion: reduceMotion))

                VStack(alignment: .leading, spacing: 18) {
                    fields
                    noteField
                }
                .modifier(Entrance(isVisible: appeared, order: 1, reduceMotion: reduceMotion))

                if let message {
                    errorBanner(message)
                        .transition(.lift)
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.xl)
            .animation(Theme.Motion.smooth, value: message)
        }
        .background(CreateScreenBackground())
        // 键盘上方的「完成」：多行输入（文本、短信内容、备注）回车是换行，
        // 电话 / 数字键盘根本没有回车键——这两种情况都只能靠它一键收起。
        // 用 safeAreaInset 而不是 ToolbarItemGroup(placement: .keyboard)：后者在 iOS 26 上
        // 键盘没完全起来时会浮在屏幕底部。键盘弹出时底部安全区包含键盘，这条就正好贴在键盘上沿。
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if focusedField != nil {
                keyboardAccessory
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: focusedField != nil)
        // 导航栏不放「收起键盘」按钮（11-27：右上角只留「生成」）。收键盘：点空白处 / 下拉滚动 / 回车（回车直接生成）。
        .dismissKeyboardOnTap()
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { CreateStepIndicator(step: 1, isComplete: true) }
            ToolbarItem(placement: .topBarTrailing) { generateButton }
        }
        .toolbar(.hidden, for: .tabBar)
        .scrollDismissesKeyboard(.interactively)
        .onSubmit(goToStudio)
        .onChange(of: draftKey) { _, _ in
            if hasAttempted { _ = validate() }
            scheduleLivePreview()
        }
        .onDisappear { livePreviewTask?.cancel() }
        .sensoryFeedback(.error, trigger: shakeCount)
        .navigationDestination(item: $studioInput) { input in
            CreateStudioView(mode: mode, input: input, design: design) {
                studioInput = nil
            }
            .secondaryPageChrome()
        }
        .onAppear {
            if !appeared { appeared = true }
            applyDebugPrefill()
            #if DEBUG
            if !didDebugRoute {
                didDebugRoute = true
                if DebugLaunchOptions.styleSheet || DebugLaunchOptions.autosaveHistory {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { goToStudio() }
                }
                if DebugLaunchOptions.autofocus {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { focusedField = "primary" }
                }
            }
            #endif
        }
    }

    /// 导航栏右上角的「生成」。永远是实心可点的强调色（不变灰）：
    /// 内容不完整时点它 → 按钮左右抖一下 + 错误触感 + 页面里出提示，不进第二步。
    private var generateButton: some View {
        Button(action: goToStudio) {
            Text(L10n.Create.generate)
                .font(.body.weight(.semibold))
        }
        .modifier(NavProminentStyle())
        .modifier(ShakeEffect(animatableData: shakeCount))
        .accessibilityLabel(L10n.Create.generate)
    }

    /// 贴在键盘上沿右侧的玻璃胶囊「完成」。只在有输入框聚焦时出现。
    private var keyboardAccessory: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                focusedField = nil
            } label: {
                Label(L10n.Common.done, systemImage: "keyboard.chevron.compact.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MonochromePalette.primaryText(colorScheme))
                    .labelStyle(.titleAndIcon)
            }
            .modifier(SmallGlassCapsuleStyle())
            .accessibilityLabel(L10n.Common.done)
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.vertical, 8)
    }

    private func goToStudio() {
        hasAttempted = true
        guard let payload = validate() else {
            withAnimation(.linear(duration: 0.42)) { shakeCount += 1 }
            return
        }
        focusedField = nil
        studioInput = CreateStudioInput(payload: payload, kind: kind, note: note)
    }

    /// 校验内容并返回要编码的字符串；不合格时把原因写进 `message`。
    /// 码制自身的规则（EAN 位数、校验位…）只有真画一次才知道，所以最后试渲染一张素码。
    private func validate() -> String? {
        do {
            guard let payload = try mode.payload(from: draft) else {
                message = L10n.Create.errorEmpty
                return nil
            }
            guard payload.utf8.count <= QRGeneratorService.maxByteCount else {
                message = L10n.Create.errorTooLong
                return nil
            }
            _ = try BarcodeImageGenerator.render(value: payload, kind: kind)
            message = nil
            return payload
        } catch let error as CreateBuildError {
            message = error.errorDescription
        } catch let error as BarcodeGenerationError {
            message = error.errorDescription
        } catch {
            message = L10n.Create.errorFailed
        }
        return nil
    }

    // MARK: - 头部 Hero 面板（实时二维码 + 类型说明）

    /// 第一步头部：深色品牌面板。左边类型图标 + 大标题 + 说明，右边是边输边显影的
    /// 二维码牌——轻点它直接进工作室精调。
    ///
    /// 参考 Kit 的 `QRGeneratorSheetView`：它把「大二维码预览」放在页面最上方当主角，
    /// 而不是缩在角落。这里和创建首页的 Hero 用同一套深色面板 + 流光边框语言，
    /// 从首页点进来不会觉得换了个 App。
    private var inputHeader: some View {
        ZStack {
            // 拉丝黑曜石钛金属底面
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.11, blue: 0.13),
                            Color(red: 0.045, green: 0.045, blue: 0.055),
                            Color(red: 0.075, green: 0.075, blue: 0.09)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 银白金属斜向光晕（无蓝色）
            RadialGradient(
                colors: [Color.white.opacity(0.14), .clear],
                center: UnitPoint(x: 0.85, y: 0.18),
                startRadius: 8,
                endRadius: 190
            )
            .allowsHitTesting(false)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
                            )

                        heroIcon
                            .foregroundStyle(.white)
                            .scaleEffect(1.08)
                    }
                    .frame(width: 40, height: 40)

                    Text(mode.title)
                        .font(.system(size: 23, weight: .semibold, design: .serif))
                        .tracking(0.2)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(modeSubtitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.64))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                qrPlate
            }
            .padding(18)
        }
        .frame(minHeight: 178)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.08), Color.white.opacity(0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        }
        .overlay {
            // 银白流光边框，呼应引导页与付费墙的金属光泽语言
            FlowingGlowBorder(
                cornerRadius: 26,
                lineWidth: 1.6,
                speed: 0.09,
                intensity: 0.62,
                tint: Color(white: 0.72),
                sheen: Color.white
            )
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .shadow(color: Color.black.opacity(0.28), radius: 20, y: 10)
    }

    /// 面板右侧的二维码牌：内容一变就重画，还什么都没填时显示虚线占位。
    private var qrPlate: some View {
        Button(action: goToStudio) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.Palette.surface)

                if let livePreviewImage {
                    Image(uiImage: livePreviewImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: kind.isOneDimensional ? 88 : 76, height: 76)
                        .padding(5)
                        // 用用户当前选中的背景色托底：深色底模板的码放在纯白牌上会脱框。
                        .background(
                            Color(hex: design.style.backgroundHex),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(
                            Theme.Palette.border,
                            style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                        )
                        .overlay {
                            heroIcon
                                .foregroundStyle(Theme.Palette.textSecondary.opacity(0.5))
                                .scaleEffect(1.15)
                        }
                        .padding(9)
                }
            }
            .frame(width: 106, height: 106)
            .overlay(alignment: .bottomTrailing) {
                if livePreviewImage != nil {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 24, height: 24)
                        .background(Theme.Palette.surface, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.Palette.border, lineWidth: 1))
                        .offset(x: 6, y: 6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            // 牌子永远是浅色：深色模式下也固定用浅色令牌，二维码才看得清。
            .environment(\.colorScheme, .light)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
        .animation(
            Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion),
            value: livePreviewImage != nil
        )
        .accessibilityLabel(L10n.Create.generate)
    }

    /// 边打字边防抖渲染迷你预览（Qewie 零延迟反馈体验）。
    private func scheduleLivePreview() {
        livePreviewTask?.cancel()
        livePreviewTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            guard let payload = try? mode.payload(from: draft),
                  payload.utf8.count <= QRGeneratorService.maxByteCount else {
                withAnimation(Theme.Motion.fade) { livePreviewImage = nil }
                return
            }
            let logo: UIImage?
            if case .type(let type) = mode, design.style.logoSource == .brand {
                logo = BrandMarkRenderer.logo(for: type, side: 64, color: .black)
            } else {
                logo = nil
            }
            if let rendered = try? BarcodeImageGenerator.render(
                value: payload,
                kind: kind,
                style: design.style,
                logo: logo,
                scale: 0.75,
                includeOuterCanvas: false
            ) {
                withAnimation(Theme.Motion.snappy) {
                    livePreviewImage = rendered
                }
            } else {
                withAnimation(Theme.Motion.fade) { livePreviewImage = nil }
            }
        }
    }

    @ViewBuilder
    private var heroIcon: some View {
        switch mode {
        case .type(let type):
            BrandMark(type: type, size: 24)
        case .barcode(let kind):
            BarcodeMark(kind: kind, size: 24)
        case .custom:
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 20, weight: .bold))
        }
    }

    private var modeSubtitle: String {
        switch mode {
        case .type(let type):
            if type.isSocial {
                return L10n.Create.subtitleSocial
            } else if type == .wifi {
                return L10n.Create.subtitleWiFi
            } else if type == .contact {
                return L10n.Create.subtitleContact
            } else {
                return L10n.Create.subtitleGeneric
            }
        case .barcode:
            return L10n.Create.subtitleBarcode
        case .custom:
            return L10n.Create.subtitleCustom
        }
    }

    // MARK: - 字段区

    @ViewBuilder
    private var fields: some View {
        switch mode {
        case .type(let type):
            // 每个字段自己是一块输入框，不再外包一张大卡片。
            VStack(alignment: .leading, spacing: 18) {
                typeFields(type)
            }

        case .barcode, .custom:
            VStack(alignment: .leading, spacing: 18) {
                if mode.canChooseFormat {
                    formatPicker

                    // 只有"自选码制"才需要比一比各码制的字符集限制；
                    // 已经进了 EAN-13 页面还念叨"条码不接受链接"是废话。
                    if kind.isOneDimensional {
                        Text(L10n.Create.formatFooter)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                field(L10n.Create.textLabel, key: "primary") {
                    rawField
                }
            }
        }
    }

    /// 自由输入：一维码只给一行（条码没有换行概念），二维给多行。
    private var rawField: some View {
        TextField(
            rawPlaceholder,
            text: $draft.primary,
            axis: kind.isOneDimensional ? .horizontal : .vertical
        )
        .font(Theme.Typography.body)
        .foregroundStyle(Theme.Palette.textPrimary)
        .lineLimit(kind.isOneDimensional ? 1...1 : 4...8)
        // 多行框空着的时候只有一行高，给个下限，否则整卡片看起来像没填东西。
        .frame(minHeight: kind.isOneDimensional ? 22 : 92, alignment: .topLeading)
        .keyboardType(kind.acceptsDigitsOnly ? .numberPad : .default)
        .textInputAutocapitalization(kind.isOneDimensional ? .characters : .sentences)
        .autocorrectionDisabled(kind.isOneDimensional)
    }

    @ViewBuilder
    private func typeFields(_ type: CreateType) -> some View {
        switch type {
        // 社交平台：只要把主页上的那串名字填进来，别的一概不问。
        case .instagram, .tiktok, .youtube, .facebook, .whatsapp,
             .telegram, .linkedin, .x, .wechat, .xiaohongshu,
             .threads, .reddit, .pinterest, .snapchat, .twitch, .spotify,
             .soundcloud, .messenger, .medium, .github,
             .behance, .dribbble, .vimeo, .tumblr:
            inputWell("primary") {
                BrandMark(type: type, size: 22)
                    .foregroundStyle(type.tint)
            } content: {
                // 把「instagram.com/」摊在输入框里：比加一行「用户名」标签更直观，
                // 用户一眼看到最终地址长什么样，也不会把 @ 或整条链接粘进来。
                HStack(spacing: 2) {
                    let prefix = type.handlePrefixDisplay
                    if !prefix.isEmpty {
                        Text(verbatim: prefix)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .fixedSize()
                    }

                    TextField(socialPlaceholder(type), text: $draft.primary)
                        .keyboardType(type == .whatsapp ? .phonePad : .default)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                }
            }

        case .website:
            field(L10n.Create.websiteLabel) {
                TextField(L10n.Create.websitePlaceholder, text: $draft.primary)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.URL)
            }

        case .text:
            field(L10n.Create.textLabel) {
                TextField(L10n.Create.textPlaceholder, text: $draft.primary, axis: .vertical)
                    .lineLimit(4...8)
            }
            characterCount

        case .email:
            field(L10n.Create.labelEmail) {
                TextField(L10n.Create.placeholderEmail, text: $draft.primary)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.emailAddress)
            }

        case .sms:
            field(L10n.Create.labelPhone) {
                TextField(L10n.Create.placeholderPhone, text: $draft.primary)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
            }
            field(L10n.Create.labelMessage) {
                TextField(L10n.Create.placeholderMessage, text: $draft.secondary, axis: .vertical)
                    .lineLimit(3...5)
            }

        case .phone:
            field(L10n.Create.labelPhone) {
                TextField(L10n.Create.placeholderPhone, text: $draft.primary)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
            }

        case .wifi:
            field(L10n.Create.labelSSID) {
                TextField(L10n.Create.placeholderSSID, text: $draft.primary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(L10n.Create.labelSecurity)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .padding(.leading, 4)

                Picker(L10n.Create.labelSecurity, selection: $draft.wifiSecurity) {
                    ForEach(WiFiSecurity.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            if draft.wifiSecurity != .none {
                field(L10n.Create.labelPassword) {
                    SecureField(L10n.Create.placeholderPassword, text: $draft.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            Toggle(isOn: $draft.wifiHidden) {
                Text(L10n.Create.labelHiddenNetwork)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
            }
            .tint(MonochromePalette.invertedBg(colorScheme))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
            )

        case .contact:
            field(L10n.Create.labelName) {
                TextField(L10n.Create.placeholderName, text: $draft.primary)
                    .textContentType(.name)
            }
            field(L10n.Create.labelPhone) {
                TextField(L10n.Create.placeholderPhone, text: $draft.secondary)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
            }
            field(L10n.Create.labelEmail) {
                TextField(L10n.Create.placeholderEmail, text: $draft.tertiary)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.emailAddress)
            }
            field(L10n.Create.labelOrganisation) {
                TextField(L10n.Create.placeholderOrganisation, text: $draft.quaternary)
            }

        case .location:
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                field(L10n.Create.labelLatitude) {
                    TextField(L10n.Create.placeholderLatitude, text: $draft.primary)
                        .keyboardType(.numbersAndPunctuation)
                }
                field(L10n.Create.labelLongitude) {
                    TextField(L10n.Create.placeholderLongitude, text: $draft.secondary)
                        .keyboardType(.numbersAndPunctuation)
                }
            }
            Text(L10n.Create.locationHint)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func socialPlaceholder(_ type: CreateType) -> String {
        switch type {
        case .whatsapp: return L10n.Create.placeholderPhone
        case .wechat: return L10n.Create.placeholderWeChat
        default: return L10n.Create.placeholderHandle
        }
    }

    private var rawPlaceholder: String {
        switch kind {
        case .ean13: return "5901234123457"
        case .ean8: return "96385074"
        case .code128: return "ABC-123456"
        case .code39: return "ABC-123"
        case .qr, .aztec, .pdf417: return L10n.Create.textPlaceholder
        }
    }

    private var characterCount: some View {
        // QR 容量按 UTF-8 字节算：中文 / emoji 一个字符 3–4 字节。
        Text(verbatim: "\(draft.primary.utf8.count) / \(QRGeneratorService.maxByteCount)")
            .font(Theme.Typography.caption)
            .foregroundStyle(
                draft.primary.utf8.count > QRGeneratorService.maxByteCount
                    ? Theme.Palette.error
                    : Theme.Palette.textSecondary
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func field<Content: View>(
        _ label: String,
        key: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(.leading, 4)

            inputWell(key ?? label, content: content)
        }
    }

    private func inputWell<Content: View>(
        _ key: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        inputWell(key, leading: { EmptyView() }, content: content)
    }

    /// 输入框：纯色底 + 细描边，聚焦时描边换成品牌蓝并浮起一点。没有渐变。
    private func inputWell<Leading: View, Content: View>(
        _ key: String,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isFocused = focusedField == key
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 12) {
            leading()
            content()
                .focused($focusedField, equals: key)
                .font(.body)
                .foregroundStyle(Theme.Palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(MonochromePalette.surface(colorScheme, active: colorScheme == .light), in: shape)
        .overlay(
            shape.strokeBorder(
                isFocused ? MonochromePalette.stroke(colorScheme, active: true) : MonochromePalette.stroke(colorScheme),
                lineWidth: isFocused ? 1.4 : 0.8
            )
        )
        .shadow(color: Color.black.opacity(isFocused ? (colorScheme == .dark ? 0.28 : 0.08) : 0), radius: 12, y: 5)
        .scaleEffect(isFocused && !reduceMotion ? 1.01 : 1)
        .animation(Theme.Motion.snappy, value: isFocused)
    }

    // MARK: - 码制（仅自定义）

    /// 七个码制自动换行。横向滚动必然把最后一个切成"EAN-1…"，用户看不出还有选项。
    private var formatPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(L10n.Create.formatTitle)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)

            WrapLayout(spacing: Theme.Spacing.xs, lineSpacing: Theme.Spacing.xs) {
                ForEach(BarcodeKind.allCases) { option in
                    formatChip(option)
                }
            }
        }
    }

    private func formatChip(_ option: BarcodeKind) -> some View {
        let isSelected = kind == option
        return Button {
            guard kind != option else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            kind = option
        } label: {
            Text(option.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? MonochromePalette.invertedFg(colorScheme) : MonochromePalette.primaryText(colorScheme))
                .padding(.horizontal, Theme.Spacing.s)
                .padding(.vertical, Theme.Spacing.xs)
                .background(
                    Capsule().fill(isSelected ? MonochromePalette.invertedBg(colorScheme) : MonochromePalette.surface(colorScheme))
                )
                .overlay(
                    Capsule().strokeBorder(isSelected ? MonochromePalette.invertedBg(colorScheme) : MonochromePalette.stroke(colorScheme), lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.16), value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - 备注 / 错误

    private var noteField: some View {
        field(L10n.Create.noteLabel) {
            TextField(L10n.Create.notePlaceholder, text: $note, axis: .vertical)
                .lineLimit(1...3)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xs) {
            WarningTriangleMark(size: 15)
                .foregroundStyle(Theme.Palette.error)
            Text(message)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.error)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.Palette.error.opacity(0.10),
            in: RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)
        )
    }

    // MARK: - 内容 key

    /// 所有字段拼成的一段 key，用来驱动实时重算（码制也算一位）。
    private var draftKey: String {
        [
            draft.primary,
            draft.secondary,
            draft.tertiary,
            draft.quaternary,
            draft.password,
            draft.wifiSecurity.rawValue,
            String(draft.wifiHidden),
            kind.rawValue
        ].joined(separator: "\u{1F}")
    }

    private func applyDebugPrefill() {
        #if DEBUG
        guard !didApplyDebug else { return }
        didApplyDebug = true
        if let value = DebugLaunchOptions.prefillGenerator {
            // 支持 "a|b" 一次填两个字段（定位、短信、联系人这类双输入表单截图要用）。
            let parts = value.components(separatedBy: "|")
            draft.primary = parts[0]
            if parts.count > 1 { draft.secondary = parts[1] }
            if parts.count > 2 { draft.tertiary = parts[2] }
            // Wi-Fi 的密码放在 `draft.password`（SecureField），不占 secondary。
            // 不补这一条，`CREATE_TYPE=wifi` 的表单永远校验不过，进不去第二步。
            if case .type(let contentType) = mode, contentType == .wifi, parts.count > 1 {
                draft.password = parts[1]
            }
        }
        if let raw = DebugLaunchOptions.barcodeKind, let preset = BarcodeKind(rawValue: raw) {
            kind = preset
        }
        if let raw = DebugLaunchOptions.stylePreset {
            // 形状|图标|前景|背景，只覆盖给出的部分。
            let parts = raw.components(separatedBy: "|")
            if parts.count > 0, let shape = DotShape(rawValue: parts[0]) { design.style.dotShape = shape }
            if parts.count > 1 {
                design.style.logoSource = parts[1] == "true" || parts[1] == "brand" ? .brand : .none
            }
            if parts.count > 2, let hex = UInt32(parts[2], radix: 16) { design.style.foregroundHex = hex }
            if parts.count > 3, let hex = UInt32(parts[3], radix: 16) { design.style.backgroundHex = hex }
        }
        if DebugLaunchOptions.customLogo {
            design.customLogo = DebugLogoImage.make()
            design.style.logoSource = .custom
            design.logoVersion += 1
        }
        if let raw = DebugLaunchOptions.templateID,
           let template = CodeTemplate.withID(raw) {
            // 放在最后：模板是一整套预设，会覆盖上面手动给的颜色/形状，
            // 但 logoSource（含刚塞进去的自定义图标）会保留。
            design.style = template.applying(to: design.style)
        }
        if let raw = DebugLaunchOptions.wallpaperID,
           let wallpaper = QRWallpaperTheme.withID(raw) {
            design.style = wallpaper.applying(to: design.style)
        }
        #endif
    }

}

// MARK: - 步骤指示

/// 导航栏中间：当前步骤名 + 两段进度条。
private struct CreateStepIndicator: View {
    let step: Int
    let isComplete: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 5) {
            Text(step == 1 ? L10n.Create.stepFill : L10n.Create.stepDesign)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(MonochromePalette.primaryText(colorScheme))

            HStack(spacing: 4) {
                ForEach(1...2, id: \.self) { index in
                    let filled = index < step || (index == step && isComplete)
                    ZStack(alignment: .leading) {
                        Capsule().fill(MonochromePalette.stroke(colorScheme))
                        Capsule()
                            .fill(MonochromePalette.primaryText(colorScheme))
                            .scaleEffect(x: filled ? 1 : 0.001, anchor: .leading)
                    }
                    .frame(width: 22, height: 3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step == 1 ? L10n.Create.stepFill : L10n.Create.stepDesign)
    }
}

// MARK: - 入场 / 抖动

private struct Entrance: ViewModifier {
    let isVisible: Bool
    let order: Int
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || reduceMotion ? 0 : 18)
            .animation(Theme.Motion.smooth.delay(Double(order) * 0.07), value: isVisible)
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(translationX: 7 * sin(animatableData * .pi * 6), y: 0)
        )
    }
}

// MARK: - 按钮样式

private struct SmallGlassCapsuleStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
        } else {
            content
                .padding(.horizontal, Theme.Spacing.s)
                .frame(height: 34)
                .glassSurface(.capsule, interactive: true)
                .buttonStyle(PressableButtonStyle())
        }
    }
}

private struct NavProminentStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
                .tint(MonochromePalette.invertedBg(colorScheme))
                .foregroundStyle(MonochromePalette.invertedFg(colorScheme))
        } else {
            content
                .foregroundStyle(MonochromePalette.primaryText(colorScheme))
        }
    }
}

#Preview("Tipo") {
    NavigationStack {
        CreateFormView(mode: .type(.instagram))
    }
    .environmentObject(SubscriptionManager())
    .modelContainer(for: ScanRecord.self, inMemory: true)
}

#Preview("Barras") {
    NavigationStack {
        CreateFormView(mode: .barcode(.ean13))
    }
    .environmentObject(SubscriptionManager())
    .modelContainer(for: ScanRecord.self, inMemory: true)
}
