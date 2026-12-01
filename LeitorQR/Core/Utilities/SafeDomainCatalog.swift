import Foundation

/// 内置的已知安全域名库。
///
/// 为什么是内置而不是联网拉名单：
/// - App 的定位是**完全离线**——不上传扫到的链接，也不为了核对一条链接去请求服务器；
/// - 名单只影响「要不要提示风险」，不是放行白名单：命中也只是不显示风险卡，不改变任何行为；
/// - 名单随版本更新，代价只是发版，不需要后端。
///
/// 收录标准：域名本身由该品牌直接运营、普通用户经常扫到、且不会作为短链或跳转中转。
/// 银行 / 政务类只收主域，避免收录支行或地方站点后把仿冒域推断错。
enum SafeDomainCatalog {

    /// 精确命中，或作为其中任一域名后缀（含各级子域）命中。
    static let trusted: [String] = [
        // 搜索 / 内容
        "google.com", "google.pt", "google.com.br", "google.co.uk", "google.es",
        "google.fr", "google.de", "google.it", "google.co.jp", "google.ca",
        "google.com.au", "gmail.com", "youtube.com", "youtu.be", "android.com",
        "wikipedia.org", "wikimedia.org", "wiktionary.org",
        // 社交
        "facebook.com", "fb.com", "instagram.com", "whatsapp.com", "messenger.com",
        "threads.net", "x.com", "twitter.com", "linkedin.com", "pinterest.com",
        "reddit.com", "tumblr.com", "discord.com", "discord.gg", "telegram.org",
        "twitch.tv", "snapchat.com",
        // 平台 / 开发
        "apple.com", "icloud.com", "me.com", "apple.co",
        "microsoft.com", "microsoftonline.com", "live.com", "office.com",
        "office365.com", "outlook.com", "msn.com", "bing.com", "xbox.com",
        "github.com", "githubusercontent.com", "gitlab.com", "bitbucket.org",
        "stackoverflow.com", "stackexchange.com", "mozilla.org", "firefox.com",
        "cloudflare.com", "adobe.com", "openai.com", "anthropic.com", "claude.ai",
        "notion.so", "figma.com", "canva.com", "dropbox.com", "box.com",
        "zoom.us", "slack.com", "wordpress.com", "medium.com", "quora.com",
        // 电商 / 出行
        "amazon.com", "amazon.co.uk", "amazon.de", "amazon.es", "amazon.fr",
        "amazon.it", "amazon.com.br", "ebay.com", "ebay.co.uk", "aliexpress.com",
        "alibaba.com", "booking.com", "airbnb.com", "uber.com", "waze.com",
        "imdb.com", "yelp.com", "tripadvisor.com", "ikea.com",
        // 影音 / 支付
        "netflix.com", "spotify.com", "tiktok.com", "deezer.com", "vimeo.com",
        "soundcloud.com", "paypal.com", "paypal.me", "paypal.pt", "paypal.com.br",
        "stripe.com",
        // 新闻
        "bbc.com", "bbc.co.uk", "cnn.com", "nytimes.com", "theguardian.com",
        "reuters.com", "forbes.com", "bloomberg.com", "nationalgeographic.com",
        // 葡萄牙（App 的主要市场）
        "sapo.pt", "publico.pt", "expresso.pt", "jn.pt", "dn.pt", "rtp.pt",
        "sic.pt", "iol.pt", "ctt.pt", "worten.pt", "fnac.pt", "continente.pt",
        "pingo-doce.pt", "minipreco.pt", "leroymerlin.pt", "olx.pt",
        "idealista.pt", "imovirtual.pt", "millenniumbcp.pt", "novobanco.pt",
        "activobank.pt", "santander.pt", "seg-social.pt", "gov.pt",
        "ulisboa.pt", "up.pt", "unl.pt", "uc.pt",
        // 巴西
        "globo.com", "uol.com.br", "terra.com.br", "ig.com.br", "estadao.com.br",
        "valor.com.br", "mercadolivre.com.br", "americanas.com.br",
        "magazineluiza.com.br", "casasbahia.com.br", "shopee.com.br",
        "nubank.com.br", "itau.com.br", "bradesco.com.br", "bb.com.br",
        "santander.com.br", "caixa.gov.br", "gov.br", "correios.com.br",
        "ifood.com.br", "picpay.com.br", "stone.com.br",
    ]

    /// 共享托管域：品牌名出现在这里的子域（`google.blogspot.com`）是正常的，
    /// 不能当成仿冒。它们本身**不是**完整信任域——`algum-ataque.blogspot.com` 仍会照常核对。
    static let sharedHosting: Set<String> = [
        "github.io", "gitlab.io", "netlify.app", "vercel.app", "pages.dev",
        "web.app", "firebaseapp.com", "blogspot.com", "wordpress.com",
        "wixsite.com", "medium.com", "notion.site", "canva.site", "tumblr.com",
        "myshopify.com", "herokuapp.com", "glitch.me", "surge.sh",
        "azurewebsites.net", "cloudfront.net", "amazonaws.com",
        "readthedocs.io", "gitbook.io", "weebly.com", "jimdofree.com",
    ]

    private static let trustedSet = Set(trusted)

    /// `example.com` 信任 `shop.example.com`，但不信任 `notexample.com`。
    static func isTrusted(_ host: String) -> Bool {
        var remainder = normalize(host)
        guard !remainder.isEmpty else { return false }
        while true {
            if trustedSet.contains(remainder) { return true }
            guard let dot = remainder.firstIndex(of: ".") else { return false }
            remainder = String(remainder[remainder.index(after: dot)...])
        }
    }

    static func isSharedHosting(_ host: String) -> Bool {
        let normalized = normalize(host)
        guard !normalized.isEmpty else { return false }
        return sharedHosting.contains(normalized)
    }

    private static func normalize(_ host: String) -> String {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while value.hasSuffix(".") { value.removeLast() }
        return value
    }
}
