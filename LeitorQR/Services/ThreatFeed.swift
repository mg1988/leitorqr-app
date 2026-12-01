import CryptoKit
import Foundation
import OSLog

/// 内置风险名单：把公开的钓鱼 / 恶意站点名单转成 **6 字节 SHA-256 前缀**存进 App，本地比对。
///
/// 为什么不是「把链接发给服务器查」：
/// - 扫到的链接永远不出设备，和 App「完全离线」的定位一致；
/// - 名单本身（`Resources/ThreatFeed/*.bin`）由 `scripts/build_threat_feed.py`
///   在发版前下载并哈希好，运行时只是本地查表，没有网络依赖。
///
/// 前缀长度 6 字节：15 万条时随机误报约百万分之几，而误报的代价只是多一句「谨慎打开」，
/// 不会拦截任何操作。
enum ThreatFeed {

    struct Snapshot: Sendable {
        let generatedAt: Date?
        let prefixBytes: Int
        /// 升序排列的 UInt64（前缀按大端补齐到 8 字节），二分查找用。
        let domainPrefixes: [UInt64]
        let urlPrefixes: [UInt64]

        static let empty = Snapshot(generatedAt: nil, prefixBytes: 6, domainPrefixes: [], urlPrefixes: [])
    }

    enum Match: Equatable {
        case domain
        case url

        var isListed: Bool { true }
    }

    private static let logger = Logger(subsystem: "com.leitorqr.app", category: "ThreatFeed")

    // MARK: - 当前生效的名单

    /// 查询会被相机元数据队列（后台线程）调用，所以当前名单放在锁里而不是 `@MainActor` 属性上。
    /// 读写都是一次指针替换，开销可忽略。
    private static let currentLock = NSLock()
    private static var currentSnapshot: Snapshot = .empty

    static var current: Snapshot {
        currentLock.lock()
        defer { currentLock.unlock() }
        return currentSnapshot
    }

    static func setCurrent(_ snapshot: Snapshot) {
        currentLock.lock()
        currentSnapshot = snapshot
        currentLock.unlock()
    }

    /// 读取内置名单（status 页和启动时用）。
    static func builtIn() -> Snapshot? {
        load(from: Bundle.main.url(forResource: "ThreatFeed", withExtension: nil)
            ?? Bundle.main.bundleURL.appendingPathComponent("ThreatFeed"))
    }

    // MARK: - 规范化（必须与 scripts/build_threat_feed.py 完全一致）

    /// 名单里的主机名：小写、去掉结尾的点。
    static func normalizeHost(_ host: String) -> String {
        var value = host.lowercased()
        while value.hasSuffix(".") { value.removeLast() }
        return value
    }

    /// 名单里的链接：小写、http 统一成 https、去掉 #fragment。
    static func normalizeURL(_ raw: String) -> String {
        var value = raw
        if let hash = value.firstIndex(of: "#") {
            value = String(value[..<hash])
        }
        value = value.lowercased()
        if value.hasPrefix("http://") {
            value = "https://" + value.dropFirst("http://".count)
        }
        return value
    }

    static func prefix(_ value: String) -> UInt64 {
        let digest = SHA256.hash(data: Data(value.utf8))
        // 取前 6 字节按大端拼成 UInt64；读取端用同一个顺序。
        var result: UInt64 = 0
        for (index, byte) in digest.prefix(6).enumerated() {
            result |= UInt64(byte) << UInt64(8 * (5 - index))
        }
        return result
    }

    // MARK: - 查询

    /// 命中的话返回名单类型。浏览器里 `www.`、子域都按上一级逐层查：
    /// 名单常只登记主域，扫到的却是 `login.evil.com`。
    static func lookup(_ url: URL, in snapshot: Snapshot) -> Match? {
        guard !snapshot.domainPrefixes.isEmpty || !snapshot.urlPrefixes.isEmpty else { return nil }

        let normalizedURL = normalizeURL(url.absoluteString)
        if !snapshot.urlPrefixes.isEmpty,
           contains(prefix(normalizedURL), in: snapshot.urlPrefixes) {
            return .url
        }

        guard var host = url.host.map(normalizeHost), !host.isEmpty else { return nil }
        // 逐层去掉最左边的 label：a.b.evil.com → b.evil.com → evil.com。
        while true {
            if contains(prefix(host), in: snapshot.domainPrefixes) { return .domain }
            guard let dot = host.firstIndex(of: "."), dot < host.index(before: host.endIndex) else {
                break
            }
            host = String(host[host.index(after: dot)...])
        }
        return nil
    }

    private static func contains(_ needle: UInt64, in sorted: [UInt64]) -> Bool {
        var low = 0
        var high = sorted.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let value = sorted[mid]
            if value == needle { return true }
            if value < needle { low = mid + 1 } else { high = mid - 1 }
        }
        return false
    }

    // MARK: - 读取

    /// 从磁盘目录读一份名单（内置资源或用户目录里的更新版本）。
    static func load(from directory: URL) -> Snapshot? {
        let domainsURL = directory.appendingPathComponent("domains.bin")
        let urlsURL = directory.appendingPathComponent("urls.bin")
        guard let domainData = try? Data(contentsOf: domainsURL), domainData.count >= 6 else { return nil }

        let meta = readMeta(in: directory)
        let prefixBytes = meta?.prefixBytes ?? 6
        // 当前构建脚本固定 6 字节；换长度必须同步改 `prefix(_:)`。
        guard prefixBytes == 6 else {
            logger.error("unsupported prefix size \(prefixBytes, privacy: .public)")
            return nil
        }

        let urlData = (try? Data(contentsOf: urlsURL)) ?? Data()
        return Snapshot(
            generatedAt: meta?.generatedAt,
            prefixBytes: prefixBytes,
            domainPrefixes: parse(domainData),
            urlPrefixes: parse(urlData)
        )
    }

    private struct Meta: Decodable {
        let prefixBytes: Int
        let generatedAt: String?
        let domainEntries: Int?
        let urlEntries: Int?
    }

    private static func readMeta(in directory: URL) -> (prefixBytes: Int, generatedAt: Date?)? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("meta.json")),
              let meta = try? JSONDecoder().decode(Meta.self, from: data) else {
            return nil
        }
        let formatter = ISO8601DateFormatter()
        return (meta.prefixBytes, meta.generatedAt.flatMap { formatter.date(from: $0) })
    }

    private static func parse(_ data: Data) -> [UInt64] {
        guard data.count >= 6 else { return [] }
        var values: [UInt64] = []
        values.reserveCapacity(data.count / 6)
        var offset = 0
        while offset + 6 <= data.count {
            var value: UInt64 = 0
            for index in 0..<6 {
                value |= UInt64(data[offset + index]) << UInt64(8 * (5 - index))
            }
            values.append(value)
            offset += 6
        }
        return values.sorted()
    }
}
