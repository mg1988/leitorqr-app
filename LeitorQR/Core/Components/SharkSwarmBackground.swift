// MARK: - 独立可复用组件：俯视多语言祝福语游鱼与水面涟漪背景
// 零外部依赖（不依赖 Assets.xcassets / AppSettings / 第三方库），直接拖入任意 iOS 17+ SwiftUI 项目即可使用。

import CoreGraphics
import SwiftUI
import UIKit

/// 项目统一背景入口（兼容 HistoryView / SettingsView / CreateLandingView 现有引用）：
/// 底层使用 `SwimmingFishBackgroundView` 俯视多语言祝福语游鱼与水面涟漪引擎，并自动跟随 App 内所选语言。
struct SharkSwarmBackground: View {
    var isPlaying: Bool = true
    var isActive: Bool = true
    var tapTriggerPoint: CGPoint? = nil

    @ObservedObject private var language = LanguageManager.shared

    var body: some View {
        SwimmingFishBackgroundView(
            isPlaying: isPlaying,
            isActive: isActive,
            tapTriggerPoint: tapTriggerPoint,
            languageCode: language.locale.identifier
        )
    }
}

// MARK: - 1. 对外暴露的 SwiftUI 视图与便捷修饰器

/// 俯视祝福语游鱼与水面波纹背景视图（可直接拖入其他 SwiftUI 项目使用）
public struct SwimmingFishBackgroundView: View {
    /// 是否播放动画
    public var isPlaying: Bool
    /// 当前页面是否处于激活状态（切到其他 Tab 时传 false 可自动暂停省电）
    public var isActive: Bool
    /// 外部传入的点击坐标，每次变化会在该点触发一圈水波涟漪
    public var tapTriggerPoint: CGPoint?
    /// 可选：自定义游鱼身上的文字数组（不传则自动根据系统语言匹配内置 18 国吉祥祝福语）
    public var customPhrases: [String]?
    /// 可选：指定语言代码（如 "zh-Hans" / "en" / "ja"），不传则自动跟随系统 Locale
    public var languageCode: String?
    /// 浅色 / 深色模式下的鱼形字符颜色
    public var lightGlyphColor: UIColor
    public var darkGlyphColor: UIColor
    /// 浅色 / 深色模式下的水面反光与涟漪颜色
    public var lightReflectionColor: Color
    public var darkReflectionColor: Color
    public var lightRippleColor: Color
    public var darkRippleColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var sim = SwimmingFishSimulation()

    public init(
        isPlaying: Bool = true,
        isActive: Bool = true,
        tapTriggerPoint: CGPoint? = nil,
        customPhrases: [String]? = nil,
        languageCode: String? = nil,
        lightGlyphColor: UIColor = UIColor(red: 0.1137, green: 0.1137, blue: 0.1333, alpha: 0.34),
        darkGlyphColor: UIColor = UIColor(red: 0.8627, green: 0.8627, blue: 0.8863, alpha: 0.26),
        lightReflectionColor: Color = Color(red: 0.2902, green: 0.2902, blue: 0.3216, opacity: 0.07),
        darkReflectionColor: Color = Color(red: 0.6039, green: 0.6039, blue: 0.6431, opacity: 0.05),
        lightRippleColor: Color = Color(red: 0.2275, green: 0.2275, blue: 0.2588, opacity: 0.42),
        darkRippleColor: Color = Color(red: 0.7216, green: 0.7216, blue: 0.7608, opacity: 0.32)
    ) {
        self.isPlaying = isPlaying
        self.isActive = isActive
        self.tapTriggerPoint = tapTriggerPoint
        self.customPhrases = customPhrases
        self.languageCode = languageCode
        self.lightGlyphColor = lightGlyphColor
        self.darkGlyphColor = darkGlyphColor
        self.lightReflectionColor = lightReflectionColor
        self.darkReflectionColor = darkReflectionColor
        self.lightRippleColor = lightRippleColor
        self.darkRippleColor = darkRippleColor
    }

    private var resolvedLang: String {
        if let languageCode, !languageCode.isEmpty { return languageCode }
        return Locale.preferredLanguages.first ?? Locale.current.identifier
    }

    private var activePhrases: [String] {
        if let customPhrases {
            let cleaned = customPhrases.filter { !$0.isEmpty }
            if !cleaned.isEmpty { return cleaned }
        }
        return StandaloneFishBlessingCatalog.phrases(for: resolvedLang)
    }

