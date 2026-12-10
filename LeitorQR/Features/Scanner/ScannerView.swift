import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// 扫描首页。打开即扫，权限、闪光灯、相册导入、变焦、异常状态全部在这一页收口。
///
/// 2026-11-27 第三版（第二版的整屏磨砂不是 iOS 26 液态玻璃，重做）：
/// - **画面全屏清晰**，玻璃只用在控件层：顶部两枚原生液态玻璃圆钮、提示胶囊、底部变焦胶囊。
///   iOS 26 走系统 `glassEffect`（不再叠黑色染色和手绘高光），框外只压一层很淡的黑。
/// - 顶部左手电、右相册；底部不放任何控件（变焦按钮已去掉，双指缩放仍可用）。扫描页不放 PRO 皇冠。
/// - 命中时取景框收拢、贴合到码的真实边框并转薄荷绿，同一拍触感；结果页弹出期间画面压暗，
///   关闭后取景框滑回原位。
/// - 没有激光扫描线、中心大对勾、全屏白闪；所有动画只播一次，支持「减弱动态效果」。
struct ScannerView: View {

    /// 只有当前被选中的 Tab 才允许占用摄像头；否则切换 Tab 后后台仍会采集。
    var isActive: Bool = true

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 扫描后自动处理：Wi-Fi 与网址独立开关，默认关闭。
    @AppStorage(ScanAutoActionSettings.wifiAutoConnectKey)
    private var wifiAutoConnect = ScanAutoActionSettings.wifiAutoConnectDefault
    @AppStorage(ScanAutoActionSettings.websiteAutoOpenKey)
    private var websiteAutoOpen = ScanAutoActionSettings.websiteAutoOpenDefault
    @AppStorage(ScanAutoActionSettings.linkAutoOpenKey)
    private var linkAutoOpen = ScanAutoActionSettings.linkAutoOpenDefault

    #if DEBUG
    /// `LEITORQR_AUTO_OPEN=1` 强制开启网址自动打开，验收跳过结果页直接开浏览器。
    private var effectiveWebsiteAutoOpen: Bool {
        DebugLaunchOptions.autoOpen ? true : websiteAutoOpen
    }
    private var effectiveWifiAutoConnect: Bool {
        DebugLaunchOptions.autoConnectWifi ? true : wifiAutoConnect
    }
    private var effectiveLinkAutoOpen: Bool {
        DebugLaunchOptions.autoOpen ? true : linkAutoOpen
    }
    #else
    private var effectiveWebsiteAutoOpen: Bool { websiteAutoOpen }
    private var effectiveWifiAutoConnect: Bool { wifiAutoConnect }
    private var effectiveLinkAutoOpen: Bool { linkAutoOpen }
    #endif

    @StateObject private var model = ScannerViewModel()
    /// 快捷指令「扫码连 Wi-Fi」的一次性状态。
    @ObservedObject private var shortcuts = ShortcutRouter.shared
    /// 快捷指令模式下连上之后，顶部提示一下连到了哪个网络。
    @State private var joinedSSID: String?
    @State private var joinedToastTask: Task<Void, Never>?
    @State private var pickedItem: PhotosPickerItem?
    @State private var focusPoint: CGPoint?
    @State private var focusTask: Task<Void, Never>?
    /// 相册导入是异步 Task，视图消失时必须取消，否则仍会弹结果页 / 写历史。
    @State private var importTask: Task<Void, Never>?
    /// 命中后的锁定态：四角贴合到码并转绿，结果页关闭后才解除。
    @State private var showSuccess = false
    /// 锁定目标（窗口坐标）。nil 时四角停在取景框自身位置。
    @State private var lockRect: CGRect?
    /// 取景框占位在窗口坐标里的位置，四角图层据此绘制。
    @State private var reticleFrame: CGRect = .zero
    /// 顶部控件条（手电 / 连续扫描 / 相册）的底边，窗口坐标。
    /// 传给相机预览层，让这条线以上的点击不触发对焦——见 `CameraPreviewView.controlsBottom`。
    @State private var controlsBottom: CGFloat = 0
    /// 手电按钮的窗口矩形，手电光锥的起点。
    @State private var torchAnchor: CGRect = .zero
    @State private var detectTask: Task<Void, Never>?
    /// 仅 Debug：`LEITORQR_SIMULATE_SCAN` 只注入一次。
    @State private var didSimulateScan = false
    /// 仅 Debug 假手电筒用：模拟器无闪光灯，需要本地状态才能验收开启态。
    @State private var fakeTorchOn: Bool = {
        #if DEBUG
        return DebugLaunchOptions.fakeTorchStartsOn
        #else
        return false
        #endif
    }()

    /// 连续批量扫描模式
    @AppStorage("scanner.isBatchMode") private var isBatchMode = false
    @State private var batchItems: [BatchScanEntry] = []
    @State private var showBatchReview = false
    @State private var batchToast: String?
    @State private var batchToastTask: Task<Void, Never>?

    /// 批次里的总次数（合并后的行数 ≠ 总次数）。
    private var batchTotalCount: Int {
        batchItems.reduce(0) { $0 + $1.count }
    }

    // MARK: - 手电筒状态（真机走 CameraScannerService，Debug 可假开）

    private var showsTorch: Bool {
        #if DEBUG
        if DebugLaunchOptions.fakeTorch { return true }
        #endif
        return model.camera.isTorchAvailable
    }

    private var isTorchOn: Bool {
        #if DEBUG
        if DebugLaunchOptions.fakeTorch { return fakeTorchOn }
        #endif
        return model.camera.isTorchOn
    }

    private func toggleTorch() {
        #if DEBUG
        if DebugLaunchOptions.fakeTorch {
            fakeTorchOn.toggle()
            return
        }
        #endif
        model.camera.toggleTorch()
    }

    private var isCameraLive: Bool {
        mode == .fake || (model.camera.availability == .authorized && model.camera.isRunning)
    }

    /// 结果页弹出期间压暗、模糊取景画面，让注意力落到结果上。
    private var isDimmed: Bool { model.sheet != nil }

    /// 模拟器没有摄像头，正常会落到「相机不可用」。这个开关只用于验收玻璃控件。
    private var mode: PreviewMode { PreviewMode.current }

    enum PreviewMode {
        case real
        case fake

        static var current: PreviewMode {
            #if DEBUG
            return DebugLaunchOptions.fakeCamera ? .fake : .real
            #else
            return .real
            #endif
        }

        static var forcesScannerUI: Bool {
            #if DEBUG
            return DebugLaunchOptions.forceScannerUI
            #else
            return false
            #endif
        }
    }

