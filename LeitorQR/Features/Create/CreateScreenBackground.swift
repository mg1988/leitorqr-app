import SwiftUI

/// 创建页背景（2026-12-13 按「蓝白渐变」参考稿重做）：
/// 顶部浅蓝 → 页面底色的竖向渐变，右上角一枚淡蓝光晕。用户本次明确要求渐变，取代 11-27 的「不用渐变」规则。
struct CreateScreenBackground: View {

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: 0x111A2E), Theme.Palette.background]
                    : [Color(hex: 0xDCE7FF), Color(hex: 0xEEF3FD), Theme.Palette.background],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()

            Circle()
                .fill(Theme.Palette.primary.opacity(colorScheme == .dark ? 0.14 : 0.10))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: 140, y: -300)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }
}