    private var isCJKStyle: Bool {
        if let customPhrases, !customPhrases.isEmpty {
            return customPhrases.joined().unicodeScalars.contains { $0.value >= 0x2E80 }
        }
        return StandaloneFishBlessingCatalog.isCJK(for: resolvedLang)
    }

    /// 精细高密度采样网格，让胸鳍、腹鳍与新月尾鳍轮廓完整呈现
    private var cell: Double {
        isCJKStyle ? 6.4 : 6.0
    }

    private var shouldAnimate: Bool {
        isPlaying && isActive && !reduceMotion && scenePhase == .active
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !shouldAnimate)) { timeline in
            Canvas { context, size in
                sim.ensureInitialized(size: size)
                if shouldAnimate {
                    sim.advance(now: timeline.date.timeIntervalSinceReferenceDate)
                }
                drawWaterAndRipples(in: &context, size: size)
                drawBlessingFish(in: &context, size: size)
            }
        }
        .onChange(of: tapTriggerPoint) { _, newPoint in
            if let pt = newPoint, shouldAnimate {
                sim.addRipple(x: pt.x, y: pt.y)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawWaterAndRipples(in context: inout GraphicsContext, size: CGSize) {
        let reflectionColor = colorScheme == .dark ? darkReflectionColor : lightReflectionColor
        let rippleColor = colorScheme == .dark ? darkRippleColor : lightRippleColor

        let center = 0.5 + 0.17 * sin(sim.simTime * 0.24)
        let reflection = Gradient(stops: [
            .init(color: .clear, location: max(0, center - 0.25)),
            .init(color: reflectionColor, location: min(1, max(0, center))),
            .init(color: .clear, location: min(1, center + 0.18))
        ])
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(reflection, startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height * 0.6))
        )

        for wave in sim.ripples {
            let phase = (sim.simTime - wave.start) / 1.55
            guard phase > 0 && phase < 1 else { continue }
            let r = wave.radius * (1 - pow(1 - phase, 2))
            let rect = CGRect(x: wave.x - r, y: wave.y - r * 0.72, width: r * 2, height: r * 1.44)
            let alpha = wave.strength * pow(1 - phase, 1.55)
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(rippleColor.opacity(alpha)),
                lineWidth: min(6, max(1.5, r * 0.12))
            )
        }
    }

    private func drawBlessingFish(in context: inout GraphicsContext, size: CGSize) {
        let cellStep = cell
        let halfCell = cellStep * 0.5
        let isDark = colorScheme == .dark
        let glyphColor = isDark ? darkGlyphColor : lightGlyphColor

        let cachedAtlas = StandaloneFishGlyphAtlasCache.atlas(
            phrases: activePhrases,
            isCJK: isCJKStyle,
            glyphColor: glyphColor,
            cell: CGFloat(cellStep)
        )
        let resolvedBody = cachedAtlas.bodyGlyphs.map { phrase in
            phrase.map { tiers in tiers.map { context.resolve(Image(uiImage: $0)) } }
        }
        let resolvedFins = cachedAtlas.finGlyphs.map { tiers in
            tiers.map { context.resolve(Image(uiImage: $0)) }
        }
        guard !resolvedBody.isEmpty, !resolvedFins.isEmpty else { return }

        let w = Double(size.width)
        let h = Double(size.height)

        SwimmingFishSimulation.silhouetteAlpha.withUnsafeBufferPointer { mask in
            guard let base = mask.baseAddress else { return }
            for (fishIdx, f) in sim.sharks.enumerated() {
                let phraseGlyphs = resolvedBody[fishIdx % resolvedBody.count]
                let charCount = phraseGlyphs.count
                guard charCount > 0 else { continue }

                let invSize = 1.0 / f.size
                let cosA = cos(f.angle) * invSize
                let sinA = sin(f.angle) * invSize
                let radius = 98.0 * f.size
                let phase = sim.simTime * 5.8 + f.phase
                let turnTerm = f.turn * 13.0
                let startY = max(0.0, floor((f.y - radius) / cellStep) * cellStep)
                let endY = min(h, f.y + radius)
                let startX = max(0.0, floor((f.x - radius) / cellStep) * cellStep)
                let endX = min(w, f.x + radius)

                var y = startY
                while y < endY {
                    let dy = y + halfCell - f.y
                    let dySin = dy * sinA
                    let dyCos = dy * cosA
                    let iy = Int(y)
                    var x = startX
                    while x < endX {
                        let dx = x + halfCell - f.x
                        let u = dx * cosA + dySin
                        if u >= -89.0 && u <= 84.0 {
                            let tail = (84.0 - u) * 0.00595
                            let bend = tail * tail * (18.0 * sin(phase - tail * 5.2) + turnTerm)
                            let v = dyCos - dx * sinA - bend
                            let absV = abs(v)
                            if absV <= 48.0 {
                                let maskX = min(179, max(0, Int(u + 90.0)))
                                let maskY = min(99, max(0, Int(v + 50.0)))
                                let alpha = base[maskY * 180 + maskX]
                                if alpha >= 32 {
                                    let ix = Int(x)
                                    let noise = Double((ix * 71 + iy * 97 + ix * iy * 3) % 127) * (1.0 / 127.0)
                                    let isCoreTorso = alpha >= 220 && u >= -38.0 && u <= 72.0
                                    let point = CGPoint(x: x + halfCell, y: y + halfCell)

                                    if isCoreTorso {
                                        let spineWeight = max(0.0, 1.0 - absV * 0.042)
                                        let density = 0.50 + 0.50 * spineWeight * (0.74 + 0.26 * noise)
                                        let tierIdx = min(3, max(1, Int(floor(density * 4.0))))
                                        let alongHead = max(0, Int((72.0 - u) / (isCJKStyle ? 9.5 : 8.4)))
                                        let acrossRow = max(0, Int((v + 16.0) / 10.0))
                                        let charIdx = (alongHead + acrossRow) % charCount
                                        context.draw(phraseGlyphs[charIdx][tierIdx], at: point)
                                    } else {
                                        // 鱼鳍与尾鳍采用高辨识度点阵符号，越靠鳍根越浓密、鳍尖自然羽化
                                        let normA = Double(alpha) * (1.0 / 255.0)
                                        let edgeFade = max(0.0, 1.0 - max(0.0, absV - 14.0) * 0.015)
                                        let strength = min(1.0, normA * (0.82 + 0.28 * noise) * (0.62 + 0.38 * edgeFade))
                                        let symIdx = min(resolvedFins.count - 1, max(1, Int(floor(strength * Double(resolvedFins.count)))))
                                        let tierIdx = min(3, max(1, Int(floor(strength * 3.6))))
                                        context.draw(resolvedFins[symIdx][tierIdx], at: point)
                                    }
                                }
                            }
                        }
                        x += cellStep
                    }
                    y += cellStep
                }
            }
        }
    }
}

