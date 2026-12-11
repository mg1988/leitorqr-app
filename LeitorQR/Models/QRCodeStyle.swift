import SwiftUI

/// 二维码外观。只做"能扫得出来"的定制：
/// 颜色、码点形状、定位角、中心图标/表情、卡片圆角与 Telegram 风格氛围主题。
///
/// `Codable`：历史记录要把样式一起存下来，下次打开还是当初那个样子。
/// 所有新增字段均为 Optional，保持旧版本历史 JSON 100% 向后兼容。
struct QRCodeStyle: Equatable, Codable {

    var foregroundHex: UInt32 = Palette.ink
    var backgroundHex: UInt32 = Palette.paper
    var dotShape: DotShape = .rounded
    /// 中心图标的来源。品牌图标、Emoji 与用户照片共用同一个「挖洞」位置。
    var logoSource: LogoSource = .none
    /// 选中的成套几何模板 ID。`nil` = 不用经典几何模板。
    var templateID: String?
    /// 定位角（三个角的「眼睛」）形状。nil = 圆角。
    var eyeShape: EyeShape?
    /// 定位角外框颜色。nil = 跟随码点前景色。
    var eyeHex: UInt32?
    /// 定位角内块形状 / 颜色。nil = 跟随外框。
    var eyeBallShape: EyeShape?
    var eyeBallHex: UInt32?
    /// 品牌图标底下那块方块的颜色。nil = 用定位角颜色。
    var logoTileHex: UInt32?

    // MARK: - Telegram + Qewie 工作室扩展字段（全 Optional 保持旧数据兼容）

    /// Telegram 风格全屏氛围壁纸主题 ID（导出时合成完整主题海报卡）。
    var wallpaperID: String?
    /// 用户通过「颜色球」选定的全屏氛围背景主色（与 Telegram 颜色页一致，独立于表情可自由混搭）。
    var ambientCanvasHex: UInt32?
    /// 用户多选的背景漂浮表情（最多 4 个，nil = 跟随壁纸默认表情，空数组 = 纯净无表情背景）。
    var backgroundEmojis: [String]?
    /// 中心 Emoji 徽章字符（当 `logoSource == .emoji` 时绘制在码中心）。
    var centerEmoji: String?
    /// 卡片圆角档位（Qewie: 直角 / 圆角 / 大圆角）。nil = 大圆角。
    var cardCornerStyle: QRCardCornerStyle?
    /// 卡片外边框风格（Qewie: 无 / 细描边 / 画框）。nil = 无边框。
    var borderStyle: QRBorderStyle?
    /// 中心徽章轮廓（Telegram 圆形 vs 方圆）。nil = 圆形。
    var badgeShape: QRBadgeShape?

    var foreground: Color { Color(hex: foregroundHex) }
    var background: Color { Color(hex: backgroundHex) }
    var resolvedEyeShape: EyeShape { eyeShape ?? .rounded }
    var resolvedEyeHex: UInt32 { eyeHex ?? foregroundHex }
    var resolvedEyeBallShape: EyeShape { eyeBallShape ?? resolvedEyeShape }
    var resolvedEyeBallHex: UInt32 { eyeBallHex ?? resolvedEyeHex }
    var resolvedCardCorner: QRCardCornerStyle { cardCornerStyle ?? .extraRound }
    var resolvedBorder: QRBorderStyle { borderStyle ?? .none }
    var resolvedBadgeShape: QRBadgeShape { badgeShape ?? .circle }
    var resolvedCenterEmoji: String { centerEmoji ?? wallpaper?.defaultCenterEmoji ?? "✨" }

    /// 实际展示在全屏背景里的漂浮表情（最多 4 个）。
    var resolvedBackgroundEmojis: [String] {
        if let custom = backgroundEmojis {
            return Array(custom.prefix(4))
        }
        return wallpaper?.emojis ?? []
    }

    /// 是否启用了全屏 Telegram 氛围海报导出（选了颜色球 / 壁纸主题 / 任意背景表情）。
    var hasAmbientPoster: Bool {
        wallpaperID != nil || ambientCanvasHex != nil || !resolvedBackgroundEmojis.isEmpty
    }

    /// 导出成品图时，要不要把整张氛围海报底板一起合成进去。
    ///
    /// 和 `hasAmbientPoster` 刻意分开：那个说的是「编辑界面的画布上要不要铺表情」，
    /// 进工作室默认就铺一层（看着有生气）；这个说的是「用户拿到手的那张图长什么样」。
    ///
    /// 默认那组表情是画布装饰，不该被烘进成品图 —— 海报底板四边各留 46% 的装饰区，
    /// 合成完二维码只占整张图的 52% 宽。用户存到相册、丢进聊天窗口被自动缩小之后，
    /// 码点就细到扫不出来了。只有用户自己挑了壁纸 / 颜色球 / 表情，才出海报。
    var exportsAmbientPoster: Bool {
        if wallpaperID != nil || ambientCanvasHex != nil { return true }
        guard let chosen = backgroundEmojis, !chosen.isEmpty else { return false }
        return chosen != QRColorOrb.defaultAmbientEmojis
    }

    /// 全屏主色与柔和渐变辅色（供画布与导出海报复用）。
    var resolvedCanvasPair: (primary: UInt32, secondary: UInt32) {
        if let hex = ambientCanvasHex {
            if let orb = QRColorOrb.all.first(where: { $0.canvasHex == hex }) {
                return (orb.canvasHex, orb.canvasSecondaryHex)
            }
            return (hex, Self.darkenHex(hex, factor: 0.82))
        }
        if let wallpaper {
            return (wallpaper.canvasHex, wallpaper.canvasSecondaryHex)
        }
        let base = studioAmbientHex
        return (base, Self.darkenHex(base, factor: 0.92))
    }

