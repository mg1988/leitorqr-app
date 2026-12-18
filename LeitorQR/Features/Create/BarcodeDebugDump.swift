#if DEBUG
import Foundation
import UIKit

/// 仅 Debug：把 7 种码制各渲染一张 PNG 到 Documents，供命令行用 Vision 解码验收。
///
/// 为什么不直接截屏解码：屏截会把 460px 宽的条码非整数倍放大到 990px，
/// 模块边界被拉伸后解码器可能认不出——那是**显示缩放**的问题，不是生成逻辑的问题。
/// 拿原始位图来判"生成的码对不对"，跟"在屏幕上好不好看"分开验。
enum BarcodeDebugDump {

    /// `LEITORQR_DUMP_BARCODES=1` 时执行一次。
    @MainActor
    static func runIfNeeded() {
        let env = ProcessInfo.processInfo.environment
        let dumpAll = env["LEITORQR_DUMP_BARCODES"] == "1"
        let dumpWifi = env["LEITORQR_DUMP_WIFI"] == "1"
        guard dumpAll || dumpWifi else { return }

        let samples: [(BarcodeKind, String)] = [
            (.qr, "https://exemplo.pt"),
            (.aztec, "https://exemplo.pt"),
            (.pdf417, "LEITOR-QR-PDF417-2026"),
            (.code128, "ABC-123456"),
            // 带完整校验位的 EAN-13，顺带走一遍"校验位校验"分支。
            (.ean13, "5901234123457"),
            // 不带校验位，走自动补位分支。
            (.ean8, "9638507"),
            (.code39, "ABC-123")
        ]

        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        for (kind, value) in samples {
            guard let image = try? BarcodeImageGenerator.render(value: value, kind: kind),
                  let data = image.pngData() else {
                continue
            }
            try? data.write(to: dir.appendingPathComponent("\(kind.rawValue).png"))
        }

        dumpLengthMatrix(into: dir)
        guard dumpAll else { return }
        dumpStyled(into: dir)
        dumpTemplates(into: dir)
        dumpNewStudioStyles(into: dir)
        dumpStyleMatrix(into: dir)
        dumpContentPayloads(into: dir)
        dumpScenarioTour(into: dir)
        NSLog("BARCODE_DUMP %@", dir.path)
    }

    /// 巡场场景验收：把 `scripts/scenario_tour.sh` 里 24 个场景的真实 payload
    /// 各自渲染成成品码，逐张交给命令行解码。覆盖用户验收时看到的每一个场景。
    @MainActor
    private static func dumpScenarioTour(into dir: URL) {
        func write(_ value: String?, _ name: String, kind: BarcodeKind = .qr) {
            guard let value,
                  let image = try? BarcodeImageGenerator.render(value: value, kind: kind),
                  let data = image.pngData() else { return }
            try? data.write(to: dir.appendingPathComponent(name))
        }

        func payload(for type: CreateType, _ p: String, _ s: String = "", _ t: String = "",
                     _ q: String = "", password: String = "", security: WiFiSecurity = .wpa,
                     hidden: Bool = false) -> String? {
            var draft = CreateDraft(primary: p, secondary: s, tertiary: t, quaternary: q)
            draft.password = password
            draft.wifiSecurity = security
            draft.wifiHidden = hidden
            return try? type.payload(from: draft)
        }

        // 内容型（走 CreateType.payload，和表单点「生成」同一条路径）
        write(payload(for: .website, "https://leitorqr.app"), "tour_website.png")
        write(payload(for: .text, "扫码试试 ✨ 你好，世界"), "tour_text.png")
        write(payload(for: .email, "genweimi@gmail.com"), "tour_email.png")
        write(payload(for: .sms, "+5511999990000", "Chegando já!"), "tour_sms.png")
        write(payload(for: .phone, "+5511999990000"), "tour_phone.png")
        write(payload(for: .wifi, "Cafe Central", "cafe2026"), "tour_wifi_wpa.png")
        write(payload(for: .wifi, "Redação Leitor", security: .none), "tour_wifi_open.png")
        write(payload(for: .wifi, "Oculta", "segredo", hidden: true), "tour_wifi_hidden.png")
        write(payload(for: .contact, "易牧", "+55 11 99999-0000", "genweimi@gmail.com"), "tour_contact.png")
        write(payload(for: .location, "-23.5505", "-46.6333"), "tour_location.png")
        write(payload(for: .instagram, "leitor.qr"), "tour_instagram.png")
        write(payload(for: .tiktok, "leitor.qr"), "tour_tiktok.png")
        write(payload(for: .youtube, "LeitorQR"), "tour_youtube.png")
        write(payload(for: .facebook, "leitor.qr"), "tour_facebook.png")
        write(payload(for: .x, "leitorqr"), "tour_x.png")
        write(payload(for: .linkedin, "leitor-qr"), "tour_linkedin.png")
        write(payload(for: .telegram, "leitor.qr"), "tour_telegram.png")
        write(payload(for: .threads, "leitor.qr"), "tour_threads.png")
        write(payload(for: .xiaohongshu, "leitorqr"), "tour_xiaohongshu.png")
        write(payload(for: .whatsapp, "5511999990000"), "tour_whatsapp.png")
        // 长文本（之前坏过的场景）
        write(payload(for: .text, String(repeating: "Leitor QR 葡萄牙语测试 ", count: 30)), "tour_text_long.png")
        // 条码类
        write("5901234123457", "tour_ean13.png", kind: .ean13)
        write("96385074", "tour_ean8.png", kind: .ean8)
        write("ABC-123456", "tour_code128.png", kind: .code128)
        write("ABC-123", "tour_code39.png", kind: .code39)
    }

