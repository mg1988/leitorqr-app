import SwiftUI

/// 内置安全域名库的可查看清单。
///
/// 用户扫到一个「没有风险提示」的链接时，需要一个能自己核实的地方：
/// 到底是因为规则没命中，还是因为域名在已知清单里。只读，不参与判定逻辑。
struct KnownSafeDomainsView: View {
    @State private var query = ""

    private var grouped: [(letter: String, domains: [String])] {
        let filtered = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? SafeDomainCatalog.trusted
            : SafeDomainCatalog.trusted.filter { $0.localizedCaseInsensitiveContains(query) }

        // 按主域名的首字母归类：com.br 这类子后缀跟着主域走，不单独分组。
        let buckets = Dictionary(grouping: filtered) { domain -> String in
            var label = domain
            for suffix in ["com.br", "com.pt", "com.au", "co.uk"] where label.hasSuffix("." + suffix) {
                label = String(label.dropLast(suffix.count + 1))
                break
            }
            guard let first = label.first else { return "#" }
            return String(first).uppercased()
        }
        return buckets.keys.sorted().map { ($0, buckets[$0, default: []].sorted()) }
    }

    var body: some View {
        List {
            if grouped.isEmpty {
                Text(L10n.Security.knownSafeEmpty)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }

            ForEach(grouped, id: \.letter) { group in
                Section(group.letter) {
                    ForEach(group.domains, id: \.self) { domain in
                        HStack(spacing: Theme.Spacing.s) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.Palette.successText)
                            Text(domain)
                                .font(Theme.Typography.body)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }

            Section {
                Label(L10n.Security.knownSafeNote, systemImage: "iphone")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.Security.knownSafeTitle)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: L10n.Security.knownSafeSearch)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(L10n.Security.knownSafeTitle)
                        .font(.headline)
                    Text(String(format: L10n.Security.knownSafeCount, SafeDomainCatalog.trusted.count))
                        .font(.caption2)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }
}