/// 一行代码挂载的修饰器（自带全局点击水波涟漪捕获）
public struct SwimmingFishBackgroundModifier: ViewModifier {
    public var isPlaying: Bool
    public var isActive: Bool
    public var customPhrases: [String]?
    public var languageCode: String?
    public var opacity: Double

    @State private var lastTapLocation: CGPoint?

    public func body(content: Content) -> some View {
        content
            .background {
                SwimmingFishBackgroundView(
                    isPlaying: isPlaying,
                    isActive: isActive,
                    tapTriggerPoint: lastTapLocation,
                    customPhrases: customPhrases,
                    languageCode: languageCode
                )
                .opacity(opacity)
                .ignoresSafeArea()
            }
            .simultaneousGesture(
                SpatialTapGesture().onEnded { value in
                    lastTapLocation = value.location
                }
            )
    }
}

public extension View {
    /// 为任意页面一键叠加俯视游鱼与点击水波涟漪背景
    func swimmingFishBackground(
        isPlaying: Bool = true,
        isActive: Bool = true,
        customPhrases: [String]? = nil,
        languageCode: String? = nil,
        opacity: Double = 1.0
    ) -> some View {
        modifier(
            SwimmingFishBackgroundModifier(
                isPlaying: isPlaying,
                isActive: isActive,
                customPhrases: customPhrases,
                languageCode: languageCode,
                opacity: opacity
            )
        )
    }
}

// MARK: - 2. 俯视鱼群物理与 180x100 剪影掩码仿真引擎

private struct SwimmingFishAgent {
    var x: Double
    var y: Double
    var angle: Double
    var size: Double
    var speed: Double
    var phase: Double
    var turn: Double
}

