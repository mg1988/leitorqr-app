import Foundation
import OSLog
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

    /// 一条待写入快照的码。**纯值类型**：从 SwiftData 模型上取下来之后再进后台，
    /// 避免在非主线程访问 `@Model` 对象。
    struct Draft {
        let id: UUID
        let title: String
        let value: String
        let image: UIImage?
        let kind: String
        let isSensitive: Bool
    }

    /// 主线程调用：把置顶记录转成纯值。渲染与写文件交给 `write(_:)`。
    @MainActor
    static func drafts(from records: [ScanRecord]) -> [Draft] {
        records
            .filter(\.isPinned)
            .sorted { $0.pinOrder < $1.pinOrder }
            .prefix(maxCount)
            .map { record in
                Draft(
                    id: record.id,
                    title: record.trimmedNote ?? record.displayTitle,
                    value: record.rawValue,
                    image: record.regeneratedImage ?? fallbackImage(for: record),
                    kind: record.contentType.rawValue,
                    isSensitive: record.contentType == .wifi
                )
            }
    }

    /// 后台调用：压缩、编码、写进 App Group 容器，再通知组件刷新。
    /// 整个函数只碰 `Draft` 里的值类型，可以安全地在后台队列执行。
    private static let logger = Logger(subsystem: "com.leitorqr.app", category: "SharedCodeStore")

    nonisolated static func write(_ drafts: [Draft]) {
        guard let fileURL else {
            Self.logger.error("shared container unavailable (app group not granted)")
            return
        }
        let entries: [Entry] = drafts.enumerated().compactMap { index, draft in
            guard let image = draft.image else { return nil }
            // 按**像素**缩到 480：`scaledDown` 比较的是点（size），
            // 一张 scale=3、444pt 的图实际是 1332px，会被当成「已经够小」而原样返回，
            // 组件进程里渲染这么大的图容易失败。
            guard let data = Self.pngData(image, maxPixelSide: 480) else { return nil }
            return Entry(
                id: draft.id,
                title: draft.title,
                value: draft.value,
                imageData: data,
                kind: draft.kind,
                isSensitive: draft.isSensitive,
                order: index
            )
        }


        do {
            let data = try JSONEncoder().encode(entries)
            try data.write(to: fileURL, options: .atomic)
            WidgetCenter.shared.reloadTimelines(ofKind: "com.mg.localicard.widget.quickcode")
            WidgetCenter.shared.reloadTimelines(ofKind: "com.mg.localicard.widget.lockscreen")
            Self.logger.info("wrote \(entries.count, privacy: .public) codes")
        } catch {
            // 快照写失败不该影响主 App：小组件显示占位，功能照常。
            Self.logger.error("write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 把图缩到指定**像素**边长后编码成 PNG。
    nonisolated static func pngData(_ image: UIImage, maxPixelSide: CGFloat) -> Data? {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longest = max(pixelWidth, pixelHeight)
        guard longest > maxPixelSide else { return image.pngData() }

        let ratio = maxPixelSide / longest
        let target = CGSize(width: pixelWidth * ratio, height: pixelHeight * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.pngData()
    }

    /// 没有历史样式可重画时（比如扫来的条码），现场渲染一张默认样式的码。
    @MainActor
    private static func fallbackImage(for record: ScanRecord) -> UIImage? {
        guard let kind = record.barcodeFormat?.barcodeKind else { return nil }
        return try? BarcodeImageGenerator.render(value: record.rawValue, kind: kind)
    }
}