    var body: some View {
        content
            // 必须先撑满，再挂背景：`.background` 的尺寸跟随内容，
            // 权限/异常页的内容只有一张卡片，不撑满的话背景只铺出中间一条。
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 全屏背景走 background 而不是 ZStack 子视图：子视图上的
            // ignoresSafeArea 会把整个 ZStack 撑到屏幕边缘，连带把 VStack
            // 里的控件也拖出安全区、压到 TabBar 下面。
            .background { screenBackdrop }
            .overlay {
                if model.isProcessing {
                    processingOverlay
                }
            }
            .onPreferenceChange(ReticleFrameKey.self) { frame in
                reticleFrame = frame
            }
            .onPreferenceChange(ControlsBottomKey.self) { bottom in
                controlsBottom = bottom
            }
            .onPreferenceChange(TorchAnchorKey.self) { rect in
                torchAnchor = rect
            }
            .onAppear {
                model.onDetected = handleDetected
                model.onFailure = { ScanFeedback.failed() }
                ScanFeedback.prepare()
                #if DEBUG
                // `LEITORQR_BATCH_MODE=1`：验收连续扫描时不用先手动点顶部的开关；
                // `=0` 强制关掉（开关是 @AppStorage，上一轮拍的批次图会留 true）。
                if let forced = DebugLaunchOptions.batchMode { isBatchMode = forced }
                // `LEITORQR_BATCH_MODE_DELAY=6`：模拟「运行中才去点开关」，写入路径与真实点击一致。
                if let delay = DebugLaunchOptions.batchModeDelay {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        isBatchMode = true
                    }
                }
                // `LEITORQR_OPEN_BATCH_REVIEW=1`：直接开批次页，验收清单与底部操作。
                if DebugLaunchOptions.openBatchReview, batchItems.isEmpty {
                    isBatchMode = true
                    // 按真实一次盘点会话的样子铺满：链接、商品条码、电话、优惠文案（连着扫了 3 次）、
                    // 邮箱、位置、短信、另一个条码。
                    // **内容要短**：每行右侧还有「+/复制」（合并行还有「− ×N」），长 URL 会被省略成
                    // 「https://loja.exemplo…」，铺在商店图里像是卡坏了。
                    // **不放 Wi-Fi 码**：列表直接显示 rawValue，会把明文密码印在图上。
                    batchItems = [
                        BatchScanEntry(content: ScanContent(rawValue: "loja.exemplo.pt", barcodeFormat: .qrCode)),
                        BatchScanEntry(content: ScanContent(rawValue: "5601234567892", barcodeFormat: .ean13)),
                        BatchScanEntry(content: ScanContent(rawValue: "tel:+351912345678", barcodeFormat: .qrCode)),
                        BatchScanEntry(content: ScanContent(rawValue: "Cupão LOJA3", barcodeFormat: .qrCode), count: 3),
                        BatchScanEntry(content: ScanContent(rawValue: "geral@loja.pt", barcodeFormat: .qrCode)),
                        BatchScanEntry(content: ScanContent(rawValue: "7891234567895", barcodeFormat: .ean13)),
                        BatchScanEntry(content: ScanContent(rawValue: "geo:38.72,-9.14", barcodeFormat: .qrCode)),
                        BatchScanEntry(content: ScanContent(rawValue: "5901234123457", barcodeFormat: .ean13))
                    ]
                    showBatchReview = true
                }
                #endif
                model.camera.setContinuousMode(isBatchMode)
                if isActive { model.camera.activate() }
                simulateScanIfNeeded()
            }
            .onChange(of: isBatchMode) { _, enabled in
                // 开关状态 → 相机服务的唯一写入口。开关本身只管翻状态，不直接调服务。
                model.camera.setContinuousMode(enabled)
            }
            .onDisappear {
                detectTask?.cancel()
                focusTask?.cancel()
                importTask?.cancel()
                batchToastTask?.cancel()
                model.camera.deactivate()
            }
            .onChange(of: isActive) { _, active in
                if active {
                    model.camera.activate()
                } else {
                    // 批次只在本次拍摄会话里有意义；切走时清掉，
                    // 否则下次回到扫码页还挂着上一批，用户分不清哪些是新扫的。
                    model.camera.deactivate()
                    if !batchItems.isEmpty && !showBatchReview {
                        batchItems.removeAll()
                        batchToast = nil
                    }
                }
            }
            .onChange(of: pickedItem) { _, newItem in
                guard newItem != nil else { return }
                importTask?.cancel()
                importTask = Task {
                    await model.handlePickedItem(newItem)
                    guard !Task.isCancelled else { return }
                    pickedItem = nil
                }
            }
            .onChange(of: shortcuts.isWiFiScanArmed) { _, armed in
                // 快捷指令进来时，收掉还开着的结果页，直接回到取景。
                if armed, model.sheet != nil { model.sheet = nil }
            }
            .onChange(of: scenePhase) { _, phase in
                // 「扫码连 Wi-Fi」只对这一次打开有效，切到后台就失效。
                if phase == .background { shortcuts.consumeWiFiScan() }
                guard phase == .active else { return }
                model.camera.refreshAuthorization()
                if mode == .fake, model.camera.availability == .unavailable { return }
                if model.camera.availability == .authorized {
                    model.camera.activate()
                }
            }
            .sheet(item: $model.sheet, onDismiss: {
                model.camera.setPaused(false)
                releaseLock()
                // 付费墙统一由 RootTabView 呈现：同一视图不能挂两个 sheet。
                // 等用户看完结果再谈订阅，也更符合「价值优先」。
                // 从快捷指令进来时不弹付费墙：用户是来连 Wi-Fi 的。
                guard isActive, !shortcuts.isWiFiScanArmed else { return }
                PaywallTriggerManager.shared.recordScanSuccess(isPremium: subscriptions.isPremium)
            }) { detection in
                if detection.results.count == 1, let first = detection.results.first {
                    ScanResultView(content: first, justScanned: true)
                } else {
                    ScanResultListView(results: detection.results)
                }
            }
            .sheet(isPresented: $showBatchReview) {
                BatchScanReviewSheet(entries: $batchItems) {
                    batchItems.removeAll()
                }
            }
            .onChange(of: showBatchReview) { _, presented in
                // 没扫到 Wi-Fi 就手动关掉批次页时也要恢复取景，
                // 否则相机停在批次页打开时的暂停态。
                if !presented { model.camera.setPaused(false) }
            }
            .alert(
                L10n.Common.error,
                isPresented: Binding(
                    get: { model.errorMessage != nil },
                    set: { if !$0 { model.errorMessage = nil } }
                )
            ) {
                Button(L10n.Common.ok, role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
    }

    /// 镜片当前的位置：锁定时贴合到码（没有码的位置就原地收紧一圈），否则停在取景框占位上。
    private var lensTarget: CGRect {
        guard showSuccess else { return reticleFrame }
        if let lockRect { return lockRect }
        return reticleFrame.insetBy(dx: reticleFrame.width * 0.12, dy: reticleFrame.height * 0.12)
    }

    /// 取景框圆角：待机圆润，锁定到码上时收紧，贴合码的直角。
    ///
    /// UI 稿的框角比早先那版紧得多（弧半径只占框边 3% 左右，2026-12-10 量过），
    /// 圆角大到 26 时四角的弧会吃掉角标一半的长度，看着像个圆角卡片而不是取景框。
    private var lensCornerRadius: CGFloat {
        showSuccess ? 10 : 18
    }

    /// 取景框边长。
    private let lensSide: CGFloat = 256

    // MARK: - 页面分支

    /// 是否显示取景画面（含 Debug 强制分支）。
    private var showsCamera: Bool {
        switch model.camera.availability {
        case .unavailable:
            return PreviewMode.forcesScannerUI || mode == .fake
        case .denied, .restricted:
            return false
        default:
            return true
        }
    }

    @ViewBuilder
    private var content: some View {
        if showsCamera {
            cameraContent
        } else if model.camera.availability == .unavailable {
            unavailableScreen
        } else {
            permissionScreen
        }
    }

    /// 全屏背景层：取景画面 → 液态玻璃镜片层 → 结果页弹出时的景深；或权限/异常页的品牌底色。
    ///
    /// 镜片层放在 background 里、控件下面：磨砂玻璃不能盖住按钮。
    /// 这一层 `ignoresSafeArea` 后铺满整个窗口，原点就是窗口原点，所以镜片直接用窗口坐标画，
    /// 不需要 GeometryReader（它放在 `.background { }.ignoresSafeArea()` 里会形成尺寸反馈）。
    @ViewBuilder
    private var screenBackdrop: some View {
        if showsCamera {
            ZStack {
                if mode == .fake {
                    FakeCameraBackdrop()
                } else {
                    CameraPreviewView(
                        session: model.camera.session,
                        onTap: { viewPoint, devicePoint in
                            model.camera.focus(at: devicePoint)
                            showFocusIndicator(at: viewPoint)
                        },
                        onPinch: { state, scale in
                            switch state {
                            case .began: model.camera.beginPinchZoom()
                            case .changed: model.camera.updatePinchZoom(scale: scale)
                            default: break
                            }
                        },
                        onAttach: { view in
                            model.camera.previewView = view
                        },
                        controlsBottom: controlsBottom
                    )
                }

                ScannerViewfinder(
                    hole: lensTarget,
                    cornerRadius: lensCornerRadius,
                    isLocked: showSuccess
                )
                .opacity(reticleFrame == .zero ? 0 : 1)

                // 手电开着时：一束暖光从手电按钮打到取景框上，框内另有一道左右往复的扫光。
                // 放在取景框之上、压暗层之下，才像「照亮了画面」而不是盖在上面。
                TorchBeamView(
                    lensRect: lensTarget,
                    cornerRadius: lensCornerRadius,
                    anchor: torchAnchor,
                    isOn: isTorchOn,
                    isLocked: showSuccess
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // 结果页弹出时只压暗、不磨砂：iOS 26 的 sheet 自己就是玻璃，
                // 背后保留真实画面，玻璃才有东西可折射。
                Color.black.opacity(0.32)
                .opacity(isDimmed ? 1 : 0)
                .animation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion), value: isDimmed)
                .allowsHitTesting(false)
            }
            .ignoresSafeArea()
        } else {
            statusBackdrop
        }
    }

