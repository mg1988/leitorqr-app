import SwiftData
import SwiftUI

/// 创建页「社交平台 → 更多」的完整平台目录。
///
/// 内置 24 个热门平台，支持按名称 / 域名搜索。点任意平台进入现有社交账号表单，
/// 表单里的主页拼接规则由 `CreateType.socialURLPrefix` 统一提供。
struct CreatePlatformListView: View {

    @State private var query = ""
    @State private var selectedPlatform: CreateType?

    private var platforms: [CreateType] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return CreateType.social }
        return CreateType.social.filter { type in
            type.title.lowercased().contains(needle)
                || type.rawValue.lowercased().contains(needle)
                || type.platformDomain.lowercased().contains(needle)
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textSecondary)

                    TextField(L10n.Create.searchPlatforms, text: $query)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)

                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.Common.close)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.Palette.surface)
                )
            }

            if platforms.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ForEach(platforms) { type in
                    Button {
                        selectedPlatform = type
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.Palette.primarySoft)
                                BrandMark(type: type, size: 22)
                                    .foregroundStyle(Theme.Palette.primary)
                            }
                            .frame(width: 40, height: 40)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(type.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.Palette.textPrimary)

                                Text(type.platformDomain)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(type.title)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(L10n.Create.sectionSocial)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedPlatform) { type in
            CreateFormView(mode: .type(type))
                .environment(\.tabBarInset, 0)
        }
        .onAppear {
            #if DEBUG
            let preset = DebugLaunchOptions.platformSearchQuery
            if !preset.isEmpty { query = preset }
            if let autoOpen = DebugLaunchOptions.platformAutoOpen,
               let type = CreateType(rawValue: autoOpen),
               type.isSocial {
                selectedPlatform = type
            }
            #endif
        }
    }
}

#Preview {
    NavigationStack {
        CreatePlatformListView()
    }
    .environmentObject(SubscriptionManager())
    .modelContainer(for: ScanRecord.self, inMemory: true)
}
