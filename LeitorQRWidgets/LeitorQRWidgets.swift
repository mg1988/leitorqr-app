import AppIntents
import SwiftUI
import WidgetKit

// MARK: - 共享快照读取

/// 与主 App 的 `SharedCodeStore` 对应的只读结构。
///
/// Extension 是独立模块，不编译主 App 的源码，所以这里重复声明一份解析结构。
/// 两边字段必须保持一致——这也是把 `appGroupID` 写成常量的原因。
struct SharedCodeEntry: Codable, Identifiable {
    let id: UUID
    let title: String
    let value: String
    let imageData: Data
    let isSensitive: Bool
}

enum SharedCodes {
    /// 必须与主 App 及两个 entitlements 文件里的 group 一致。
    static let appGroupID = "group.com.mg.localicard"

    static func load() -> [SharedCodeEntry] {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupID
        ) else { return [] }
        let url = container.appendingPathComponent("shared_codes.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SharedCodeEntry].self, from: data)) ?? []
    }
}

// MARK: - 打开扫码页

/// 控制中心按钮与锁屏组件的共同动作：打开 App 的扫码页。
struct OpenScannerIntent: AppIntent {

    static let title: LocalizedStringResource = "intent.openScanner.title"
    static let description = IntentDescription("intent.openScanner.description")
    /// 扫码需要相机画面，必须把 App 拉到前台。
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        // Extension 是独立模块，拿不到主 App 里那个 `Notification.Name` 扩展，
        // 这里直接用相同的原始字符串——两边必须保持一致。
        NotificationCenter.default.post(
            name: Notification.Name("com.leitorqr.switchToScanTab"),
            object: nil
        )
        return .result()
    }
}

// MARK: - 控制中心

/// iOS 18+ 控制中心按钮。用户把它加到控制中心后，一按就进扫码页。
@available(iOS 18.0, *)
struct ScannerControl: ControlWidget {

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.mg.localicard.control.scan") {
            ControlWidgetButton(action: OpenScannerIntent()) {
                Label("control.scan.title", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("control.scan.displayName")
        .description("control.scan.description")
    }
}

// MARK: - 扫码入口组件（锁屏）

struct ScannerWidget: Widget {

    private let kind = "com.mg.localicard.widget.scan"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScannerTimeline()) { entry in
            ScannerWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("widget.scan.displayName")
        .description("widget.scan.description")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

struct ScannerTimelineEntry: TimelineEntry {
    let date: Date
}

/// 内容恒定，不需要刷新；给一个很长的重载策略即可。
struct ScannerTimeline: TimelineProvider {

    func placeholder(in context: Context) -> ScannerTimelineEntry {
        ScannerTimelineEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (ScannerTimelineEntry) -> Void) {
        completion(ScannerTimelineEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScannerTimelineEntry>) -> Void) {
        completion(Timeline(entries: [ScannerTimelineEntry(date: Date())], policy: .never))
    }
}

struct ScannerWidgetView: View {

    let entry: ScannerTimelineEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            // 锁屏圆形槽位空间小，只放图标。
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 20, weight: .medium))
            }
            .widgetURL(URL(string: "leitorqr://scan"))
        case .accessoryInline:
            Label("widget.scan.inline", systemImage: "qrcode.viewfinder")
                .widgetURL(URL(string: "leitorqr://scan"))
        default:
            HStack(spacing: 8) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 18, weight: .semibold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("widget.scan.title")
                        .font(.system(size: 13, weight: .semibold))
                    Text("widget.scan.subtitle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .widgetURL(URL(string: "leitorqr://scan"))
        }
    }
}

// MARK: - 快捷码组件（桌面）

/// 桌面组件：直接展示置顶的码，不用打开 App。
///
/// 只读 `SharedCodes.load()` 的结果——App Group 没配置时列表为空，
/// 组件退化成「去置顶一个码」的引导，不会报错。
struct QuickCodeWidget: Widget {

    private let kind = "com.mg.localicard.widget.quickcode"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickCodeTimeline()) { entry in
            QuickCodeWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("widget.quickcode.displayName")
        .description("widget.quickcode.description")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickCodeEntry: TimelineEntry {
    let date: Date
    let codes: [SharedCodeEntry]
}

struct QuickCodeTimeline: TimelineProvider {

    func placeholder(in context: Context) -> QuickCodeEntry {
        QuickCodeEntry(date: Date(), codes: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (QuickCodeEntry) -> Void) {
        completion(QuickCodeEntry(date: Date(), codes: SharedCodes.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickCodeEntry>) -> Void) {
        // 数据变了由主 App 触发重载；这里半小时兜底刷一次即可。
        let entry = QuickCodeEntry(date: Date(), codes: SharedCodes.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800))))
    }
}

struct QuickCodeWidgetView: View {

    let entry: QuickCodeEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.codes.isEmpty {
            emptyState
        } else if family == .systemMedium {
            HStack(spacing: 10) {
                ForEach(entry.codes.prefix(3)) { code in
                    codeCell(code)
                }
            }
        } else {
            codeCell(entry.codes[0])
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "pin")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
            Text("widget.quickcode.empty.title")
                .font(.system(size: 12, weight: .semibold))
            Text("widget.quickcode.empty.body")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(4)
        .widgetURL(URL(string: "leitorqr://history"))
    }

    private func codeCell(_ code: SharedCodeEntry) -> some View {
        VStack(spacing: 3) {
            if let image = UIImage(data: code.imageData) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            // Wi-Fi 密码之类的内容不直接印在桌面上，只给名字。
            Text(code.title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
        // 点击进详情：Wi-Fi 这类敏感码在这里看内容，而不是靠 HTTP 式的猜。
        .widgetURL(URL(string: "leitorqr://history"))
    }
}

// MARK: - 小组件注册

@main
struct LeitorQRWidgets: WidgetBundle {

    @WidgetBundleBuilder
    var body: some Widget {
        ScannerWidget()
        QuickCodeWidget()
        if #available(iOS 18.0, *) {
            ScannerControl()
        }
    }
}
