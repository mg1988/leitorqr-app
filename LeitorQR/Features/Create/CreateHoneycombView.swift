import SwiftUI
import UIKit

/// 全屏 3D 球面高斯毛玻璃蜂窝模板画布（无导航栏、无顶部筛选、无底部按钮，纯净沉浸式 3D 球冠）。
///
/// - **纯浏览滚动，不自动选中**：
///   2D 任意方向自由拖拽与轻惯性回弹，仅按球面空间透视自然放大居中区域，绝不在滚动过程中触发选中状态。
/// - **点击即选中并直达创建**：
///   仅在手指轻点某个 3D 高斯毛玻璃球珠时亮起选中光环并伴随轻触感，随即进入对应二维码/条形码创建页。
/// - **高斯毛玻璃 + 3D 球面曲率 + 液态光泽**：
///   真实 `.ultraThinMaterial` 背景模糊、预缓存微磨砂颗粒纹理、随球面角度流动的液态扫光、
///   顶部凸透镜高光与菲涅尔晶边，背景辅以柔和视差高斯光斑透射。
struct CreateHoneycombView: View {

    let namespace: Namespace.ID
    let onSelect: (CreateMode, String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tileSize: CGFloat = 110
    private let gap: CGFloat = 10
    private let rows: Int = 5
    private let columns: Int = 5
    private let focusRadius: CGFloat = 64
    private let fadeRadius: CGFloat = 355
    private let minimumScale: CGFloat = 0.50
    private let scaleDistance: CGFloat = 760
    private let sphereRadius: CGFloat = 325
    private let springResponse: Double = 0.40
    private let springDamping: Double = 0.84

    @State private var settledOffset: CGSize?
    @State private var dragTranslation: CGSize = .zero
    /// 仅在点击具体气泡时短暂标记选中并立即跳转进入创建页；滚动过程永不改变。
    @State private var tappedMode: CreateMode?
    @State private var tapHapticTick: Int = 0
    /// 防止拖完松手瞬间误触发气泡点击。
    @State private var suppressTapUntil: Date = .distantPast

    /// 5 × 5 = 25 个唯一创建模板（中心 `(2, 2)` 为「网址」，内环 6 格为最高频类型，外环覆盖社交 / 内容 / 条形码）
    private static let grid: [[HoneycombItem]] = [
        // Row 0 (staggered right)
        [
            HoneycombItem(mode: .custom),
            HoneycombItem(mode: .type(.sms)),
            HoneycombItem(mode: .type(.location)),
            HoneycombItem(mode: .type(.whatsapp)),
            HoneycombItem(mode: .type(.tiktok))
        ],
        // Row 1
        [
            HoneycombItem(mode: .barcode(.aztec)),
            HoneycombItem(mode: .type(.text)),
            HoneycombItem(mode: .type(.wifi)),
            HoneycombItem(mode: .type(.wechat)),
            HoneycombItem(mode: .type(.youtube))
        ],
        // Row 2 (staggered right — 初始居中 (2,2) Website)
        [
            HoneycombItem(mode: .type(.email)),
            HoneycombItem(mode: .type(.telegram)),
            HoneycombItem(mode: .type(.website)),
            HoneycombItem(mode: .type(.instagram)),
            HoneycombItem(mode: .type(.facebook))
        ],
        // Row 3
        [
            HoneycombItem(mode: .barcode(.pdf417)),
            HoneycombItem(mode: .type(.phone)),
            HoneycombItem(mode: .type(.contact)),
            HoneycombItem(mode: .type(.xiaohongshu)),
            HoneycombItem(mode: .type(.x))
        ],
        // Row 4 (staggered right)
        [
            HoneycombItem(mode: .barcode(.ean13)),
            HoneycombItem(mode: .barcode(.ean8)),
            HoneycombItem(mode: .barcode(.code128)),
            HoneycombItem(mode: .type(.linkedin)),
            HoneycombItem(mode: .barcode(.code39))
        ]
    ]

    var body: some View {
        GeometryReader { geometry in
            let viewport = geometry.size
            // 底部无悬浮按钮，球冠重心正居画面中央
            let focalCenter = CGPoint(x: viewport.width / 2, y: viewport.height * 0.49)
            let start = centeredOffset(row: 2, column: 2, focalCenter: focalCenter)
            let base = settledOffset ?? start
            let offset = clampOffset(
                CGSize(
                    width: base.width + dragTranslation.width,
                    height: base.height + dragTranslation.height
                ),
                focalCenter: focalCenter
            )

            ZStack(alignment: .topLeading) {
                // 多层柔和视差高斯环境光场（纯空间氛围光，不随滚动切换选中色）
                gaussianAmbientLightStage(focalCenter: focalCenter, offset: offset)
                    .allowsHitTesting(false)

                ForEach(0..<rows, id: \.self) { row in
                    ForEach(0..<columns, id: \.self) { column in
                        tile(
                            row: row,
                            column: column,
                            offset: offset,
                            focalCenter: focalCenter
                        )
                    }
                }
            }
            .frame(width: viewport.width, height: viewport.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        suppressTapUntil = Date().addingTimeInterval(0.22)
                        withTransaction(Transaction(animation: nil)) {
                            dragTranslation = value.translation
                        }
                    }
                    .onEnded { value in
                        suppressTapUntil = Date().addingTimeInterval(0.18)
                        let extraX = max(-165, min(165, (value.predictedEndTranslation.width - value.translation.width) * 0.36))
                        let extraY = max(-165, min(165, (value.predictedEndTranslation.height - value.translation.height) * 0.36))
                        let released = clampOffset(
                            CGSize(
                                width: base.width + value.translation.width + extraX,
                                height: base.height + value.translation.height + extraY
                            ),
                            focalCenter: focalCenter
                        )
                        let targetCell = nearestCell(to: released, focalCenter: focalCenter)
                        let targetOffset = centeredOffset(row: targetCell.row, column: targetCell.column, focalCenter: focalCenter)

                        withAnimation(reduceMotion ? nil : .spring(response: springResponse, dampingFraction: springDamping)) {
                            settledOffset = targetOffset
                            dragTranslation = .zero
                        }
                    }
            )
        }
        .sensoryFeedback(.impact(weight: .light), trigger: tapHapticTick)
        .onAppear {
            tappedMode = nil
        }
    }

