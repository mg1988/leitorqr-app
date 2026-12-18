import SwiftUI

/// 历史记录空状态（高级黑白金属风）。
///
/// 与模板页及历史页 3D 卡片堆叠保持一致：用三张叠放的曜石/拉丝银卡片插画
/// 替代旧版白色文件夹位图，配以黑白单色胶囊主次按钮。
struct HistoryEmptyPlaceholderView: View {

    var onAddTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false

    private var isDark: Bool { colorScheme == .dark }
    private var primaryInk: Color { isDark ? .white : Color(hex: 0x0D0D0F) }
    private var inverseInk: Color { isDark ? Color(hex: 0x0D0D0F) : .white }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 26) {
                cardStackIllustration
                    .scaleEffect(isRevealed ? 1 : 0.92)
                    .opacity(isRevealed ? 1 : 0)

                VStack(spacing: 8) {
                    Text(L10n.History.emptyTitle)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .tracking(-0.3)
                        .foregroundStyle(Theme.Palette.textPrimary)

                    Text(L10n.History.emptyMessage)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3.5)
                        .frame(maxWidth: 280)
                }
                .opacity(isRevealed ? 1 : 0)
                .offset(y: isRevealed ? 0 : 10)

                actions
                    .opacity(isRevealed ? 1 : 0)
                    .offset(y: isRevealed ? 0 : 14)
            }

            Spacer(minLength: 0)
        }
        .padding(.bottom, Theme.Spacing.xl)
        .onAppear {
            if reduceMotion {
                isRevealed = true
            } else {
                withAnimation(.spring(response: 0.56, dampingFraction: 0.80).delay(0.05)) {
                    isRevealed = true
                }
            }
        }
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                NotificationCenter.default.post(name: .switchToScanTab, object: nil)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 15, weight: .semibold))
                    Text(L10n.History.scanNow)
                        .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(inverseInk)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    LinearGradient(
                        colors: isDark
                            ? [Color.white, Color(white: 0.90)]
                            : [Color(hex: 0x1A1A1F), Color(hex: 0x09090B)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule(style: .continuous)
                )
                .shadow(color: Color.black.opacity(isDark ? 0.30 : 0.14), radius: 14, x: 0, y: 6)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onAddTap()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text(L10n.History.manualEntry)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(primaryInk)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    Capsule(style: .continuous)
                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(primaryInk.opacity(0.14), lineWidth: 0.8)
                )
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))
        }
        .padding(.horizontal, 36)
    }

    // MARK: - Luxury Metallic Card Stack Illustration

    private var cardStackIllustration: some View {
        ZStack {
            // 底部柔和环境阴影
            Ellipse()
                .fill(Color.black.opacity(isDark ? 0.45 : 0.12))
                .frame(width: 150, height: 22)
                .blur(radius: 14)
                .offset(y: 78)

            // 左侧后景卡：条形码纹理抽象
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(hex: 0x26262C), Color(hex: 0x131317)]
                            : [Color(hex: 0x2E2E35), Color(hex: 0x16161B)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 112, height: 144)
                .overlay(
                    VStack(spacing: 6) {
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach(0..<11, id: \.self) { idx in
                                Capsule()
                                    .fill(Color.white.opacity(idx % 3 == 0 ? 0.28 : 0.14))
                                    .frame(width: idx % 2 == 0 ? 2 : 3.5, height: 22)
                            }
                        }
                        .padding(.bottom, 18)
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                )
                .rotationEffect(.degrees(isRevealed ? -11 : -4))
                .offset(x: isRevealed ? -38 : -16, y: 6)
                .shadow(color: .black.opacity(isDark ? 0.35 : 0.16), radius: 12, x: -4, y: 8)

            // 右侧后景卡：极简金属网格卡
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(hex: 0x303038), Color(hex: 0x18181D)]
                            : [Color(hex: 0x3B3B44), Color(hex: 0x1C1C22)],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                )
                .frame(width: 112, height: 144)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                )
                .overlay(
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Spacer()
                            Circle()
                                .fill(Color.white.opacity(0.22))
                                .frame(width: 6, height: 6)
                        }
                        Spacer()
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white.opacity(0.16))
                            .frame(width: 44, height: 4)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white.opacity(0.09))
                            .frame(width: 28, height: 4)
                    }
                    .padding(14)
                )
                .rotationEffect(.degrees(isRevealed ? 10 : 3))
                .offset(x: isRevealed ? 38 : 16, y: 4)
                .shadow(color: .black.opacity(isDark ? 0.35 : 0.16), radius: 12, x: 4, y: 8)

            // 前景主卡：曜石黑金属二维码取景卡
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x1E1E24), Color(hex: 0x0A0A0D)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 128, height: 162)
                .overlay(
                    // 顶部拉丝银斜向高光
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.14), location: 0.0),
                                    .init(color: Color.white.opacity(0.03), location: 0.35),
                                    .init(color: .clear, location: 0.58)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay {
                    VStack(spacing: 0) {
                        HStack {
                            Text("ARCHIVE")
                                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                .tracking(1.4)
                                .foregroundStyle(Color.white.opacity(0.50))
                            Spacer()
                            Text("00")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.70))
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 14)

                        Spacer()

                        // 取景框 + 中心极简 QR 图标
                        ZStack {
                            EmptyCardViewfinderCorners()
                                .stroke(
                                    Color.white.opacity(0.82),
                                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                                )
                                .frame(width: 62, height: 62)

                            Image(systemName: "qrcode")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [Color.white, Color.white.opacity(0.55)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        }

                        Spacer()

                        HStack(spacing: 4) {
                            Capsule()
                                .fill(Color.white.opacity(0.24))
                                .frame(width: 22, height: 3)
                            Spacer()
                            Circle()
                                .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                                .frame(width: 8, height: 8)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), Color.white.opacity(0.10), Color.white.opacity(0.20)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                )
                .shadow(color: .black.opacity(isDark ? 0.55 : 0.24), radius: 22, x: 0, y: 12)
        }
        .frame(width: 210, height: 184)
        .accessibilityHidden(true)
    }
}

/// 空状态前景卡片内的极简四角取景框。
private struct EmptyCardViewfinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let len = min(rect.width, rect.height) * 0.26
        let r: CGFloat = 7
        var p = Path()

        // 左上
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))

        // 右上
        p.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))

        // 右下
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - len))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - len, y: rect.maxY))

        // 左下
        p.move(to: CGPoint(x: rect.minX + len, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - len))

        return p
    }
}

// MARK: - 搜索无结果占位图

struct SearchEmptyStateView: View {

    let query: String
    var onClear: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                    .frame(width: 82, height: 82)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Theme.Palette.border.opacity(0.7), lineWidth: 0.75)
                    )

                Image(systemName: "magnifyingglass")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Theme.Palette.textPrimary.opacity(0.75))
            }

            VStack(spacing: 8) {
                Text(L10n.History.searchEmptyTitle)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)

                Text(L10n.History.searchEmptyMessage(query))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            Button(action: onClear) {
                Text(L10n.History.clearSearch)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .background(
                        Capsule()
                            .fill(Theme.Palette.textPrimary.opacity(0.10))
                    )
            }
            .buttonStyle(PressScaleStyle())

            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }
}