    /// 工作室全屏画布在某个系统外观下的实际底色。
    ///
    /// 画布颜色来自**样式**（与系统外观无关），而顶栏/底栏的文字颜色来自**调色板**（跟随外观）。
    /// 两者不绑定就会出现「浅色画布 + 深色模式白字」这种读不出来的组合，所以深色模式
    /// 一律把样式本色压向深底，让整页真的跟着系统变暗。
    func canvasBackdropHex(for colorScheme: ColorScheme) -> UInt32 {
        canvasBackdropHex(for: colorScheme, from: resolvedCanvasPair.primary)
    }

    /// 同上，但针对画布的第二色（渐变辅色），保证深浅两档一起压暗、不会出现断层。
    func canvasBackdropHex(for colorScheme: ColorScheme, from base: UInt32) -> UInt32 {
        guard colorScheme == .dark else { return base }
        return Self.blendHex(base, with: 0x10151E, ratio: 0.88)
    }

    /// 该外观下画布算不算深底（决定顶栏/底栏文字与玻璃的明暗倾向）。
    func canvasIsDark(for colorScheme: ColorScheme) -> Bool {
        colorScheme == .dark || isAmbientDark
    }

    /// 底部抽屉的柔和融合底色（参照 Telegram 颜色/表情页：在浅色模式下呈现与当前主题呼应的暖/冷浅雾色）。
    func sheetSurfaceColor(for colorScheme: ColorScheme) -> Color {
        let base = resolvedCanvasPair.primary
        if colorScheme == .dark {
            return Color(hex: Self.blendHex(base, with: 0x151A23, ratio: 0.86))
        }
        return Color(hex: Self.blendHex(base, with: 0xF7F5F0, ratio: 0.82))
    }

    /// 这套样式里有没有**买断后才能保存 / 分享**的部分。
    /// 编辑与随机探索时完全免费试玩（先看到效果再决定买不买），只在保存 / 分享时拦。
    var usesPremiumFeatures: Bool {
        let orbPremium = ambientCanvasHex.flatMap { hex in
            QRColorOrb.all.first(where: { $0.canvasHex == hex })?.isPremium
        } ?? false
        let hasProEmoji = resolvedBackgroundEmojis.contains { !QRColorOrb.freeEmojis.contains($0) }
        return template?.isPremium == true
            || wallpaper?.isPremium == true
            || orbPremium
            || hasProEmoji
            || dotShape.isPremium
            || resolvedEyeShape.isPremium
            || resolvedEyeBallShape.isPremium
            || logoSource == .custom
            || logoSource == .emoji
    }

    /// 当前经典模板。
    var template: CodeTemplate? {
        templateID.flatMap(CodeTemplate.withID)
    }

    /// 当前 Telegram 风格氛围壁纸主题。
    var wallpaper: QRWallpaperTheme? {
        wallpaperID.flatMap(QRWallpaperTheme.withID)
    }

    /// 工作室全屏氛围背景的主色：颜色球 > 壁纸主题 > 经典模板 > Qewie 柔和单色。
    var studioAmbientHex: UInt32 {
        if let hex = ambientCanvasHex { return hex }
        if let wallpaper { return wallpaper.canvasHex }
        if let template { return template.canvasHex }
        if backgroundHex != 0xFFFFFF {
            return backgroundHex
        }
        return Self.softAmbientHex(from: resolvedEyeHex)
    }

    /// 氛围画布偏深还是偏浅（决定顶栏/底栏文字和玻璃的明暗倾向）。
    var isAmbientDark: Bool {
        if let hex = ambientCanvasHex {
            return Self.relativeLuminance(hex) < 0.45
        }
        if let wallpaper { return wallpaper.isDarkCanvas }
        return Self.relativeLuminance(studioAmbientHex) < 0.36
    }

    /// 前景色板：精选高对比度色，配白底与浅色底均轻松超过 4.5:1。
    static let foregroundSwatches: [UInt32] = [
        0x111418, // 墨黑
        0x9E6408, // 暖金棕（Telegram 风格）
        0x1B2A4A, // 深海蓝
        0x1864AB, // 蔚蓝
        0x0E5C55, // 松绿
        0x1F6B3A, // 森林绿
        0x8C1C2B, // 酒红
        0x5B2A86, // 薰衣草深紫
        0x6D4C41, // 醇香摩卡
        0xC2255C  // 莓果粉
    ]

    /// 背景色板：纯白 + Qewie 标志性的柔和糖果浅色底，保证高可读性。
    static let backgroundSwatches: [UInt32] = [
        0xFFFFFF, // 纯白
        0xF7F3EA, // 暖米
        0xE7F2FE, // 天空浅蓝（Qewie）
        0xE8F7EE, // 薄荷浅绿（Qewie）
        0xF0E6FA, // 柔和薰衣草（Qewie）
        0xFCE8F3, // 樱粉（Qewie）
        0xF3ECE6, // 拿铁浅棕（Qewie）
        0xFFF4E0  // 奶油琥珀
    ]

    /// 中心 Emoji 精选色板（Telegram 表情风格）。
    static let curatedEmojis: [String] = [
        "✨", "🚀", "🔥", "💖", "🐱", "🐶", "🌸", "☕️",
        "🌿", "🎉", "🎵", "⚡️", "💎", "🦄", "🌈", "😎",
        "🥳", "🎁", "📍", "📶", "💬", "📸", "🛍️", "🏆"
    ]

    private enum Palette {
        static let ink: UInt32 = 0x111418
        static let paper: UInt32 = 0xFFFFFF
    }

