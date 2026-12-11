import SwiftUI

/// 创建首页的「活」二维码卡片。
///
/// 交互与状态机参考 QRStudio Kit（`LivingQRCardView` + `QRMatrixEngine` + `Wireframe3D`）：
/// - 每 4.2 秒一道斜向扫光掠过点阵；
/// - 按住拖动会在触点激起涟漪，点阵随距离缩放 / 染色 / 轻微推开，整张卡跟着倾斜；
/// - 轻点一次点阵像溶解一样旋开，露出旋转的 3D 八面体线框；再点一次收回来。
///
/// 落地时改了三处，都是项目的硬约束：
/// 1. **不用任何渐变**（用户两次要求）。Kit 的锥形流光边框、玻璃背板全靠
///    AngularGradient / RadialGradient；这里改用 `Shape.trim` 画一段绕边跑的亮弧，
///    背板用纯色 + 阴影，视觉上一样有光感。
/// 2. 矩阵提取走 `QRCodeRenderer.exportModules(for:)`。Kit 直接拿
///    `CIQRCodeGenerator` 的 extent 当模块数，没裁 Core Image 多出来的那 2px 静区，
///    内容一长整张码就错位（本项目踩过）。
/// 3. 所有颜色 / 圆角 / 动效取自 `Theme`，不硬编码。
struct LivingQRCodeView: View {
    let payload: String
    var cardSize: CGFloat = 144
    var qrSize: CGFloat = 132
    @Binding var wireframeActive: Bool
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dots: [LivingDot] = []
    @State private var finders: [LivingFinder] = []
    @State private var gridSize: Int = 21
    @State private var ripples: [LivingRipple] = []
    @State private var pointerActive = false
    @State private var pointer = CGPoint(x: 0.5, y: 0.5)
    @State private var tilt: CGSize = .zero
    @State private var dissolve: Double = 0
    @State private var lastFrame: TimeInterval = 0
    @State private var toggledAt: TimeInterval = 0
    @State private var borderPhase: Double = 0

    private var cornerRadius: CGFloat { cardSize > 200 ? 28 : 22 }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let cycle = now.truncatingRemainder(dividingBy: 4.2)
            let ambient = (cycle <= 1.25 && dissolve < 0.05 && !reduceMotion)
                ? LivingQREngine.easeInOutCubic(cycle / 1.25)
                : -1.0