private struct SwimmingWaterRipple {
    let x: Double
    let y: Double
    let start: Double
    let radius: Double
    let strength: Double
}

@MainActor
private final class SwimmingFishSimulation {
    static let silhouetteAlpha: [UInt8] = buildSilhouetteMask()

    var sharks: [SwimmingFishAgent] = []
    var ripples: [SwimmingWaterRipple] = []
    var canvasSize: CGSize = .zero
    var simTime: Double = 0
    var lastFrameTimestamp: Double = 0

    func ensureInitialized(size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        if abs(size.width - canvasSize.width) < 1 && abs(size.height - canvasSize.height) < 1 && !sharks.isEmpty {
            return
        }
        canvasSize = size
        let w = Double(size.width), h = Double(size.height)
        let scale = min(1.08, max(0.74, min(w / 402.0, h / 820.0)))
        let seeds: [(Double, Double, Double, Double, Double)] = [
            (0.54, 0.117, -2.85, 0.86, 67),
            (0.88, 0.290, -1.85, 0.97, 84),
            (0.21, 0.386,  0.58, 0.85, 72),
            (0.70, 0.555,  2.30, 1.00, 81),
            (0.125, 0.705, -1.25, 0.94, 86),
            (0.67, 0.840, -0.12, 1.03, 74)
        ]
        sharks = seeds.enumerated().map { idx, s in
            SwimmingFishAgent(
                x: s.0 * w,
                y: s.1 * h,
                angle: s.2,
                size: s.3 * scale,
                speed: s.4 * scale,
                phase: Double(idx) * 2.37,
                turn: 0
            )
        }
    }

    func addRipple(x: Double, y: Double, radius: Double = 112, strength: Double = 0.20) {
        if ripples.count >= 4 { ripples.removeFirst() }
        ripples.append(SwimmingWaterRipple(x: x, y: y, start: simTime, radius: radius, strength: strength))
    }

    func advance(now: Double) {
        guard !sharks.isEmpty else { return }
        let dt = lastFrameTimestamp > 0 ? min(0.04, max(0, now - lastFrameTimestamp)) : 0
        lastFrameTimestamp = now
        guard dt > 0 else { return }
        simTime += dt

        stepPhysics(w: Double(canvasSize.width), h: Double(canvasSize.height), dt: dt)

        for f in sharks {
            let phase = simTime * 5.8 + f.phase - 5.0
            if cos(phase) >= 0 || cos(phase - dt * 5.8) < 0 { continue }
            if Int(floor(phase / (2 * .pi))) % 6 != 0 { continue }
            let side = (18 * sin(phase) + f.turn * 13) * f.size
            let tail = 74 * f.size
            addRipple(
                x: f.x - tail * cos(f.angle) - side * sin(f.angle),
                y: f.y - tail * sin(f.angle) + side * cos(f.angle),
                radius: 49 * f.size,
                strength: 0.12
            )
        }
        ripples.removeAll { (simTime - $0.start) / 1.55 >= 1.0 }
    }