    // MARK: - 相机画面

    /// 布局（2026-11-27 第二版）：
    /// ```
    ///  [手电]                   [相册]     ← 两枚玻璃圆钮，顶部左右对称
    ///
    ///  ░░░░░░ 深色磨砂玻璃 ░░░░░░░░░░░░
    ///  ░░░  ╭──────────────╮  ░░░░░░░
    ///  ░░░  │  清晰的镜片   │  ░░░░░░░    ← 只有这里是清楚的画面
    ///  ░░░  ╰──────────────╯  ░░░░░░░
    ///       对准二维码或条形码
    ///       自动识别，无需拍照
    ///
    ///                                      ← 底部不放控件（双指缩放仍可用）
    /// ```
    private var cameraContent: some View {
        ZStack {
            if !isCameraLive, mode == .real {
                connectingBadge
            }

            VStack(spacing: 0) {
                // 顶部控件条单独包一层，只为测量它的底边（窗口坐标），
                // 交给相机预览层判断「这一下是点按钮还是点画面对焦」。
                VStack(spacing: 0) {
                    topBar
                    if isBatchMode {
                        batchStatusBar
                            .padding(.top, 10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ControlsBottomKey.self,
                            value: proxy.frame(in: .global).maxY
                        )
                    }
                }
                Spacer(minLength: Theme.Spacing.m)
                lensArea
                Spacer(minLength: Theme.Spacing.m)

                // 底部爪印水印：UI 稿里很淡，只用来收束画面，不承载操作。
                PawPrintShape()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 40, height: 34)
                    .padding(.bottom, Theme.Spacing.xs)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            if let focusPoint {
                // 对焦点来自全屏坐标（预览层忽略安全区），这里同口径对齐。
                FocusIndicator()
                    .position(focusPoint)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
            }

            if let joinedSSID {
                VStack {
                    FeedbackToast(systemImage: "wifi", message: L10n.Scanner.wifiJoined(joinedSSID))
                        .padding(.top, 64)
                    Spacer(minLength: 0)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let batchToast {
                VStack {
                    FeedbackToast(systemImage: "rectangle.stack.fill", message: batchToast)
                        // 连续模式下顶部还有一条批次浮条，提示要让开它的位置。
                        .padding(.top, 64)
                        .padding(.top, isBatchMode ? 44 : 0)
                    Spacer(minLength: 0)
                }
                .transaction { transaction in
                    // 连续扫两下时内容会换，但入场动画不该每换一次都重播一遍。
                    transaction.animation = nil
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sensoryFeedback(.success, trigger: joinedSSID) { _, new in new != nil }
        // 相机页固定按深色界面渲染（和系统相机一样）：玻璃控件不随系统浅色模式变成白片，
        // 白色图标在任何画面上都清楚。只作用在这一层，结果 sheet 仍跟随系统外观。
        .environment(\.colorScheme, .dark)
    }

    /// 顶部：左手电、连续扫描切换、右相册 → 改为 UI 稿的顺序：
    /// 左「连续扫描」，右「手电」「相册」。手电开着时它会向下打出一束光（见 `torchBeam`）。
    private var topBar: some View {
        GlassGroup(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                // 左：连续扫描模式开关
                GlassCircleButton(
                    systemImage: "circle.dashed",
                    tint: isBatchMode ? Theme.Palette.scanLock.opacity(0.28) : nil,
                    size: 46,
                    accessibilityLabel: L10n.BatchScan.modeToggle,
                    isOn: isBatchMode,
                    onColor: Theme.Palette.scanLock
                ) {
                    // 这里只翻状态。同步给相机服务交给 `onChange(of: isBatchMode)`
                    // ——闭包里再读一次 `isBatchMode` 有可能拿到旧的自包含值，
                    // 把服务侧的连续模式又写回 false（开关看着开着、扫码照样弹结果页）。
                    withAnimation(Theme.Motion.snappy) {
                        isBatchMode.toggle()
                    }
                }
                .sensoryFeedback(.selection, trigger: isBatchMode)

                Spacer(minLength: 0)

                if showsTorch {
                    GlassCircleButton(
                        systemImage: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                        // UI 稿里手电开着时按钮仍是白玻璃，只是按钮外有一圈暖光、图标保持白色。
                        // 早先给 0.22 的暖色 tint，整枚按钮变成实心黄块，比旁边的相册按钮
                        // 显眼一大截，像「选中了某项」而不是「灯开着」。这里只留 0.09 的底温。
                        tint: isTorchOn ? Theme.Palette.torch.opacity(0.09) : nil,
                        size: 46,
                        accessibilityLabel: L10n.Scanner.flashlight,
                        isOn: isTorchOn,
                        onColor: .white,
                        // 灯头朝下：光往下打到取景框上，图标朝上就跟光效反着。
                        iconRotation: .degrees(isTorchOn ? 180 : 0),
                        action: toggleTorch
                    )
                    .sensoryFeedback(.impact(weight: .light), trigger: isTorchOn)
                    .background {
                        // 光锥的起点：这一枚按钮的窗口坐标，交给 `TorchBeamView` 画光束。
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: TorchAnchorKey.self,
                                value: proxy.frame(in: .global)
                            )
                        }
                    }
                }

                PhotosGlassPicker(pickedItem: $pickedItem, style: .icon, iconSize: 46)
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.top, Theme.Spacing.xs)
    }

    /// 连续模式下的悬浮状态浮条
    private var batchStatusBar: some View {
        Button {
            showBatchReview = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.Palette.scanLock)

                Text(L10n.BatchScan.statusBadge(batchTotalCount))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(batchTotalCount)))

                Text(L10n.BatchScan.viewBatch)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Palette.scanLock)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.Palette.scanLock)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassSurface(.capsule, tone: .dark)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.BatchScan.statusBadge(batchTotalCount))
    }

    /// 取景框占位 + 框下的提示。取景框本身由背景里的 `ScannerViewfinder` 画（这里只报告位置），
    /// 这样锁定时取景框才能离开占位、贴到画面里任意位置的码上。
    private var lensArea: some View {
        VStack(spacing: 18) {
            Color.clear
                .frame(width: lensSide, height: lensSide)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: ReticleFrameKey.self, value: proxy.frame(in: .global))
                    }
                }
                // 探头猫：坐在取景框上沿，paws 压在框边上（UI 稿的吉祥物）。
                .overlay(alignment: .top) { catPeek }
                .accessibilityHidden(true)

            hintLine
        }
    }

    /// 探头猫。宽度按取景框比例定，底边压在框的上沿：素材是按「趴在一条边上」裁的，
    /// 所以底边一贴到框线，爪子看起来就搭在框上，被裁掉的下半身也刚好被挡住。
    private var catPeek: some View {
        let width = lensSide * 0.66
        let height = width * 357.0 / 720.0
        return Image("CatPeek")
            .resizable()
            .scaledToFit()
            .frame(width: width)
            // 素材是按「趴在一条边沿上」裁的，底边是硬切。压进框内 8pt 后，
            // 这一刀会正好落在玻璃面板上留一道直线（前爪下方那圈深色毛最明显）。
            // 这里把底边 9pt 化开，切口就自然融进面板里了。
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    Rectangle()
                        .frame(height: 9)
                        .blur(radius: 7)
                }
            }
            .overlay(alignment: .leading) {
                MotionMarks()
                    .offset(x: -13, y: -height * 0.22)
            }
            .offset(x: -12, y: -height + 8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// 取景框下的提示。UI 稿里是一行纯文字（不再是玻璃胶囊），所以这里只压一点阴影保证可读。
    private var hintLine: some View {
        HStack(spacing: 7) {
            if showSuccess {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.Palette.scanLock)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
            if shortcuts.isWiFiScanArmed && !showSuccess {
                Image(systemName: "wifi")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
            Text(showSuccess ? L10n.Scanner.detected : (shortcuts.isWiFiScanArmed ? L10n.Scanner.hintWiFi : L10n.Scanner.hint))
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(.white.opacity(0.88))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .shadow(color: .black.opacity(0.55), radius: 8, y: 1)
        .frame(maxWidth: 356)
        .animation(Theme.Motion.success, value: showSuccess)
        .animation(Theme.Motion.smooth, value: shortcuts.isWiFiScanArmed)
    }

    private var connectingBadge: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ProgressView()
                .tint(.white)
            Text(L10n.Scanner.connecting)
                .font(Theme.Typography.caption)
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .glassSurface(.capsule, tone: .dark)
    }

    // MARK: - 权限与异常

    private var statusBackdrop: some View {
        Theme.Palette.cameraBackdrop
            .ignoresSafeArea()
    }

    private var permissionScreen: some View {
        statusCard(
            icon: "camera.metering.unknown",
            title: L10n.Scanner.permissionTitle,
            message: L10n.Scanner.permissionMessage
        ) {
            GlassPrimaryButton(
                title: L10n.Scanner.permissionOpenSettings,
                systemImage: "gearshape",
                height: 48,
                action: openSystemSettings
            )

            PhotosGlassPicker(pickedItem: $pickedItem)
        }
    }

    private var unavailableScreen: some View {
        statusCard(
            icon: "video.slash",
            title: L10n.Scanner.unavailableTitle,
            message: L10n.Scanner.unavailableMessage
        ) {
            PhotosGlassPicker(pickedItem: $pickedItem)
        }
    }

    private func statusCard<Actions: View>(
        icon: String,
        title: String,
        message: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.bottom, Theme.Spacing.xxs)

            Text(title)
                .font(Theme.Typography.sectionTitle)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text(message)
                .font(Theme.Typography.body)
                .foregroundStyle(.white.opacity(0.78))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.Spacing.xs)

            VStack(spacing: Theme.Spacing.s) {
                actions()
            }
        }
        .padding(Theme.Spacing.l)
        .glassSurface(
            RoundedRectangle(cornerRadius: Theme.Radius.sheet, style: .continuous),
            tone: .dark
        )
        .padding(.horizontal, Theme.Spacing.pageMargin)
    }

    private var processingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()

            HStack(spacing: Theme.Spacing.s) {
                ProgressView()
                    .tint(.white)
                Text(L10n.Scanner.processing)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .glassSurface(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous),
                tone: .dark
            )
        }
        .transition(.opacity)
        // 这层只是「正在处理」的提示，没有可点的东西。不关掉命中会把整屏按钮
        // 一起吃掉——连续扫描时每次识别都会短暂出现，用户的感觉就是「按钮不灵」。
        .allowsHitTesting(false)
    }

    // MARK: - 行为

    /// 识别成功的完整反馈链：触感 → 四角锁定到码 → 写历史 → 稍后弹结果页。
    ///
    /// 顺序很关键：结果页是 `.sheet`，一弹出来就会盖住半个取景画面。先弹 sheet
    /// 等于把锁定动画遮掉，所以这里留一小段让四角贴合完成，触感与视觉落在同一拍上。
    private func handleDetected(_ contents: [ScanContent]) {
        guard !contents.isEmpty else { return }

        ScanFeedback.detected()
        saveToHistory(contents)

        // 快捷指令「扫码连 Wi-Fi」：这一次扫到 Wi-Fi 码时无视设置开关，直接连接；用掉即失效。
        let viaShortcut = shortcuts.isWiFiScanArmed
            && contents.count == 1
            && contents.first?.type == .wifi
        if viaShortcut { shortcuts.consumeWiFiScan() }

        let decision = ScanAutoActionResolver.decide(
            contents: contents,
            wifiAutoConnect: effectiveWifiAutoConnect || viaShortcut,
            websiteAutoOpen: effectiveWebsiteAutoOpen,
            linkAutoOpen: effectiveLinkAutoOpen
        )

        // 只有相机命中才有「码在画面里的位置」；相册导入原地收紧即可。
        let fromCamera = contents.first?.source == .camera
        let target = fromCamera ? lockTarget(from: model.camera.lastDetectionRect) : nil

        // 连续扫描的真相在相机服务上，而不是视图里的 `@AppStorage`：
        // 视图那份可能被闭包捕获成旧值（开关已经点亮，判断却还是关着）。
        if model.camera.isContinuousMode && fromCamera {
            absorbIntoBatch(contents, target: target)
            return
        }

        detectTask?.cancel()
        withAnimation(Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion)) {
            lockRect = reduceMotion ? nil : target
            showSuccess = true
        }

        detectTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: successHoldNanoseconds)
            guard !Task.isCancelled else { return }

            // 这 0.5 秒的锁定期里用户把连续扫描打开了：这批码应该进批次，
            // 不能再拿一个结果面板把人从取景里拽出来。
            if model.camera.isContinuousMode && fromCamera {
                absorbIntoBatch(contents, target: target)
                return
            }

            switch decision {
            case .showResults:
                // 锁定态保持到结果页关闭（onDismiss 里解除），四角再滑回取景框。
                model.showSheet(for: contents)
            case .autoOpenWebsite(let url):
                // 低风险网址：直接用系统浏览器打开，不再弹结果页。
                releaseLock()
                openURL(url)
            case .autoConnectWiFi(let network):
                // 连不上（无 entitlement、用户拒绝、不在范围）就回退到结果页，
                // 让用户看到密码和错误信息，不至于「扫了什么都没发生」。
                let result = await WiFiConnector.join(network)
                if result != .joined {
                    model.showSheet(for: contents)
                } else {
                    releaseLock()
                    showJoinedToast(network.ssid)
                }
            case .autoOpenSystemAction(let url):
                // 电话 / 短信 / 邮件 / 地图：交给对应系统 App。
                // 系统自身的确认弹窗仍是最后一道闸，这里不额外拦截。
                releaseLock()
                openURL(url)
            }
        }
    }

    /// 连续扫描模式下的完整反馈：记入批次、顶部浮条确认、短锁定后回到取景。
    ///
    /// 落库已在 `handleDetected` 开头 `saveToHistory` 做过——批次只是「这一轮扫过哪些」
    /// 的视图，不能只存在内存里，否则离开这一页就全丢了。
    ///
    /// 单次模式那条路也会在锁定期结束后复用它：用户在那 0.5 秒里打开连续扫描，
    /// 这一帧应当进批次，而不是再弹一个结果面板。
    private func absorbIntoBatch(_ contents: [ScanContent], target: CGRect?) {
        detectTask?.cancel()
        var mergedResults: [(entry: BatchScanEntry, repeated: Bool)] = []
        for content in contents {
            mergedResults.append(mergeIntoBatch(content))
        }
        withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
            lockRect = reduceMotion ? nil : target
            showSuccess = true
        }
        if let first = mergedResults.first {
            showBatchToast(first.entry, repeated: first.repeated)
        }
        detectTask = Task { @MainActor in
            // 连续模式下锁定态只闪一下：取景不能被压住，否则下一个码就对不上了。
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            releaseLock()
        }
    }

    /// 自动连上 Wi-Fi 后在顶部提示 2 秒。系统确认弹窗关掉以后，用户需要一个「成了」的结果。
    private func showJoinedToast(_ ssid: String) {
        joinedToastTask?.cancel()
        withAnimation(Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion)) {
            joinedSSID = ssid
        }
        joinedToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) { joinedSSID = nil }
        }
    }

    /// 连续扫描模式下顶部弹出轻量浮条：新码显示编号，重复码显示已累计几次。
    private func showBatchToast(_ entry: BatchScanEntry, repeated: Bool) {
        batchToastTask?.cancel()
        let position = (batchItems.firstIndex { $0.id == entry.id } ?? 0) + 1
        let preview = entry.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = preview.count > 20 ? "\(preview.prefix(18))…" : preview
        let headline = repeated
            ? L10n.BatchScan.itemMerged(position, count: entry.count)
            : L10n.BatchScan.itemAdded(position)
        withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
            batchToast = "\(headline): \(display)"
        }
        batchToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) { batchToast = nil }
        }
    }

    /// 把一次命中并入批次：内容相同的行只累计次数，不新增行。
    /// 返回这一行和它是否是重复命中（用于浮条文案）。
    @discardableResult
    private func mergeIntoBatch(_ content: ScanContent) -> (entry: BatchScanEntry, repeated: Bool) {
        // 按内容本身比较，不按 id：每次识别都会生成新的 ScanContent。
        if let index = batchItems.firstIndex(where: { $0.rawValue == content.rawValue }) {
            batchItems[index].count += 1
            return (batchItems[index], true)
        }
        let entry = BatchScanEntry(content: content)
        withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
            batchItems.append(entry)
        }
        return (entry, false)
    }

    /// 码的外接矩形 → 四角的锁定目标：四周外扩一点，再保证不小于 88pt、不出屏幕。
    private func lockTarget(from detected: CGRect?) -> CGRect? {
        guard var rect = detected, rect.width.isFinite, rect.height.isFinite else { return nil }
        rect = rect.insetBy(dx: -12, dy: -12)
        let minSide: CGFloat = 88
        if rect.width < minSide { rect = rect.insetBy(dx: -(minSide - rect.width) / 2, dy: 0) }
        if rect.height < minSide { rect = rect.insetBy(dx: 0, dy: -(minSide - rect.height) / 2) }
        // 窗口拿不到时不裁剪（极少见），宁可贴歪一点也不丢掉锁定动画。
        guard let bounds = model.camera.previewView?.window?.bounds else { return rect }
        let screen = bounds.insetBy(dx: 8, dy: 8)
        let clipped = rect.intersection(screen)
        return clipped.isNull || clipped.width < 40 || clipped.height < 40 ? nil : clipped
    }

    /// 解除锁定：四角从码的位置平滑滑回取景框。
    private func releaseLock() {
        detectTask?.cancel()
        withAnimation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion)) {
            showSuccess = false
            lockRect = nil
        }
    }

    /// 锁定后停留多久再弹结果页。0.5 秒：够看清四角贴合 + 转绿，又不至于让人觉得卡住。
    /// Debug 可用 `LEITORQR_SUCCESS_HOLD` 拉长，方便截图验收。
    private var successHoldNanoseconds: UInt64 {
        #if DEBUG
        if let hold = DebugLaunchOptions.successHoldMilliseconds {
            return hold * 1_000_000
        }
        #endif
        return reduceMotion ? 250_000_000 : 500_000_000
    }

    /// 写入历史。相机与相册共用这一条路径——扫到的码一定能在「Histórico」里找到，
    /// 免费版的条数上限由 `HistoryStore` 自己裁。
    ///
    /// 落盘失败必须让用户看到：静默失败会变成"扫了但历史里没有"的灵异问题。
    private func saveToHistory(_ contents: [ScanContent]) {
        let premium = subscriptions.isPremium
        var didFail = false
        for content in contents {
            let saved = HistoryStore.save(content, in: modelContext, isPremium: premium)
            didFail = didFail || !saved
        }
        if didFail {
            model.errorMessage = L10n.Result.saveFailed
        }
    }

    /// 仅 Debug：注入一次识别，用来验收锁定动画与写历史链路（模拟器没有摄像头）。
    private func simulateScanIfNeeded() {
        #if DEBUG
        guard !didSimulateScan, let raw = DebugLaunchOptions.simulatedScan else { return }
        didSimulateScan = true
        // `|||` 分隔可注入多个码，验收「一帧多码 → 选择列表」。
        // 不能用逗号：`geo:38.7223,-9.1393` 这种坐标本身就带逗号，会被拆成两个码。
        let payloads = raw.components(separatedBy: "|||")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let contents = payloads.map { payload -> ScanContent in
            let format = DebugLaunchOptions.inferFormat(for: payload)
            return ScanContent(rawValue: payload, barcodeFormat: format, source: .camera)
        }
        Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: UInt64(DebugLaunchOptions.simulatedScanDelay * 1_000_000_000)
            )
            model.simulateDetects(contents)
            // `LEITORQR_BATCH_REVIEW_AFTER_SCAN=1`：注入结束后自动打开批次页，
            // 验收「真实扫描 → 合并 → 清点」整条链路。
            if DebugLaunchOptions.batchReviewAfterScan {
                try? await Task.sleep(nanoseconds: 900_000_000)
                showBatchReview = true
            }
        }
        #endif
    }

    private func showFocusIndicator(at point: CGPoint) {
        focusTask?.cancel()
        withAnimation(Theme.Motion.snappy) {
            focusPoint = point
        }
        focusTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) {
                focusPoint = nil
            }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

