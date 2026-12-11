import SwiftUI

/// 二维码工作室的全屏氛围背景。
///
/// 两种形态无缝切换：
/// 1. **Telegram 动态氛围模式**（选中了颜色球 / 壁纸主题 / 任意背景漂浮表情）：
///    全屏沉浸式双色主调 + 错落排布的大/中/小三级景深 Emoji 浮纹。
///    通过 `TimelineView(.animation)` + 单层 `Canvas` 在 GPU 管线里以 60/120fps 驱动每个表情
///    做独立相位的轻柔漂浮、微摆、呼吸缩放与景深视差，丝滑省电且不干扰前景交互；
///    开启系统「减弱动态效果」时自动静止。
/// 2. **Qewie 柔和单色模式**（未选氛围色与表情时）：
///    全屏随二维码卡片主色平滑过渡到同色系柔和氛围底，极细点阵增添纸感。
struct QRWallpaperCanvasView: View {

    let style: QRCodeStyle
    /// 全屏页面时忽略安全区；嵌入历史详情卡片时设为 false，保证表情坐标严丝合缝贴合卡片尺寸。
    var ignoresSafeAreaEdges: Bool = true
    /// 只属于编辑界面的「氛围装饰」表情（进工作室默认铺的那一层）。
    ///
    /// 刻意不写进 `style`：那一层不是用户选的，跟着记录存下来会把每条作品都变成
    /// 「海报」缩略图，还会把导出图撑成一张大留白海报（码只占一半宽，扫不出来）。
    /// 这里给它一条只活在界面上的路。
    var decorEmojis: [String] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// 记录入场基准时间，驱动每个表情连续平滑的相位运动。
    @State private var startDate = Date()
    /// 切换颜色或增删表情时的涟漪弹跳起点时间，让表情由内向外轻快弹起。
    @State private var burstDate = Date.distantPast

    /// 42 个精心编排的归一化位置 (x, y, 字号pt, 初始旋转度, 不透明度, emoji 索引)。
    /// 刻意在中央 y ∈ [0.30, 0.64] 的核心区避让，让大号 Emoji 分布在卡片上下方与四周边缘，
    /// 呈现类似 Telegram 二维码页面的景深和呼吸感。
    private static let emojiSpots: [(CGFloat, CGFloat, CGFloat, Double, Double, Int)] = [
        // 顶部区域
        (0.06, 0.05, 16, -12, 0.82, 2),
        (0.22, 0.09, 26,   8, 0.96, 2),
        (0.37, 0.04, 18, -10, 0.85, 1),
        (0.48, 0.10, 22,   6, 0.94, 3),
        (0.58, 0.04, 15,  14, 0.80, 0),
        (0.79, 0.05, 22,  -8, 0.92, 2),
        (0.93, 0.06, 17,  10, 0.86, 3),

        // 上中区域（白卡上方呼吸带）
        (0.06, 0.17, 16,  10, 0.85, 3),
        (0.14, 0.17, 25,  -8, 0.96, 1),
        (0.35, 0.16, 40,  -6, 1.00, 0),
        (0.58, 0.16, 42,   5, 1.00, 2),
        (0.80, 0.16, 34,  -6, 0.98, 3),
        (0.92, 0.17, 17,  12, 0.85, 1),

        // 卡片上沿过渡带
        (0.10, 0.25, 14, -10, 0.80, 2),
        (0.24, 0.26, 28,   7, 0.96, 3),
        (0.47, 0.25, 29,  -8, 0.98, 1),
        (0.65, 0.25, 28,   8, 0.96, 0),
        (0.94, 0.26, 16,  -6, 0.82, 2),

        // 卡片左右边缘微景深点缀
        (0.04, 0.42, 16,   8, 0.80, 0),
        (0.96, 0.43, 18, -10, 0.82, 3),
        (0.05, 0.56, 15,  -8, 0.82, 1),
        (0.94, 0.52, 22,  10, 0.92, 2),

        // 下中区域（白卡下方呼吸带）
        (0.16, 0.67, 29,  -8, 0.98, 3),
        (0.34, 0.66, 36,   6, 1.00, 1),
        (0.58, 0.66, 38,  -5, 1.00, 0),
        (0.80, 0.66, 32,   7, 0.98, 2),
        (0.93, 0.68, 16, -12, 0.84, 3),

        // 底部区域（工具栏周围）
        (0.09, 0.76, 18,  10, 0.86, 0),
        (0.25, 0.75, 26,  -6, 0.96, 2),
        (0.46, 0.77, 28,   8, 0.96, 3),
        (0.66, 0.76, 32,  -7, 0.98, 1),
        (0.87, 0.76, 22,  10, 0.90, 0),

        (0.15, 0.84, 28,  -8, 0.96, 1),
        (0.34, 0.85, 38,   6, 1.00, 0),
        (0.55, 0.84, 40,  -6, 1.00, 2),
        (0.81, 0.85, 36,   7, 0.98, 3),
        (0.94, 0.86, 16, -10, 0.84, 1),

        (0.08, 0.93, 20,   8, 0.90, 3),
        (0.25, 0.92, 26,  -6, 0.95, 3),
        (0.46, 0.91, 28,   6, 0.96, 1),
        (0.75, 0.94, 20,  -8, 0.90, 2),
        (0.92, 0.94, 18,  10, 0.88, 0)
    ]