    /// 内容型 payload 验收：Wi-Fi / 通讯录 / 位置 / 短信 / 电话 / 邮件 / 社交 / 长文本。
    ///
    /// 前面的矩阵全是 `https://exemplo.pt` 这种短 URL，而用户日常真正会生成的
    /// 是 `WIFI:T:…`、`BEGIN:VCARD`、`geo:…` 这类内容码：它们更长、字符集更杂
    /// （分号、转义、CJK、emoji），容量一上去矩阵就变密，同样可能扫不出来。
    /// 这里直接调 `CreateType.payload(from:)`——和用户表单里点「生成」走的是同一条编码路径。
    @MainActor
    private static func dumpContentPayloads(into dir: URL) {
        func write(_ value: String?, as name: String) {
            guard let value, let image = try? BarcodeImageGenerator.render(value: value, kind: .qr),
                  let data = image.pngData() else { return }
            try? data.write(to: dir.appendingPathComponent(name))
        }

        func payload(for type: CreateType, _ p: String, _ s: String = "", _ t: String = "",
                     _ q: String = "", password: String = "", security: WiFiSecurity = .wpa,
                     hidden: Bool = false) -> String? {
            var draft = CreateDraft(primary: p, secondary: s, tertiary: t, quaternary: q)
            draft.password = password
            draft.wifiSecurity = security
            draft.wifiHidden = hidden
            return try? type.payload(from: draft)
        }

        write(payload(for: .wifi, "Café Central", "café2026"), as: "content_wifi.png")
        write(payload(for: .wifi, "Casa", password: "senha", security: .wpa), as: "content_wifi_wpa2.png")
        write(payload(for: .wifi, "Guest", security: .none), as: "content_wifi_open.png")
        write(payload(for: .wifi, "Oculta", password: "segredo", hidden: true), as: "content_wifi_hidden.png")
        write(payload(for: .contact, "易牧", "+55 11 99999-0000", "genweimi@gmail.com", "Leitor QR"),
              as: "content_contact.png")
        write(payload(for: .contact, "José da Silva, Neto", "+55 11 98888-7777"),
              as: "content_contact_escaped.png")
        write(payload(for: .location, "-23.5505", "-46.6333"), as: "content_location.png")
        write(payload(for: .sms, "+5511999990000", "Chegando já!"), as: "content_sms.png")
        write(payload(for: .sms, "+5511999990000"), as: "content_sms_no_body.png")
        write(payload(for: .phone, "+5511999990000"), as: "content_phone.png")
        write(payload(for: .email, "genweimi@gmail.com"), as: "content_email.png")
        write(payload(for: .instagram, "leitor.qr"), as: "content_instagram.png")
        write(payload(for: .text, "扫码试试 ✨ 你好，世界"), as: "content_text_emoji.png")
        write(payload(for: .text, String(repeating: "Leitor QR — 葡萄牙语测试 ", count: 40)),
              as: "content_text_long.png")
        // 长文本 × 中心品牌徽章：文本类型自带橙色品牌徽章（见 CreateType.brandHex），
        // 码一密起来，徽章挖的洞 + 橙色块就可能把解码器搞瞎。对比同一负载的无徽章版。
        let longText = String(repeating: "Leitor QR 葡萄牙语测试 ", count: 30)
        var badgeStyle = QRCodeStyle()
        badgeStyle.logoSource = .brand
        badgeStyle.logoTileHex = 0xFF9500
        if let img = try? BarcodeImageGenerator.render(
            value: longText, kind: .qr, style: badgeStyle,
            logo: BrandMarkRenderer.logo(for: .text, side: 84, color: .black)
        ), let data = img.pngData() {
            try? data.write(to: dir.appendingPathComponent("content_long_with_badge.png"))
        }
        var plainStyle = QRCodeStyle()
        if let img = try? BarcodeImageGenerator.render(value: longText, kind: .qr, style: plainStyle),
           let data = img.pngData() {
            try? data.write(to: dir.appendingPathComponent("content_long_no_badge.png"))
        }
        // 密度阶梯：徽章对不同版本的影响。短码（v1-v3）带徽章能扫，
        // 长码不行——怀疑是居中的徽章吃掉了中心附近的 alignment pattern。
        for times in [5, 10, 15, 20, 30] {
            let text = String(repeating: "Leitor QR 葡萄牙语测试 ", count: times)
            var st = QRCodeStyle()
            st.logoSource = .brand
            st.logoTileHex = 0xFF9500
            if let img = try? BarcodeImageGenerator.render(
                value: text, kind: .qr, style: st,
                logo: BrandMarkRenderer.logo(for: .text, side: 84, color: .black)
            ), let data = img.pngData() {
                try? data.write(to: dir.appendingPathComponent("content_badge_v\(times).png"))
            }
        }
    }