// MARK: - 取景框位置

/// 取景框占位在窗口坐标里的位置。
private struct ReticleFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// 顶部控件条底边（窗口坐标）。相机预览层用它在命中判断上让开按钮那一带。
private struct ControlsBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 手电按钮的窗口矩形。光锥要从这枚按钮的下沿打向取景框，而按钮在 SwiftUI 布局里，
/// 光锥画在全屏背景层上（窗口坐标），两边只有靠这个值对齐。
private struct TorchAnchorKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

// MARK: - 相册导入

/// 相册入口。两种形态共用一套挑选逻辑：
/// - `.icon`：扫描页右上角的玻璃圆钮（常态，不遮挡取景画面）。
/// - `.prominent`：相机不可用 / 权限被拒时的降级主按钮。
///
/// 用 `.photosPicker(isPresented:)` 而不是 `PhotosPicker` 直接包 Label，
/// 这样按钮本体仍是标准 `Button`，能吃到系统 `.glassProminent` 与 `GlassCircleButton`。
struct PhotosGlassPicker: View {

    enum Style {
        case icon
        case prominent
    }

    @Binding var pickedItem: PhotosPickerItem?
    var style: Style = .prominent
    var iconSize: CGFloat = 40

    @State private var isPresented = false

    var body: some View {
        Group {
            switch style {
            case .icon:
                GlassCircleButton(
                    systemImage: "photo.on.rectangle.angled",
                    size: iconSize,
                    accessibilityLabel: L10n.Scanner.importFromPhotos
                ) {
                    isPresented = true
                }
            case .prominent:
                GlassPrimaryButton(
                    title: L10n.Scanner.importFromPhotos,
                    systemImage: "photo.on.rectangle.angled"
                ) {
                    isPresented = true
                }
            }
        }
        .photosPicker(
            isPresented: $isPresented,
            selection: $pickedItem,
            matching: .images,
            photoLibrary: .shared()
        )
    }
}

