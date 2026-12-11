import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// 自己画二维码。
///
/// 为什么不用 `CIFilter.qrCodeGenerator` 直接出图：它只会画黑白方块，
/// 改不了颜色、码点形状，也没法在中心留位放图标或 Emoji。所以这里只借用它算出**模块矩阵**，
/// 然后用 Core Graphics 重画一遍。
///
/// 两个不能省的保护：
/// - 纠错级别固定 H（约 30% 冗余），否则中心图标会把码挖坏。
/// - 三个角的定位图案单独画（外框 + 内块），不跟随码点形状——保持标准 1:1:3:1:1 比例，确保 100% 可扫。
enum QRCodeRenderer {

    /// 模块边长（点数）。12 与 `QRGeneratorService` 同级，分享出去也够解码。
    private static let moduleSize: CGFloat = 12
    /// 静区 4 个模块，规范下限。
    private static let quietZone = 4

    static func render(
        value: String,
        style: QRCodeStyle,
        logo: UIImage?,
        scale: CGFloat? = nil
    ) throws -> UIImage {
        let matrix = try modules(for: value)
        let count = matrix.count
        let side = CGFloat(count + quietZone * 2) * moduleSize

        let foreground = UIColor(style.foreground)
        let background = UIColor(style.background)

        let hasEmojiBadge = style.logoSource == .emoji
        let hasCenterBadge = hasEmojiBadge || logo != nil

        // 中心徽章（品牌图标 / 表情）在密码上会让整枚码扫不出来。
        // 居中挖洞会连着中心附近的 alignment pattern 一起吃：实测 435 字节起
        // （版本 17+）带徽章的码 Vision 全解不出，去掉徽章就正常。
        // 可扫性优先：密码不画徽章，短码照旧。
        let badgeSafe = count < 60

        // scale 为 nil 时跟屏幕走（成品 / 分享）；缩略图传小一点的倍数，省时省内存。
        let format = UIGraphicsImageRendererFormat.default()
        if let scale { format.scale = scale }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            let ctx = context.cgContext
            background.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))

            // 有中心图标/表情时，底下的码点直接不画（而不是画完再盖一块），液态 / 横条 / 书法形的边缘才干净。
            // 纠错级别 H，挖掉 ~5% 面积完全没问题。
            let hole: CGRect? = (hasCenterBadge && badgeSafe)
                ? logoFrame(side: side).insetBy(dx: -moduleSize * 0.35, dy: -moduleSize * 0.35)
                : nil

            foreground.setFill()
            drawModules(matrix, shape: style.dotShape, hole: hole, badgeShape: style.resolvedBadgeShape, in: ctx)
            drawFinderPatterns(
                count: count,
                frameShape: style.resolvedEyeShape,
                ballShape: style.resolvedEyeBallShape,
                frameColor: UIColor(hex: style.resolvedEyeHex),
                ballColor: UIColor(hex: style.resolvedEyeBallHex),
                background: background,
                in: ctx
            )

            if hasEmojiBadge, badgeSafe {
                drawEmojiBadge(
                    style.resolvedCenterEmoji,
                    side: side,
                    badgeShape: style.resolvedBadgeShape,
                    accent: UIColor(hex: style.resolvedEyeHex),
                    background: background,
                    in: ctx
                )
            } else if let logo, badgeSafe {
                drawLogo(
                    logo,
                    side: side,
                    tinted: style.logoSource == .brand,
                    badgeShape: style.resolvedBadgeShape,
                    tile: UIColor(hex: style.logoTileHex ?? style.resolvedEyeHex),
                    background: background,
                    in: ctx
                )
            }
        }
    }

    // MARK: - 模块矩阵

    /// 供矢量导出复用：与屏幕渲染完全同一份模块矩阵。
    static func exportModules(for value: String) throws -> [[Bool]] {
        try modules(for: value)
    }

    private static func modules(for value: String) throws -> [[Bool]] {
        guard let data = value.data(using: .utf8) else {
            throw BarcodeGenerationError.generationFailed
        }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "H"
        guard let output = filter.outputImage else {
            throw BarcodeGenerationError.generationFailed
        }

        let extent = output.extent.integral
        let padded = Int(extent.width)
        guard padded > 2, padded == Int(extent.height) else {
            throw BarcodeGenerationError.generationFailed
        }

        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = ciContext.createCGImage(output, from: extent) else {
            throw BarcodeGenerationError.generationFailed
        }

        guard let bitmap = CGContext(
            data: nil,
            width: padded,
            height: padded,
            bitsPerComponent: 8,
            bytesPerRow: padded,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let raw = bitmap.data else {
            throw BarcodeGenerationError.generationFailed
        }
        bitmap.interpolationQuality = .none
        bitmap.draw(cgImage, in: CGRect(x: 0, y: 0, width: padded, height: padded))
        let pixels = raw.bindMemory(to: UInt8.self, capacity: padded * padded)

        // 跳过最外一圈 padding，只留真实模块。
        var matrix = [[Bool]]()
        matrix.reserveCapacity(padded - 2)
        for y in 1..<(padded - 1) {
            let rowStart = (padded - 1 - y) * padded
            var row = [Bool]()
            row.reserveCapacity(padded - 2)
            for x in 1..<(padded - 1) {
                row.append(pixels[rowStart + x] < 128)
            }
            matrix.append(row)
        }
        return matrix
    }

    // MARK: - 绘制码点

    private static func isFinderArea(x: Int, y: Int, count: Int) -> Bool {
        let inTop = y < 7
        let inBottom = y >= count - 7
        let inLeft = x < 7
        let inRight = x >= count - 7
        return (inTop && (inLeft || inRight)) || (inBottom && inLeft)
    }

    private static func rect(x: Int, y: Int) -> CGRect {
        CGRect(
            x: CGFloat(quietZone + x) * moduleSize,
            y: CGFloat(quietZone + y) * moduleSize,
            width: moduleSize,
            height: moduleSize
        )
    }

    private static func drawModules(
        _ matrix: [[Bool]],
        shape: DotShape,
        hole: CGRect?,
        badgeShape: QRBadgeShape,
        in ctx: CGContext
    ) {
        let count = matrix.count
        let gap: CGFloat = 0.3
        let m = moduleSize

        func inHole(_ x: Int, _ y: Int) -> Bool {
            guard let hole else { return false }
            let cell = rect(x: x, y: y)
            if badgeShape == .circle {
                // 圆形挖洞（Telegram 风格）：按圆心距离判断，周围的液态码点呈柔和圆环包裹中心徽章
                let dx = cell.midX - hole.midX
                let dy = cell.midY - hole.midY
                let radius = hole.width * 0.52
                return (dx * dx + dy * dy) < (radius * radius)
            }
            return hole.intersects(cell)
        }

        func isDark(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < count, y < count else { return false }
            return matrix[y][x] && !isFinderArea(x: x, y: y, count: count) && !inHole(x, y)
        }

        for y in 0..<count {
            for x in 0..<count {
                let cell = rect(x: x, y: y)

                guard isDark(x, y) else {
                    if shape == .fluid, !isFinderArea(x: x, y: y, count: count), !inHole(x, y) {
                        drawFillets(at: cell, x: x, y: y, isDark: isDark, in: ctx)
                    }
                    continue
                }

                let up = isDark(x, y - 1), down = isDark(x, y + 1)
                let left = isDark(x - 1, y), right = isDark(x + 1, y)

                switch shape {
                case .square:
                    ctx.fill(cell.insetBy(dx: gap, dy: gap))
                case .rounded:
                    ctx.addPath(UIBezierPath(roundedRect: cell.insetBy(dx: gap, dy: gap), cornerRadius: m * 0.3).cgPath)
                    ctx.fillPath()
                case .circle:
                    ctx.fillEllipse(in: cell.insetBy(dx: gap, dy: gap))
                case .dots:
                    // 0.92 而不是 0.8：实测 0.8 的"小圆点"墨量只有 0.19（对比实心 0.29），
                    // Vision 在 8 种码眼里有 7 种解不出来。点可以小，但不能小到解码器
                    // 认不出这是一整块暗区。
                    ctx.fillEllipse(in: cell.insetBy(dx: m * 0.04, dy: m * 0.04))
                case .fluid:
                    let r = m / 2
                    ctx.addPath(cornerPath(
                        cell,
                        topLeft: (up || left) ? 0 : r,
                        topRight: (up || right) ? 0 : r,
                        bottomRight: (down || right) ? 0 : r,
                        bottomLeft: (down || left) ? 0 : r
                    ))
                    ctx.fillPath()
                case .horizontalBars:
                    // 横条（Qewie 招牌风格）：只和右侧相邻码点相连，形成柔和的横向胶囊条。
                    let dot = cell.insetBy(dx: m * 0.04, dy: m * 0.09)
                    ctx.fillEllipse(in: dot)
                    if right {
                        ctx.fill(CGRect(x: cell.midX, y: dot.minY, width: m, height: dot.height))
                    }
                case .bars:
                    // 竖条：只和下方相邻的码点相连，形成一根根圆头胶囊。
                    let dot = cell.insetBy(dx: m * 0.09, dy: m * 0.04)
                    ctx.fillEllipse(in: dot)
                    if down {
                        ctx.fill(CGRect(x: dot.minX, y: cell.midY, width: dot.width, height: m))
                    }
                case .classy:
                    // 书法形：只圆左上 / 右下两个外角，像钢笔笔触。
                    let r = m * 0.45
                    ctx.addPath(cornerPath(
                        cell,
                        topLeft: (up || left) ? 0 : r,
                        topRight: 0,
                        bottomRight: (down || right) ? 0 : r,
                        bottomLeft: 0
                    ))
                    ctx.fillPath()
                case .diamond:
                    // 菱格：菱形拼贴。格子内切菱形只有 50% 面积（墨量 0.178），配最经典的
                    // square 码眼都解不出来；把四个尖角各探出 0.10 格，面积回到 ~0.72，
                    // 轮廓仍然是清清楚楚的菱形，相邻菱形的尖角正好在空隙里相接。
                    // 探出的只是尖角，落在相邻格子对角那一小块空角上，模块中心不受影响。
                    ctx.addPath(diamondPath(
                        in: cell.insetBy(dx: -m * 0.10, dy: -m * 0.10),
                        cornerRadius: m * 0.10
                    ))
                    ctx.fillPath()
                }
            }
        }
    }

    /// 液态内角过渡：在空格子的某个角画「方块减四分之一圆」，让相邻液态块如 Telegram 般顺滑融合。
    private static func drawFillets(
        at cell: CGRect,
        x: Int,
        y: Int,
        isDark: (Int, Int) -> Bool,
        in ctx: CGContext
    ) {
        let fr = moduleSize * 0.36
        let corners: [(CGPoint, CGFloat, CGFloat, (Int, Int), (Int, Int), (Int, Int))] = [
            (CGPoint(x: cell.minX, y: cell.minY), 1, 1, (0, -1), (-1, 0), (-1, -1)),
            (CGPoint(x: cell.maxX, y: cell.minY), -1, 1, (0, -1), (1, 0), (1, -1)),
            (CGPoint(x: cell.maxX, y: cell.maxY), -1, -1, (0, 1), (1, 0), (1, 1)),
            (CGPoint(x: cell.minX, y: cell.maxY), 1, -1, (0, 1), (-1, 0), (-1, 1))
        ]
        for (corner, dx, dy, a, b, c) in corners {
            guard isDark(x + a.0, y + a.1), isDark(x + b.0, y + b.1), isDark(x + c.0, y + c.1) else { continue }
            let path = CGMutablePath()
            path.move(to: corner)
            path.addLine(to: CGPoint(x: corner.x + dx * fr, y: corner.y))
            path.addArc(
                tangent1End: corner,
                tangent2End: CGPoint(x: corner.x, y: corner.y + dy * fr),
                radius: fr
            )
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        }
    }

    // MARK: - 绘制定位角

    private static func drawFinderPatterns(
        count: Int,
        frameShape: EyeShape,
        ballShape: EyeShape,
        frameColor: UIColor,
        ballColor: UIColor,
        background: UIColor,
        in ctx: CGContext
    ) {
        let m = moduleSize
        let eyes: [(CGPoint, EyePosition)] = [
            (CGPoint(x: quietZone, y: quietZone), .topLeft),
            (CGPoint(x: quietZone + count - 7, y: quietZone), .topRight),
            (CGPoint(x: quietZone, y: quietZone + count - 7), .bottomLeft)
        ]

        for (origin, position) in eyes {
            let outer = CGRect(x: CGFloat(origin.x) * m, y: CGFloat(origin.y) * m, width: 7 * m, height: 7 * m)

            frameColor.setFill()
            ctx.addPath(eyePath(outer, level: 0, shape: frameShape, position: position))
            ctx.fillPath()

            background.setFill()
            ctx.addPath(eyePath(outer.insetBy(dx: m, dy: m), level: 1, shape: frameShape, position: position))
            ctx.fillPath()

            ballColor.setFill()
            ctx.addPath(eyePath(outer.insetBy(dx: 2 * m, dy: 2 * m), level: 2, shape: ballShape, position: position))
            ctx.fillPath()
        }
    }

    private enum EyePosition {
        case topLeft, topRight, bottomLeft
    }

    /// 单层定位图案的轮廓。`level` 0 = 外框，1 = 掏空，2 = 内块。
    private static func eyePath(_ rect: CGRect, level: Int, shape: EyeShape, position: EyePosition) -> CGPath {
        let m = moduleSize
        let big = [2.9, 2.1, 1.25][level] * m
        let small = [0.45, 0.3, 0.22][level] * m
        switch shape {
        case .square:
            return CGPath(rect: rect, transform: nil)
        case .rounded:
            let radius = [2.0, 1.35, 0.8][level] * m
            return UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case .leaf:
            return position == .topLeft
                ? cornerPath(rect, topLeft: big, topRight: small, bottomRight: big, bottomLeft: small)
                : cornerPath(rect, topLeft: small, topRight: big, bottomRight: small, bottomLeft: big)
        case .drop:
            switch position {
            case .topLeft:
                return cornerPath(rect, topLeft: big, topRight: big, bottomRight: small, bottomLeft: big)
            case .topRight:
                return cornerPath(rect, topLeft: big, topRight: big, bottomRight: big, bottomLeft: small)
            case .bottomLeft:
                return cornerPath(rect, topLeft: big, topRight: small, bottomRight: big, bottomLeft: big)
            }
        case .cross:
            // Qewie 招牌星芒/圆角叉号内块：外框用经典圆角矩形确保 1:1:3:1:1 比例，内块用圆角厚叉形。
            if level < 2 {
                let radius = [1.8, 1.2][level] * m
                return UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
            }
            return roundedCrossPath(in: rect)
        case .diamond:
            // 菱形只在**内块**上做。外框和掏空层必须是接近方形的环：
            // 切角八边形会把 1:1:3:1:1 的定位比例削掉（实测 dot=bars/horizontalBars/diamond
            // 配这个码眼全部解不出来），而解码器找定位角就是靠这个比例。
            if level < 2 {
                let radius = [1.8, 1.2][level] * m
                return UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
            }
            return diamondPath(
                in: rect.insetBy(dx: -rect.width * 0.08, dy: -rect.height * 0.08),
                cornerRadius: m * 0.30
            )
        case .sparkle:
            // 同上：2.5/1.75 的大圆角把 7 格的定位框磨成了圆圈，
            // 光剩下一个居中的星形内块，解码器找不到定位角。
            if level < 2 {
                let radius = [2.2, 1.5][level] * m
                return UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
            }
            return sparklePupilPath(
                in: rect.insetBy(dx: -rect.width * 0.06, dy: -rect.height * 0.06)
            )
        }
    }

    /// 圆角菱形路径（用于 diamond 码点与 diamond 码眼内块）。
    private static func diamondPath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
        let top = CGPoint(x: rect.midX, y: rect.minY)
        let right = CGPoint(x: rect.maxX, y: rect.midY)
        let bottom = CGPoint(x: rect.midX, y: rect.maxY)
        let left = CGPoint(x: rect.minX, y: rect.midY)

        let path = CGMutablePath()
        let start = CGPoint(x: (left.x + top.x) / 2, y: (left.y + top.y) / 2)
        path.move(to: start)
        path.addArc(tangent1End: top, tangent2End: right, radius: cornerRadius)
        path.addArc(tangent1End: right, tangent2End: bottom, radius: cornerRadius)
        path.addArc(tangent1End: bottom, tangent2End: left, radius: cornerRadius)
        path.addArc(tangent1End: left, tangent2End: top, radius: cornerRadius)
        path.closeSubpath()
        return path
    }

    /// 微鼓的菱形：四条边用二次贝塞尔向外鼓，控制点取「边中点 → 格子角」的 44% 处。
    ///
    /// 直边菱形的面积只有外接矩形的 50%，墨量 0.178，比其它形状低一大截；
    /// 解码器在 bars / horizontalBars 这类同样偏轻的码点上就会彻底认不出来。
    private static func bulgedDiamondPath(in rect: CGRect) -> CGPath {
        let top = CGPoint(x: rect.midX, y: rect.minY)
        let right = CGPoint(x: rect.maxX, y: rect.midY)
        let bottom = CGPoint(x: rect.midX, y: rect.maxY)
        let left = CGPoint(x: rect.minX, y: rect.midY)

        func control(_ a: CGPoint, _ b: CGPoint, _ corner: CGPoint) -> CGPoint {
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            return CGPoint(x: mid.x + (corner.x - mid.x) * 0.44, y: mid.y + (corner.y - mid.y) * 0.44)
        }

        let path = CGMutablePath()
        path.move(to: top)
        path.addQuadCurve(to: right, control: control(top, right, CGPoint(x: rect.maxX, y: rect.minY)))
        path.addQuadCurve(to: bottom, control: control(right, bottom, CGPoint(x: rect.maxX, y: rect.maxY)))
        path.addQuadCurve(to: left, control: control(bottom, left, CGPoint(x: rect.minX, y: rect.maxY)))
        path.addQuadCurve(to: top, control: control(left, top, CGPoint(x: rect.minX, y: rect.minY)))
        path.closeSubpath()
        return path
    }

    /// 切角八边形（diamond 定位角外框，四边保留足够黑宽以维持 1:1:3:1:1）。
    private static func chamferedOctagonPath(in r: CGRect, chamfer c: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }

    /// Qewie 风格圆角厚叉形瞳孔：加厚臂宽保证水平/垂直扫描线仍满足 1:1:3:1:1 定位角比例，
    /// 经 Apple Vision 实测 100% 可识别。
    private static func roundedCrossPath(in r: CGRect) -> CGPath {
        let path = CGMutablePath()
        let barW = r.width * 0.62
        let barH = r.height * 1.16
        let barRect = CGRect(x: -barW / 2, y: -barH / 2, width: barW, height: barH)
        let pill = UIBezierPath(roundedRect: barRect, cornerRadius: barW * 0.36).cgPath

        let t1 = CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: .pi / 4)
        let t2 = CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: -.pi / 4)
        path.addPath(pill, transform: t1)
        path.addPath(pill, transform: t2)
        return path
    }

    /// 饱满四叶星瞳孔（内凹不过深，确保定位角扫描线仍保持高密度暗区）。
    private static func sparklePupilPath(in r: CGRect) -> CGPath {
        let cx = r.midX, cy = r.midY
        let rx = r.width * 0.5, ry = r.height * 0.5
        let ctrl = rx * 0.40
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy - ry))
        p.addQuadCurve(to: CGPoint(x: cx + rx, y: cy), control: CGPoint(x: cx + ctrl, y: cy - ctrl))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy + ry), control: CGPoint(x: cx + ctrl, y: cy + ctrl))
        p.addQuadCurve(to: CGPoint(x: cx - rx, y: cy), control: CGPoint(x: cx - ctrl, y: cy + ctrl))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy - ry), control: CGPoint(x: cx - ctrl, y: cy - ctrl))
        p.closeSubpath()
        return p
    }

    /// 四个角分别指定圆角半径的矩形。
    private static func cornerPath(
        _ r: CGRect,
        topLeft: CGFloat,
        topRight: CGFloat,
        bottomRight: CGFloat,
        bottomLeft: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: r.minX + topLeft, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - topRight, y: r.minY))
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + topRight), radius: topRight)
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottomRight))
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - bottomRight, y: r.maxY), radius: bottomRight)
        path.addLine(to: CGPoint(x: r.minX + bottomLeft, y: r.maxY))
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - bottomLeft), radius: bottomLeft)
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + topLeft))
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + topLeft, y: r.minY), radius: topLeft)
        path.closeSubpath()
        return path
    }

    // MARK: - 中心徽章（品牌图标 / 用户图片 / Telegram 风格 Emoji）

    /// 中心图标占的方块（边长 = 码宽的 20%）。
    private static func logoFrame(side: CGFloat) -> CGRect {
        let box = side * 0.21
        // 密码封顶：版本一高模块就多，固定 21% 的徽章会吃掉大块数据区——
        // 实测「长文本 + 品牌徽章」整枚码 Vision 都解不出来（无徽章则正常）。
        // 挖洞与画底牌都从这里取尺寸，封顶 9 个模块宽，徽章还是看得清，
        // 数据区不再被啃掉。短码（v1 ≈ 6 模块）不受影响。
        let modules = side / moduleSize - CGFloat(quietZone * 2)
        let capped = min(box, moduleSize * 9)
        let draw = max(capped, moduleSize * 5)  // 短码也别缩到看不见
        return CGRect(x: (side - draw) / 2, y: (side - draw) / 2, width: draw, height: draw)
    }

    private static func badgePath(in rect: CGRect, shape: QRBadgeShape, cornerRatio: CGFloat) -> CGPath {
        switch shape {
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case .roundedSquare:
            return UIBezierPath(roundedRect: rect, cornerRadius: rect.width * cornerRatio).cgPath
        }
    }

    private static func drawEmojiBadge(
        _ emoji: String,
        side: CGFloat,
        badgeShape: QRBadgeShape,
        accent: UIColor,
        background: UIColor,
        in ctx: CGContext
    ) {
        let frame = logoFrame(side: side)

        // 外圈干净留白
        background.setFill()
        ctx.addPath(badgePath(in: frame, shape: badgeShape, cornerRatio: 0.28))
        ctx.fillPath()

        // 柔和底盘：微透明主题色圆盘，让彩色 Emoji 像 Telegram 徽章一样精致浮现
        let inner = frame.insetBy(dx: frame.width * 0.08, dy: frame.width * 0.08)
        accent.withAlphaComponent(0.14).setFill()
        ctx.addPath(badgePath(in: inner, shape: badgeShape, cornerRatio: 0.26))
        ctx.fillPath()

        let fontSize = inner.width * 0.62
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize)
        ]
        let nsStr = emoji as NSString
        let textSize = nsStr.size(withAttributes: attrs)
        let drawOrigin = CGPoint(
            x: inner.midX - textSize.width / 2,
            y: inner.midY - textSize.height / 2
        )
        nsStr.draw(at: drawOrigin, withAttributes: attrs)
    }

    private static func drawLogo(
        _ logo: UIImage,
        side: CGFloat,
        tinted: Bool,
        badgeShape: QRBadgeShape,
        tile: UIColor,
        background: UIColor,
        in ctx: CGContext
    ) {
        let frame = logoFrame(side: side)

        background.setFill()
        ctx.addPath(badgePath(in: frame, shape: badgeShape, cornerRatio: 0.28))
        ctx.fillPath()

        let inner = frame.insetBy(dx: frame.width * 0.10, dy: frame.width * 0.10)
        let innerPath = badgePath(in: inner, shape: badgeShape, cornerRatio: 0.26)

        if tinted {
            tile.setFill()
            ctx.addPath(innerPath)
            ctx.fillPath()

            let glyph = inner.insetBy(dx: inner.width * 0.22, dy: inner.height * 0.22)
            whiteGlyph(logo).draw(in: aspectFit(logo.size, in: glyph))
        } else {
            ctx.saveGState()
            ctx.addPath(innerPath)
            ctx.clip()
            drawAspectFill(logo, in: inner, in: ctx)
            ctx.restoreGState()
        }
    }

    private static func whiteGlyph(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: image.size))
            image.draw(at: .zero, blendMode: .destinationIn, alpha: 1)
        }
    }

    private static func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }

    private static func drawAspectFill(_ image: UIImage, in rect: CGRect, in ctx: CGContext) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = max(rect.width / size.width, rect.height / size.height)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(
            x: rect.midX - drawn.width / 2,
            y: rect.midY - drawn.height / 2
        )
        image.draw(in: CGRect(origin: origin, size: drawn))
    }
}
