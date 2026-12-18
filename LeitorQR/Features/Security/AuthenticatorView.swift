import SwiftUI
import UIKit

/// 两步验证账号列表：动态码 + 倒计时圈，点按复制，左滑删除。
/// 数据只来自 Keychain（`OTPKeychainStore`），不经过 SwiftData。
struct AuthenticatorView: View {

    @State private var accounts: [OTPAccount] = []
    @State private var copiedID: UUID?
    @State private var pendingDelete: OTPAccount?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            List {
                ForEach(accounts) { account in
                    row(account, now: context.date)
                        .swipeActions {
                            Button(role: .destructive) { pendingDelete = account } label: {
                                Image(systemName: "trash")
                            }
                        }
                        .listRowBackground(Theme.Palette.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Palette.background.ignoresSafeArea())
            .overlay {
                if accounts.isEmpty {
                    ContentUnavailableView(L10n.ResultType.otp, systemImage: "lock.rotation")
                }
            }
        }
        .navigationTitle(L10n.ResultType.otp)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Palette.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .environment(\.colorScheme, .dark)
        .onAppear { accounts = OTPKeychainStore.loadAll() }
        .sensoryFeedback(.success, trigger: copiedID) { _, new in new != nil }
        .confirmationDialog(
            pendingDelete?.displayTitle ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                if let target = pendingDelete, OTPKeychainStore.delete(target.id) {
                    accounts.removeAll { $0.id == target.id }
                }
                pendingDelete = nil
            } label: { Image(systemName: "trash") }
        }
    }

    private func row(_ account: OTPAccount, now: Date) -> some View {
        let code = OTPGenerator.code(for: account, at: now)
        let remaining = OTPGenerator.secondsRemaining(for: account, at: now)
        let fraction = Double(remaining) / Double(max(1, account.period))
        return Button {
            UIPasteboard.general.setItems(
                [[UIPasteboard.typeAutomatic: code]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
            )
            copiedID = account.id
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if copiedID == account.id { copiedID = nil }
            }
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(account.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                    if !account.issuer.isEmpty && !account.accountName.isEmpty {
                        Text(account.accountName)
                            .font(.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Text(grouped(code))
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .foregroundStyle(remaining <= 5 && account.kind == .totp ? Color.red : Theme.Palette.primary)
                        .contentTransition(.numericText())
                }
                Spacer()
                if copiedID == account.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.Palette.successText)
                } else if account.kind == .totp {
                    ZStack {
                        Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 3)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(ScanContentType.otp.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(remaining)").font(.caption2.monospacedDigit())
                    }
                    .frame(width: 30, height: 30)
                    .animation(.linear(duration: 1), value: remaining)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(account.displayTitle), \(code)")
    }

    /// 123456 → "123 456"，更好读。
    private func grouped(_ code: String) -> String {
        guard code.count == 6 || code.count == 8 else { return code }
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return "\(code[..<mid]) \(code[mid...])"
    }
}