    /// WCAG 对比度。低于 3 基本只能靠运气，界面上要直说。
    var contrastRatio: Double {
        let a = Self.relativeLuminance(foregroundHex)
        let b = Self.relativeLuminance(backgroundHex)
        let lighter = max(a, b)
        let darker = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    var isLowContrast: Bool { contrastRatio < 3 }

    static func relativeLuminance(_ hex: UInt32) -> Double {
        func channel(_ raw: UInt32) -> Double {
            let value = Double(raw & 0xFF) / 255
            return value <= 0.03928
                ? value / 12.92
                : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(hex >> 16)
            + 0.7152 * channel(hex >> 8)
            + 0.0722 * channel(hex)
    }

    /// 把一个前景色混入 86% 白色，得到 Qewie 风格的柔和同色系屏幕氛围色。
    private static func softAmbientHex(from hex: UInt32) -> UInt32 {
        blendHex(hex, with: 0xFFFFFF, ratio: 0.86)
    }

    static func blendHex(_ a: UInt32, with b: UInt32, ratio: Double) -> UInt32 {
        let ar = Double((a >> 16) & 0xFF), ag = Double((a >> 8) & 0xFF), ab = Double(a & 0xFF)
        let br = Double((b >> 16) & 0xFF), bg = Double((b >> 8) & 0xFF), bb = Double(b & 0xFF)
        let nr = UInt32(max(0, min(255, (ar * (1 - ratio) + br * ratio).rounded())))
        let ng = UInt32(max(0, min(255, (ag * (1 - ratio) + bg * ratio).rounded())))
        let nb = UInt32(max(0, min(255, (ab * (1 - ratio) + bb * ratio).rounded())))
        return (nr << 16) | (ng << 8) | nb
    }

    static func darkenHex(_ hex: UInt32, factor: Double) -> UInt32 {
        let r = UInt32(max(0, min(255, (Double((hex >> 16) & 0xFF) * factor).rounded())))
        let g = UInt32(max(0, min(255, (Double((hex >> 8) & 0xFF) * factor).rounded())))
        let b = UInt32(max(0, min(255, (Double(hex & 0xFF) * factor).rounded())))
        return (r << 16) | (g << 8) | b
    }

    // MARK: - Qewie 魔法随机生成器

    /// 一键生成高审美、高对比度、100% 可扫的和谐二维码风格组合。
    ///
    /// - Parameters:
    ///   - preferPremium: 是否允许混入 PRO 壁纸与液态/横条/星芒等高阶造型。
    ///     （第 1 次随机给免费惊艳款，第 2 次起自然展示 PRO 惊艳组合以激发转化。）
    ///   - current: 当前样式（避免随机到完全一样的外观）。
    static func randomHarmonic(
        preferPremium: Bool,
        preserving current: QRCodeStyle
    ) -> QRCodeStyle {
        var next = current
        next.templateID = nil

        // 一半概率切 Telegram 氛围壁纸主题，一半概率切 Qewie 柔和单色糖果卡片风
        let useWallpaper = Bool.random()

        if useWallpaper {
            let pool = preferPremium
                ? QRWallpaperTheme.all
                : QRWallpaperTheme.all.filter { !$0.isPremium }
            let candidates = pool.filter { $0.id != current.wallpaperID }
            if let picked = (candidates.isEmpty ? pool : candidates).randomElement() {
                next = picked.applying(to: next)
                if preferPremium {
                    let premiumDots: [DotShape] = [.fluid, .horizontalBars, .dots, .classy, .bars]
                    let premiumEyes: [EyeShape] = [.rounded, .circle, .leaf, .drop, .cross]
                    next.dotShape = premiumDots.randomElement() ?? picked.dotShape
                    next.eyeShape = premiumEyes.randomElement() ?? picked.eyeShape
                    next.eyeBallShape = [next.eyeShape, .circle, .drop, .diamond].compactMap { $0 }.randomElement()
                }
                next.cardCornerStyle = [.round, .extraRound].randomElement()
                next.borderStyle = [.none, .subtle].randomElement()
                return next
            }
        }

        // Qewie 风格：柔和同色系卡片 + 鲜明高对比前景 + 灵动像素与码眼
        struct HarmonicPair {
            let fg: UInt32
            let bg: UInt32
            let eye: UInt32?
        }
        let pairs: [HarmonicPair] = [
            HarmonicPair(fg: 0x1B2A4A, bg: 0xE7F2FE, eye: 0x1C7ED6), // 天空蓝
            HarmonicPair(fg: 0x134E32, bg: 0xE8F7EE, eye: 0x12A45F), // 薄荷绿
            HarmonicPair(fg: 0x3B1D6E, bg: 0xF0E6FA, eye: 0x7048E8), // 薰衣草紫（Qewie 经典）
            HarmonicPair(fg: 0x7A163C, bg: 0xFCE8F3, eye: 0xD6336C), // 樱桃粉
            HarmonicPair(fg: 0x4E342E, bg: 0xF3ECE6, eye: 0x795548), // 摩卡棕
            HarmonicPair(fg: 0x8A4B08, bg: 0xFFF4E0, eye: 0xC67D0E), // 琥珀金
            HarmonicPair(fg: 0x111418, bg: 0xFFFFFF, eye: 0x2449E6), // 极简蓝眼
            HarmonicPair(fg: 0x0B4F6C, bg: 0xE3F4F9, eye: 0x0C8599)  // 冰川青
        ]

        let filtered = pairs.filter { $0.bg != current.backgroundHex || $0.fg != current.foregroundHex }
        let picked = (filtered.isEmpty ? pairs : filtered).randomElement() ?? pairs[0]

        next.wallpaperID = nil
        next.ambientCanvasHex = nil
        next.backgroundEmojis = []
        next.foregroundHex = picked.fg
        next.backgroundHex = picked.bg
        next.eyeHex = Bool.random() ? picked.eye : nil
        next.eyeBallHex = next.eyeHex == nil ? nil : picked.fg

        if preferPremium {
            let dots: [DotShape] = [.fluid, .horizontalBars, .dots, .classy, .bars, .diamond]
            let eyes: [EyeShape] = [.rounded, .circle, .leaf, .drop, .cross, .diamond, .sparkle]
            next.dotShape = dots.randomElement() ?? .fluid
            next.eyeShape = eyes.randomElement() ?? .drop
            next.eyeBallShape = eyes.randomElement()
        } else {
            let freeDots: [DotShape] = [.rounded, .circle, .square]
            let freeEyes: [EyeShape] = [.rounded, .square]
            next.dotShape = freeDots.randomElement() ?? .rounded
            next.eyeShape = freeEyes.randomElement() ?? .rounded
            next.eyeBallShape = nil
        }
        next.cardCornerStyle = QRCardCornerStyle.allCases.randomElement() ?? .extraRound
        next.borderStyle = QRBorderStyle.allCases.randomElement() ?? .none
        return next
    }
}

// MARK: - 卡片圆角 / 边框 / 徽章轮廓（Qewie + Telegram）

enum QRCardCornerStyle: String, CaseIterable, Identifiable, Codable {
    case sharp
    case round
    case extraRound

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sharp: return L10n.Create.cornerSharp
        case .round: return L10n.Create.cornerRound
        case .extraRound: return L10n.Create.cornerExtraRound
        }
    }

