import CoreImage
import SwiftUI
import UIKit

/// 两步验证器（TOTP / HOTP）：高级黑白金属 / 曜石工业风格。
///
/// 完整功能：
/// - 实时生成 6 / 8 位动态码（SHA1 / SHA256 / SHA512），TOTP 圆环倒计时 + HOTP 手动步进计数器。
/// - 一键复制验证码（写入本地剪贴板并设置 60 秒自动过期，保护敏感动态码）。
/// - 支持搜索过滤、编辑名称/服务商、左滑/长按删除（确认后从 Keychain 移除）。
/// - 内置添加面板：支持手动输入 Base32 密钥、粘贴 `otpauth://` 链接、以及一键跳转扫码绑定。
/// - 所有密钥仅存 Keychain（`WhenUnlockedThisDeviceOnly`、不同步），绝不写入 SwiftData。
struct AuthenticatorView: View {

    /// 作为底部原生 Tab 页签展示时为 `true`，内部自带 `NavigationStack`；
    /// 从设置页 `NavigationLink` 推入时为 `false`，复用外层导航栈。
    var embeddedInTab: Bool = false

    @State private var accounts: [OTPAccount] = []
    @State private var searchText = ""
    @State private var copiedID: UUID?
    @State private var pendingDelete: OTPAccount?
    @State private var editingAccount: OTPAccount?
    @State private var exportingAccount: OTPAccount?
    @State private var showAddSheet = false
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }
    private var canvasColor: Color { isDark ? Theme.Palette.background : Color(hex: 0xF5F5F7) }
    private var cardSurface: Color { isDark ? Color(hex: 0x131316).opacity(0.84) : Color.white.opacity(0.86) }
    private var cardStroke: Color { isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.07) }
    private var primaryInk: Color { isDark ? .white : Color(hex: 0x0D0D0F) }
    private var secondaryInk: Color { isDark ? Color.white.opacity(0.58) : Color.black.opacity(0.52) }

    private var filteredAccounts: [OTPAccount] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return accounts }
        return accounts.filter {
            $0.issuer.localizedCaseInsensitiveContains(query)
                || $0.accountName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        if embeddedInTab {
            NavigationStack {
                mainContent
            }
        } else {
            mainContent
        }
    }

    private var mainContent: some View {
        ZStack(alignment: .bottom) {
            if accounts.isEmpty {
                emptyStateView
            } else {
                accountListContent
            }

            if let toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(toastMessage)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(isDark ? Color(hex: 0x0D0D0F) : .white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(isDark ? Color.white : Color(hex: 0x0D0D0F), in: Capsule())
                .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background {
            ZStack {
                canvasColor.ignoresSafeArea()
                SharkSwarmBackground().ignoresSafeArea()
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationTitle("验证器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    NotificationCenter.default.post(name: .switchToScanTab, object: nil)
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("扫码绑定")
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(primaryInk)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("添加验证账号")
            }
        }
        .onAppear { reloadAccounts() }
        .sensoryFeedback(.success, trigger: copiedID) { _, new in new != nil }
        .sheet(isPresented: $showAddSheet) {
            AddOTPAccountSheet(
                onSaved: { newAccount in
                    reloadAccounts()
                    showToast("已添加「\(newAccount.displayTitle)」")
                },
                onScanTap: {
                    showAddSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        NotificationCenter.default.post(name: .switchToScanTab, object: nil)
                    }
                }
            )
            .preferredColorScheme(colorScheme)
        }
        .sheet(item: $editingAccount) { account in
            EditOTPAccountSheet(account: account) { updated in
                OTPKeychainStore.save(updated)
                reloadAccounts()
                showToast("已更新账号信息")
            }
            .preferredColorScheme(colorScheme)
        }
        .sheet(item: $exportingAccount) { account in
            OTPExportSheet(account: account) { message in
                showToast(message)
            }
            .preferredColorScheme(colorScheme)
        }
        .confirmationDialog(
            "删除「\(pendingDelete?.displayTitle ?? "")」？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除账号", role: .destructive) {
                if let target = pendingDelete, OTPKeychainStore.delete(target.id) {
                    withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
                        accounts.removeAll { $0.id == target.id }
                    }
                    showToast("已删除账号")
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("删除后此设备将无法继续生成该账号的两步验证码。")
        }
    }

    // MARK: - 账号列表（每秒刷新动态码）

    private var accountListContent: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView {
                LazyVStack(spacing: 12) {
                    // 顶部极简搜索框
                    if accounts.count >= 2 || !searchText.isEmpty {
                        searchBar
                            .padding(.top, 6)
                    }

                    // 顶部安全状态小徽标
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("密钥仅存本机钥匙串 · 离线安全生成 · \(accounts.count) 个账号")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(secondaryInk)
                    .padding(.horizontal, 4)
                    .padding(.top, accounts.count >= 2 ? 0 : 6)

                    if filteredAccounts.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(secondaryInk)
                            Text("未找到匹配的验证账号")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(primaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else {
                        ForEach(filteredAccounts) { account in
                            accountCard(account, now: context.date)
                                .contextMenu {
                                    Button {
                                        copyCode(for: account, at: context.date)
                                    } label: {
                                        Label("复制验证码", systemImage: "doc.on.doc")
                                    }
                                    Button {
                                        exportingAccount = account
                                    } label: {
                                        Label("迁移 / 导出", systemImage: "qrcode")
                                    }
                                    if account.kind == .hotp {
                                        Button {
                                            advanceHOTPCounter(for: account)
                                        } label: {
                                            Label("生成下一个", systemImage: "arrow.clockwise")
                                        }
                                    }
                                    Button {
                                        editingAccount = account
                                    } label: {
                                        Label("编辑备注", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        pendingDelete = account
                                    } label: {
                                        Label("删除账号", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(secondaryInk)
            TextField("搜索服务商或账号", text: $searchText)
                .font(.system(size: 15))
                .foregroundStyle(primaryInk)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(secondaryInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(cardStroke, lineWidth: 0.8)
        )
    }

    private func accountCard(_ account: OTPAccount, now: Date) -> some View {
        let code = OTPGenerator.code(for: account, at: now)
        let remaining = OTPGenerator.secondsRemaining(for: account, at: now)
        let fraction = Double(remaining) / Double(max(1, account.period))
        let isExpiring = account.kind == .totp && remaining <= 5
        let isCopied = copiedID == account.id
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return VStack(alignment: .leading, spacing: 14) {
            // 顶部：首字母金属徽标 + 服务商/账号 + 算法标签 + 右侧操作按钮
            HStack(spacing: 12) {
                issuerBadge(for: account)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayTitle)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    if !account.issuer.isEmpty && !account.accountName.isEmpty {
                        Text(account.accountName)
                            .font(.system(size: 12.5))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    Text(account.kind == .totp ? "TOTP" : "HOTP")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                            in: Capsule()
                        )

                    Button {
                        exportingAccount = account
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(secondaryInk)
                            .frame(width: 30, height: 30)
                            .background(
                                isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("迁移或导出 \(account.displayTitle)")
                }
            }

            // 底部：超大等宽验证码 + TOTP 倒计时圆环 / HOTP 刷新按钮
            HStack(alignment: .center) {
                Text(grouped(code))
                    .font(.system(size: 32, weight: .bold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(isExpiring ? Color(hex: 0xEF4444) : primaryInk)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: code)

                Spacer()

                if isCopied {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                        Text("已复制")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(isDark ? Color(hex: 0x0D0D0F) : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(isDark ? Color.white : Color(hex: 0x0D0D0F), in: Capsule())
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                } else if account.kind == .totp {
                    ZStack {
                        Circle()
                            .stroke(primaryInk.opacity(0.12), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(
                                isExpiring ? Color(hex: 0xEF4444) : primaryInk,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        Text("\(remaining)")
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(isExpiring ? Color(hex: 0xEF4444) : primaryInk)
                    }
                    .frame(width: 34, height: 34)
                    .animation(.linear(duration: 0.95), value: remaining)
                } else {
                    Button {
                        advanceHOTPCounter(for: account)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(primaryInk)
                            .frame(width: 34, height: 34)
                            .background(
                                isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("生成下一个验证码")
                }
            }
        }
        .padding(16)
        .background(cardSurface, in: shape)
        .overlay(
            shape.strokeBorder(
                isCopied ? primaryInk.opacity(0.75) : cardStroke,
                lineWidth: isCopied ? 1.4 : 0.85
            )
        )
        .shadow(
            color: Color.black.opacity(isDark ? 0.24 : 0.05),
            radius: 10,
            y: 4
        )
        .contentShape(shape)
        .onTapGesture {
            copyCode(for: account, at: now)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(account.displayTitle)，验证码 \(code)")
        .accessibilityHint("轻点复制验证码")
        .accessibilityAddTraits(.isButton)
    }

    private func issuerBadge(for account: OTPAccount) -> some View {
        let initial = account.displayTitle.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(hex: 0x2A2A30), Color(hex: 0x18181C)]
                            : [Color(hex: 0x1E1E22), Color(hex: 0x0B0B0D)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 40, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                )

            if initial.isEmpty {
                Image(systemName: "key.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text(initial)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
    }

    // MARK: - 黑白金属风空态页

    private var emptyStateView: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            // 三叠金属感盾牌卡片插画（与历史页空态同风格）
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(isDark ? Color(hex: 0x16161A) : Color(hex: 0xE6E6EB))
                    .frame(width: 158, height: 190)
                    .rotationEffect(.degrees(-10))
                    .offset(x: -24, y: 8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.8)
                            .rotationEffect(.degrees(-10))
                            .offset(x: -24, y: 8)
                    )

                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(isDark ? Color(hex: 0x1E1E24) : Color(hex: 0xDCDCE2))
                    .frame(width: 158, height: 190)
                    .rotationEffect(.degrees(9))
                    .offset(x: 22, y: 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.8)
                            .rotationEffect(.degrees(9))
                            .offset(x: 22, y: 6)
                    )

                VStack(spacing: 16) {
                    HStack {
                        Text("2FA · TOTP")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                            .foregroundStyle(Color.white.opacity(0.60))
                        Spacer()
                        Circle()
                            .fill(Color.white.opacity(0.28))
                            .frame(width: 6, height: 6)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, Color.white.opacity(0.65)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    Text("••• •••")
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.45))

                    Spacer(minLength: 0)
                }
                .padding(18)
                .frame(width: 166, height: 204)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x1B1B20), Color(hex: 0x0A0A0D)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(isDark ? 0.45 : 0.18), radius: 22, y: 12)
            }
            .padding(.bottom, 30)

            VStack(spacing: 8) {
                Text("暂无验证器账号")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryInk)

                Text("添加 TOTP / HOTP 两步验证密钥，或直接扫码绑定。\n所有密钥仅加密保存在本机钥匙串，绝不上云。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3.5)
                    .padding(.horizontal, 36)
            }
            .padding(.bottom, 26)

            // 两个黑白单色胶囊按钮
            VStack(spacing: 12) {
                Button {
                    showAddSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                        Text("添加验证账号")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(isDark ? Color(hex: 0x0D0D0F) : .white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(isDark ? Color.white : Color(hex: 0x0D0D0F), in: Capsule())
                    .shadow(color: .black.opacity(isDark ? 0.30 : 0.14), radius: 12, y: 5)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))

                Button {
                    NotificationCenter.default.post(name: .switchToScanTab, object: nil)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 14.5, weight: .semibold))
                        Text("扫码绑定账号")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        cardSurface,
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(cardStroke, lineWidth: 0.9))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
            }
            .padding(.horizontal, 36)

            Spacer(minLength: 40)
        }
    }

    // MARK: - 行为

    private func reloadAccounts() {
        accounts = OTPKeychainStore.loadAll()
    }

    private func copyCode(for account: OTPAccount, at date: Date) {
        let code = OTPGenerator.code(for: account, at: date)
        UIPasteboard.general.setItems(
            [[UIPasteboard.typeAutomatic: code]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
            copiedID = account.id
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if copiedID == account.id {
                withAnimation(.easeOut(duration: 0.25)) { copiedID = nil }
            }
        }
    }

    private func advanceHOTPCounter(for account: OTPAccount) {
        var updated = account
        updated.counter += 1
        OTPKeychainStore.save(updated)
        reloadAccounts()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showToast("已刷新计数器 #\(updated.counter)")
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut(duration: 0.25)) { toastMessage = nil }
        }
    }

    private func grouped(_ code: String) -> String {
        guard code.count == 6 || code.count == 8 else { return code }
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return "\(code[..<mid]) \(code[mid...])"
    }
}

// MARK: - 添加验证账号弹窗（手动 Base32 / 粘贴 otpauth:// / 扫码）

private struct AddOTPAccountSheet: View {
    let onSaved: (OTPAccount) -> Void
    let onScanTap: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var issuer = ""
    @State private var accountName = ""
    @State private var base32Key = ""
    @State private var kind: OTPAccount.Kind = .totp
    @State private var algorithm: OTPAccount.Algorithm = .sha1
    @State private var digits = 6
    @State private var period = 30
    @State private var initialCounterText = "0"
    @State private var errorMessage: String?

    private var isDark: Bool { colorScheme == .dark }
    private var canvasColor: Color { isDark ? Color(hex: 0x070709) : Color(hex: 0xF5F5F7) }
    private var surfaceColor: Color { isDark ? Color(hex: 0x131316) : Color.white }
    private var primaryInk: Color { isDark ? .white : Color(hex: 0x0D0D0F) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button(action: onScanTap) {
                        HStack(spacing: 12) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(primaryInk)
                                .frame(width: 32, height: 32)
                                .background(
                                    isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("扫描二维码快速绑定")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(primaryInk)
                                Text("识别标准 otpauth:// 二维码自动填入")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                    .listRowBackground(surfaceColor)
                }

                Section("账号信息") {
                    TextField("服务商（如 GitHub、Google）", text: $issuer)
                        .listRowBackground(surfaceColor)
                    TextField("账号名称（如邮箱或用户名）", text: $accountName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(surfaceColor)

                    HStack(spacing: 8) {
                        TextField("Base32 密钥或 otpauth:// 链接", text: $base32Key)
                            .font(.system(size: 14, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button("粘贴") {
                            if let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) {
                                handlePaste(str)
                            }
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(isDark ? Color(hex: 0x0D0D0F) : .white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isDark ? Color.white : Color(hex: 0x0D0D0F), in: Capsule())
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(surfaceColor)
                }

                Section("高级参数") {
                    Picker("类型", selection: $kind) {
                        Text("基于时间 (TOTP)").tag(OTPAccount.Kind.totp)
                        Text("基于计数 (HOTP)").tag(OTPAccount.Kind.hotp)
                    }
                    .listRowBackground(surfaceColor)

                    Picker("算法", selection: $algorithm) {
                        Text("SHA-1").tag(OTPAccount.Algorithm.sha1)
                        Text("SHA-256").tag(OTPAccount.Algorithm.sha256)
                        Text("SHA-512").tag(OTPAccount.Algorithm.sha512)
                    }
                    .listRowBackground(surfaceColor)

                    Picker("位数", selection: $digits) {
                        Text("6 位").tag(6)
                        Text("8 位").tag(8)
                    }
                    .listRowBackground(surfaceColor)

                    if kind == .totp {
                        Picker("刷新周期", selection: $period) {
                            Text("30 秒").tag(30)
                            Text("60 秒").tag(60)
                        }
                        .listRowBackground(surfaceColor)
                    } else {
                        HStack {
                            Text("初始计数器")
                            Spacer()
                            TextField("0", text: $initialCounterText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                        }
                        .listRowBackground(surfaceColor)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(hex: 0xEF4444))
                            .listRowBackground(surfaceColor)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(canvasColor.ignoresSafeArea())
            .tint(primaryInk)
            .navigationTitle("添加验证账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveAccount() }
                        .fontWeight(.bold)
                        .foregroundStyle(primaryInk)
                }
            }
        }
    }

    private func handlePaste(_ raw: String) {
        errorMessage = nil
        if OTPAuthURI.isOTPAuth(raw), let parsed = OTPAuthURI.parse(raw) {
            issuer = parsed.issuer
            accountName = parsed.accountName
            kind = parsed.kind
            algorithm = parsed.algorithm
            digits = parsed.digits
            period = parsed.period
            initialCounterText = String(parsed.counter)
            base32Key = raw
        } else {
            base32Key = raw
        }
    }

    private func saveAccount() {
        errorMessage = nil
        let rawInput = base32Key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else {
            errorMessage = "请输入 Base32 密钥或粘贴 otpauth:// 链接。"
            return
        }

        let candidate: OTPAccount
        if OTPAuthURI.isOTPAuth(rawInput) {
            guard var parsed = OTPAuthURI.parse(rawInput) else {
                errorMessage = "无法解析该 otpauth:// 链接，请检查格式。"
                return
            }
            if !issuer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parsed.issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !accountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parsed.accountName = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            candidate = parsed
        } else {
            let trimmedIssuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedAccount = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedIssuer.isEmpty || !trimmedAccount.isEmpty else {
                errorMessage = "请至少填写服务商或账号名称。"
                return
            }
            guard let keyData = Base32.decode(rawInput), !keyData.isEmpty else {
                errorMessage = "密钥不是有效的 Base32 格式（仅支持 A–Z 与 2–7）。"
                return
            }
            var acc = OTPAccount(
                kind: kind,
                issuer: trimmedIssuer,
                accountName: trimmedAccount,
                keyMaterial: keyData
            )
            acc.algorithm = algorithm
            acc.digits = digits
            acc.period = period
            if kind == .hotp {
                acc.counter = UInt64(initialCounterText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            }
            candidate = acc
        }

        if OTPKeychainStore.contains(candidate) {
            errorMessage = "该验证账号已存在，无需重复添加。"
            return
        }

        guard OTPKeychainStore.save(candidate) else {
            errorMessage = "写入本机钥匙串失败，请重试。"
            return
        }

        onSaved(candidate)
        dismiss()
    }
}

// MARK: - 编辑账号备注弹窗

private struct EditOTPAccountSheet: View {
    let account: OTPAccount
    let onSave: (OTPAccount) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var issuer: String
    @State private var accountName: String

    init(account: OTPAccount, onSave: @escaping (OTPAccount) -> Void) {
        self.account = account
        self.onSave = onSave
        _issuer = State(initialValue: account.issuer)
        _accountName = State(initialValue: account.accountName)
    }

    private var isDark: Bool { colorScheme == .dark }
    private var canvasColor: Color { isDark ? Color(hex: 0x070709) : Color(hex: 0xF5F5F7) }
    private var surfaceColor: Color { isDark ? Color(hex: 0x131316) : Color.white }
    private var primaryInk: Color { isDark ? .white : Color(hex: 0x0D0D0F) }

    var body: some View {
        NavigationStack {
            Form {
                Section("账号备注") {
                    TextField("服务商", text: $issuer)
                        .listRowBackground(surfaceColor)
                    TextField("账号名称", text: $accountName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(surfaceColor)
                }
            }
            .scrollContentBackground(.hidden)
            .background(canvasColor.ignoresSafeArea())
            .tint(primaryInk)
            .navigationTitle("编辑账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var updated = account
                        updated.issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.accountName = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(updated)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(primaryInk)
                }
            }
        }
    }
}

// MARK: - 验证器迁移 / 导出弹窗（二维码 + 复制链接）

private struct OTPExportSheet: View {
    let account: OTPAccount
    let onNotice: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var showFullURI = false

    private var isDark: Bool { colorScheme == .dark }
    private var canvasColor: Color { isDark ? Color(hex: 0x070709) : Color(hex: 0xF5F5F7) }
    private var cardSurface: Color { isDark ? Color(hex: 0x131316) : Color.white }
    private var cardStroke: Color { isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08) }
    private var primaryInk: Color { isDark ? .white : Color(hex: 0x0D0D0F) }
    private var secondaryInk: Color { isDark ? Color.white.opacity(0.58) : Color.black.opacity(0.52) }

    private var exportURI: String { account.otpAuthURI }
    private var qrImage: UIImage? { Self.makeQRCode(from: exportURI, dimension: 640) }

    private var parameterSummary: String {
        let typeText = account.kind == .totp ? "TOTP" : "HOTP"
        let timing = account.kind == .totp ? "\(account.period) 秒" : "计数 #\(account.counter)"
        return "\(typeText) · \(account.digits) 位 · \(timing)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 账号信息头部
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: isDark
                                            ? [Color(hex: 0x2A2A30), Color(hex: 0x18181C)]
                                            : [Color(hex: 0x1E1E22), Color(hex: 0x0B0B0D)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 44, height: 44)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                                )
                            let initial = account.displayTitle.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
                            if initial.isEmpty {
                                Image(systemName: "key.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            } else {
                                Text(initial)
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(account.displayTitle)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                            if !account.issuer.isEmpty && !account.accountName.isEmpty {
                                Text(account.accountName)
                                    .font(.system(size: 13))
                                    .foregroundStyle(secondaryInk)
                                    .lineLimit(1)
                            }
                            Text(parameterSummary)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(secondaryInk)
                        }

                        Spacer()
                    }
                    .padding(14)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.85)
                    )

                    // 标准 otpauth:// 二维码卡片（固定白底确保跨设备扫码识别率）
                    VStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.white)
                                .frame(width: 244, height: 244)
                                .shadow(color: .black.opacity(isDark ? 0.35 : 0.08), radius: 14, y: 6)

                            if let qrImage {
                                Image(uiImage: qrImage)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 212, height: 212)
                            } else {
                                VStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .font(.system(size: 28, weight: .light))
                                        .foregroundStyle(.black.opacity(0.6))
                                    Text("二维码生成失败")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.black.opacity(0.6))
                                }
                            }
                        }

                        Text("用其他手机或验证器 App 扫描此二维码即可添加")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)

                    // 安全提醒胶囊
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xEF4444))
                        Text("二维码包含明文密钥，请勿截屏外传")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(primaryInk)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        Color(hex: 0xEF4444).opacity(isDark ? 0.14 : 0.08),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color(hex: 0xEF4444).opacity(0.28), lineWidth: 0.8)
                    )

                    // 脱敏 / 明文 URI 预览
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("迁移链接 (otpauth://)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(secondaryInk)
                            Spacer()
                            Button {
                                showFullURI.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: showFullURI ? "eye.slash" : "eye")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text(showFullURI ? "隐藏密钥" : "显示完整")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(primaryInk)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(showFullURI ? exportURI : account.maskedOTPAuthURI)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(primaryInk.opacity(0.88))
                            .lineLimit(3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(14)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(cardStroke, lineWidth: 0.85)
                    )

                    // 主操作按钮：复制迁移链接
                    Button {
                        copyExportURI()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 14.5, weight: .bold))
                            Text("复制迁移链接")
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(isDark ? Color(hex: 0x0D0D0F) : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(isDark ? Color.white : Color(hex: 0x0D0D0F), in: Capsule())
                        .shadow(color: .black.opacity(isDark ? 0.30 : 0.14), radius: 12, y: 5)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                    .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(canvasColor.ignoresSafeArea())
            .navigationTitle("迁移 / 导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(primaryInk)
                }
            }
        }
    }

    private func copyExportURI() {
        UIPasteboard.general.setItems(
            [[UIPasteboard.typeAutomatic: exportURI]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onNotice("已复制迁移链接（60 秒后自动清除）")
    }

    private static func makeQRCode(from string: String, dimension: CGFloat) -> UIImage? {
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }

        let scaleX = dimension / output.extent.width
        let scaleY = dimension / output.extent.height
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