// MARK: - 取景框

/// 取景框：画面保持全屏清晰（iOS 26 Liquid Glass 的原则——内容在下、玻璃只做控件层），
/// 框外只压一层很淡的黑（不磨砂），框角是沿圆角走的圆弧。
///
/// - 待机：停在取景框占位上，静止，没有任何循环动画。
/// - 锁定：框收拢、平移到码的外接矩形上，圆角收紧，框角转薄荷绿并带一圈柔光，框外再暗一档。
///
/// 这一层铺满窗口，挖孔直接用窗口坐标画；框角用 frame + position 摆放，与挖孔在同一个动画事务里插值。
struct ScannerViewfinder: View {
    var hole: CGRect
    var cornerRadius: CGFloat
    var isLocked: Bool

    var body: some View {
        ZStack {
            // 框外压暗。UI 稿是近乎全黑的场景，压得太浅取景框就不「发光」了。
            Color.black.opacity(isLocked ? 0.44 : 0.30)
                .mask {
                    LensCutout(hole: hole, cornerRadius: cornerRadius)
                        .fill(style: FillStyle(eoFill: true))
                }

            // 框内的玻璃面板：一层很薄的提亮 + 内描边，让取景区像一块镜片而不是空框。
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.white.opacity(isLocked ? 0.02 : 0.06))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                }
                .frame(width: max(hole.width, 1), height: max(hole.height, 1))
                .position(x: hole.midX, y: hole.midY)

