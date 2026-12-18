import SwiftData
import SwiftUI

/// 创建页「社交平台 → 更多」的完整平台目录。
///
/// 与创建首页保持同一套深黑工业质感 + 极简浅灰画布 + 游鱼背景视觉体系，
/// 内置全部 24 个社交平台，支持按名称 / 代码 / 域名搜索。
struct CreatePlatformListView: View {

    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var selectedPlatform: CreateType?

    private var canvasBackground: Color {
        colorScheme == .dark ? Theme.Palette.background : Color(hex: 0xF5F5F7)
    }

    private var platforms: [CreateType] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return CreateType.social }
        return CreateType.social.filter { type in
            type.title.lowercased().contains(needle)
                || type.rawValue.lowercased().contains(needle)
                || type.platformDomain.lowercased().contains(needle)
                || Self.badgeCode(for: type).lowercased().contains(needle)
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            searchBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, 8)

            if platforms.isEmpty {
                Spacer(minLength: 0)
                ContentUnavailableView.search(text: query)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(platforms) { type in
                            platformRow(for: type)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.top, 2)
                }
                .contentMargins(.bottom, 24, for: .scrollContent)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                canvasBackground.ignoresSafeArea()
                SharkSwarmBackground().ignoresSafeArea()
            }
        }
        .tint(Theme.Palette.textPrimary)
        .navigationTitle(L10n.Create.sectionSocial)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedPlatform) { type in
            CreateFormView(mode: .type(type))
                .environment(\.tabBarInset, 0)
                .secondaryPageChrome()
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

    // MARK: - 搜索栏（与首页列表模式同款）

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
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
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Common.close)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.Palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
        )
    }

    // MARK: - 社交平台卡片行（深黑金属质感缩略图 + 白色品牌图标，去蓝色）

    private func platformRow(for type: CreateType) -> some View {
        Button {
            selectedPlatform = type
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Image("SocialCard_\(type.rawValue)")
                        .resizable()
                        .scaledToFill()
                    Color.black.opacity(0.36)
                    BrandMark(type: type, size: 20)
                        .foregroundStyle(.white)
                }
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(type.title)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .lineLimit(1)

                        Text(Self.badgeCode(for: type))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Theme.Palette.surfaceSunken)
                            )
                    }

                    Text(type.platformDomain)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary.opacity(0.6))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.Palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.Palette.border.opacity(0.75), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.14 : 0.03), radius: 10, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.985))
        .accessibilityLabel(type.title)
    }

    private static func badgeCode(for type: CreateType) -> String {
        switch type {
        case .instagram: return "IG"
        case .tiktok: return "TIK"
        case .youtube: return "YTB"
        case .facebook: return "FB"
        case .whatsapp: return "WA"
        case .telegram: return "TG"
        case .linkedin: return "IN"
        case .x: return "X"
        case .wechat: return "WX"
        case .xiaohongshu: return "XHS"
        case .threads: return "THR"
        case .reddit: return "RDT"
        case .pinterest: return "PIN"
        case .snapchat: return "SNP"
        case .twitch: return "TWT"
        case .spotify: return "SPT"
        case .soundcloud: return "SCD"
        case .messenger: return "MSG"
        case .medium: return "MDM"
        case .github: return "GIT"
        case .behance: return "BEH"
        case .dribbble: return "DRB"
        case .vimeo: return "VIM"
        case .tumblr: return "TMB"
        default: return String(type.rawValue.prefix(3)).uppercased()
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
