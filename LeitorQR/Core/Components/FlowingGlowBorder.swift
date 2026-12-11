import SwiftUI

/// 绕边流动的光带。
///
/// QRStudio Kit 的「流光边框」是 `AngularGradient` 锥形渐变 + 旋转角度。本项目
/// 不允许任何渐变类型（用户两次强调），所以换成另一种画法：
/// 沿圆角矩形取一段真实贝塞尔弧，用**三层不同宽度 / 透明度 / 模糊半径**叠加，
/// 窄而亮的前端 + 宽而暗的拖尾，人眼读到的是同一件事——一道光泽绕着边框跑。
///
/// 试过把周界切成几十段实色短线来模拟锥形渐变：拐角处会露出接缝，段之间还会
/// 因为叠加而出现周期性的亮块，已放弃。
///
/// 用法：
/// - 不传 `phase` 就自己跑一条时间轴（`speed` 圈/秒）；
/// - 调用方已经有 `TimelineView` 时传 `phase`，避免两套时间轴相位打架。
struct FlowingGlowBorder: View {

    /// 卡片圆角，跟被描边的容器保持一致。
    var cornerRadius: CGFloat
    /// 光带最亮那层的粗细，其余层按比例推。
    var lineWidth: CGFloat = 2.2
    /// 每秒绕几圈。0 = 静止。
    var speed: Double = 0.14
    /// 亮度 0…1，0 时只剩发丝边。
    var intensity: Double = 1
    /// 外部相位 0…1。传了就完全由调用方驱动。
    var phase: Double?
    /// 主光颜色。
    var tint: Color = Theme.Palette.primary
    /// 前端高光颜色。传 nil 就用 `tint`。
    var sheen: Color? = Theme.Palette.primaryGlow
    /// 光带离容器边缘的距离。nil 时按线宽自动算。
    /// 传负值可让光带压在边缘外侧（浅色卡片上靠深色背景才看得见）。
    var insetOverride: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var coreColor: Color { sheen ?? tint }

    var body: some View {
        Group {
            if let phase {
                ribbon(phase: phase)
            } else if reduceMotion {
                ribbon(phase: 0.12)
            } else {
                // 30Hz 足够：最慢一档 0.1 圈/秒 ≈ 36°/秒，跟满帧看不出差别，
                // 但能省掉一半的离屏模糊开销（每道光是 6 层带 blur 的描边）。
                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    ribbon(phase: (t * speed).truncatingRemainder(dividingBy: 1))
                }
            }
        }
        // 必须先把这几层带 blur 的描边合成一个图层：否则调用方加的 `clipShape`
        // 裁不住它们，光会从面板边缘外面漏出来（圆角外冒出一道蓝条）。
        .compositingGroup()
        .allowsHitTesting(false)
    }

    // MARK: - 绘制

    private func ribbon(phase: Double) -> some View {
        ZStack {
            // 发丝边：光带跑过去之后边框不能「消失」，所以底边常驻。
            // 压得很淡——否则整圈都亮，看起来就只是一条蓝色描边，不像有光在跑。
            RingArc(cornerRadius: cornerRadius, start: 0, length: 1, inset: inset)
                .stroke(tint.opacity(0.10 * max(0.4, intensity)), lineWidth: 1)

            lobe(head: phase, gain: 1)
            // 对角冷光：Kit 里第二个锥形亮部，弱一档，避免整圈一样亮。
            lobe(head: phase + 0.5, gain: 0.62)
        }
    }

    /// 一道光：所有层**共用同一个头**，只让尾巴的长短和宽度不同。
    ///
    /// 早期版本让三层的头尾各自错开，结果每条层的终点都露出一道生硬的截断，
    /// 看上去像贴了三条胶带。改成共用头之后，衰减只发生在尾部，头部就是一个亮点。
    @ViewBuilder
    private func lobe(head: Double, gain: Double) -> some View {
        let a = intensity * gain

        layer(head: head, length: 0.26, width: lineWidth * 2.2, blurR: lineWidth * 2.4,
              opacity: 0.13 * a, color: tint)
        layer(head: head, length: 0.15, width: lineWidth * 1.5, blurR: lineWidth * 0.9,
              opacity: 0.26 * a, color: tint)
        // 头部要短：拉太长就变成「一段亮边」，看不出是一个点在跑。
        layer(head: head, length: 0.055, width: lineWidth * 1.1, blurR: lineWidth * 0.35,
              opacity: 1.0 * a, color: coreColor)
    }

    private func layer(
        head: Double,
        length: Double,
        width: CGFloat,
        blurR: CGFloat,
        opacity: Double,
        color: Color
    ) -> some View {
        RingArc(cornerRadius: cornerRadius, start: head - length, length: length, inset: inset)
            .stroke(color.opacity(opacity), style: .init(lineWidth: width, lineCap: .round))
            .blur(radius: blurR)
    }

    /// 光带离容器边缘的距离。贴边太近会被外发光糊住，太远又像多画了一圈边框。
    private var inset: CGFloat { insetOverride ?? lineWidth * 3.8 }
}

/// 圆角矩形周界上的一段弧，`end` 超过 1 时自动回绕到起点那一侧。
private struct RingArc: Shape {
    var cornerRadius: CGFloat
    var start: Double
    var length: Double
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let inner = rect.insetBy(dx: inset, dy: inset)
        guard inner.width > 1, inner.height > 1 else { return Path() }
        let base = Path(
            roundedRect: inner,
            cornerRadius: max(0, cornerRadius - inset),
            style: .continuous
        )

        let from = start.truncatingRemainder(dividingBy: 1)
        let s = from < 0 ? from + 1 : from
        let e = s + length

        if e <= 1 {
            return base.trimmedPath(from: s, to: e)
        }
        var path = base.trimmedPath(from: s, to: 1)
        path.addPath(base.trimmedPath(from: 0, to: min(1, e - 1)))
        return path
    }
}

#Preview {
    VStack(spacing: 24) {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(Theme.Palette.ink)
            .frame(height: 190)
            .overlay(
                FlowingGlowBorder(
                    cornerRadius: 28,
                    lineWidth: 1.8,
                    tint: Theme.Palette.primaryGlow,
                    sheen: .white
                )
            )
            .padding(.horizontal, 16)

        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Theme.Palette.surface)
            .frame(width: 132, height: 132)
            .overlay(FlowingGlowBorder(cornerRadius: 22))
    }
    .padding()
    .background(Theme.Palette.background)
}