            // 框中央的激光线：外光晕 + 亮芯，锁定时淡出（那时框已收拢到码上）。
            laserLine
                .opacity(isLocked ? 0 : 1)
                .position(x: hole.midX, y: hole.midY)

            LensCorners(cornerRadius: cornerRadius, lineWidth: 5.5)
                .stroke(
                    isLocked ? Theme.Palette.scanLock : Theme.Palette.scanFrame,
                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                )
                .shadow(
                    color: (isLocked ? Theme.Palette.scanLock : Theme.Palette.scanFrame).opacity(0.75),
                    radius: isLocked ? 14 : 9
                )
                .frame(width: max(hole.width + 6, 1), height: max(hole.height + 6, 1))
                .position(x: hole.midX, y: hole.midY)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 水平激光线。不用渐变：光晕是同一颜色的多层模糊胶囊叠出来的，两端自然收圆。
    private var laserLine: some View {
        ZStack {
            Capsule()
                .fill(Theme.Palette.scanFrame.opacity(0.62))
                .frame(width: max(hole.width - 16, 1), height: 14)
                .blur(radius: 16)
            Capsule()
                .fill(Theme.Palette.scanFrame.opacity(0.98))
                .frame(width: max(hole.width - 14, 1), height: 3.2)
                .blur(radius: 2.2)
            Capsule()
                .fill(Color.white)
                .frame(width: max(hole.width - 30, 1), height: 1.3)
        }
    }
}

/// 整屏坐标里的手电光效：一束暖光从手电按钮斜打到取景框上沿，框内再叠一道左右往复的扫光。
///
/// 全部用**纯色 + 模糊**叠出光感（项目禁用渐变）：锥体是两三片同色多边形，光晕靠 `blur`，
/// 两端靠胶囊收圆。关灯时整层淡出，不保留任何残影。
struct TorchBeamView: View {

    var lensRect: CGRect
    var cornerRadius: CGFloat
    /// 手电按钮的窗口矩形（由 `TorchAnchorKey` 量出来）。
    var anchor: CGRect
    var isOn: Bool
    var isLocked: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var beamTint: Color { Color(hex: 0xFFD98A) }

    var body: some View {
        ZStack {
            if isOn, anchor != .zero, lensRect != .zero {
                // 灯在摇摆：落点跟着在框的上沿左右扫，灯口不动。
                TimelineView(.animation(paused: reduceMotion)) { context in
                    beam(sway: reduceMotion ? 0 : sway(at: context.date))
                }
                sweepBand
            }
        }
        .opacity(isOn ? 1 : 0)
        .animation(Theme.Motion.resolve(Theme.Motion.fade, reduceMotion: reduceMotion), value: isOn)
        .allowsHitTesting(false)
    }