    // MARK: - 背景高斯模糊环境光场（柔和中性空间光，透过毛玻璃球珠呈现通透折射）

    private func gaussianAmbientLightStage(focalCenter: CGPoint, offset: CGSize) -> some View {
        let parallaxX = max(-36, min(36, offset.width * 0.08))
        let parallaxY = max(-36, min(36, offset.height * 0.08))

        return ZStack {
            Circle()
                .fill(Theme.Palette.primary.opacity(colorScheme == .dark ? 0.24 : 0.14))
                .frame(width: 280, height: 280)
                .blur(radius: 76)
                .position(x: focalCenter.x + parallaxX, y: focalCenter.y + parallaxY)

            Circle()
                .fill(
                    (colorScheme == .dark ? Color(hex: 0x5EE7FF) : Color(hex: 0x389BFF))
                        .opacity(colorScheme == .dark ? 0.16 : 0.13)
                )
                .frame(width: 220, height: 220)
                .blur(radius: 74)
                .position(x: focalCenter.x - 115 - parallaxX * 0.6, y: focalCenter.y - 140 - parallaxY * 0.6)

            Circle()
                .fill(
                    (colorScheme == .dark ? Color(hex: 0xC084FC) : Color(hex: 0xFF6B9D))
                        .opacity(colorScheme == .dark ? 0.16 : 0.12)
                )
                .frame(width: 230, height: 230)
                .blur(radius: 78)
                .position(x: focalCenter.x + 120 + parallaxX * 0.5, y: focalCenter.y + 135 + parallaxY * 0.5)
        }
    }

    // MARK: - 单个 3D 球面高斯毛玻璃气泡（纯空间放大，仅点击选中）

