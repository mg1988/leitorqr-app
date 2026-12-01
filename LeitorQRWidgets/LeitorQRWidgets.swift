import AppIntents
import SwiftUI
import WidgetKit

// MARK: - 打开扫码页

/// 控制中心按钮与锁屏组件的共同动作：打开 App 的扫码页。
///
/// 刻意不放在 Widget 里做「扫描」：相机只能在主 App 前台运行，
/// 小组件点一下能做的仅仅是**把用户送到扫码页**。这个 intent 只是给
/// `OpenIntent` / `ControlConfigurationIntent` 一个明确的落点。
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

// MARK: - 锁屏组件

/// 锁屏 / 桌面小组件：一个能按的扫码入口。
///
/// 不在这里显示名片码或 Wi-Fi 码——那需要 App Group 共享历史数据，
/// 而且把 Wi-Fi 密码画在锁屏上本身就是安全问题。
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
            // 锁屏圆形槽位空间小，只放图标 + 极短标签。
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

// MARK: - 小组件注册

@main
struct LeitorQRWidgets: WidgetBundle {

    @WidgetBundleBuilder
    var body: some Widget {
        ScannerWidget()
        if #available(iOS 18.0, *) {
            ScannerControl()
        }
    }
}