    /// 摇摆量：落点平面上的横向位移（pt）。
    ///
    /// 整束光绕灯口左右摆，落点在框的上沿来回扫。用「把落点平移」而不是
    /// `rotationEffect` 旋转整层：旋转会把裁进镜片的受光面一起转走，光斑就歪出框了。
    private func sway(at date: Date) -> CGFloat {
        22 * sin(date.timeIntervalSinceReferenceDate * 2 * .pi / 3.6)
    }

    /// 锥体 + 灯口高光 + 几粒黄色火花。
    ///
    /// UI 稿里这是一盏**有边界的聚光灯**：从灯口斜下，落在取景框右半边上沿，
    /// 框内那一段被镜片接着，于是框左上依然是暗的。早先 blur 给到 26、落地区间
    /// 从框中线起算，整束糊成一片雾，把背景从上到下都染暖了，看着像眩光而不是灯光。
    private func beam(sway: CGFloat) -> some View {
        let apex = CGPoint(x: anchor.midX, y: anchor.maxY - 8)
        let landingTop = lensRect.minY + 10
        let span = lensRect.width * 0.40
        let landingTo = lensRect.maxX - 2 + sway
        let landingFrom = landingTo - span

        return ZStack {
            // 外侧锥：整束的轮廓，只负责范围。
            TorchCone(apex: apex, from: landingFrom, to: landingTo, top: landingTop, halfWidth: 15)
                .fill(beamTint.opacity(0.12))
                .blur(radius: 12)

            // 内侧锥：灯芯，边缘更清楚才有「打过去」的方向感。
            TorchCone(
                apex: apex,
                from: landingFrom + span * 0.42,
                to: landingTo,
                top: landingTop,
                halfWidth: 5
            )
            .fill(beamTint.opacity(0.26))
            .blur(radius: 6)

            // 落在框上沿的光池：锥体是光束，这一块是「被照亮的面」。
            Ellipse()
                .fill(beamTint.opacity(0.30))
                .frame(width: span * 1.02, height: 46)
                .blur(radius: 18)
                .position(x: landingTo - span * 0.34, y: landingTop + 2)

            // 落点高光：光与框相接的那一小块最亮，少了它光束看着「悬空」、没打到框上。
            Ellipse()
                .fill(Color(hex: 0xFFF3D0).opacity(0.40))
                .frame(width: span * 0.52, height: 16)
                .blur(radius: 9)
                .position(x: landingTo - span * 0.34, y: landingTop)

            // 框内扩散：镜片接着这束光、并让它按同样的张角继续散开的那一段。
            insideSpill(from: landingFrom, to: landingTo, top: lensRect.minY + 2)

            // 灯口的高光团
            Circle()
                .fill(Color(hex: 0xFFF0C2).opacity(0.5))
                .frame(width: 22, height: 22)
                .blur(radius: 9)
                .position(x: apex.x, y: apex.y - 5)

            // 火花：灯口左侧三撇，随开灯淡入
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Color(hex: 0xFFE07A).opacity(0.9))
                    .frame(width: 3, height: index == 1 ? 7 : 5)
                    .rotationEffect(.degrees(index == 0 ? -42 : (index == 1 ? -18 : 12)))
                    .position(
                        x: anchor.minX - 6 - CGFloat(index) * 7,
                        y: anchor.minY + 10 + CGFloat(index) * 5
                    )
                    .blur(radius: 0.4)
            }
        }
        .blendMode(.screen)
    }

    /// 框内扩散：**同一束光**穿过框沿后按同样的张角继续散开的那一段。
    ///
    /// 早先这里是一块定尺寸的椭圆跟着落点平移，看着像镜片上贴了张光斑、跟外面的
    /// 锥体没有关系——外面越散它不散。现在用和锥体一致的张角往下延，左右边界
    /// 随落点一起走，光才「跟着光束扩散」。仍裁进圆角，不会漏到框外。
    ///
    /// 坐标要**相对镜片**：容器原点是镜片左上角，而形状按整屏坐标算，这里先减掉偏移。
    /// 直接给整屏坐标再 `position`，光斑会被镜片容器裁没。
    private func insideSpill(from: CGFloat, to: CGFloat, top: CGFloat) -> some View {
        let dx = lensRect.minX
        let dy = lensRect.minY
        let h = max(lensRect.height, 1)
        let width = to - from
        // 张角直接取自锥体：落地区间半宽 ÷ 灯口到落点的落差。
        let tanAngle = (width / 2) / max(lensRect.minY - anchor.maxY, 1)

        // 三段同心扇叠出衰减：越往下越暗、越散。项目禁用渐变，只能靠同色多层叠加，
        // 和激光线、光锥是同一套手法。单层的话整块是均匀的暖雾，读不出「张开」。
        let layers: [(depth: CGFloat, alpha: Double, blur: CGFloat)] = [
            (h * 0.26, 0.18, 12),
            (h * 0.46, 0.13, 20),
            (h * 0.66, 0.085, 28)
        ]

        return ZStack {
            ForEach(0..<layers.count, id: \.self) { index in
                let layer = layers[index]
                TorchFan(
                    from: from - dx,
                    to: to - dx,
                    top: top - dy,
                    depth: layer.depth,
                    spread: layer.depth * tanAngle * 0.9
                )
                .fill(beamTint.opacity(layer.alpha))
                .blur(radius: layer.blur)
            }

            // 灯芯那一段（靠右）：镜片上最亮的落点，给「光从这一侧进来」一个方向。
            TorchFan(
                from: from + width * 0.34 - dx,
                to: to - dx,
                top: top - dy,
                depth: h * 0.32,
                spread: h * 0.32 * tanAngle * 0.5
            )
            .fill(beamTint.opacity(0.16))
            .blur(radius: 10)
        }
        .frame(width: max(lensRect.width, 1), height: h)
        .clipShape(RoundedRectangle(cornerRadius: max(cornerRadius - 4, 8), style: .continuous))
        .position(x: lensRect.midX, y: lensRect.midY)
    }

    /// 框内的左右扫光：一条很宽的光带在镜片里往复走，超出部分被镜片圆角裁掉。
    ///
    /// 用 `TimelineView(.animation)` 而不是 `withAnimation(.repeatForever)`：后者在这层
    /// （跟着偏好值不断重算的整屏坐标视图里）实测拿不到稳定相位，两帧截图完全没变化。
    private var sweepBand: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let period: Double = 4.2
            let phase = reduceMotion
                ? 0.5
                : 0.5 + 0.5 * sin(context.date.timeIntervalSinceReferenceDate * 2 * .pi / period)
            ZStack {
                Rectangle()
                    .fill(Color(hex: 0xFFC978).opacity(0.30))
                    .frame(width: max(lensRect.width * 0.46, 1), height: max(lensRect.height, 1))
                    .blur(radius: 26)
                // 一道细亮芯：真机相机画面比假背景亮得多，只给淡光带的话几乎看不出来。
                Rectangle()
                    .fill(Color(hex: 0xFFE3AE).opacity(0.34))
                    .frame(width: 3, height: max(lensRect.height * 0.72, 1))
                    .blur(radius: 6)
            }
                .offset(x: (phase - 0.5) * lensRect.width * 0.94)
                .frame(width: max(lensRect.width, 1), height: max(lensRect.height, 1))
                .clipShape(
                    RoundedRectangle(cornerRadius: max(cornerRadius - 4, 8), style: .continuous)
                )
                .position(x: lensRect.midX, y: lensRect.midY)
                .opacity(isLocked ? 0 : 1)
        }
    }
}