    private func tile(row: Int, column: Int, offset: CGSize, focalCenter: CGPoint) -> some View {
        let center = tileCenter(row: row, column: column)
        let rawX = center.x + offset.width
        let rawY = center.y + offset.height
        let dx = rawX - focalCenter.x
        let dy = rawY - focalCenter.y
        let rawDist = hypot(dx, dy)

        // 球面曲率投影：外围气泡顺着隐形 3D 球面自然内收
        let normalizedDist = min(1.0, rawDist / fadeRadius)
        let sphericalPull: CGFloat = reduceMotion ? 1.0 : (1.0 - 0.14 * normalizedDist * normalizedDist)
        let x = focalCenter.x + dx * sphericalPull
        let y = focalCenter.y + dy * sphericalPull
        let distance = hypot(x - focalCenter.x, y - focalCenter.y)

        let opacity = min(max(1 - max(0, distance - focusRadius) / (fadeRadius - focusRadius), 0), 1)
        let baseScale = max(minimumScale, 1 - distance / scaleDistance)
        let centerProximity = max(0.0, min(1.0, 1.0 - distance / (focusRadius * 1.65)))
        let scale = baseScale * (1.0 + 0.12 * centerProximity)

        // 3D 球面切线偏转角
        let tiltDegrees = reduceMotion ? 0.0 : min(44.0, Double(distance / sphereRadius) * 42.0)
        let axisX: CGFloat = rawDist > 0.5 ? (-dy / rawDist) : 0
        let axisY: CGFloat = rawDist > 0.5 ? (dx / rawDist) : 1
        let depthDim = reduceMotion ? 0.0 : (-0.14 * Double(normalizedDist * normalizedDist))

        let item = Self.grid[row][column]
        let sourceID = "honeycomb_\(item.mode.heroID)"
        let isTapped = (tappedMode == item.mode)

        return Button {
            guard Date() >= suppressTapUntil else { return }
            tapHapticTick += 1
            withAnimation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion)) {
                tappedMode = item.mode
            }
            onSelect(item.mode, sourceID)
        } label: {
            HoneycombGlassOrbTile(
                item: item,
                size: tileSize,
                isSelected: isTapped,
                centerProximity: centerProximity,
                normX: max(-1, min(1, dx / fadeRadius)),
                normY: max(-1, min(1, dy / fadeRadius))
            )
            .heroTransitionSource(id: sourceID, in: namespace)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.91))
        .rotation3DEffect(
            .degrees(tiltDegrees),
            axis: (x: axisX, y: axisY, z: 0),
            perspective: 0.52
        )
        .scaleEffect(scale)
        .brightness(depthDim)
        .opacity(opacity)
        .zIndex(isTapped ? 40 : Double(20.0 - min(20.0, distance / 25.0)))
        .position(x: x, y: y)
        .allowsHitTesting(opacity > 0.14)
        .accessibilityLabel(item.title)
        .accessibilityHidden(opacity < 0.12)
    }

    // MARK: - 六边形交错网格与中心平滑回弹数学

    private func tileCenter(row: Int, column: Int) -> CGPoint {
        let pitch = tileSize + gap
        return CGPoint(
            x: tileSize / 2 + CGFloat(column) * pitch + (row.isMultiple(of: 2) ? pitch / 2 : 0),
            y: tileSize / 2 + CGFloat(row) * pitch
        )
    }

    private func clampOffset(_ offset: CGSize, focalCenter: CGPoint) -> CGSize {
        let first = tileCenter(row: 1, column: 0)
        let last = tileCenter(row: rows - 1, column: columns - 1)
        let evenLast = tileCenter(row: rows.isMultiple(of: 2) ? rows - 2 : rows - 1, column: columns - 1)
        return CGSize(
            width: min(max(offset.width, focalCenter.x - max(last.x, evenLast.x)), focalCenter.x - first.x),
            height: min(max(offset.height, focalCenter.y - last.y), focalCenter.y - tileCenter(row: 0, column: 0).y)
        )
    }

    private func centeredOffset(row: Int, column: Int, focalCenter: CGPoint) -> CGSize {
        let center = tileCenter(row: row, column: column)
        return clampOffset(
            CGSize(width: focalCenter.x - center.x, height: focalCenter.y - center.y),
            focalCenter: focalCenter
        )
    }

    private func nearestCell(to offset: CGSize, focalCenter: CGPoint) -> GridCell {
        let targetX = focalCenter.x - offset.width
        let targetY = focalCenter.y - offset.height
        let pitch = tileSize + gap
        let approximateRow = min(max(Int(((targetY - tileSize / 2) / pitch).rounded()), 0), rows - 1)
        var bestRow = 2
        var bestColumn = 2
        var bestDistance = CGFloat.infinity

        for row in max(0, approximateRow - 1)...min(rows - 1, approximateRow + 1) {
            let stagger = row.isMultiple(of: 2) ? pitch / 2 : 0
            let column = min(max(Int(((targetX - tileSize / 2 - stagger) / pitch).rounded()), 0), columns - 1)
            let center = tileCenter(row: row, column: column)
            let distance = pow(center.x - targetX, 2) + pow(center.y - targetY, 2)
            if distance < bestDistance {
                bestDistance = distance
                bestRow = row
                bestColumn = column
            }
        }
        return GridCell(row: bestRow, column: bestColumn)
    }
}