    /// 全矩阵验收：9 种码点 × 8 种码眼，外加中心徽章、反色底、边框与圆角档位。
    ///
    /// 为什么单开一组：`new_dot_*` / `new_eye_*` 只覆盖了"新增"的那几个形状，
    /// 老的形状（square / rounded / circle / dots / bars / classy）和码眼×码点的交叉组合
    /// 从来没被机器判过——用户说"不同点的二维码扫不出来"，问题往往就出在某个形状组合上：
    /// 码点缩得太小、码点之间缝隙过大、定位角被切成断线，人眼看着没问题，解码器认不出。
    ///
    /// 文件命名 `matrix_dot_<码点>__eye_<码眼>.png`，用 `scripts/verify_barcodes.swift` 一次判完。
    @MainActor
    private static func dumpStyleMatrix(into dir: URL) {
        let value = "https://exemplo.pt"

        func write(_ image: UIImage?, as name: String) {
            guard let image, let data = image.pngData() else { return }
            try? data.write(to: dir.appendingPathComponent(name))
        }

        // 1. 单变量：每种码点（码眼保持默认），每种码眼（码点保持默认）。
        for shape in DotShape.allCases {
            var style = QRCodeStyle()
            style.dotShape = shape
            write(try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
                  as: "matrix_dot_\(shape.rawValue)__eye_default.png")
        }
        for eye in EyeShape.allCases {
            var style = QRCodeStyle()
            style.eyeShape = eye
            style.eyeBallShape = eye
            write(try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
                  as: "matrix_dot_default__eye_\(eye.rawValue).png")
        }

        // 2. 交叉组合：码点 × 码眼，9×8 = 72 张。最容易翻车的就是这里。
        for shape in DotShape.allCases {
            for eye in EyeShape.allCases {
                var style = QRCodeStyle()
                style.dotShape = shape
                style.eyeShape = eye
                style.eyeBallShape = eye
                write(try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
                      as: "matrix_dot_\(shape.rawValue)__eye_\(eye.rawValue).png")
            }
        }

        // 3. 中心徽章：形状 × 徽章轮廓（Emoji 与品牌图标各一套）。
        for badge in QRBadgeShape.allCases {
            var emojiStyle = QRCodeStyle()
            emojiStyle.logoSource = .emoji
            emojiStyle.centerEmoji = "✨"
            emojiStyle.badgeShape = badge
            write(try? BarcodeImageGenerator.render(value: value, kind: .qr, style: emojiStyle),
                  as: "matrix_badge_emoji__\(badge.rawValue).png")

            if let type = CreateType(rawValue: "instagram") {
                var brandStyle = QRCodeStyle()
                brandStyle.logoSource = .brand
                brandStyle.logoTileHex = type.brandHex
                brandStyle.badgeShape = badge
                let logo = BrandMarkRenderer.logo(for: type, side: 84, color: .black)
                write(try? BarcodeImageGenerator.render(
                    value: value, kind: .qr, style: brandStyle, logo: logo
                ), as: "matrix_badge_brand__\(badge.rawValue).png")
            }
        }

        // 4. 反色底：白码点压在深底上。这是用户能选出来的最危险的一种配色，
        //    很多解码器只认"深色码点 + 浅色底"。
        for hex in [UInt32(0x111418), 0x1B2A4A, 0x2A52F0] {
            var style = QRCodeStyle()
            style.foregroundHex = 0xFFFFFF
            style.backgroundHex = hex
            write(try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
                  as: String(format: "matrix_invert__%06X.png", hex))
        }

        // 5. 圆角 × 边框：Qewie 卡片的两种装饰档位。
        for corner in QRCardCornerStyle.allCases {
            for border in QRBorderStyle.allCases {
                var style = QRCodeStyle()
                style.cardCornerStyle = corner
                style.borderStyle = border
                write(try? BarcodeImageGenerator.render(
                    value: value, kind: .qr, style: style, includeOuterCanvas: true
                ), as: "matrix_card_\(corner.rawValue)__\(border.rawValue).png")
            }
        }
    }

