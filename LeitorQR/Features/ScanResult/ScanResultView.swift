import SwiftData
import SwiftUI
import UIKit

/// 单条结果详情：从扫码页 push 推出（左侧返回按钮、隐藏底栏、无右上角关闭按钮），或作为 sheet 展示。
///
/// 正文独立滚动，操作栏固定在底部拇指区。采用与新版设置 / 付费墙一致的曜石黑与陶瓷白单色工业风格。
struct ScanResultView: View {
    let content: ScanContent
    /// 刚扫到的结果（区别于从历史点进来的）。为 true 时播放入场动画并显示「已存历史」。
    var justScanned: Bool = false
    /// 是否由 NavigationStack push 推出（true 时不嵌套 NavigationStack，隐藏底栏，左上角显示返回按钮，右上角无关闭按钮）。
    var isPushed: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var detent: PresentationDetent = .large

    private var canvasBackground: Color {
        colorScheme == .dark ? Color(hex: 0x070709) : Color(hex: 0xF5F5F7)
    }

    var body: some View {
        if isPushed {
            resultBody
                .navigationBarBackButtonHidden(true)
                .toolbar(.hidden, for: .tabBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .tint(colorScheme == .dark ? .white : Color(hex: 0x0D0D0F))
                        .accessibilityLabel(L10n.Common.back)
                    }
                }
        } else {
            NavigationStack {
                resultBody
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .tint(Theme.Palette.textSecondary)
                            .accessibilityLabel(L10n.Common.close)
                        }
                    }
            }
            .presentationDetents([.fraction(0.64), .large], selection: $detent)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Theme.Radius.sheet)
            .presentationBackground(canvasBackground)
        }
    }

    private var resultBody: some View {
        ScanResultContent(content: content, justScanned: justScanned, canRescan: true, pinsActions: true)
            .navigationTitle(L10n.Result.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// 一张图片里识别到多个码时的选择列表。
struct ScanResultListView: View {
    let results: [ScanContent]
    var isPushed: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var canvasBackground: Color {
        colorScheme == .dark ? Color(hex: 0x070709) : Color(hex: 0xF5F5F7)
    }

    var body: some View {
        if isPushed {
            listContent
                .navigationBarBackButtonHidden(true)
                .toolbar(.hidden, for: .tabBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .tint(colorScheme == .dark ? .white : Color(hex: 0x0D0D0F))
                        .accessibilityLabel(L10n.Common.back)
                    }
                }
        } else {
            NavigationStack {
                listContent
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(L10n.Common.close) { dismiss() }
                                .font(Theme.Typography.bodyEmphasis)
                        }
                    }
            }
            .presentationDetents([.large])
            .presentationBackground(canvasBackground)
        }
    }

    private var listContent: some View {
        List(results) { item in
            NavigationLink {
                ScrollView {
                    ScanResultContent(content: item, canRescan: true)
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.vertical, Theme.Spacing.m)
                }
                .background(canvasBackground.ignoresSafeArea())
                .navigationTitle(L10n.Result.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .tabBar)
            } label: {
                HStack(spacing: Theme.Spacing.s) {
                    ContentTypeBadge(type: item.type, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayHost ?? item.type.localizedName)
                            .font(Theme.Typography.bodyEmphasis)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .lineLimit(1)
                        Text(item.summary)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, Theme.Spacing.xxs)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(canvasBackground.ignoresSafeArea())
        .navigationTitle(L10n.Result.multipleTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// 结果正文：类型、内容、操作。历史和扫描共用。
struct ScanResultContent: View {
    let content: ScanContent
    /// 刚扫到的结果：在头部补一条「已存历史」，让"保存"这件事看得见，
    /// 而不是要用户自己切到 Histórico 去确认。
    var justScanned: Bool = false
    /// 旧参数，保留给调用点兼容。重构后不再有「重新扫描」按钮（下拉 / 关闭就是再扫一次）。
    var canRescan: Bool = false
    /// sheet 模式：正文自己滚动、操作栏钉在底部；inline 模式（历史详情 / 多码列表）：操作栏跟在正文后面。
    var pinsActions: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 入场：判定环从 0 画到 1，各段「对焦」进场。只在刚扫到时播放。
    @State private var entered = false
    @State private var ringProgress: CGFloat = 0
    @State private var verdictRevealed = false
    @State private var presentedContentID: UUID?

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var subscriptions: SubscriptionManager

    @State private var didCopy = false
    @State private var resetTask: Task<Void, Never>?
    @State private var didCopyPassword = false
    @State private var copyPasswordTask: Task<Void, Never>?
    @State private var stampVisible = false
    @State private var isConnectingWiFi = false
    @State private var otpBound = false
    @State private var wifiAlert: WiFiJoinAlert?
    @State private var trustedHosts = RiskStore.whitelist

    /// 联系人 / 日程走系统编辑器。用枚举而不是两个 Bool：
    /// `sheet(isPresented:)` 里再判 `if let`，解析失败就会弹出一个空白 sheet。
    private enum ComposerSheet: Identifiable {
        case contact(ContactCard)
        case event(CalendarEvent)

        var id: String {
            switch self {
            case .contact(let card):
                return "contact-\(card.name)-\(card.phone)"
            case .event(let event):
                return "event-\(event.summary)-\(event.start?.timeIntervalSince1970 ?? 0)"
            }
        }
    }

    @State private var composer: ComposerSheet?
    /// 结果卡片里被复制的字段（IBAN / 加密地址）。共用一份状态，只允许一个高亮。
    @State private var copiedField: String?
    @State private var copyFieldTask: Task<Void, Never>?
    /// 结果页 PRO 提示已经露出的次数。只在前几次扫描时出现，之后彻底消失——
    /// 每次都弹就变成骚扰，和「不搞套路」的定位冲突。
    @AppStorage("scan.proHint.count") private var proHintCount = 0

    private var parsedWiFi: WiFiNetwork? {
        guard content.type == .wifi else { return nil }
        return WiFiNetwork.parse(content.rawValue)
    }

    private var parsedContact: ContactCard? {
        guard content.type == .contact else { return nil }
        return ContactCard.parse(content.rawValue)
    }

    private var parsedEvent: CalendarEvent? {
        guard content.type == .event else { return nil }
        return CalendarEvent.parse(content.rawValue)
    }

    /// 邮件码一律拆成收件人/主题/正文来显示。
    /// 之前只在这两项非空时才拆，结果 `mailto:a@b.pt` 会退回「内容: mailto:a@b.pt」——
    /// 明明能解析出收件人，没必要把协议头摊给用户看。
    private var parsedMail: MailMessage? {
        guard content.type == .email else { return nil }
        return MailMessage.parse(content.rawValue)
    }

    private var parsedPayment: SEPAPayment? {
        guard content.type == .payment else { return nil }
        return SEPAPayment.parse(content.rawValue)
    }

    private var parsedOTP: OTPAccount? {
        content.type == .otp ? OTPAuthURI.parse(content.rawValue) : nil
    }

    private var parsedCrypto: CryptoPayment? {
        guard content.type == .crypto else { return nil }
        return CryptoPayment.parse(content.rawValue)
    }

    private func isTrusted(_ host: String?) -> Bool {
        guard let host else { return false }
        let lower = host.lowercased()
        return trustedHosts.contains { lower == $0 || lower.hasSuffix(".\($0)") }
    }

    /// 刚扫到且没开「减弱动态效果」才播入场；其余情况直接显示最终状态。
    private var animatesEntrance: Bool { justScanned && !reduceMotion }
    private var isEntered: Bool { entered || !animatesEntrance }

    var body: some View {
        Group {
            if pinsActions {
                ScrollView {
                    mainColumn
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, Theme.Spacing.xs)
                        .padding(.bottom, Theme.Spacing.l)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .modifier(
                    BottomActionBar {
                        actionBar
                            .padding(.horizontal, Theme.Spacing.pageMargin)
                            .padding(.top, Theme.Spacing.s)
                            .padding(.bottom, Theme.Spacing.m)
                            .focusIn(3, active: isEntered, reduceMotion: reduceMotion)
                    }
                )
                .background {
                    Theme.Result.backdrop.ignoresSafeArea()
                        .overlay(alignment: .top) {
                            ResultAmbientGlow(color: verdictColor, lit: isEntered, reduceMotion: reduceMotion)
                        }
                }
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    mainColumn
                    actionBar
                }
            }
        }
        .task(id: content.id) { await runEntrance() }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced {
                entered = true
                ringProgress = 1
                verdictRevealed = true
                stampVisible = true
            }
        }
        // 计数放在 onDisappear：放 onAppear 会在第 3 次扫描时把 count 顶到 3，
        // 触发 body 重算，提示当场闪一下就消失。
        .onDisappear {
            resetTask?.cancel()
            copyPasswordTask?.cancel()
            copyFieldTask?.cancel()
            if justScanned && !subscriptions.isPremium {
                proHintCount += 1
            }
        }
        .alert(item: $wifiAlert) { alert in
            let message = alert.detail.map { Text($0) }
            if alert.opensSettings {
                return Alert(
                    title: Text(alert.title),
                    message: message,
                    primaryButton: .default(Text(L10n.Scanner.permissionOpenSettings)) { openSystemSettings() },
                    secondaryButton: .cancel(Text(L10n.Common.cancel))
                )
            }
            return Alert(title: Text(alert.title), message: message,
                         dismissButton: .default(Text(L10n.Common.ok)))
        }
        // 系统编辑器用一个枚举承载：`isPresented + if let` 在解析失败时会弹出空白 sheet。
        .sheet(item: $composer) { sheet in
            switch sheet {
            case .contact(let card):
                ContactComposer(card: card) { composer = nil }
                    .ignoresSafeArea()
            case .event(let event):
                EventComposer(event: event) { composer = nil }
                    .ignoresSafeArea()
            }
        }
        #if DEBUG
        // `LEITORQR_WIFI_ALERT=restricted|failed` 直接弹对应提示，用于验收文案
        // （simctl 点不了按钮，真实连接在模拟器上也没什么可连的）。
        // 必须延后一拍：alert 的 presentation 在视图刚挂载时还没就绪，同步赋值会被吞掉。
        .task {
            let demo = DebugLaunchOptions.wifiAlert
            guard demo == "restricted" || demo == "failed" else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            if demo == "restricted" {
                wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiRestricted,
                                          detail: L10n.Result.wifiRestrictedDetail)
            } else {
                wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiFailed,
                                          detail: L10n.Result.wifiFailedDetail)
            }
        }
        // 系统编辑器同样点不出来，这里直接拉起用于截图验收。
        .task {
            guard let compose = DebugLaunchOptions.autoCompose else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            switch compose {
            case "contact":
                if let card = parsedContact { composer = .contact(card) }
            case "event":
                if let event = parsedEvent { composer = .event(event) }
            default:
                break
            }
        }
        #endif
    }

    // MARK: - 正文

    private var mainColumn: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            hero
                .focusIn(0, active: isEntered, reduceMotion: reduceMotion)

            // 网址先给判定细节，再给内容：quishing 防护的价值必须在第一屏被看见。
            if content.type == .url {
                riskCard
                    .focusIn(1, active: isEntered, reduceMotion: reduceMotion)
            }

            contentCard
                .focusIn(2, active: isEntered, reduceMotion: reduceMotion)

            if showsProHint {
                proHint
                    .focusIn(3, active: isEntered, reduceMotion: reduceMotion)
            }
        }
    }

    @MainActor
    private func runEntrance() async {
        guard animatesEntrance else {
            entered = true
            ringProgress = 1
            verdictRevealed = true
            stampVisible = true
            return
        }
        guard presentedContentID != content.id else { return }
        presentedContentID = content.id
        // 同一容器换结果时重新入场；先提交初始帧，避免 sheet 出现时动画已跳到末帧。
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            entered = false
            ringProgress = 0
            verdictRevealed = false
            stampVisible = false
        }
        do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
        guard !Task.isCancelled, !reduceMotion else { return }
        entered = true
        withAnimation(Theme.Result.ringDraw.delay(0.08)) {
            ringProgress = 1
        }
        // 等描绘真正结束后再揭示结论，避免「还在检查，已出现结论」的时序。
        do { try await Task.sleep(for: Theme.Result.verdictDelay) } catch { return }
        guard !Task.isCancelled else { return }
        withAnimation(Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion)) {
            verdictRevealed = true
            stampVisible = true
        }
    }

    // MARK: - 头部（判定环 + 标题）

    /// 居中的头部：判定环里是类型图标，环的颜色就是结论（网址 = 风险等级，其余 = 类型色）；
    /// 下面一行元信息，再下面是最重要的那一句（域名 / Wi-Fi 名 / 姓名 / 日程标题…）。
    private var hero: some View {
        VStack(spacing: Theme.Result.heroSpacing) {
            VerdictRing(
                type: content.type,
                ringColor: verdictColor,
                badgeSymbol: verdictBadge,
                progress: animatesEntrance ? ringProgress : 1,
                revealed: verdictRevealed || !animatesEntrance,
                animates: animatesEntrance
            )
            .sensoryFeedback(.impact(weight: .light), trigger: verdictRevealed) { _, new in justScanned && new }

            VStack(spacing: Theme.Spacing.s) {
                resultMetadata

                Text(heroTitle)
                    .font(
                        content.type == .url ? Theme.Result.domainTitle : Theme.Result.heroTitle
                    )
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if justScanned && content.type != .otp {
                savedStamp
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.xs)
        .padding(.bottom, Theme.Spacing.s)
    }

    /// 头部大标题：网址显示真实域名（等宽，quishing 的核心就是让人看清真实目标），其余用解析后的一句话。
    private var heroTitle: String {
        if content.type == .url, let host = content.displayHost { return host }
        // 长文本留在正文里完整阅读，头部只承担标题，避免重复两遍整段内容。
        if content.type == .text { return content.type.localizedName }
        let summary = content.readableSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        return summary.isEmpty ? content.type.localizedName : summary
    }

    private var resultMetadata: some View {
        Text([content.type.localizedName, formatAndSource].joined(separator: " · "))
            .foregroundStyle(Theme.Palette.textSecondary)
            .multilineTextAlignment(.center)
            .font(.caption.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var formatAndSource: String {
        [content.barcodeFormat?.displayName, content.source.localizedName]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// 网址的风险等级（白名单命中按低风险算）；其余类型为 nil。
    private var verdictLevel: QRRiskLevel? {
        guard content.type == .url, let url = content.openableURL else { return nil }
        return isTrusted(url.host) ? .low : QRRiskAnalyzer.analyze(url).level
    }

    private var verdictColor: Color {
        verdictLevel.map { riskFill($0) } ?? content.type.tint
    }

    private var verdictBadge: String? {
        switch verdictLevel {
        case .low?: return "checkmark.circle.fill"
        case .medium?: return "exclamationmark.circle.fill"
        case .high?: return "xmark.circle.fill"
        case nil: return nil
        }
    }

    /// 「已存历史」提示。带一点入场动画：稍晚出现、从上方落位，
    /// 让人感觉"刚刚存进去"，而不是页面上本来就印着一行字。
    private var savedStamp: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            ZStack {
                Circle()
                    .fill(Theme.Palette.success)
                    .frame(width: 14, height: 14)
                    .scaleEffect(stampVisible || reduceMotion ? 1 : 0.4)
                CheckmarkMark(size: 8)
                    .foregroundStyle(Color.white)
            }
            Text(L10n.Result.savedToHistory)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(Theme.Palette.textSecondary)
        .padding(.horizontal, Theme.Spacing.xs)
        .padding(.vertical, 5)
        .background(Theme.Palette.success.opacity(0.06), in: Capsule())
        .opacity(stampVisible ? 1 : 0)
        .offset(y: stampVisible || reduceMotion ? 0 : -6)
    }

    private var contentCard: some View {
        Group {
            if let account = parsedOTP {
                otpCodeCard(account)
            } else if let network = parsedWiFi {
                wifiCard(network)
            } else if let card = parsedContact {
                contactCard(card)
            } else if let event = parsedEvent {
                eventCard(event)
            } else if let payment = parsedPayment {
                paymentCard(payment)
            } else if let crypto = parsedCrypto {
                cryptoCard(crypto)
            } else if let mail = parsedMail {
                mailCard(mail)
            } else {
                genericContentCard
            }
        }
    }

    /// 验证器码：像系统相机交给「密码」App 一样，扫到即自动添加，并直接显示实时动态码。
    private func otpCodeCard(_ account: OTPAccount) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let code = OTPGenerator.code(for: account, at: context.date)
            let remaining = OTPGenerator.secondsRemaining(for: account, at: context.date)
            let fraction = Double(remaining) / Double(max(1, account.period))
            Button { copyOTPCode(code) } label: {
                HStack(spacing: Theme.Spacing.s) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(L10n.ResultType.otp)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text(groupedOTP(code))
                            .font(.system(size: 34, weight: .semibold, design: .monospaced))
                            .foregroundStyle(account.kind == .totp && remaining <= 5 ? Color.red : Theme.Palette.primary)
                            .contentTransition(.numericText())
                    }
                    Spacer()
                    if didCopy {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.green)
                    } else if account.kind == .totp {
                        ZStack {
                            Circle().stroke(Theme.Palette.textSecondary.opacity(0.2), lineWidth: 3)
                            Circle().trim(from: 0, to: fraction)
                                .stroke(Theme.Palette.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(remaining)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .frame(width: 36, height: 36)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Result.copy)
        }
        .modifier(ResultCardSurface())
        .task { autoBindOTP(account) }
    }

    private func groupedOTP(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return String(code.prefix(3)) + " " + String(code.suffix(3))
    }

    /// 刚扫到就写入 Keychain；同一账号已存在则只标记为已添加，不重复写。
    private func autoBindOTP(_ account: OTPAccount) {
        guard justScanned, !otpBound else { return }
        if OTPKeychainStore.contains(account) { otpBound = true; return }
        otpBound = OTPKeychainStore.save(account)
    }

    /// 动态码走敏感剪贴板（仅本机、会过期），不经过 Handoff。
    private func copyOTPCode(_ code: String) {
        SensitivePasteboard.copy(code)
        withAnimation(Theme.Motion.fade) { didCopy = true }
        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) { didCopy = false }
        }
    }

    /// Wi-Fi 结果不能摊原始负载：`WIFI:T:WPA;S:…;P:…;;` 对用户等于乱码，
    /// 而且自动连接失败时（自签名没有 Hotspot 权限）他得靠这页的信息手动加入网络，
    /// 所以 SSID、密码、加密方式必须拆开逐行给出，密码还得能一键复制。
    private func wifiCard(_ network: WiFiNetwork) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "wifi")
                    .font(.system(size: 12, weight: .semibold))
                Text(L10n.Result.wifiInfoTitle)
                    .font(Theme.Typography.caption.weight(.semibold))
                Spacer(minLength: 0)
                if network.isHidden {
                    Text(L10n.Result.wifiHidden)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.Palette.textSecondary.opacity(0.12), in: Capsule())
                }
            }
            .foregroundStyle(Theme.Palette.textSecondary)

            wifiRow(L10n.Result.wifiSSID, value: network.ssid)

            if !network.password.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(L10n.Result.wifiPassword)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .frame(width: 68, alignment: .leading)

                    Text(network.password)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: Theme.Spacing.xs)

                    Button {
                        // 密码来自二维码：不进跨设备接力、90 秒过期，避免被其他 App 捞走。
                        SensitivePasteboard.copy(network.password)
                        withAnimation(Theme.Motion.fade) { didCopyPassword = true }
                        copyPasswordTask?.cancel()
                        copyPasswordTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_400_000_000)
                            guard !Task.isCancelled else { return }
                            withAnimation(Theme.Motion.fade) { didCopyPassword = false }
                        }
                    } label: {
                        Image(systemName: didCopyPassword ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(didCopyPassword ? Theme.Palette.success : Theme.Palette.primary)
                            .frame(width: Theme.Layout.minTapTarget, height: Theme.Layout.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Result.wifiCopyPassword)
                }
            }

            wifiRow(L10n.Result.wifiSecurityLabel, value: wifiSecurityText(network.security))

            Text(L10n.Result.wifiManualHint)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .modifier(ResultCardSurface())
    }

    private func wifiRow(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Text(title)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .frame(width: 68, alignment: .leading)

            Text(value)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }

    private func wifiSecurityText(_ security: WiFiNetwork.Security) -> String {
        switch security {
        case .wpa: return L10n.Create.wifiSecurityWPA
        case .wep: return L10n.Create.wifiSecurityWEP
        case .open: return L10n.Create.wifiSecurityNone
        case .enterprise: return "EAP"
        }
    }

    // MARK: - 结构化内容卡片（联系人 / 日程 / 转账 / 加密地址）

    /// 卡片标题行。`trailing` 用来放币种、金额这类短标记。
    private func cardHeader(_ title: String, symbol: String, trailing: String? = nil) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
            Text(title)
                .font(Theme.Typography.caption.weight(.semibold))
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.Palette.textSecondary.opacity(0.12), in: Capsule())
            }
        }
        .foregroundStyle(Theme.Palette.textSecondary)
    }

    /// 字段用「标签在上、值在下」的竖排：`Beneficiário` / `Recipient` / `受益者` 长短
    /// 差得多，固定标签宽度在某个语言下必然被挤断。
    private func infoField(
        _ title: String,
        value: String,
        monospaced: Bool = false,
        copyKey: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(value)
                    .font(monospaced ? .system(.body, design: .monospaced) : Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                if let copyKey {
                    copyFieldButton(key: copyKey, value: value)
                }
            }
        }
    }

    private func copyFieldButton(key: String, value: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            withAnimation(Theme.Motion.fade) { copiedField = key }
            copyFieldTask?.cancel()
            copyFieldTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(Theme.Motion.fade) { copiedField = nil }
            }
        } label: {
            Image(systemName: copiedField == key ? "checkmark" : "doc.on.doc")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(copiedField == key ? Theme.Palette.success : Theme.Palette.primary)
                .frame(width: Theme.Layout.minTapTarget, height: Theme.Layout.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.Result.copy)
    }

    /// 联系人：先把「这是谁」摊清楚。加通讯录是写入操作，必须让用户看完再决定。
    private func contactCard(_ card: ContactCard) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            cardHeader(L10n.Result.contactTitle, symbol: "person.crop.circle")

            if !card.name.isEmpty {
                infoField(L10n.Result.contactName, value: card.name)
            }
            if !card.phone.isEmpty {
                infoField(L10n.Result.contactPhone, value: card.phone, monospaced: true)
            }
            if !card.email.isEmpty {
                infoField(L10n.Result.contactEmail, value: card.email)
            }
            if !card.organization.isEmpty {
                infoField(L10n.Result.contactOrg, value: card.organization)
            }
        }
        .modifier(ResultCardSurface())
    }

    /// 日程：时间必须写清楚，用户点「加入日历」前得知道会不会冲突。
    private func eventCard(_ event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            cardHeader(L10n.Result.eventTitle, symbol: "calendar")

            infoField(L10n.Result.eventSummary, value: event.summary)

            if let start = event.start {
                infoField(L10n.Result.eventStart, value: dateText(start))
            }
            if let end = event.end {
                infoField(L10n.Result.eventEnd, value: dateText(end))
            }
            if !event.location.isEmpty {
                infoField(L10n.Result.eventLocationField, value: event.location)
            }
        }
        .modifier(ResultCardSurface())
    }

    /// 欧洲账单付款码。iOS 起不了 SEPA 转账（没有开放银行接口），
    /// 这页的实际用途是「把 IBAN / 金额 / 参考号抄进手机银行」，所以字段要可复制。
    private func paymentCard(_ payment: SEPAPayment) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            cardHeader(L10n.Result.paymentTitle, symbol: "eurosign.circle",
                       trailing: payment.displayAmount.isEmpty ? nil : payment.displayAmount)

            if !payment.recipient.isEmpty {
                infoField(L10n.Result.paymentRecipient, value: payment.recipient)
            }
            infoField(L10n.Result.paymentIBAN, value: payment.iban,
                      monospaced: true, copyKey: "iban")
            if !payment.bic.isEmpty {
                infoField(L10n.Result.paymentBIC, value: payment.bic, monospaced: true)
            }
            if !payment.reference.isEmpty {
                infoField(L10n.Result.paymentReference, value: payment.reference)
            }

            Text(L10n.Result.paymentNote)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .modifier(ResultCardSurface())
    }

    /// 加密地址：地址长且不可逆，抄错一位钱就没了，所以整段等宽展示 + 一键复制。
    private func cryptoCard(_ crypto: CryptoPayment) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            cardHeader(L10n.Result.cryptoTitle, symbol: "bitcoinsign.circle",
                       trailing: crypto.currencyName)

            infoField(L10n.Result.cryptoAddress, value: crypto.address,
                      monospaced: true, copyKey: "address")

            if !crypto.amount.isEmpty {
                infoField(L10n.Result.cryptoAmount, value: crypto.amount)
            }
        }
        .modifier(ResultCardSurface())
    }

    /// 邮件码：收件人 / 主题 / 正文。正文可能很长，允许换行。
    private func mailCard(_ mail: MailMessage) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            cardHeader(L10n.Result.mailTitle, symbol: "envelope")

            infoField(L10n.Result.mailTo, value: mail.recipient)
            if !mail.subject.isEmpty {
                infoField(L10n.Result.mailSubject, value: mail.subject)
            }
            if !mail.body.isEmpty {
                infoField(L10n.Result.mailBody, value: mail.body)
            }
        }
        .modifier(ResultCardSurface())
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = LanguageManager.shared.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    // 验证器码的原文带 TOTP 密钥：界面上只显示打码后的版本，防止旁观或截图泄露。
    private var displayedRawValue: String {
        guard content.type == .otp else { return content.rawValue }
        return content.rawValue.replacingOccurrences(
            of: "(?i)(secret=)[^&]*", with: "$1••••••••", options: .regularExpression
        )
    }

    private var genericContentCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            cardHeader(L10n.Result.contentLabel, symbol: content.type == .url ? "link" : "text.alignleft",
                       trailing: content.openableURL?.scheme?.uppercased())

            Text(displayedRawValue)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.textPrimary)
                .tint(Theme.Palette.primary)
                .lineSpacing(4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        }
        .modifier(ResultCardSurface())
    }

    /// 端侧链接特征核对。只提示值得核对的点，不拦截、不判定安全。
    /// 真实域名用等宽大字突出——quishing 的核心就是让人看不清实际目标。
    /// 判定用整块浅色铺底（安全=薄荷、待核对=琥珀、风险=红），一眼就能分出三态。
    private var riskCard: some View {
        let assessment = content.openableURL.map { QRRiskAnalyzer.analyze($0) }
        return Group {
            if let url = content.openableURL, let assessment {
                let trusted = isTrusted(url.host)
                let knownSafe = !trusted && SafeDomainCatalog.isTrusted(url.host ?? "")
                let tone = trusted ? QRRiskLevel.low : assessment.level
                VStack(alignment: .leading, spacing: 0) {
                    riskHeader(tone: tone, trusted: trusted, knownSafe: knownSafe)
                        .padding(.bottom, Theme.Spacing.xs)

                    if trusted {
                        Text(L10n.Result.riskTrustedDetail)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    } else if knownSafe {
                        Text(L10n.Result.riskKnownSafeDetail)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if assessment.findings.isEmpty {
                        Text(L10n.Result.riskNone)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    } else {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            ForEach(assessment.findings.prefix(4), id: \.key) { finding in
                                HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                                    Circle()
                                        .fill(riskFill(finding.level))
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 5)
                                    Text(finding.localized)
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(Theme.Palette.textPrimary.opacity(0.82))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }

                    // 加白名单：仅 PRO。用户主动点开付费墙，不受冷却期限制。
                    if !trusted, let host = url.host {
                        Button {
                            if subscriptions.isPremium {
                                withAnimation(Theme.Motion.smooth) { addToWhitelist(host) }
                            } else {
                                PaywallTriggerManager.shared.triggerFeatureGate("security.whitelist")
                            }
                        } label: {
                            HStack(spacing: Theme.Spacing.xs) {
                                Label(whitelistActionLabel, systemImage: "checkmark.shield")
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: Theme.Spacing.xxs)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            .font(Theme.Typography.caption.weight(.medium))
                            .frame(minHeight: Theme.Layout.minTapTarget, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .foregroundStyle(Theme.Palette.primary)
                        .buttonStyle(ResultTextControlStyle())
                    }

                    Text(L10n.Result.riskDisclaimer)
                        .font(.caption2)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, trusted || url.host == nil ? Theme.Spacing.xs : 0)
                }
                .modifier(ResultCardSurface(tint: riskFill(tone)))
                .animation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion), value: trusted)
                .sensoryFeedback(.success, trigger: trusted) { _, new in new }
                .task(id: url.absoluteString) {
                    // 每次展示结果页记一条核对历史；白名单命中也要记，便于回溯。
                    RiskStore.record(assessment: assessment, url: url, in: modelContext)
                }
            }
        }
    }

    private func riskHeader(tone: QRRiskLevel, trusted: Bool, knownSafe: Bool) -> some View {
        let title = Label {
            Text(L10n.Result.riskTitle)
                .foregroundStyle(Theme.Palette.textPrimary)
        } icon: {
            Image(systemName: trusted || knownSafe ? "checkmark.shield.fill" : riskSymbol(tone))
                .foregroundStyle(riskColor(tone))
                .imageScale(.large)
        }
        .font(Theme.Typography.bodyEmphasis)
        let badge = Text(trusted ? L10n.Result.riskTrusted : (knownSafe ? L10n.Result.riskKnownSafe : riskLabel(tone)))
            .font(.caption.weight(.semibold))
            .foregroundStyle(riskColor(tone))
            .padding(.horizontal, Theme.Spacing.xs)
            .padding(.vertical, Theme.Spacing.xxs)
            .background(riskFill(tone).opacity(0.12), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                title.fixedSize()
                Spacer(minLength: 0)
                badge.fixedSize()
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                title
                badge
            }
        }
    }

    /// 高风险且未信任的网址：主按钮降级成危险色描边，不再用实心主色诱导点击。
    private var isHighRiskURL: Bool {
        guard let url = content.openableURL, !isTrusted(url.host) else { return false }
        return QRRiskAnalyzer.analyze(url).level == .high
    }

    private func addToWhitelist(_ host: String) {
        guard RiskStore.addToWhitelist(host) else { return }
        trustedHosts = RiskStore.whitelist
    }

    /// 「加入信任」按钮的文案。
    ///
    /// 资产里这条串自带 `(PRO)` 后缀（用来告诉免费用户这是付费功能），
    /// 但已购用户看到的是「（付费功能标记）」，读起来像功能还没解锁。
    /// `PRO` 是品牌词、所有语言都保持原文，所以直接按括号切掉是安全的；
    /// 免费用户仍然看到完整标注。
    private var whitelistActionLabel: String {
        let full = L10n.Result.riskAddWhitelist
        guard subscriptions.isPremium else { return full }
        return full.replacingOccurrences(
            of: #"\s*[（(]\s*PRO\s*[）)]"#,
            with: "",
            options: .regularExpression
        )
    }

    /// 文字 / 图标用的风险色（安全态用对比度足够的 successText）。
    private func riskColor(_ level: QRRiskLevel) -> Color {
        switch level {
        case .low: return Theme.Palette.successText
        case .medium: return Theme.Palette.warning
        case .high: return Theme.Palette.error
        }
    }

    /// 铺底 / 圆点用的风险色。
    private func riskFill(_ level: QRRiskLevel) -> Color {
        switch level {
        case .low: return Theme.Palette.success
        case .medium: return Theme.Palette.warning
        case .high: return Theme.Palette.error
        }
    }

    private func riskLabel(_ level: QRRiskLevel) -> String {
        switch level {
        case .low: return L10n.Result.riskLow
        case .medium: return L10n.Result.riskMedium
        case .high: return L10n.Result.riskHigh
        }
    }

    private func riskSymbol(_ level: QRRiskLevel) -> String {
        switch level {
        case .low: return "shield.checkered"
        case .medium: return "exclamationmark.shield"
        case .high: return "exclamationmark.shield.fill"
        }
    }

    /// Day 0 软钩子。
    ///
    /// RevenueCat 2026 的数据：89.4% 的试用启动发生在安装当天，当天没开始就基本不再回来。
    /// 而原本的付费墙要等「历史满 10 条」才出现，绝大多数用户一辈子见不到。
    /// 这里在**刚扫完的结果页**补一条提示：不拦截、不倒计时、不遮挡任何按钮，
    /// 用户点不点都能继续用——硬付费墙转化是 freemium 的 5 倍，但那是另一门生意。
    private var proHint: some View {
        Button {
            PaywallTriggerManager.shared.triggerFeatureGate("result.proHint")
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.primary)
                    .frame(width: 26, height: 26)
                    .background(Theme.Palette.primary.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.Result.proHintTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .multilineTextAlignment(.leading)

                    Text(L10n.Result.proHintBody)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: Theme.Spacing.xs)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Theme.Palette.surface,
                in: RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)
                    .strokeBorder(Theme.Palette.primary.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(L10n.Result.proHintCTA)
    }

    /// 只在前 3 次「扫描后弹出的结果页」露出，历史详情里不出现。
    private var showsProHint: Bool {
        justScanned && !subscriptions.isPremium && proHintCount < 3
    }

    // MARK: - 操作栏

    /// 一个按内容类型变化的主操作。
    private struct ResultAction: Identifiable {
        let id: String
        let title: String
        let symbol: String
        var isCaution = false
        var isBusy = false
        let perform: () -> Void
    }

    /// 本条内容可用的主操作，按重要性排序。第一个做成大按钮，其余收进左侧的玻璃圆钮。
    private var primaryActions: [ResultAction] {
        var list: [ResultAction] = []
        if let url = content.openableURL {
            list.append(ResultAction(
                id: "open",
                title: L10n.Result.openExternal,
                symbol: isHighRiskURL ? "exclamationmark.triangle" : "safari",
                isCaution: isHighRiskURL
            ) { openExternally(url) })
        }
        if let network = parsedWiFi {
            list.append(ResultAction(
                id: "wifi",
                title: isConnectingWiFi ? L10n.Result.wifiConnecting : L10n.Result.wifiConnect,
                symbol: "wifi",
                isBusy: isConnectingWiFi
            ) { Task { await connect(network) } })
        }
        if let action = content.externalAction {
            list.append(ResultAction(id: "external", title: action.title, symbol: action.symbol) {
                openExternally(action)
            })
        }
        if let card = parsedContact {
            list.append(ResultAction(id: "contact", title: L10n.Result.contactAdd, symbol: "person.crop.circle.badge.plus") {
                addContact(card)
            })
        }
        if let event = parsedEvent {
            list.append(ResultAction(id: "event", title: L10n.Result.eventAdd, symbol: "calendar.badge.plus") {
                addEvent(event)
            })
        }
        if let crypto = parsedCrypto {
            list.append(ResultAction(id: "wallet", title: L10n.Result.cryptoOpenWallet, symbol: "wallet.pass") {
                openWallet(crypto)
            })
        }
        if let account = parsedOTP {
            let already = otpBound || OTPKeychainStore.contains(account)
            list.insert(ResultAction(
                id: "otp",
                title: already ? L10n.Result.otpAdded : L10n.Result.otpAdd,
                symbol: already ? "checkmark.shield" : "lock.rotation"
            ) {
                guard !already else { return }
                otpBound = OTPKeychainStore.save(account)
            }, at: 0)
        }
        return list
    }

    /// 左边一排玻璃圆钮（其余操作 · 复制 · 分享），右边一颗撑满的主按钮。
    /// 纯文本 / 条码没有主操作时，「复制」升为主按钮。
    private var actionBar: some View {
        let actions = primaryActions
        let main = actions.first
        let extras = actions.dropFirst()

        return GlassGroup(spacing: Theme.Spacing.s) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: Theme.Spacing.s) {
                    HStack(spacing: Theme.Spacing.s) {
                        secondaryActions(main: main, extras: Array(extras))
                    }
                    primaryButton(main)
                }
            } else {
                HStack(spacing: Theme.Spacing.s) {
                    secondaryActions(main: main, extras: Array(extras))
                    primaryButton(main)
                }
            }
        }
        .sensoryFeedback(.success, trigger: didCopy) { _, new in new }
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: didCopy)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: isConnectingWiFi)
    }

    @ViewBuilder
    private func secondaryActions(main: ResultAction?, extras: [ResultAction]) -> some View {
        ForEach(extras) { action in
            circleButton(symbol: action.symbol, label: action.title, action: action.perform)
        }
        if main != nil && content.type != .otp {
            circleButton(
                symbol: didCopy ? "checkmark" : "doc.on.doc",
                label: didCopy ? L10n.Result.copied : L10n.Result.copy,
                highlighted: didCopy,
                action: copyValue
            )
        }
        if content.type != .otp {
            ShareLink(item: content.rawValue) {
                circleIcon(symbol: "square.and.arrow.up", highlighted: false)
            }
            .buttonStyle(ResultControlStyle())
            .accessibilityLabel(L10n.Result.share)
        }
    }

    @ViewBuilder
    private func primaryButton(_ main: ResultAction?) -> some View {
        if let main {
            mainButton(main)
        } else {
            mainButton(ResultAction(
                id: "copy",
                title: didCopy ? L10n.Result.copied : L10n.Result.copy,
                symbol: didCopy ? "checkmark" : "doc.on.doc"
            ) { copyValue() })
        }
    }

    private func mainButton(_ action: ResultAction) -> some View {
        Button(action: action.perform) {
            HStack(spacing: Theme.Spacing.xs) {
                if action.isBusy {
                    ProgressView().tint(action.isCaution ? Theme.Palette.error : .white)
                } else {
                    Image(systemName: action.symbol)
                        .contentTransition(.symbolEffect(.replace))
                }
                Text(action.title)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
            }
            .font(Theme.Typography.button)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: Theme.Result.actionHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(ResultControlStyle(primary: true, caution: action.isCaution))
        .disabled(action.isBusy)
    }

    private func circleButton(
        symbol: String,
        label: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            circleIcon(symbol: symbol, highlighted: highlighted)
        }
        .buttonStyle(ResultControlStyle(highlighted: highlighted))
        .accessibilityLabel(label)
    }

    private func circleIcon(symbol: String, highlighted: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(highlighted ? Theme.Palette.successText : Theme.Palette.textPrimary)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: Theme.Result.actionHeight, height: Theme.Result.actionHeight)
            .contentShape(Rectangle())
    }

    private func openExternally(_ url: URL) {
        guard UIApplication.shared.canOpenURL(url) else {
            wifiAlert = WiFiJoinAlert(title: L10n.Result.actionFailed,
                                      detail: L10n.Result.actionFailedDetail)
            return
        }
        UIApplication.shared.open(url, options: [:]) { success in
            guard !success else { return }
            Task { @MainActor in
                wifiAlert = WiFiJoinAlert(title: L10n.Result.actionFailed,
                                          detail: L10n.Result.actionFailedDetail)
            }
        }
    }

    private func openExternally(_ action: ScanExternalAction) {
        openExternally(action.url)
    }

    /// 加密钱包的 scheme（`bitcoin:` 等）不在 `LSApplicationQueriesSchemes` 里，
    /// `canOpenURL` 一律返回 false，所以这里**不能**先探测，只能直接 open 再处理失败。
    private func openWallet(_ crypto: CryptoPayment) {
        // 走 openURI：剥掉 r=/req-* 参数，别让钱包去拉攻击者可控的支付请求 URL。
        guard let url = crypto.openURI else { return }
        UIApplication.shared.open(url, options: [:]) { success in
            guard !success else { return }
            Task { @MainActor in
                wifiAlert = WiFiJoinAlert(title: L10n.Result.actionFailed,
                                          detail: L10n.Result.actionFailedDetail)
            }
        }
    }

    // 两个 add 都要标 @MainActor：`Task { }` 继承创建时的 actor 上下文，
    // 方法不加隔离的话，`await` 回来再改 @State 就不保证在主线程上。
    @MainActor
    private func addContact(_ card: ContactCard) {
        Task {
            guard await ContactAccess.request() else {
                wifiAlert = WiFiJoinAlert(title: L10n.Result.contactAccessDenied,
                                          detail: L10n.Result.contactAccessDeniedDetail,
                                          opensSettings: true)
                return
            }
            composer = .contact(card)
        }
    }

    @MainActor
    private func addEvent(_ event: CalendarEvent) {
        Task {
            guard await CalendarAccess.requestWriteOnly() else {
                wifiAlert = WiFiJoinAlert(title: L10n.Result.eventAccessDenied,
                                          detail: L10n.Result.eventAccessDeniedDetail,
                                          opensSettings: true)
                return
            }
            composer = .event(event)
        }
    }

    /// 权限被拒时唯一的出路就是系统设置。少了这个按钮，用户只能自己去找。
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func connect(_ network: WiFiNetwork) async {
        isConnectingWiFi = true
        defer { isConnectingWiFi = false }
        let result = await WiFiConnector.join(network)
        switch result {
        case .joined:
            wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiJoined,
                                      detail: String(format: L10n.Result.wifiJoinedDetail, network.ssid))
        case .userDenied:
            wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiDenied,
                                      detail: L10n.Result.wifiDeniedDetail)
        case .invalidCredentials:
            wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiFailed,
                                      detail: L10n.Result.wifiInvalidDetail)
        case .unsupported:
            wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiUnsupported,
                                      detail: L10n.Result.wifiUnsupportedDetail)
        case .notPermitted:
            // 自签名 / 个人账号没有 Hotspot Configuration 权限。
            // 别报「请检查网络是否在范围内」——网络可能就在手边，是 App 连不了。
            wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiRestricted,
                                      detail: L10n.Result.wifiRestrictedDetail)
        case .failed:
            wifiAlert = WiFiJoinAlert(title: L10n.Result.wifiFailed,
                                      detail: L10n.Result.wifiFailedDetail)
        }
    }

    private func copyValue() {
        // Wi-Fi 码的原文里带密码，走敏感剪贴板；其余内容保留普通复制的跨设备接力。
        if content.type == .wifi || content.type == .otp {
            SensitivePasteboard.copy(content.rawValue)
        } else {
            UIPasteboard.general.string = content.rawValue
        }
        withAnimation(Theme.Motion.fade) { didCopy = true }

        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) { didCopy = false }
        }
    }

    @Environment(\.dismiss) private var dismiss
}