// MARK: - 3D 高斯毛玻璃球珠（真实背景模糊 + 微磨砂颗粒纹理 + 流动液态镜面光泽）

private struct HoneycombGlassOrbTile: View {

    let item: HoneycombItem
    let size: CGFloat
    /// 仅在点击触发时为 true，滚动过程中所有气泡保持统一纯净玻璃质感、不出现选中框。
    let isSelected: Bool
    let centerProximity: CGFloat
    let normX: CGFloat
    let normY: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let lightX = 0.28 - Double(normX) * 0.16
        let lightY = 0.20 - Double(normY) * 0.14
        let sweepShift = Double(normX) * 0.24

        ZStack {
            // 1. 真实高斯背景模糊基底
            Circle()
                .fill(.ultraThinMaterial)

            // 2. 通透着色玻璃体
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: item.tint.opacity(colorScheme == .dark ? 0.80 : 0.86), location: 0.0),
                            .init(color: item.tint.opacity(colorScheme == .dark ? 0.62 : 0.72), location: 0.58),
                            .init(color: item.tint.opacity(colorScheme == .dark ? 0.42 : 0.58), location: 1.0)
                        ],
                        center: UnitPoint(x: lightX, y: lightY),
                        startRadius: 4,
                        endRadius: size * 0.72
                    )
                )

            // 3. 立体球体明暗体积光
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.30), location: 0.0),
                            .init(color: .clear, location: 0.46),
                            .init(color: Color.black.opacity(colorScheme == .dark ? 0.46 : 0.24), location: 1.0)
                        ],
                        center: UnitPoint(x: lightX, y: lightY),
                        startRadius: 2,
                        endRadius: size * 0.78
                    )
                )

            // 4. 高斯磨砂微颗粒纹理
            FrostedGlassGrainOverlay(opacity: colorScheme == .dark ? 0.20 : 0.15)
                .clipShape(Circle())

            // 5. 随角度滑移的斜向液态玻璃扫光光泽
            Circle()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: max(0.0, 0.04 + sweepShift)),
                            .init(color: Color.white.opacity(0.14), location: max(0.0, min(1.0, 0.22 + sweepShift))),
                            .init(color: Color.white.opacity(colorScheme == .dark ? 0.36 : 0.46), location: max(0.0, min(1.0, 0.31 + sweepShift))),
                            .init(color: Color.white.opacity(0.10), location: max(0.0, min(1.0, 0.42 + sweepShift))),
                            .init(color: .clear, location: min(1.0, 0.58 + sweepShift))
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 6. 顶部凸透镜玻璃弯月高光 + 晶点镜面反光
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.78),
                            Color.white.opacity(0.24),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: size * 0.64, height: size * 0.30)
                .offset(x: -normX * 5, y: -size * 0.29)
                .blur(radius: 1.0)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.88), .clear],
                        center: .center,
                        startRadius: 0.5,
                        endRadius: size * 0.14
                    )
                )
                .frame(width: size * 0.26, height: size * 0.26)
                .offset(x: -size * 0.22 - normX * 4, y: -size * 0.24 - normY * 3)

            // 7. 底部彩色焦散折射回光
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.32 + 0.14 * Double(centerProximity)),
                            .clear
                        ],
                        center: UnitPoint(x: 0.68, y: 0.90),
                        startRadius: 2,
                        endRadius: size * 0.40
                    )
                )
                .blendMode(.plusLighter)

            // 8. 悬浮内嵌的立体图标 + 标题
            VStack(spacing: 5) {
                item.mark(size: 31)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.30), radius: 4, x: 0, y: 2.5)

                Text(item.title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 10)
            }
            .offset(y: 2)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // 9. 菲涅尔玻璃边缘折射环（平时保持统一通透质感；仅点击选中瞬间亮起纯白高亮边框）
        .overlay {
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: isSelected
                            ? [
                                Color.white.opacity(1.0),
                                Color.white.opacity(0.75),
                                Color(hex: 0xA5F3FC).opacity(0.65),
                                Color.white.opacity(0.95)
                            ]
                            : [
                                Color.white.opacity(colorScheme == .dark ? 0.72 : 0.92),
                                Color.white.opacity(0.22),
                                Color.black.opacity(colorScheme == .dark ? 0.38 : 0.15),
                                Color.white.opacity(0.46)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isSelected ? 2.6 : 1.6
                )
        }
        // 内壁玻璃厚度倒角环
        .overlay {
            Circle()
                .inset(by: 2.2)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.48), .clear, Color.black.opacity(0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
        }
        // 10. 双重立体空间投影
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? (0.46 + 0.14 * Double(centerProximity)) : (0.15 + 0.08 * Double(centerProximity))),
            radius: 7 + 5 * centerProximity,
            x: normX * 6,
            y: (6 + 5 * centerProximity) + normY * 4
        )
        .shadow(
            color: item.tint.opacity(isSelected ? 0.68 : (0.18 + 0.22 * Double(centerProximity))),
            radius: isSelected ? 24 : (9 + 8 * centerProximity),
            y: 5 + 4 * centerProximity
        )
    }
}