    private func stepPhysics(w: Double, h: Double, dt: Double) {
        for i in sharks.indices {
            let fish = sharks[i]
            let dx = cos(fish.angle), dy = sin(fish.angle)
            let lookX = fish.x + dx * fish.speed, lookY = fish.y + dy * fish.speed
            let wallX = Self.clamp((55 - lookX) / 70, 0, 1) - Self.clamp((lookX - w + 55) / 70, 0, 1)
            let wallY = Self.clamp((62 - lookY) / 76, 0, 1) - Self.clamp((lookY - h + 62) / 76, 0, 1)
            var turn = 0.6 * sin(simTime * 1.46 + fish.phase) + 0.47 * sin(simTime * 0.75 + fish.phase * 3)
            let cross = dx * wallY - dy * wallX
            let approach = -(dx * wallX + dy * wallY)
            turn += 2.6 * cross

            var blocked = false
            for j in sharks.indices where j != i {
                let other = sharks[j]
                let rx = other.x - fish.x, ry = other.y - fish.y
                if dx * rx + dy * ry < 0 { continue }
                if hypot(rx, ry) < 96 * (fish.size + other.size) && abs(dx * ry - dy * rx) < 65 { blocked = true }
                let vx = other.speed * cos(other.angle) - dx * fish.speed
                let vy = other.speed * sin(other.angle) - dy * fish.speed
                let t = Self.clamp(-(rx * vx + ry * vy) / (vx * vx + vy * vy + 1), 0, 1.15)
                let clearance = hypot(rx + vx * t, ry + vy * t)
                let risk = Self.clamp(1 - clearance / (88 * (fish.size + other.size)), 0, 1)
                turn += (dx * ry - dy * rx > 0 ? -1 : 1) * risk * 2.9
            }
            if blocked { turn = (fish.turn >= 0 ? 1 : -1) * 1.7 }
            if approach > 0.55 {
                let steering = abs(cross) < 0.24 ? (fish.turn == 0 ? 1 : fish.turn) : cross
                turn = (steering >= 0 ? 1 : -1) * 1.7
            }
            sharks[i].turn += (Self.clamp(turn, -1.7, 1.7) - fish.turn) * (1 - exp(-dt * 4))
        }

        for i in sharks.indices {
            sharks[i].angle += dt * sharks[i].turn
            sharks[i].x += cos(sharks[i].angle) * sharks[i].speed * dt
            sharks[i].y += sin(sharks[i].angle) * sharks[i].speed * dt
        }

        for i in sharks.indices {
            for j in (i + 1)..<sharks.count {
                let dx = sharks[i].x - sharks[j].x, dy = sharks[i].y - sharks[j].y
                let d = max(1, hypot(dx, dy))
                let push = max(0, 89 * (sharks[i].size + sharks[j].size) - d) / (2 * d)
                sharks[i].x += dx * push; sharks[i].y += dy * push
                sharks[j].x -= dx * push; sharks[j].y -= dy * push
            }
            sharks[i].x = Self.clamp(sharks[i].x, -20, w + 20)
            sharks[i].y = Self.clamp(sharks[i].y, 0, h)
        }
    }

    static func clamp(_ n: Double, _ lo: Double, _ hi: Double) -> Double {
        max(lo, min(hi, n))
    }

    private static func buildSilhouetteMask() -> [UInt8] {
        let width = 180, height = 100
        var alpha = [UInt8](repeating: 0, count: width * height)
        guard let ctx = CGContext(
            data: &alpha, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return alpha }

        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let fins = CGMutablePath()
        // 胸鳍
        fins.move(to: CGPoint(x: 44, y: 11))
        fins.addQuadCurve(to: CGPoint(x: 4, y: 44), control: CGPoint(x: 34, y: 34))
        fins.addQuadCurve(to: CGPoint(x: 12, y: 11), control: CGPoint(x: 16, y: 26))
        fins.closeSubpath()
        // 腹鳍
        fins.move(to: CGPoint(x: -10, y: 7))
        fins.addQuadCurve(to: CGPoint(x: -32, y: 24), control: CGPoint(x: -18, y: 20))
        fins.addLine(to: CGPoint(x: -25, y: 5))
        fins.closeSubpath()
        // 尾鳍
        fins.move(to: CGPoint(x: -54, y: 2.5))
        fins.addQuadCurve(to: CGPoint(x: -87, y: 26), control: CGPoint(x: -70, y: 19))
        fins.addQuadCurve(to: CGPoint(x: -73, y: 0), control: CGPoint(x: -77, y: 10))
        fins.closeSubpath()

        for side in [1.0, -1.0] {
            ctx.saveGState()
            ctx.translateBy(x: 90, y: 50); ctx.scaleBy(x: 1, y: side)
            ctx.setFillColor(gray: 0.72, alpha: 1); ctx.addPath(fins); ctx.fillPath()
            ctx.restoreGState()
        }

        let body = CGMutablePath()
        body.move(to: CGPoint(x: 82, y: 0))
        body.addCurve(to: CGPoint(x: 42, y: 15.5), control1: CGPoint(x: 78, y: 11), control2: CGPoint(x: 62, y: 15.5))
        body.addCurve(to: CGPoint(x: -48, y: 3.5), control1: CGPoint(x: 8, y: 15.5), control2: CGPoint(x: -18, y: 6.5))
        body.addLine(to: CGPoint(x: -72, y: 2)); body.addLine(to: CGPoint(x: -72, y: -2)); body.addLine(to: CGPoint(x: -48, y: -3.5))
        body.addCurve(to: CGPoint(x: 42, y: -15.5), control1: CGPoint(x: -18, y: -6.5), control2: CGPoint(x: 8, y: -15.5))
        body.addCurve(to: CGPoint(x: 82, y: 0), control1: CGPoint(x: 62, y: -15.5), control2: CGPoint(x: 78, y: -11))
        body.closeSubpath()

        ctx.saveGState()
        ctx.translateBy(x: 90, y: 50); ctx.setFillColor(gray: 1.0, alpha: 1); ctx.addPath(body); ctx.fillPath()
        ctx.restoreGState()
        return alpha
    }
}

