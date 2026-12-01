import SwiftUI

/// 内置风险名单：条目数、打包日期、来源说明。
///
/// 名单是哈希，没法给人「浏览」。这一页要回答的是：
/// 有没有在生效、覆盖多少、这份数据是什么时候打包的。
struct ThreatFeedView: View {
    @State private var store = ThreatFeedStore.shared

    var body: some View {
        List {
            Section {
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.Palette.error)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: L10n.Security.threatFeedCount, store.entryCount))
                            .font(Theme.Typography.bodyEmphasis)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .contentTransition(.numericText(value: Double(store.entryCount)))
                        Text(updatedLabel)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
            } header: {
                Text(L10n.Security.threatFeedTitle)
            } footer: {
                Text(L10n.Security.threatFeedFooter)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.Security.threatFeedTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var updatedLabel: String {
        guard let date = store.generatedAt else { return L10n.Security.threatFeedNeverUpdated }
        // 跟随 App 内选的语言，而不是系统语言。
        let text = date.formatted(
            .dateTime.year().month().day().locale(LanguageManager.shared.locale)
        )
        return String(format: L10n.Security.threatFeedUpdated, text)
    }
}