    /// 预览卡片的 SwiftUI 圆角半径。
    var previewRadius: CGFloat {
        switch self {
        case .sharp: return 6
        case .round: return 22
        case .extraRound: return 36
        }
    }

    /// 导出画布里按卡片边长换算的圆角比例。
    var exportRatio: CGFloat {
        switch self {
        case .sharp: return 0.02
        case .round: return 0.075
        case .extraRound: return 0.125
        }
    }
}

enum QRBorderStyle: String, CaseIterable, Identifiable, Codable {
    case none
    case subtle
    case framed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n.Create.borderNone
        case .subtle: return L10n.Create.borderSubtle
        case .framed: return L10n.Create.borderFramed
        }
    }
}

enum QRBadgeShape: String, CaseIterable, Identifiable, Codable {
    case circle
    case roundedSquare

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circle: return L10n.Create.badgeCircle
        case .roundedSquare: return L10n.Create.badgeRounded
        }
    }
}

// MARK: - Telegram 风格全屏氛围壁纸主题

/// 参考 Telegram 二维码页面的全屏氛围主题：
/// 饱满主题底色 + 错落排布的专属 Emoji 浮纹 + 居中柔和圆角白卡 + 色彩呼应的液态二维码。
struct QRWallpaperTheme: Identifiable, Equatable {
    let id: String
    /// 全屏底色（主色与柔和渐变辅色）。
    let canvasHex: UInt32
    let canvasSecondaryHex: UInt32
    /// 居中二维码卡片底色（固定高对比浅色/纯白）。
    let cardHex: UInt32
    /// 码点前景色（与主题色相呼应，确保在白卡上对比度 > 4.5:1）。
    let foregroundHex: UInt32
    /// 定位角强调色（nil = 跟随前景色）。
    let eyeHex: UInt32?
    /// 铺满全屏背景的 Emoji 组合（按固定视觉节奏错落分布）。
    let emojis: [String]
    /// 默认推荐的中心 Emoji。
    let defaultCenterEmoji: String
    /// 默认码点与码眼形状。
    let dotShape: DotShape
    let eyeShape: EyeShape
    /// 底色偏深时，顶部和底部的玻璃控件采用深色适配。
    let isDarkCanvas: Bool
    var isPremium: Bool = false

    var canvasColor: Color { Color(hex: canvasHex) }
    var canvasSecondaryColor: Color { Color(hex: canvasSecondaryHex) }
    var cardColor: Color { Color(hex: cardHex) }
    var foregroundColor: Color { Color(hex: foregroundHex) }

    var name: String {
        switch id {
        case "amber-pets": return L10n.Create.wallpaperAmberPets
        case "ocean-wave": return L10n.Create.wallpaperOceanWave
        case "sakura-love": return L10n.Create.wallpaperSakuraLove
        case "matcha-leaf": return L10n.Create.wallpaperMatchaLeaf
        case "lavender-dream": return L10n.Create.wallpaperLavenderDream
        case "sunset-vibes": return L10n.Create.wallpaperSunsetVibes
        case "midnight-cosmic": return L10n.Create.wallpaperMidnightCosmic
        case "coffee-minimal": return L10n.Create.wallpaperCoffeeMinimal
        case "neon-cyber": return L10n.Create.wallpaperNeonCyber
        default: return L10n.Create.wallpaperNone
        }
    }

    /// 套用到样式上：切到主题配套的液态配色与卡片，保留用户选定的中心图标来源。
    func applying(to style: QRCodeStyle) -> QRCodeStyle {
        var next = style
        next.wallpaperID = id
        next.ambientCanvasHex = canvasHex
        next.backgroundEmojis = emojis
        next.templateID = nil
        next.foregroundHex = foregroundHex
        next.backgroundHex = cardHex
        next.eyeHex = eyeHex
        next.eyeBallHex = eyeHex == nil ? nil : foregroundHex
        next.dotShape = dotShape
        next.eyeShape = eyeShape
        next.eyeBallShape = nil
        next.logoTileHex = eyeHex ?? foregroundHex
        next.cardCornerStyle = .extraRound
        next.badgeShape = .circle
        if next.centerEmoji == nil {
            next.centerEmoji = defaultCenterEmoji
        }
        return next
    }