// MARK: - 3. 内置 18 国多语言祝福语语料与字符纹理缓存

private enum StandaloneFishBlessingCatalog {
    static func phrases(for languageCode: String) -> [String] {
        let lower = languageCode.lowercased()
        if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
            return ["年年有餘萬事順意", "平安喜樂歲歲無憂", "心想事成吉星高照", "前程似錦步步高升", "好運連連福氣滿滿", "諸事順遂笑口常開"]
        }
        if lower.hasPrefix("zh") {
            return ["年年有余万事顺意", "平安喜乐岁岁无忧", "心想事成吉星高照", "前程似锦步步高升", "好运连连福气满满", "诸事顺遂笑口常开"]
        }
        if lower.hasPrefix("ja") {
            return ["平安無事万事順調", "福徳円満幸多かれ", "心願成就吉祥招福", "前途洋々日々好日", "笑門来福運気上昇", "健康長寿穏やか幸"]
        }
        if lower.hasPrefix("ko") {
            return ["행복가득만사형통", "평안기쁨건강장수", "소원성취행운가득", "꽃길만걷길축복해", "웃음가득복받아요", "좋은일만가득하길"]
        }
        if lower.hasPrefix("es") {
            return ["PAZ·Y·ALEGRÍA·", "BUENA·SUERTE·", "FELIZ·SIEMPRE·", "ÉXITO·Y·SALUD·", "SUEÑOS·REAL·", "MIL·BENDICIÓN·"]
        }
        if lower.hasPrefix("fr") {
            return ["BONHEUR·PAIX·", "BONNE·CHANCE·", "JOIE·TOUJOURS·", "DOUCE·VIE·", "SUCCÈS·SANTÉ·", "RÊVES·RÉALISÉS·"]
        }
        if lower.hasPrefix("de") {
            return ["GLÜCK·UND·SEGEN·", "FRIEDEN·FREUDE·", "ALLES·GUTE·", "VIEL·ERFOLG·", "GESUND·FROH·", "SONNENSCHEIN·"]
        }
        if lower.hasPrefix("it") {
            return ["PACE·E·GIOIA·", "BUONA·FORTUNA·", "SEMPRE·FELICE·", "SALUTE·AMORE·", "SOGNI·VERI·", "GIORNI·LIETI·"]
        }
        if lower.hasPrefix("pt") {
            return ["PAZ·E·ALEGRIA·", "BOA·SORTE·", "SEMPRE·FELIZ·", "SAÚDE·SUCESSO·", "SONHOS·REAIS·", "BOAS·ENERGIAS·"]
        }
        if lower.hasPrefix("ru") {
            return ["МИР·И·РАДОСТЬ·", "УДАЧИ·ВСЕГДА·", "СЧАСТЬЯ·ТЕБЕ·", "ДОБРЫХ·ДНЕЙ·", "МЕЧТЫ·СБУДУТСЯ·", "ЗДОРОВЬЯ·СИЛ·"]
        }
        if lower.hasPrefix("ar") {
            return ["سلام·وفرح·", "حظ·سعيد·", "خير·وبركة·", "أيام·جميلة·", "نجاح·دائم·", "سعادة·وأمل·"]
        }
        if lower.hasPrefix("th") {
            return ["โชคดีมีสุขสมหวัง", "ร่มเย็นเป็นสุขใจ", "สมปรารถนาทุกสิ่ง", "ก้าวหน้ารุ่งเรือง", "สุขกายสบายใจ", "มีแต่เรื่องดีดี"]
        }
        if lower.hasPrefix("vi") {
            return ["AN·KHANG·VUI·", "MAY·MẮN·MÃI·", "VẠN·SỰ·NHƯ·Ý·", "BÌNH·AN·HẠNH·", "THÀNH·CÔNG·", "NIỀM·VUI·MỚI·"]
        }
        if lower.hasPrefix("id") {
            return ["DAMAI·BAHAGIA·", "SEMOGA·BERKAH·", "SUKSES·SELALU·", "SEHAT·CERIA·", "HARAPAN·NYATA·", "HARI·INDAH·"]
        }
        if lower.hasPrefix("tr") {
            return ["HUZUR·NEŞE·", "BOL·ŞANS·", "HER·DAİM·MUTLU·", "SAĞLIK·BAŞARI·", "GÜZEL·GÜNLER·", "UMUT·SEVGİ·"]
        }
        if lower.hasPrefix("nl") {
            return ["GELUK·EN·VREDE·", "VEEL·SUCCES·", "ALTIJD·BLIJ·", "MOOIE·DAGEN·", "GEZOND·EN·VRIJ·", "ZONNESCHIJN·"]
        }
        if lower.hasPrefix("pl") {
            return ["POKÓJ·RADOŚĆ·", "POWODZENIA·", "SZCZĘŚCIA·MOC·", "DOBRYCH·DNI·", "ZDROWIA·SIŁ·", "SPEŁNIENIA·"]
        }
        return ["PEACE·JOY·LUCKY·", "GOOD·FORTUNE·", "WISHES·COME·TRUE·", "BRIGHT·FUTURE·", "STAY·BLESSED·", "HAPPY·ALWAYS·"]
    }

    static func isCJK(for languageCode: String) -> Bool {
        let lower = languageCode.lowercased()
        return lower.hasPrefix("zh") || lower.hasPrefix("ja") || lower.hasPrefix("ko") || lower.hasPrefix("th")
    }
}

