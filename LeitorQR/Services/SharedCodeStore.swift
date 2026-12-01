import Foundation
import UIKit
import WidgetKit

/// 主 App 与小组件之间共享的「快捷码」快照。
///
/// 为什么不直接让小组件读 SwiftData：数据库文件在 App 自己的沙盒里，小组件
/// 访问不到；把整库搬进 App Group 容器又要处理迁移、并发写入、版本升级，
/// 为了给用户显示一张码，代价太大且容易丢数据。
///
/// 所以这里只写一份**只读的 JSON 快照**（几条最常用的码 + 渲染好的 PNG），
/// 主 App 在数据变化时刷新它，小组件只读不写。App Group 没配置时整层安静地降级，
/// 不影响主 App 的任何功能。
enum SharedCodeStore {

    /// 与 Support/*.entitlements 里声明的 group 保持一致。
    static let appGroupID = "group.com.mg.localicard"

    /// 小组件里最多展示几张码。再多小组件放不下，也会拖慢渲染。
    static let maxCount = 3

    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        /// 展示用的标题（备注优先，其次域名 / 类型名）。
        let title: String
        /// 具体内容，供无障碍朗读与「复制」使用。
        let value: String
        /// 渲染好的码图（PNG）。小组件里不再跑 Core Image，读出来直接用。
        let imageData: Data
        /// 码的类型（url / wifi / contact…）。组件要用它显示「Wi-Fi · 点击查看」。
        let kind: String
        /// Wi-Fi 码在小组件里默认隐藏内容——锁屏上不该显示密码。
        let isSensitive: Bool
        /// 置顶顺序，小组件按这个排布；轮换时也用它做稳定排序。
        let order: Int
    }

    // MARK: - 位置

    /// App Group 容器；没配置时才回落到 App 自己的目录（此时小组件读不到，但主 App 不会崩）。
    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    /// App Group 是否真的可用。设置页用它决定要不要显示「小组件」相关说明。
    static var isAvailable: Bool { containerURL != nil }

    private static var fileURL: URL? {
        (containerURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)?
            .appendingPathComponent("shared_codes.json")
    }

    // MARK: - 读

    static func load() -> [Entry] {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    // MARK: - 写

    /// 用当前置顶记录重建快照。主 App 在置顶 / 收藏 / 删除后调用。
    ///
    /// 渲染在后台进行：`BarcodeImageGenerator.render` 有几十毫秒开销，
    /// 不能让它在滚动或手势回调里同步跑。
    static func refresh(from records: [ScanRecord]) {
        guard let fileURL else { return }
        let picked = records
            .filter(\.isPinned)
            .sorted { $0.pinOrder < $1.pinOrder }
            .prefix(maxCount)

        let entries: [Entry] = picked.enumerated().compactMap { index, record in
            guard let image = record.regeneratedImage ?? fallbackImage(for: record) else { return nil }
            // 桌面大组件一屏放 4 张，每张约 120pt；480px 足够任何 @3x 屏。
            let scaled = image.scaledDown(to: 480)
            guard let data = scaled.pngData() else { return nil }
            return Entry(
                id: record.id,
                title: record.trimmedNote ?? record.displayTitle,
                value: record.rawValue,
                imageData: data,
                kind: record.contentType.rawValue,
                isSensitive: record.contentType == .wifi,
                order: index
            )
        }

        do {
            let data = try JSONEncoder().encode(entries)
            try data.write(to: fileURL, options: .atomic)
            // 快照变了才重载组件；这个调用很便宜，但没必要每次置顶都刷全部时间线。
            WidgetCenter.shared.reloadTimelines(ofKind: "com.mg.localicard.widget.quickcode")
        } catch {
            // 快照写失败不该影响主 App：小组件显示占位，功能照常。
        }
    }

    /// 没有历史样式可重画时（比如扫来的条码），现场渲染一张默认样式的码。
    private static func fallbackImage(for record: ScanRecord) -> UIImage? {
        guard let kind = record.barcodeFormat?.barcodeKind else { return nil }
        return try? BarcodeImageGenerator.render(value: record.rawValue, kind: kind)
    }
}