    var body: some View {
        let pair = style.resolvedCanvasPair
        let chosen = style.resolvedBackgroundEmojis
        let emojis = chosen.isEmpty ? decorEmojis : chosen
        // 画布主色是样式给的，与系统外观无关；深色模式下要自己压暗，
        // 否则整页仍是浅底，而顶栏/底栏已经是深色模式的白字（读不出来）。
        let backdropPrimary = style.canvasBackdropHex(for: colorScheme, from: pair.primary)
        let backdropSecondary = style.canvasBackdropHex(for: colorScheme, from: pair.secondary)
        let backdropIsDark = style.canvasIsDark(for: colorScheme)

        ZStack {
            if style.hasAmbientPoster || !emojis.isEmpty {
                LinearGradient(
                    colors: [Color(hex: backdropPrimary), Color(hex: backdropSecondary)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(ignoresSafeAreaEdges ? .all : [])

                if !emojis.isEmpty {
                    TimelineView(.animation(paused: reduceMotion)) { timeline in
                        let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSince(startDate)
                        Canvas(rendersAsynchronously: true) { context, size in
                            let w = size.width
                            let h = size.height
                            // 在卡片小尺寸容器里自动按宽度比例微调表情字号，保证大卡片与全屏都精致均衡
                            let fontScale = min(1.0, max(0.62, w / 390.0))

                            for (index, spot) in Self.emojiSpots.enumerated() {
                                let emoji = emojis[spot.5 % emojis.count]
                                let resolved = context.resolve(
                                    Text(emoji).font(.system(size: spot.2 * fontScale))
                                )

                                // 每个表情独立相位 + 按字号分层景深（前景大表情振幅更大、更有层次感）
                                let depth = Double(spot.2 / 40.0)
                                let phase = Double(index) * 1.47
                                let speedY = 0.85 + Double(index % 5) * 0.16
                                let speedX = 0.62 + Double(index % 4) * 0.14
                                let speedRot = 0.95 + Double(index % 3) * 0.22
                                let speedPulse = 1.15 + Double(index % 4) * 0.18

                                let ampY = (5.0 + 7.5 * depth) * Double(fontScale)
                                let ampX = (3.0 + 4.5 * depth) * Double(fontScale)

                                let dy = sin(elapsed * speedY + phase) * ampY
                                let dx = cos(elapsed * speedX + phase * 0.73) * ampX
                                let swayDeg = sin(elapsed * speedRot + phase * 1.15) * (6.5 + 3.5 * depth)
                                var scale = 1.0 + sin(elapsed * speedPulse + phase * 1.35) * (0.045 + 0.035 * depth)

                                // 切换颜色/表情时由中心向外扩散的弹性涟漪
                                let distFromCenter = hypot(Double(spot.0 - 0.5), Double(spot.1 - 0.5))
                                let burstElapsed = timeline.date.timeIntervalSince(burstDate) - distFromCenter * 0.26
                                if !reduceMotion, burstElapsed > 0, burstElapsed < 0.75 {
                                    let wave = sin(burstElapsed * .pi / 0.32) * exp(-burstElapsed * 4.2)
                                    scale *= (1.0 + 0.26 * wave)
                                }

                                let px = spot.0 * w + dx
                                let py = spot.1 * h + dy
                                let angle = Angle.degrees(spot.3 + swayDeg)

                                context.drawLayer { layer in
                                    layer.opacity = spot.4
                                    layer.translateBy(x: px, y: py)
                                    layer.rotate(by: angle)
                                    layer.scaleBy(x: scale, y: scale)
                                    layer.draw(resolved, at: .zero, anchor: .center)
                                }
                            }
                        }
                        .ignoresSafeArea(ignoresSafeAreaEdges ? .all : [])
                        .allowsHitTesting(false)
                    }
                }
            } else {
                // Qewie 风格全屏柔和染色底 + 极细点阵纹理
                Color(hex: style.canvasBackdropHex(for: colorScheme))
                    .ignoresSafeArea(ignoresSafeAreaEdges ? .all : [])

                Canvas { context, size in
                    let spacing: CGFloat = 24
                    let dotRadius: CGFloat = 1.0
                    let dotColor = backdropIsDark
                        ? Color.white.opacity(0.06)
                        : Color.black.opacity(0.045)
                    var x: CGFloat = spacing / 2
                    while x < size.width {
                        var y: CGFloat = spacing / 2
                        while y < size.height {
                            context.fill(
                                Path(ellipseIn: CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)),
                                with: .color(dotColor)
                            )
                            y += spacing
                        }
                        x += spacing
                    }
                }
                .ignoresSafeArea(ignoresSafeAreaEdges ? .all : [])
                .allowsHitTesting(false)
            }
        }
        .animation(Theme.Motion.resolve(Theme.Motion.smooth, reduceMotion: reduceMotion), value: pair.primary)
        .onChange(of: emojis) { _, _ in
            burstDate = Date()
        }
        .onChange(of: pair.primary) { _, _ in
            burstDate = Date()
        }
    }
}