    /// 验收所有新增 Qewie 码点/码眼、Telegram Emoji 中心徽章以及 9 款氛围壁纸海报的真实可扫性。
    @MainActor
    private static func dumpNewStudioStyles(into dir: URL) {
        let value = "https://exemplo.pt"

        // 2026-12-11：默认样式现在自带氛围表情背景，`hasAmbientPoster` 变 true，
        // 导出会走 composePoster。这条专盯「默认导出还能不能扫」。
        do {
            var style = QRCodeStyle()
            style.backgroundEmojis = QRColorOrb.defaultAmbientEmojis
            if let img = try? BarcodeImageGenerator.render(
                value: value, kind: .qr, style: style, includeOuterCanvas: true
            ), let data = img.pngData() {
                try? data.write(to: dir.appendingPathComponent("poster_default_emoji.png"))
            }
            if let img = try? BarcodeImageGenerator.render(
                value: value, kind: .qr, style: style, includeOuterCanvas: false
            ), let data = img.pngData() {
                try? data.write(to: dir.appendingPathComponent("poster_default_card_only.png"))
            }
        }

        // 复刻「真实创建流程」的导出：社交类型 → 品牌图标徽章 + 默认表情背景 + 海报画布。
        // 这是用户点保存 / 分享时真正拿到的那张图，必须单独验一遍。
        do {
            var style = QRCodeStyle()
            if let instagram = CreateType(rawValue: "instagram") {
                style.logoSource = .brand
                style.logoTileHex = instagram.brandHex
                let logo = BrandMarkRenderer.logo(for: instagram, side: 84, color: .black)
                style.backgroundEmojis = QRColorOrb.defaultAmbientEmojis
                let payload = "https://instagram.com/leitor.qr"
                if let img = try? BarcodeImageGenerator.render(
                    value: payload, kind: .qr, style: style, logo: logo, includeOuterCanvas: true
                ), let data = img.pngData() {
                    try? data.write(to: dir.appendingPathComponent("poster_real_export.png"))
                    // 分享面板会把 PNG 转成 JPEG，并按消息尺寸缩一遍——这条路也要验。
                    if let jpg = img.jpegData(compressionQuality: 0.7) {
                        try? jpg.write(to: dir.appendingPathComponent("poster_real_export.jpg"))
                    }
                    let small = img.scaledDown(to: 1200)
                    if let data = small.pngData() {
                        try? data.write(to: dir.appendingPathComponent("poster_real_export_small.png"))
                    }
                }
            }
        }

        for shape in [DotShape.fluid, .horizontalBars, .diamond] {
            var style = QRCodeStyle()
            style.dotShape = shape
            if let img = try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
               let data = img.pngData() {
                try? data.write(to: dir.appendingPathComponent("new_dot_\(shape.rawValue).png"))
            }
        }

        for eye in [EyeShape.cross, .diamond, .sparkle] {
            var style = QRCodeStyle()
            style.dotShape = .fluid
            style.eyeShape = eye
            style.eyeBallShape = eye
            if let img = try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
               let data = img.pngData() {
                try? data.write(to: dir.appendingPathComponent("new_eye_\(eye.rawValue).png"))
            }
        }

        var emojiBadge = QRCodeStyle()
        emojiBadge.dotShape = .fluid
        emojiBadge.logoSource = .emoji
        emojiBadge.centerEmoji = "🚀"
        emojiBadge.badgeShape = .circle
        if let img = try? BarcodeImageGenerator.render(value: value, kind: .qr, style: emojiBadge),
           let data = img.pngData() {
            try? data.write(to: dir.appendingPathComponent("new_emoji_badge.png"))
        }

        for theme in QRWallpaperTheme.all {
            var style = theme.applying(to: QRCodeStyle())
            style.logoSource = .emoji
            style.centerEmoji = theme.defaultCenterEmoji
            if let img = try? BarcodeImageGenerator.render(value: value, kind: .qr, style: style),
               let data = img.pngData() {
                let short = theme.id.replacingOccurrences(of: "-", with: "_")
                try? data.write(to: dir.appendingPathComponent("new_wallpaper_\(short).png"))
            }
        }
    }