/// 手电锥体：灯口一个小口，往下张开到取景框上沿的一段区间。
struct TorchCone: Shape {
    var apex: CGPoint
    var from: CGFloat
    var to: CGFloat
    var top: CGFloat
    var halfWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: apex.x - halfWidth, y: apex.y))
        path.addLine(to: CGPoint(x: apex.x + halfWidth, y: apex.y))
        path.addLine(to: CGPoint(x: to, y: top))
        path.addLine(to: CGPoint(x: from, y: top))
        path.closeSubpath()
        return path
    }
}

/// 光束进镜片后的扩散扇：上沿接住落地区间，往镜片里越走越宽。
/// 张角和外面的锥体一致，这一段才像是「同一束光接着往下走」，而不是另贴一块光斑。
struct TorchFan: Shape {
    var from: CGFloat
    var to: CGFloat
    var top: CGFloat
    var depth: CGFloat
    var spread: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: from, y: top))
        path.addLine(to: CGPoint(x: to, y: top))
        path.addLine(to: CGPoint(x: to + spread, y: top + depth))
        path.addLine(to: CGPoint(x: from - spread, y: top + depth))
        path.closeSubpath()
        return path
    }
}

/// 猫左侧的两道蓝色动作线（UI 稿里表示「探头」的小记号）。
struct MotionMarks: View {
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<2, id: \.self) { index in
                Capsule()
                    .fill(Theme.Palette.scanFrame)
                    .frame(width: 4.5, height: index == 0 ? 12 : 18)
                    .rotationEffect(.degrees(-28))
                    .offset(y: index == 0 ? 3 : -3)
            }
        }
        .shadow(color: Theme.Palette.scanFrame.opacity(0.75), radius: 5)
        .allowsHitTesting(false)
    }
}

/// 爪印水印：四个脚趾 + 一块掌垫。
struct PawPrintShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        // 掌垫
        path.addRoundedRect(
            in: CGRect(x: rect.minX + w * 0.23, y: rect.minY + h * 0.46, width: w * 0.54, height: h * 0.44),
            cornerSize: CGSize(width: w * 0.22, height: h * 0.22)
        )
        // 四趾：中间两枚更高，外侧两枚外撇（用椭圆近似）
        let toes: [(cx: CGFloat, cy: CGFloat, d: CGFloat)] = [
            (0.15, 0.30, 0.19),
            (0.35, 0.14, 0.21),
            (0.57, 0.14, 0.21),
            (0.77, 0.30, 0.19)
        ]
        for toe in toes {
            path.addEllipse(in: CGRect(
                x: rect.minX + w * (toe.cx - toe.d / 2),
                y: rect.minY + h * toe.cy,
                width: w * toe.d,
                height: h * toe.d * 1.25
            ))
        }
        return path
    }
}
/// `hole` 和圆角都可动画，锁定时洞平滑地收拢到码上。
struct LensCutout: Shape {
    var hole: CGRect
    var cornerRadius: CGFloat

    var animatableData: AnimatablePair<CGRect.AnimatableData, CGFloat> {
        get { AnimatablePair(hole.animatableData, cornerRadius) }
        set {
            hole.animatableData = newValue.first
            cornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        guard hole.width > 1, hole.height > 1 else { return path }
        path.addRoundedRect(
            in: hole,
            cornerSize: CGSize(width: cornerRadius, height: cornerRadius),
            style: .continuous
        )
        return path
    }
}

/// 四个圆弧取景角：每个角沿着圆角弧线走，再往两边各伸出一段直线。
/// 线宽的一半向外让出，四角刚好压在镜片高光边外侧。
struct LensCorners: Shape {
    var cornerRadius: CGFloat
    var lineWidth: CGFloat = 4

    var animatableData: CGFloat {
        get { cornerRadius }
        set { cornerRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let inset = lineWidth / 2
        let r0 = rect.insetBy(dx: inset, dy: inset)
        let side = min(r0.width, r0.height)
        guard side > 4 else { return path }
        let radius = min(cornerRadius + inset, side / 2)
        let leg = min(side * 0.12, 30)
        let x0 = r0.minX, y0 = r0.minY, x1 = r0.maxX, y1 = r0.maxY

        // 左上
        path.move(to: CGPoint(x: x0, y: y0 + radius + leg))
        path.addLine(to: CGPoint(x: x0, y: y0 + radius))
        path.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0 + radius, y: y0), radius: radius)
        path.addLine(to: CGPoint(x: x0 + radius + leg, y: y0))

        // 右上
        path.move(to: CGPoint(x: x1 - radius - leg, y: y0))
        path.addLine(to: CGPoint(x: x1 - radius, y: y0))
        path.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y0 + radius), radius: radius)
        path.addLine(to: CGPoint(x: x1, y: y0 + radius + leg))

        // 右下
        path.move(to: CGPoint(x: x1, y: y1 - radius - leg))
        path.addLine(to: CGPoint(x: x1, y: y1 - radius))
        path.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x1 - radius, y: y1), radius: radius)
        path.addLine(to: CGPoint(x: x1 - radius - leg, y: y1))

        // 左下
        path.move(to: CGPoint(x: x0 + radius + leg, y: y1))
        path.addLine(to: CGPoint(x: x0 + radius, y: y1))
        path.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y1 - radius), radius: radius)
        path.addLine(to: CGPoint(x: x0, y: y1 - radius - leg))

        return path
    }
}

/// 点击对焦的短暂指示框。
struct FocusIndicator: View {
    @State private var scale: CGFloat = 1.35

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(Color.white, lineWidth: 1.5)
            .frame(width: 74, height: 74)
            .scaleEffect(scale)
            .onAppear {
                withAnimation(Theme.Motion.success) {
                    scale = 1
                }
            }
    }
}

/// 仅在 Debug 的 `LEITORQR_FAKE_CAMERA=1` 下使用的假取景画面。
/// 模拟器没有摄像头，用它来验收玻璃控件的折射、对比度与布局。
/// 有暖色块与深浅分区，才能看出玻璃有没有把背景"吃掉"。
///
/// 注意：这里刻意**不用 GeometryReader**。它放进 `.background { }.ignoresSafeArea()`
/// 里会形成尺寸反馈，把主线程卡在反复布局上（表现为定时器不触发、动画定格）。
struct FakeCameraBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hex: 0x2B3A4A),
                    Color(hex: 0x4A5A65),
                    Color(hex: 0x1C2229)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color(hex: 0xE8B06A).opacity(0.75))
                .frame(width: 260, height: 260)
                .blur(radius: 60)
                .offset(x: -110, y: -280)

            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x7FA8C9).opacity(0.55))
                .frame(width: 340, height: 240)
                .blur(radius: 50)
                .offset(x: 90, y: 120)

            Capsule()
                .fill(Color.white.opacity(0.12))
                .frame(width: 360, height: 90)
                .blur(radius: 40)
                .offset(y: 380)
        }
    }
}

#Preview {
    ScannerView(isActive: true)
        .environmentObject(SubscriptionManager())
        .modelContainer(for: ScanRecord.self, inMemory: true)
}