@MainActor
private enum StandaloneFishGlyphAtlasCache {
    struct Entry {
        let key: String
        let bodyGlyphs: [[[UIImage]]]
        let finGlyphs: [[UIImage]]
    }

    private static var cached: Entry?
    private static let finSymbols: [Character] = ["·", ":", "+", "×"]

    static func atlas(phrases: [String], isCJK: Bool, glyphColor: UIColor, cell: CGFloat) -> Entry {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, baseAlpha: CGFloat = 1
        glyphColor.getRed(&r, green: &g, blue: &b, alpha: &baseAlpha)

        let colorKey = String(format: "%.3f_%.3f_%.3f_%.3f", r, g, b, baseAlpha)
        let cacheKey = "\(colorKey)_\(isCJK)_\(phrases.joined(separator: "|"))_\(Int(cell * 10))"
        if let cached, cached.key == cacheKey { return cached }

        let bodyFont = isCJK
            ? UIFont.systemFont(ofSize: cell * 0.94, weight: .medium)
            : UIFont.monospacedSystemFont(ofSize: cell * 0.98, weight: .bold)
        let finFont = UIFont.monospacedSystemFont(ofSize: cell * 1.04, weight: .bold)
        let boxSize = CGSize(width: ceil(cell + 2), height: ceil(cell + 2))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false

        let tiers: [Double] = [0.50, 0.68, 0.86, 1.0]
        var bodyPool: [Character: [UIImage]] = [:]

        func renderTiers(for ch: Character, font: UIFont) -> [UIImage] {
            let str = String(ch) as NSString
            return tiers.map { tier in
                let color = UIColor(red: r, green: g, blue: b, alpha: baseAlpha * CGFloat(tier))
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let textSize = str.size(withAttributes: attrs)
                let origin = CGPoint(x: (boxSize.width - textSize.width) * 0.5, y: (boxSize.height - textSize.height) * 0.5)
                return UIGraphicsImageRenderer(size: boxSize, format: format).image { _ in
                    str.draw(at: origin, withAttributes: attrs)
                }
            }
        }

        let builtBody = phrases.map { phrase in
            phrase.map { ch -> [UIImage] in
                if let existing = bodyPool[ch] { return existing }
                let imgs = renderTiers(for: ch, font: bodyFont)
                bodyPool[ch] = imgs
                return imgs
            }
        }
        let builtFins = finSymbols.map { renderTiers(for: $0, font: finFont) }

        let entry = Entry(key: cacheKey, bodyGlyphs: builtBody, finGlyphs: builtFins)
        cached = entry
        return entry
    }
}

#Preview {
    VStack {
        Spacer()
        Text("点击屏幕任意位置触发水波")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.bottom, 40)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .swimmingFishBackground()
}