    /// `LEITORQR_DUMP_WIFI=1`：按「内容长度 × 码点形状」铺一组 Wi-Fi 负载。
    ///
    /// Wi-Fi 的 payload（`WIFI:T:WPA;S:…;P:…;;`）天生就 30 字符起步，
    /// 正好落在自绘圆角码点解码不稳的区间里。这一组用来定位「多长开始扫不出、
    /// 换 square 能不能救回来」，而不是拿一个样本碰运气。
    @MainActor
    private static func dumpLengthMatrix(into dir: URL) {
        guard ProcessInfo.processInfo.environment["LEITORQR_DUMP_WIFI"] == "1" else { return }

        let payloads: [(String, String)] = [
            ("w27", "WIFI:T:WPA;S:Casa;P:senha;;"),
            ("w37", "WIFI:T:WPA;S:MinhaCasa;P:senha12345;;"),
            ("w45", "WIFI:T:WPA;S:Casa-do-Joao;P:senha1234567890;;"),
            ("w56", "WIFI:T:WPA;S:Rede-do-Escritorio;P:umaSenhaBemLonga2026;;"),
            ("w70", "WIFI:T:WPA;S:Rede-do-Escritorio-Principal;P:umaSenhaBemLonga2026;;"),
            ("w85", "WIFI:T:WPA2-EAP;S:Universidade-Faculdade-Engenharia;P:senhaSuperSecreta2026!;H:true;;"),
            ("url70", "https://exemplo.pt/pagina/muito/comprida?utm=abc&id=1234567890&ref=xyz")
        ]
        let shapes: [DotShape] = [.square, .rounded, .circle]

        for (name, value) in payloads {
            for shape in shapes {
                var style = QRCodeStyle()
                style.dotShape = shape
                do {
                    let image = try BarcodeImageGenerator.render(value: value, kind: .qr, style: style)
                    guard let data = image.pngData() else { continue }
                    try data.write(to: dir.appendingPathComponent("len_\(name)_\(shape.rawValue).png"))
                } catch {
                    NSLog("BARCODE_DUMP len_%@_%@ failed", name, shape.rawValue)
                }
            }
        }
    }