            ZStack {
                roundedBody

                // 绕边跑的亮弧：Shape.trim 只画周界的一小段，不需要锥形渐变。
                borderComet

                VStack(spacing: 8) {
                    ZStack {
                        matrixCanvas(now: now, ambient: ambient)
                        centerEmblem
                    }
                    .frame(width: qrSize, height: qrSize)
                }
            }
            .frame(width: cardSize, height: cardSize)
            .rotation3DEffect(.degrees(tilt.height), axis: (x: 1, y: 0, z: 0))
            .rotation3DEffect(.degrees(tilt.width), axis: (x: 0, y: 1, z: 0))
            .scaleEffect(wireframeActive ? 0.988 : 1)
            // 相位推进放在 TimelineView 里：偏好值驱动的整屏动画用 repeatForever 拿不到稳定相位。
            .onChange(of: timeline.date) { _, date in
                let t = date.timeIntervalSinceReferenceDate
                let dt = lastFrame == 0 ? 0 : min(0.05, max(0, t - lastFrame))
                lastFrame = t
                let target = wireframeActive ? 1.0 : 0.0
                dissolve += (target - dissolve) * min(1, dt * (target > dissolve ? 4.4 : 3.2))
                if reduceMotion { dissolve = target }
                borderPhase = (borderPhase + dt * (dissolve > 0.05 ? 0.32 : 0.12))
                    .truncatingRemainder(dividingBy: 1)
                ripples.removeAll { t - $0.start > 1.4 }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !reduceMotion else { return }
                    pointerActive = true
                    let nx = LivingQREngine.clamp01(value.location.x / cardSize)
                    let ny = LivingQREngine.clamp01(value.location.y / cardSize)
                    pointer = CGPoint(x: nx, y: ny)
                    tilt = CGSize(width: (nx - 0.5) * 6.5, height: (0.5 - ny) * 6.5)
                    let t = Date().timeIntervalSinceReferenceDate
                    if ripples.last.map({ t - $0.start > 0.12 }) ?? true {
                        ripples.append(LivingRipple(nx: nx, ny: ny, start: t, strength: 0.7))
                    }
                }
                .onEnded { value in
                    pointerActive = false
                    withAnimation(Theme.Motion.smooth) { tilt = .zero }
                    guard abs(value.translation.width) < 8, abs(value.translation.height) < 8 else { return }
                    let t = Date().timeIntervalSinceReferenceDate
                    toggledAt = t
                    ripples.append(LivingRipple(nx: 0.5, ny: 0.5, start: t, strength: 1.25))
                    wireframeActive.toggle()
                    onTap?()
                }
        )
        .onAppear { rebuild() }
        .onChange(of: payload) { _, _ in rebuild() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Create.previewLive)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - 层

    private var roundedBody: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.Palette.surface)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.Palette.border, lineWidth: 1)
        }
        .overlay {
            // 顶上一小片提亮：两枚实心模糊椭圆叠出来，不用径向渐变。
            VStack {
                Ellipse()
                    .fill(Theme.Palette.primary.opacity(0.10))
                    .frame(width: cardSize * 0.72, height: cardSize * 0.34)
                    .blur(radius: 18)
                    .offset(y: -cardSize * 0.28)
                Spacer()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(color: Theme.Palette.primary.opacity(wireframeActive ? 0.28 : 0.12), radius: 16, y: 6)
    }

    private var borderComet: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius + 2, style: .continuous)
                .strokeBorder(Theme.Palette.primary.opacity(wireframeActive ? 0.30 : 0.14), lineWidth: 1)

            // Kit 的锥形流光边框：这里由 `FlowingGlowBorder` 用实色短弧拼出来，无渐变。
            FlowingGlowBorder(
                cornerRadius: cornerRadius + 2,
                lineWidth: 1.9,
                intensity: wireframeActive ? 1 : 0.85,
                phase: borderPhase,
                // 压到卡片边缘外侧：白光底上蓝光看不出来，得让它压着深色面板才成立。
                insetOverride: -0.4
            )
        }
        .padding(-2)
        .allowsHitTesting(false)
    }

    private func matrixCanvas(now: TimeInterval, ambient: Double) -> some View {
        Canvas { ctx, size in
            let pad: Double = cardSize > 200 ? 10 : 6
            let gridPx = size.width - pad * 2
            let cell = gridPx / Double(max(gridSize, 1))
            let dark = Theme.Palette.textPrimary

            // 定位角： Kit 的圆角 L 形，三个角各画一圈粗描边 + 内芯。
            let finderFade = LivingQREngine.clamp01(1 - dissolve * 1.45)
            if finderFade > 0.01 {
                for f in finders {
                    let fx = pad + Double(f.col) * cell
                    let fy = pad + Double(f.row) * cell
                    let side = 7 * cell
                    let stroke = cell * 1.04
                    let outer = CGRect(
                        x: fx + stroke * 0.5, y: fy + stroke * 0.5,
                        width: side - stroke, height: side - stroke
                    )
                    ctx.stroke(
                        Path(roundedRect: outer, cornerRadius: cell * 1.5),
                        with: .color(dark.opacity(finderFade)),
                        lineWidth: stroke
                    )
                    let inset = cell * 2.02
                    let inner = CGRect(
                        x: fx + inset, y: fy + inset,
                        width: side - inset * 2, height: side - inset * 2
                    )
                    ctx.fill(
                        Path(roundedRect: inner, cornerRadius: cell * 0.85),
                        with: .color(Theme.Palette.primary.opacity(0.75 * finderFade))
                    )
                }
            }

            if dissolve < 0.99 {
                let base = cell * 0.39
                for dot in dots {
                    let s = LivingQREngine.sample(
                        dot, now: now, ripples: ripples,
                        pointerActive: pointerActive, pointer: pointer,
                        dissolve: dissolve, ambient: ambient
                    )
                    guard s.alpha > 0.015, s.scale > 0.02 else { continue }
                    let x = pad + (dot.nx + s.offsetX) * gridPx
                    let y = pad + (dot.ny + s.offsetY) * gridPx
                    let r = base * s.scale
                    let color = s.mix > 0.25 ? Theme.Palette.primary : dark
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                        with: .color(color.opacity(s.alpha))
                    )
                }
            }

            if dissolve > 0.14 {
                let elapsed = now - toggledAt
                let edges = LivingWireframe.octahedron.project(
                    rotY: 0.55 + elapsed * 1.25,
                    rotX: 0.24 + sin(elapsed * 1.3) * 0.09,
                    center: CGPoint(x: size.width / 2, y: size.height / 2),
                    scale: (cardSize > 200 ? 68 : 40) * (0.68 + 0.32 * LivingQREngine.easeOutCubic(dissolve))
                )
                let alpha = LivingQREngine.easeOutCubic(LivingQREngine.clamp01((dissolve - 0.14) / 0.55))
                for edge in edges {
                    var path = Path()
                    path.move(to: edge.p1)
                    path.addLine(to: edge.p2)
                    ctx.stroke(
                        path,
                        with: .color(Theme.Palette.primary.opacity(edge.alpha * alpha)),
                        style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var centerEmblem: some View {
        Circle()
            .fill(Theme.Palette.surface)
            .frame(width: cardSize > 200 ? 44 : 27, height: cardSize > 200 ? 44 : 27)
            .overlay(Circle().strokeBorder(Theme.Palette.border, lineWidth: 1))
            .overlay {
                RoundedRectangle(cornerRadius: cardSize > 200 ? 5 : 3, style: .continuous)
                    .fill(Theme.Palette.primary)
                    .frame(width: cardSize > 200 ? 16 : 10, height: cardSize > 200 ? 16 : 10)
                    .rotationEffect(.degrees(45))
            }
            .opacity(LivingQREngine.clamp01(1 - dissolve * 2.4))
            .allowsHitTesting(false)
    }

    // MARK: - 矩阵

    private func rebuild() {
        guard let matrix = try? QRCodeRenderer.exportModules(for: payload), !matrix.isEmpty else {
            dots = []
            finders = []
            return
        }
        let n = matrix.count
        gridSize = n
        var next: [LivingDot] = []
        for r in 0..<n {
            for c in 0..<n {
                guard matrix[r][c], !LivingQREngine.isFinder(row: r, col: c, size: n) else { continue }
                let nx = (Double(c) + 0.5) / Double(n)
                let ny = (Double(r) + 0.5) / Double(n)
                // 中心圆片留给徽标；只是装饰卡，允许挖空。
                guard hypot(nx - 0.5, ny - 0.5) > 0.145 else { continue }
                let seed = LivingQREngine.hash(row: r, col: c)
                let dx = nx - 0.5, dy = ny - 0.5
                next.append(LivingDot(
                    row: r, col: c, nx: nx, ny: ny,
                    dist: hypot(dx, dy),
                    angle: atan2(dy, dx) + (seed - 0.5) * 0.9,
                    seed: seed
                ))
            }
        }
        dots = next
        finders = [
            LivingFinder(row: 0, col: 0),
            LivingFinder(row: 0, col: n - 7),
            LivingFinder(row: n - 7, col: 0)
        ]
    }
}

// MARK: - 数据

private struct LivingDot {
    let row: Int
    let col: Int
    let nx: Double
    let ny: Double
    let dist: Double
    let angle: Double
    let seed: Double
}

private struct LivingFinder {
    let row: Int
    let col: Int
}

private struct LivingRipple {
    let nx: Double
    let ny: Double
    let start: TimeInterval
    let strength: Double
}

private struct LivingSample {
    let scale: Double
    let alpha: Double
    let offsetX: Double
    let offsetY: Double
    let mix: Double
}

// MARK: - 点阵状态机

private enum LivingQREngine {
    static func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }

    static func easeOutCubic(_ t: Double) -> Double {
        let inv = 1 - clamp01(t)
        return 1 - inv * inv * inv
    }

    static func easeInOutCubic(_ t: Double) -> Double {
        let x = clamp01(t)
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    static func hash(row: Int, col: Int) -> Double {
        let n = sin(Double(row) * 127.1 + Double(col) * 311.7) * 43758.5453123
        return n - floor(n)
    }

    static func isFinder(row: Int, col: Int, size: Int) -> Bool {
        (row < 7 && col < 7) || (row < 7 && col >= size - 7) || (row >= size - 7 && col < 7)
    }

    static func sample(
        _ dot: LivingDot,
        now: TimeInterval,
        ripples: [LivingRipple],
        pointerActive: Bool,
        pointer: CGPoint,
        dissolve: Double,
        ambient: Double
    ) -> LivingSample {
        var scale = 1.0
        var alpha = 1.0
        var ox = 0.0
        var oy = 0.0
        var mix = 0.0

        if pointerActive {
            let dx = dot.nx - pointer.x, dy = dot.ny - pointer.y
            let d = hypot(dx, dy)
            if d < 0.42 {
                let influence = pow(1 - d / 0.42, 1.7)
                let wave = sin(d * 28 - now * 10)
                mix = max(mix, influence * (0.65 + 0.35 * wave))
                scale *= 1 + influence * (0.16 * wave - 0.08)
                if d > 0.001 {
                    let push = influence * 0.012 * (0.5 + 0.5 * wave)
                    ox += (dx / d) * push
                    oy += (dy / d) * push
                }
            }
        }

        for r in ripples {
            let age = now - r.start
            guard age >= 0, age <= 1.35 else { continue }
            let dx = dot.nx - r.nx, dy = dot.ny - r.ny
            let d = hypot(dx, dy)
            let band = abs(d - age * 0.95)
            let width = 0.18
            guard band < width else { continue }
            let env = (1 - band / width) * (1 - age / 1.35) * r.strength
            let crest = cos((band / width) * .pi * 0.5)
            mix = max(mix, clamp01(crest * env * 1.15))
            scale *= 1 - env * 0.22 + crest * env * 0.32
            if d > 0.001 {
                let disp = crest * env * 0.016
                ox += (dx / d) * disp
                oy += (dy / d) * disp
            }
        }

        if ambient >= 0, ambient <= 1 {
            let diag = (dot.nx * 0.65 + dot.ny * 0.75) / 1.4
            let delta = abs(diag - (ambient * 1.35 - 0.18))
            if delta < 0.22 {
                let bell = cos((delta / 0.22) * (.pi * 0.5))
                mix = max(mix, bell * 0.82)
                scale *= 1 + bell * 0.14
            }
        }

        if dissolve > 0 {
            let delay = dot.dist * 0.62 + dot.seed * 0.28
            let local = easeInOutCubic(clamp01((dissolve * 1.28 - delay * 0.55) / 0.55))
            let swirl = dot.angle + local * 1.15
            let pull = local * (0.14 + 0.12 * dot.seed)
            ox += cos(swirl) * pull * (0.4 + dot.dist)
            oy += sin(swirl) * pull * (0.4 + dot.dist)
            mix = max(mix, sin(local * .pi) * 0.95)
            scale *= max(0, 1 - local)
            alpha *= max(0, 1 - local * 1.05)
        }

        return LivingSample(
            scale: max(0, min(1.5, scale)), alpha: clamp01(alpha),
            offsetX: ox, offsetY: oy, mix: clamp01(mix)
        )
    }
}

// MARK: - 3D 线框

private struct LivingVec3 {
    let x: Double
    let y: Double
    let z: Double
}
private struct LivingEdge {
    let a: Int
    let b: Int
}
private struct LivingProjectedEdge {
    let p1: CGPoint
    let p2: CGPoint
    let depth: Double
    let alpha: Double
}

private struct LivingWireframeModel {
    let vertices: [LivingVec3]
    let edges: [LivingEdge]

    func project(rotY: Double, rotX: Double, center: CGPoint, scale: Double) -> [LivingProjectedEdge] {
        let cy = cos(rotY), sy = sin(rotY), cx = cos(rotX), sx = sin(rotX)
        let cam = 3.6
        let pts = vertices.map { v -> (CGPoint, Double) in
            let x1 = v.x * cy - v.z * sy
            let z1 = v.x * sy + v.z * cy
            let y2 = v.y * cx - z1 * sx
            let z2 = v.y * sx + z1 * cx
            let p = cam / (cam - z2)
            return (CGPoint(x: center.x + x1 * scale * p, y: center.y + y2 * scale * p), z2)
        }
        return edges.map { e in
            let a = pts[e.a], b = pts[e.b]
            let z = (a.1 + b.1) * 0.5
            return LivingProjectedEdge(
                p1: a.0, p2: b.0, depth: z,
                alpha: 0.28 + LivingQREngine.clamp01((z + 0.9) / 1.8) * 0.66
            )
        }.sorted { $0.depth < $1.depth }
    }
}

private enum LivingWireframe {
    static let octahedron: LivingWireframeModel = {
        let r = 0.62, midY = 0.12, gap = 0.09
        let v = [
            LivingVec3(x: 0, y: -1.04, z: 0),
            LivingVec3(x: 0, y: midY - gap, z: r),
            LivingVec3(x: r, y: midY - gap, z: 0),
            LivingVec3(x: 0, y: midY - gap, z: -r),
            LivingVec3(x: -r, y: midY - gap, z: 0),
            LivingVec3(x: 0, y: 0.24 - gap, z: 0),
            LivingVec3(x: 0, y: 1.04, z: 0),
            LivingVec3(x: 0, y: midY + gap, z: r),
            LivingVec3(x: r, y: midY + gap, z: 0),
            LivingVec3(x: 0, y: midY + gap, z: -r),
            LivingVec3(x: -r, y: midY + gap, z: 0)
        ]
        let e = [
            (0,1),(0,2),(0,3),(0,4),(1,2),(2,3),(3,4),(4,1),
            (5,1),(5,2),(5,3),(5,4),(6,7),(6,8),(6,9),(6,10),
            (7,8),(8,9),(9,10),(10,7)
        ].map { LivingEdge(a: $0.0, b: $0.1) }
        return LivingWireframeModel(vertices: v, edges: e)
    }()

}