// MARK: - 判定环

/// 一次性描环、结论角标与扩散光。静态结果不重复播放，减弱动态效果时直接展示结论。
private struct VerdictRing: View {
    let type: ScanContentType
    let ringColor: Color
    let badgeSymbol: String?
    let progress: CGFloat
    let revealed: Bool
    let animates: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rippleProgress: CGFloat = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(ringColor.opacity(0.35), lineWidth: 1)
                .scaleEffect(1 + rippleProgress * 0.34)
                .opacity(revealed && animates && !reduceMotion ? 1 - rippleProgress : 0)
            Circle()
                .fill(ringColor.opacity(0.16))
                .blur(radius: 16)
                .padding(4)
            Circle()
                .stroke(ringColor.opacity(0.16), lineWidth: 4.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(ringColor.gradient, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: ringColor.opacity(0.52), radius: 8)
            Circle()
                .fill(LinearGradient(colors: [type.tint.opacity(0.15), type.tint.opacity(0.035)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(
                    LinearGradient(colors: [type.tint.opacity(0.24), type.tint.opacity(0.06)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
                .padding(10)
            Image(systemName: type.icon)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(type.tint)
                .scaleEffect(revealed || reduceMotion ? 1 : 0.92)
                .animation(Theme.Motion.resolve(Theme.Motion.success, reduceMotion: reduceMotion), value: revealed)
        }
        .frame(width: Theme.Result.ringSize, height: Theme.Result.ringSize)
        .overlay(alignment: .bottomTrailing) {
            if let badgeSymbol, revealed {
                Image(systemName: badgeSymbol)
                    .font(.system(size: 25, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, ringColor)
                    .background(Theme.Result.backdrop, in: Circle())
                    .offset(x: 1, y: 1)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .onChange(of: revealed) { _, done in
            if !done { rippleProgress = 0 }
            guard done, animates, !reduceMotion else { return }
            withAnimation(Theme.Result.ripple) { rippleProgress = 1 }
        }
        .accessibilityHidden(true)
    }
}

/// 只在顶部保留柔和的语义色，正文和操作区维持稳定对比度。
private struct ResultAmbientGlow: View {
    let color: Color
    let lit: Bool
    let reduceMotion: Bool

    var body: some View {
        RadialGradient(colors: [color.opacity(0.22), color.opacity(0.075), .clear],
                       center: .top, startRadius: 0, endRadius: 350)
            .frame(height: 380)
            .frame(maxWidth: .infinity)
            .opacity(lit ? 1 : 0)
            .animation(Theme.Motion.resolve(Theme.Result.ambient, reduceMotion: reduceMotion), value: lit)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 结果内容用实色承载，细边界与低饱和语义底色保持层次。
private struct ResultCardSurface: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Result.cardRadius, style: .continuous)
        content
            .padding(Theme.Result.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(LinearGradient(colors: [Theme.Result.surfaceHighlight, Theme.Result.surface],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                if let tint { shape.fill(tint.opacity(0.105)) }
            }
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [tint?.opacity(0.26) ?? Theme.Result.edge,
                                        tint?.opacity(0.08) ?? Theme.Result.edge.opacity(0.38)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.1), radius: 12, y: 6)
    }
}

/// 文本操作只轻微改变透明度，不让整张信息卡跟着缩放。
private struct ResultTextControlStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(Theme.Motion.resolve(Theme.Motion.fade, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// 原生玻璃用于功能控件；高风险操作始终是描边，按压与成功色变化保持同一节奏。
private struct ResultControlStyle: ButtonStyle {
    var primary = false
    var caution = false
    var highlighted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        decorated(configuration.label)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: configuration.isPressed)
    }

    @ViewBuilder
    private func decorated<Label: View>(_ label: Label) -> some View {
        if caution {
            label
                .foregroundStyle(Theme.Palette.error)
                .background(Theme.Palette.error.opacity(0.035), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.Palette.error.opacity(0.85), lineWidth: 1.25))
        } else if primary {
            label
                .foregroundStyle(.white)
                .background(Theme.Palette.primaryFill.gradient, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                .shadow(color: Theme.Palette.primaryFill.opacity(0.18), radius: 10, y: 4)
        } else {
            label.glassSurface(.circle, tint: highlighted ? Theme.Palette.success.opacity(0.12) : nil)
        }
    }
}

// MARK: - 对焦式入场

/// 「对焦」入场：从轻微模糊、略小、略低的位置变清晰，像镜头对上焦。按序号错开 70ms。
/// 减弱动态效果时只做淡入。
private struct FocusIn: ViewModifier {
    let index: Int
    let active: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(active ? 1 : 0)
            .blur(radius: active || reduceMotion ? 0 : 3)
            .scaleEffect(active || reduceMotion ? 1 : 0.985, anchor: .top)
            .offset(y: active || reduceMotion ? 0 : 10)
            .animation(
                Theme.Motion.resolve(Theme.Result.settle, reduceMotion: reduceMotion)
                    .delay(reduceMotion ? 0 : 0.06 + Double(index) * 0.07),
                value: active
            )
    }
}

private extension View {
    func focusIn(_ index: Int, active: Bool, reduceMotion: Bool) -> some View {
        modifier(FocusIn(index: index, active: active, reduceMotion: reduceMotion))
    }
}

// MARK: - 操作栏样式

// 操作栏的三个样式（MainActionStyle / BottomActionBar / GlassCircleStyle）
// 已提到 `Core/Theme/GlassStyle.swift`：批次清单页也要用同一套，
// 留在功能文件里当 private 只能让另一处再手拼一遍色块。

/// 结果页的图标次要操作：圆形凹陷底 + 图标 + 小字。复制成功时图标原地替换成对勾并染成薄荷绿。
struct ResultActionIcon: View {
    let systemImage: String
    let title: String
    var isHighlighted: Bool = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isHighlighted ? Theme.Palette.successText : Theme.Palette.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 52, height: 52)
                .background(
                    Circle().fill(isHighlighted ? Theme.Palette.success.opacity(0.16) : Theme.Palette.surfaceSunken)
                )
                .overlay(Circle().strokeBorder(Theme.Palette.border.opacity(isHighlighted ? 0 : 1), lineWidth: 1))
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Palette.textSecondary)
                .contentTransition(.opacity)
                .lineLimit(1)
        }
        .frame(minWidth: 64)
        .contentShape(Rectangle())
        .animation(Theme.Motion.snappy, value: isHighlighted)
    }
}

/// 连接结果弹窗。成功时带 SSID，失败时给出可执行的下一步。
struct WiFiJoinAlert: Identifiable {
    let id = UUID()
    let title: String
    let detail: String?
    /// 权限类提示额外给一个「打开设置」入口，普通提示只留 OK。
    var opensSettings: Bool = false
}

#Preview {
    ScanResultView(
        content: ScanContent(
            rawValue: "https://exemplo.pt/menu",
            barcodeFormat: .qrCode,
            source: .camera
        )
    )
}