    static let all: [QRWallpaperTheme] = [
        // 1. 暖金萌宠（免费体验款，致敬 Telegram 经典暖金 Emoji 界面）
        QRWallpaperTheme(
            id: "amber-pets",
            canvasHex: 0xC68816,
            canvasSecondaryHex: 0xA86E08,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x8F5A06,
            eyeHex: 0xA36808,
            emojis: ["🐱", "🐶", "😄", "😗"],
            defaultCenterEmoji: "✨",
            dotShape: .rounded,
            eyeShape: .rounded,
            isDarkCanvas: true,
            isPremium: false
        ),
        // 2. 深海波光（PRO）
        QRWallpaperTheme(
            id: "ocean-wave",
            canvasHex: 0x1971C2,
            canvasSecondaryHex: 0x0B4F8A,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x145591,
            eyeHex: 0x1C7ED6,
            emojis: ["🐳", "🌊", "🫧", "🐚"],
            defaultCenterEmoji: "🌊",
            dotShape: .fluid,
            eyeShape: .rounded,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 3. 梦幻薰衣草（PRO，融合 Qewie 标志性紫调）
        QRWallpaperTheme(
            id: "lavender-dream",
            canvasHex: 0x7048E8,
            canvasSecondaryHex: 0x5230B8,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x45249C,
            eyeHex: 0x6741D9,
            emojis: ["🦄", "💜", "🔮", "🌙"],
            defaultCenterEmoji: "🔮",
            dotShape: .horizontalBars,
            eyeShape: .drop,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 4. 樱粉浪漫（PRO）
        QRWallpaperTheme(
            id: "sakura-love",
            canvasHex: 0xD6336C,
            canvasSecondaryHex: 0xB32255,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x8C1842,
            eyeHex: 0xC2255C,
            emojis: ["🌸", "💖", "🦋", "✨"],
            defaultCenterEmoji: "🌸",
            dotShape: .fluid,
            eyeShape: .leaf,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 5. 森系抹茶（PRO）
        QRWallpaperTheme(
            id: "matcha-leaf",
            canvasHex: 0x1E8E5A,
            canvasSecondaryHex: 0x126940,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x115C38,
            eyeHex: 0x1E8E5A,
            emojis: ["🌿", "🍵", "🍀", "🌱"],
            defaultCenterEmoji: "🌿",
            dotShape: .classy,
            eyeShape: .leaf,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 6. 落日橘光（PRO）
        QRWallpaperTheme(
            id: "sunset-vibes",
            canvasHex: 0xD9480F,
            canvasSecondaryHex: 0xB03206,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x8F2D06,
            eyeHex: 0xD9480F,
            emojis: ["🔥", "🧡", "☀️", "🌴"],
            defaultCenterEmoji: "🔥",
            dotShape: .fluid,
            eyeShape: .drop,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 7. 星际午夜（PRO）
        QRWallpaperTheme(
            id: "midnight-cosmic",
            canvasHex: 0x14213D,
            canvasSecondaryHex: 0x0B1325,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x14213D,
            eyeHex: 0x2B59C3,
            emojis: ["🚀", "⭐️", "🪐", "⚡️"],
            defaultCenterEmoji: "🚀",
            dotShape: .dots,
            eyeShape: .circle,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 8. 醇香摩卡（PRO）
        QRWallpaperTheme(
            id: "coffee-minimal",
            canvasHex: 0x795548,
            canvasSecondaryHex: 0x56392F,
            cardHex: 0xFFFBF5,
            foregroundHex: 0x4E342E,
            eyeHex: 0x6D4C41,
            emojis: ["☕️", "🥐", "🤎", "🍂"],
            defaultCenterEmoji: "☕️",
            dotShape: .horizontalBars,
            eyeShape: .rounded,
            isDarkCanvas: true,
            isPremium: true
        ),
        // 9. 赛博电光（PRO）
        QRWallpaperTheme(
            id: "neon-cyber",
            canvasHex: 0x2B2D42,
            canvasSecondaryHex: 0x1A1C2C,
            cardHex: 0xFFFFFF,
            foregroundHex: 0x1E2238,
            eyeHex: 0x5C4BFF,
            emojis: ["🎮", "💎", "⚡️", "👾"],
            defaultCenterEmoji: "💎",
            dotShape: .fluid,
            eyeShape: .cross,
            isDarkCanvas: true,
            isPremium: true
        )
    ]

    static func withID(_ id: String) -> QRWallpaperTheme? {
        all.first { $0.id == id }
    }
}

// MARK: - 中心图标来源

enum LogoSource: String, CaseIterable, Identifiable, Codable {
    case none
    case brand
    case emoji
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n.Create.logoNone
        case .brand: return L10n.Create.logoBrand
        case .emoji: return L10n.Create.logoEmoji
        case .custom: return L10n.Create.logoCustom
        }
    }

    var symbolName: String {
        switch self {
        case .none: return "slash.circle"
        case .brand: return "app.badge"
        case .emoji: return "face.smiling"
        case .custom: return "photo"
        }
    }

    var isPremium: Bool {
        switch self {
        case .none, .brand: return false
        case .emoji, .custom: return true
        }
    }
}

// MARK: - 码点形状

/// 码点形状。
/// - square / rounded / circle：免费。
/// - dots / fluid / horizontalBars / bars / classy / diamond：PRO。
/// rawValue 不能改：历史记录里存的就是它。新增形状必须用 `scripts/decode_barcode.swift` 跑一遍再上线。
enum DotShape: String, CaseIterable, Identifiable, Codable {
    case square
    case rounded
    case circle
    case dots
    case fluid
    case horizontalBars
    case bars
    case classy
    case diamond

    var id: String { rawValue }

    var title: String {
        switch self {
        case .square: return L10n.Create.shapeSquare
        case .rounded: return L10n.Create.shapeRounded
        case .circle: return L10n.Create.shapeCircle
        case .dots: return L10n.Create.shapeDots
        case .fluid: return L10n.Create.shapeFluid
        case .horizontalBars: return L10n.Create.shapeHorizontalBars
        case .bars: return L10n.Create.shapeBars
        case .classy: return L10n.Create.shapeClassy
        case .diamond: return L10n.Create.shapeDiamond
        }
    }

    var symbolName: String {
        switch self {
        case .square: return "square.fill"
        case .rounded: return "app.fill"
        case .circle: return "circle.fill"
        case .dots: return "circle.grid.3x3.fill"
        case .fluid: return "drop.fill"
        case .horizontalBars: return "line.3.horizontal"
        case .bars: return "pause.fill"
        case .classy: return "leaf.fill"
        case .diamond: return "diamond.fill"
        }
    }

    var isPremium: Bool {
        switch self {
        case .square, .rounded, .circle: return false
        case .dots, .fluid, .horizontalBars, .bars, .classy, .diamond: return true
        }
    }
}

// MARK: - 定位角形状

/// 定位角形状。square / rounded 免费，其余为 PRO。
enum EyeShape: String, CaseIterable, Identifiable, Codable {
    case square
    case rounded
    case circle
    case leaf
    case drop
    case cross
    case diamond
    case sparkle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .square: return L10n.Create.eyeSquare
        case .rounded: return L10n.Create.eyeRounded
        case .circle: return L10n.Create.eyeCircle
        case .leaf: return L10n.Create.eyeLeaf
        case .drop: return L10n.Create.eyeDrop
        case .cross: return L10n.Create.eyeCross
        case .diamond: return L10n.Create.eyeDiamond
        case .sparkle: return L10n.Create.eyeSparkle
        }
    }

    var isPremium: Bool {
        switch self {
        case .square, .rounded: return false
        case .circle, .leaf, .drop, .cross, .diamond, .sparkle: return true
        }
    }
}

// MARK: - 精选纯色样式预设

struct QRStylePreset: Identifiable, Equatable {
    let id: String
    let foregroundHex: UInt32
    let backgroundHex: UInt32
    let dotShape: DotShape
    let eyeShape: EyeShape
    var ballShape: EyeShape? = nil
    var eyeHex: UInt32? = nil
    var ballHex: UInt32? = nil

    var isPremium: Bool {
        dotShape.isPremium || eyeShape.isPremium || (ballShape?.isPremium ?? false)
    }

    var name: String {
        switch id {
        case "ink": return L10n.Create.presetInk
        case "sapphire": return L10n.Create.presetSapphire
        case "classic": return L10n.Create.presetClassic
        case "midnight": return L10n.Create.presetMidnight
        case "coral": return L10n.Create.presetCoral
        case "forest": return L10n.Create.presetForest
        case "violet": return L10n.Create.presetViolet
        default: return L10n.Create.presetBordeaux
        }
    }

    func applying(to style: QRCodeStyle) -> QRCodeStyle {
        var next = style
        next.foregroundHex = foregroundHex
        next.backgroundHex = backgroundHex
        next.dotShape = dotShape
        next.eyeShape = eyeShape
        next.eyeBallShape = ballShape
        next.eyeHex = eyeHex
        next.eyeBallHex = ballHex
        next.templateID = nil
        next.wallpaperID = nil
        next.ambientCanvasHex = nil
        next.backgroundEmojis = []
        return next
    }

    func matches(_ style: QRCodeStyle) -> Bool {
        let frame = eyeHex ?? foregroundHex
        return style.templateID == nil
            && style.wallpaperID == nil
            && style.ambientCanvasHex == nil
            && style.foregroundHex == foregroundHex
            && style.backgroundHex == backgroundHex
            && style.dotShape == dotShape
            && style.resolvedEyeShape == eyeShape
            && style.resolvedEyeBallShape == (ballShape ?? eyeShape)
            && style.resolvedEyeHex == frame
            && style.resolvedEyeBallHex == (ballHex ?? frame)
    }

    static let all: [QRStylePreset] = [
        QRStylePreset(id: "classic", foregroundHex: 0x101418, backgroundHex: 0xFFFFFF,
                      dotShape: .rounded, eyeShape: .rounded),
        QRStylePreset(id: "ink", foregroundHex: 0x101418, backgroundHex: 0xFFFFFF,
                      dotShape: .fluid, eyeShape: .rounded),
        QRStylePreset(id: "sapphire", foregroundHex: 0x14286B, backgroundHex: 0xE7F2FE,
                      dotShape: .fluid, eyeShape: .rounded, ballShape: .circle,
                      eyeHex: 0x2449E6, ballHex: 0x14286B),
        QRStylePreset(id: "violet", foregroundHex: 0x3B1D6E, backgroundHex: 0xF0E6FA,
                      dotShape: .horizontalBars, eyeShape: .drop, ballShape: .cross,
                      eyeHex: 0x6741D9, ballHex: 0x3B1D6E),
        QRStylePreset(id: "midnight", foregroundHex: 0x0B1B3F, backgroundHex: 0xEEF3FF,
                      dotShape: .dots, eyeShape: .circle, ballShape: .circle,
                      eyeHex: 0x2449E6, ballHex: 0x0B1B3F),
        QRStylePreset(id: "coral", foregroundHex: 0x5C2312, backgroundHex: 0xFFF3EC,
                      dotShape: .fluid, eyeShape: .leaf,
                      eyeHex: 0xC8441F, ballHex: 0x5C2312),
        QRStylePreset(id: "forest", foregroundHex: 0x123D2A, backgroundHex: 0xE8F7EE,
                      dotShape: .classy, eyeShape: .leaf, ballShape: .circle,
                      eyeHex: 0x1C7A4B, ballHex: 0x123D2A),
        QRStylePreset(id: "bordeaux", foregroundHex: 0x5A1128, backgroundHex: 0xFCE8F3,
                      dotShape: .diamond, eyeShape: .diamond, ballShape: .sparkle,
                      eyeHex: 0xA3214A, ballHex: 0x5A1128)
    ]
}

// MARK: - Telegram 风格 30 色渐变色球（全屏背景 + 二维码配色一键联动）

/// 参照 Telegram「颜色」抽屉的 6×5 立体色球色盘：
/// 点击任意色球，同时切换全屏背景、二维码前景色、定位角与中心品牌徽章色，
/// 但**保留用户当前的背景漂浮表情与码点/码眼造型**，可自由组合出上千种专属风格。
struct QRColorOrb: Identifiable, Equatable {
    let id: String
    /// 全屏氛围主色（球心高光色）
    let canvasHex: UInt32
    /// 全屏渐变深色（球边阴影色）
    let canvasSecondaryHex: UInt32
    /// 白卡上的二维码深色前景（确保 WCAG 对比度 ≥ 4.5:1）
    let qrForegroundHex: UInt32
    var isPremium: Bool = false

    /// 免费开放的 starter 背景表情集（与暖金萌宠一致 + 常用基础表情），其余全套表情库归 PRO。
    static let freeEmojis: Set<String> = [
        "🐱", "🐶", "😄", "😗", "✨", "❤️", "⭐️", "🔥"
    ]

    /// 进入工作室时默认铺在画布上的那层氛围表情。
    ///
    /// **只活在界面上**：由 `QRWallpaperCanvasView.decorEmojis` 传进去，不写进 `style`。
    /// 一旦进样式，`hasAmbientPoster` 就会对所有新记录成真 —— 历史缩略图全变成同一张海报底，
    /// 导出也会变成大留白海报（码只占一半宽，转发后扫不出来）。
    ///
    /// **只能取 `freeEmojis` 里的**：`usesPremiumFeatures` 会把「有 PRO 表情」当成
    /// 付费特性，用户之后在面板里把这组表情"选中"一次就不该被付费墙拦住。
    static let defaultAmbientEmojis: [String] = ["✨", "😄", "⭐️", "🔥"]

    /// 6 列 × 5 行共 30 款立体渐变色球，色相完整覆盖（前 6 款 + 暖金免费，其余丰富色阶 PRO）。
    static let all: [QRColorOrb] = [
        // Row 1: 极简黑灰 / 石墨 / 深靛 / 雾蓝（6 款免费）
        QRColorOrb(id: "obsidian",   canvasHex: 0x26292E, canvasSecondaryHex: 0x15171A, qrForegroundHex: 0x181B20, isPremium: false),
        QRColorOrb(id: "charcoal",   canvasHex: 0x3D434A, canvasSecondaryHex: 0x282D33, qrForegroundHex: 0x2A3036, isPremium: false),
        QRColorOrb(id: "slate",      canvasHex: 0x455A64, canvasSecondaryHex: 0x2E3F47, qrForegroundHex: 0x2B414B, isPremium: false),
        QRColorOrb(id: "indigoMist", canvasHex: 0x4B5C82, canvasSecondaryHex: 0x33405E, qrForegroundHex: 0x2E3E63, isPremium: false),
        QRColorOrb(id: "steelBlue",  canvasHex: 0x7E93A6, canvasSecondaryHex: 0x5E7285, qrForegroundHex: 0x354B5E, isPremium: false),
        QRColorOrb(id: "lavenderGray", canvasHex: 0x8F95AA, canvasSecondaryHex: 0x6E7489, qrForegroundHex: 0x42485E, isPremium: false),

        // Row 2: 玫瑰 / 绯红 / 珊瑚 / 焦糖 / 暖橘 / 摩卡
        QRColorOrb(id: "rosePink",   canvasHex: 0xC86B8E, canvasSecondaryHex: 0xA64B6D, qrForegroundHex: 0x8C2B50, isPremium: true),
        QRColorOrb(id: "crimson",    canvasHex: 0xC94747, canvasSecondaryHex: 0xA32C2C, qrForegroundHex: 0x912020, isPremium: true),
        QRColorOrb(id: "coralRed",   canvasHex: 0xDC4C52, canvasSecondaryHex: 0xB83238, qrForegroundHex: 0x9C2228, isPremium: true),
        QRColorOrb(id: "terracotta", canvasHex: 0xC85A34, canvasSecondaryHex: 0xA3401E, qrForegroundHex: 0x8C3414, isPremium: true),
        QRColorOrb(id: "sunsetOrange", canvasHex: 0xE16738, canvasSecondaryHex: 0xBD4B20, qrForegroundHex: 0x9E3912, isPremium: true),
        QRColorOrb(id: "caramel",    canvasHex: 0xB8774E, canvasSecondaryHex: 0x945934, qrForegroundHex: 0x7A4422, isPremium: true),

        // Row 3: 蜜桃 / 姜黄 / 琥珀金（Telegram 经典免费款！）/ 焦棕 / 橄榄金
        QRColorOrb(id: "peach",      canvasHex: 0xDB8E5E, canvasSecondaryHex: 0xB56A3C, qrForegroundHex: 0x8F4D22, isPremium: true),
        QRColorOrb(id: "ochre",      canvasHex: 0xCC8A3A, canvasSecondaryHex: 0xA86B20, qrForegroundHex: 0x8A520E, isPremium: true),
        QRColorOrb(id: "honey",      canvasHex: 0xCE9334, canvasSecondaryHex: 0xAB7218, qrForegroundHex: 0x8C5808, isPremium: true),
        QRColorOrb(id: "amberGold",  canvasHex: 0xC68816, canvasSecondaryHex: 0xA86E08, qrForegroundHex: 0x8F5A06, isPremium: false),
        QRColorOrb(id: "bronze",     canvasHex: 0x9F7B30, canvasSecondaryHex: 0x7E5E1C, qrForegroundHex: 0x6E5010, isPremium: true),
        QRColorOrb(id: "oliveGold",  canvasHex: 0x9F9440, canvasSecondaryHex: 0x7D7326, qrForegroundHex: 0x615815, isPremium: true),

        // Row 4: 柠檬金 / 苔藓 / 抹茶 / 森林 / 青柠 / 翡翠
        QRColorOrb(id: "mustard",    canvasHex: 0xC8AE3E, canvasSecondaryHex: 0xA68D22, qrForegroundHex: 0x78630B, isPremium: true),
        QRColorOrb(id: "moss",       canvasHex: 0xA4983E, canvasSecondaryHex: 0x827724, qrForegroundHex: 0x635912, isPremium: true),
        QRColorOrb(id: "avocado",    canvasHex: 0x7EAB50, canvasSecondaryHex: 0x5D8A32, qrForegroundHex: 0x3D6318, isPremium: true),
        QRColorOrb(id: "matcha",     canvasHex: 0x5EA352, canvasSecondaryHex: 0x3F8234, qrForegroundHex: 0x265E1E, isPremium: true),
        QRColorOrb(id: "forest",     canvasHex: 0x4E9958, canvasSecondaryHex: 0x317A3B, qrForegroundHex: 0x1D5C27, isPremium: true),
        QRColorOrb(id: "emerald",    canvasHex: 0x48B67A, canvasSecondaryHex: 0x2B945B, qrForegroundHex: 0x15693B, isPremium: true),

        // Row 5: 薄荷青 / 松石 / 天蓝 / 钴蓝 / 薰衣草紫 / 莓果紫
        QRColorOrb(id: "mintTeal",   canvasHex: 0x3CB09E, canvasSecondaryHex: 0x228C7C, qrForegroundHex: 0x116357, isPremium: true),
        QRColorOrb(id: "turquoise",  canvasHex: 0x28A1B4, canvasSecondaryHex: 0x147E90, qrForegroundHex: 0x0C5A69, isPremium: true),
        QRColorOrb(id: "oceanBlue",  canvasHex: 0x288CE0, canvasSecondaryHex: 0x156BB8, qrForegroundHex: 0x12528C, isPremium: false),
        QRColorOrb(id: "royalBlue",  canvasHex: 0x4C6EF5, canvasSecondaryHex: 0x3250C9, qrForegroundHex: 0x223B9E, isPremium: true),
        QRColorOrb(id: "lavender",   canvasHex: 0x7048E8, canvasSecondaryHex: 0x5230B8, qrForegroundHex: 0x45249C, isPremium: true),
        QRColorOrb(id: "berryPurple",canvasHex: 0xAE3EC9, canvasSecondaryHex: 0x86239E, qrForegroundHex: 0x6B1580, isPremium: true)
    ]

    /// 套用到样式：只改整体配色风格（全屏背景 + 二维码前景 + 码眼 + 中心品牌色），保留用户选好的表情和码点形状。
    func applying(to style: QRCodeStyle) -> QRCodeStyle {
        var next = style
        next.templateID = nil
        next.wallpaperID = nil
        next.ambientCanvasHex = canvasHex
        next.foregroundHex = qrForegroundHex
        next.backgroundHex = 0xFFFFFF
        next.eyeHex = qrForegroundHex
        next.eyeBallHex = qrForegroundHex
        next.logoTileHex = qrForegroundHex
        return next
    }
}

/// Telegram 风格分类表情库（支持背景多选最多 4 个 + 中心徽章单选）。
enum QREmojiCategory: String, CaseIterable, Identifiable {
    case smileys
    case animals
    case nature
    case party
    case symbols

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .smileys: return "face.smiling"
        case .animals: return "pawprint.fill"
        case .nature: return "leaf.fill"
        case .party: return "sparkles"
        case .symbols: return "heart.fill"
        }
    }

    var emojis: [String] {
        switch self {
        case .smileys:
            return ["😄", "😗", "😀", "🥰", "😍", "🤩", "😎", "🥳", "🥹", "😊", "😉", "😋", "🤗", "😜", "😇", "🤠"]
        case .animals:
            return ["🐱", "🐶", "🦊", "🐼", "🐨", "🦁", "🐸", "🦄", "🐳", "🦋", "🐝", "🐥", "🐙", "🦖", "🦩", "🐇"]
        case .nature:
            return ["🌸", "🌺", "🌻", "🌿", "🍀", "🌴", "🌊", "🌈", "☀️", "🌙", "⭐️", "❄️", "🍁", "🌵", "🍄", "🪐"]
        case .party:
            return ["✨", "🔥", "🎉", "🎁", "🎈", "🚀", "💎", "🎵", "🎮", "☕️", "🥐", "🍰", "🍓", "🍑", "🍕", "🏆"]
        case .symbols:
            return ["❤️", "🧡", "💛", "💚", "💙", "💜", "💖", "⚡️", "🔮", "🫧", "👑", "🎯", "📍", "📶", "💬", "📸"]
        }
    }
}
