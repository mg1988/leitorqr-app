import SwiftUI

/// 创建页背景：高级金属黑曜石 / 陶瓷白单色渐变氛围，与引导页、付费墙、模板首页完全统一。
struct CreateScreenBackground: View {

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.06, green: 0.06, blue: 0.075), MonochromePalette.canvas(.dark)]
                    : [Color(red: 0.945, green: 0.945, blue: 0.955), MonochromePalette.canvas(.light)],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()

            // 右上角极淡银白金属高光，营造拉丝质感氛围（无彩色）。
            RadialGradient(
                colors: [
                    (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.035)),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 380
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}
