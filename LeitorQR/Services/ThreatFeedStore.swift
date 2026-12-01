import Foundation
import Observation
import OSLog

/// 内置风险名单的持有者：启动时从 App 包里读一次，全程本地。
///
/// 名单由 `scripts/build_threat_feed.py` 在发版前生成，
/// 只包含文件名、哈希前缀和生成时间——没有网络请求，也不要任何权限。
@MainActor
@Observable
final class ThreatFeedStore {

    /// 全 App 共用一份：启动时加载，结果页/设置页按需读取。
    static let shared = ThreatFeedStore()

    private(set) var snapshot: ThreatFeed.Snapshot = .empty

    private var didStart = false

    private static let logger = Logger(subsystem: "com.leitorqr.app", category: "ThreatFeedStore")

    private init() {}

    var entryCount: Int { snapshot.domainPrefixes.count + snapshot.urlPrefixes.count }

    /// 名单的生成时间，也就是这次发版打包时下载数据的时间。
    var generatedAt: Date? { snapshot.generatedAt }

    /// 冷启动加载内置名单。只读一次；失败时保持空名单，规则核对照常工作。
    func start() {
        guard !didStart else { return }
        didStart = true

        let snapshot = ThreatFeed.builtIn() ?? .empty
        self.snapshot = snapshot
        ThreatFeed.setCurrent(snapshot)
        Self.logger.info("loaded built-in threat feed: \(snapshot.domainPrefixes.count, privacy: .public) domains")
    }
}