// MARK: - 预缓存高斯毛玻璃微磨砂纹理（跨创建页与历史展架复用）

struct FrostedGlassGrainOverlay: View {
    let opacity: Double

    var body: some View {
        if let grain = GlassGrainTexture.shared {
            Image(uiImage: grain)
                .resizable(resizingMode: .tile)
                .interpolation(.none)
                .blendMode(.overlay)
                .opacity(opacity)
                .allowsHitTesting(false)
        }
    }
}

private enum GlassGrainTexture {
    static let shared: UIImage? = makeTile(side: 128)

    private static func makeTile(side: Int) -> UIImage? {
        let count = side * side
        var pixels = [UInt8](repeating: 128, count: count)
        var state: UInt64 = 0x9E3779B97F4A7C15
        @inline(__always)
        func nextByte() -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 56) & 0xFF)
        }

        for i in 0..<count {
            let g = (nextByte() + nextByte() + nextByte()) / 3
            pixels[i] = UInt8(clamping: g)
        }

        let colorSpace = CGColorSpaceCreateDeviceGray()
        return pixels.withUnsafeMutableBytes { raw -> UIImage? in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: side,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ),
                  let cgImage = ctx.makeImage() else {
                return nil
            }
            return UIImage(cgImage: cgImage, scale: 2.0, orientation: .up)
        }
    }
}

// MARK: - 内部数据模型

private struct GridCell: Equatable {
    let row: Int
    let column: Int
}

private struct HoneycombItem {
    let mode: CreateMode

    var title: String { mode.title }
    var tint: Color { mode.tint }

    @ViewBuilder
    func mark(size: CGFloat) -> some View {
        switch mode {
        case .type(let type):
            BrandMark(type: type, size: size)
        case .barcode(let kind):
            BarcodeMark(kind: kind, size: size)
        case .custom:
            PlusMark(size: size * 0.85)
        }
    }
}