    /// 模板外围画了一圈装饰，必须用真解码器验一遍：装饰有没有吃掉定位角、
    /// 码区静区够不够、深色画布会不会让 Vision 找不到边界。
    @MainActor
    private static func dumpTemplates(into dir: URL) {
        for template in CodeTemplate.all {
            let id = template.id
            let short = id.replacingOccurrences(of: "-", with: "_")
            // 固定用与 qr.png 同量级的短内容做基线：这一组要验的是
            // 「模板装饰会不会破坏一个本来能扫的码」，变量只能留一个。
            // 长度的边界另由 dumpLengthMatrix 单独铺（27→85 字符 × 三种码点形状），
            // 两组分开跑才能分清「是装饰吃掉了码」还是「长内容本来就解不出」。
            let value = "https://exemplo.pt"
            let style = template.applying(to: QRCodeStyle())

            do {
                let image = try BarcodeImageGenerator.render(
                    value: value,
                    kind: .qr,
                    style: style
                )
                if let data = image.pngData() {
                    try data.write(to: dir.appendingPathComponent("template_\(short).png"))
                }
            } catch {
                NSLog("BARCODE_DUMP template_%@ failed: %@", short, String(describing: error))
            }

            // 同内容、同码制的黑白对照：确认这批基线码本身能扫。
            // 模板图检不出时先看对照——对照也挂了就说明问题不在装饰。
            do {
                let plain = try BarcodeImageGenerator.render(
                    value: value,
                    kind: .qr,
                    style: QRCodeStyle()
                )
                if let data = plain.pngData() {
                    try data.write(to: dir.appendingPathComponent("plain_\(short).png"))
                }
            } catch {
                NSLog("BARCODE_DUMP plain_%@ failed: %@", short, String(describing: error))
            }
        }
    }

    /// 样式化后的码还能不能扫？圆点会啃掉每个模块的边角、中心图标又挖掉一块，
    /// 这两件事都在消耗纠错冗余——必须用真解码器验一遍，不能靠肉眼觉得"看起来还行"。
    @MainActor
    private static func dumpStyled(into dir: URL) {
        var circleLogo = QRCodeStyle()
        circleLogo.dotShape = .circle
        circleLogo.logoSource = .brand
        circleLogo.foregroundHex = 0x1B2A4A

        var brandColor = QRCodeStyle()
        brandColor.dotShape = .rounded
        brandColor.foregroundHex = 0x246BCE
        brandColor.backgroundHex = 0xF7F3EA

        var tintedBars = QRCodeStyle()
        tintedBars.foregroundHex = 0x0E5C55
        tintedBars.backgroundHex = 0xEFF2F6

        let logo = BrandMarkRenderer.logo(for: .instagram, side: 84, color: circleLogo.foreground)

        var customLogoStyle = QRCodeStyle()
        customLogoStyle.dotShape = .circle
        customLogoStyle.logoSource = .custom

        let styled: [(String, BarcodeKind, String, QRCodeStyle, UIImage?)] = [
            ("qr_circle_logo", .qr, "https://exemplo.pt", circleLogo, logo),
            ("qr_custom_logo", .qr, "https://exemplo.pt", customLogoStyle, DebugLogoImage.make()),
            ("qr_brand_color", .qr, "https://exemplo.pt/estilo", brandColor, nil),
            ("aztec_tinted", .aztec, "https://exemplo.pt", brandColor, nil),
            ("pdf417_tinted", .pdf417, "LEITOR-QR-PDF417-2026", tintedBars, nil),
            ("code128_tinted", .code128, "ABC-123456", tintedBars, nil),
            ("ean13_tinted", .ean13, "5901234123457", tintedBars, nil)
        ]

        for (name, kind, value, style, mark) in styled {
            do {
                let image = try BarcodeImageGenerator.render(
                    value: value,
                    kind: kind,
                    style: style,
                    logo: mark
                )
                guard let data = image.pngData() else {
                    NSLog("BARCODE_DUMP %@ pngData nil", name)
                    continue
                }
                try data.write(to: dir.appendingPathComponent("\(name).png"))
            } catch {
                NSLog("BARCODE_DUMP %@ failed: %@", name, String(describing: error))
            }
        }
    }
}
#endif
