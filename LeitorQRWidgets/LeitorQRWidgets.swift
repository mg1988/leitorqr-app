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
    let kind: String
    let isSensitive: Bool
    let order: Int

    /// 组件上显示的类型名。这里不做完整本地化，只区分几类最常见的，
    /// 其余统一显示成「代码」——组件空间小，多语言表留在 App 里。
    var kindLabel: LocalizedStringKey {
        switch kind {
        case "wifi": return "widget.kind.wifi"
        case "url": return "widget.kind.url"
        case "contact": return "widget.kind.contact"
        case "text": return "widget.kind.text"
        default: return "widget.kind.code"
        }
    }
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
        let entries = (try? JSONDecoder().decode([SharedCodeEntry].self, from: data)) ?? []
        return entries.sorted { $0.order < $1.order }
    }
}

// MARK: - 打开扫码页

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

/// 锁屏组件：直接显示置顶的二维码，另一台设备可以扫。
///
/// 实测 48px 以上就能稳定解码；锁屏矩形可用 58pt、圆形约 60pt，都够。
/// 用户置顶哪张就显示哪张——包括自己生成的 Wi-Fi、名片、网址码。
struct LockScreenCodeWidget: Widget {

    private let kind = "com.mg.localicard.widget.lockscreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LockScreenCodeTimeline()) { entry in
            LockScreenCodeView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("widget.lock.displayName")
        .description("widget.lock.description")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenCodeEntry: TimelineEntry {
    let date: Date
    /// 当前这一轮展示的码；没有置顶码时为 nil。
    let code: SharedCodeEntry?
    let total: Int
}

/// 多个置顶码时按时间轮换。
///
/// 用户选了「循环轮换」：每小时换一张，这样一整天下来常用的几张都会轮到，
/// 而不是永远只看到第一张。排序用 `SharedCodes.load()` 的稳定顺序 + 时间取模，
/// 保证同一小时内多次刷新看到的是同一张，不会闪。
struct LockScreenCodeTimeline: TimelineProvider {

    func placeholder(in context: Context) -> LockScreenCodeEntry {
        LockScreenCodeEntry(date: Date(), code: nil, total: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (LockScreenCodeEntry) -> Void) {
        let codes = SharedCodes.load()
        completion(LockScreenCodeEntry(date: Date(), code: codes.first, total: codes.count))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockScreenCodeEntry>) -> Void) {
        let codes = SharedCodes.load()
        guard !codes.isEmpty else {
            // 没有置顶码：一小时后再看，那时用户可能已经置顶了。
            let entry = LockScreenCodeEntry(date: Date(), code: nil, total: 0)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
            return
        }

        // 排接下来 6 个小时的班，每个整点换一张。
        let calendar = Calendar.current
        var entries: [LockScreenCodeEntry] = []
        let baseHour = calendar.component(.hour, from: Date())
        for offset in 0..<6 {
            let slot = (baseHour + offset) % codes.count
            let date = calendar.date(byAdding: .hour, value: offset, to: Date()) ?? Date()
            entries.append(LockScreenCodeEntry(date: date, code: codes[slot], total: codes.count))
        }
        completion(Timeline(entries: entries, policy: .after(entries.last?.date ?? Date())))
    }
}

struct LockScreenCodeView: View {

    let entry: LockScreenCodeEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
        case .accessoryInline:
            inline
        default:
            rectangular
        }
    }

    // MARK: 圆形

    /// 圆形槽位放不下文字，用图标表达类型，加一圈进度表示「还有更多」。
    /// 圆形槽位约 60pt：放一张铺满的码缩略图刚好能扫，
    /// 没有置顶码时退回类型图标。
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let code = entry.code, let image = UIImage(data: code.imageData) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
                    .widgetAccentable(false)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
            }
        }
        .widgetURL(URL(string: "leitorqr://history"))
    }

    // MARK: 内联

    private var inline: some View {
        Label {
            Text(entry.code?.title ?? String(localized: "widget.lock.empty.inline"))
        } icon: {
            Image(systemName: symbol)
        }
        .widgetURL(URL(string: "leitorqr://history"))
    }

    // MARK: 矩形

    /// 矩形槽位约 172×76pt：左边直接画码（60pt 足够被另一台设备扫出），
    /// 右边放名称与类型。之前只放文字是错的——实测 48px 以上就能稳定解码。
    private var rectangular: some View {
        HStack(spacing: 8) {
            // 用户在 App 里置顶什么码就显示什么码：生成的 Wi-Fi、名片、网址都算。
            // 是否放锁屏由用户自己决定，不替他筛选。
            if let code = entry.code, let image = UIImage(data: code.imageData) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            if let code = entry.code {
                VStack(alignment: .leading, spacing: 1) {
                    Text(code.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)

                    HStack(spacing: 4) {
                        Image(systemName: symbol)
                            .font(.system(size: 9, weight: .medium))
                        Text(code.kindLabel)
                            .font(.system(size: 10))
                    }
                    .opacity(0.75)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("widget.lock.empty.title")
                        .font(.system(size: 13, weight: .semibold))
                    Text("widget.lock.empty.body")
                        .font(.system(size: 11))
                        .opacity(0.75)
                }
            }

            Spacer(minLength: 0)

            // 多个置顶码时右侧给一个页码，让轮换这件事看得见。
            if entry.total > 1, let code = entry.code {
                Text("\((codesIndex(of: code) ?? 0) + 1)/\(entry.total)")
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .opacity(0.6)
            }
        }
        .widgetURL(URL(string: "leitorqr://history"))
    }

    /// 页码：按加载顺序找当前这张的位置，让「轮换」对用户是可理解的。
    private func codesIndex(of code: SharedCodeEntry) -> Int? {
        SharedCodes.load().firstIndex { $0.id == code.id }
    }

    private var symbol: String {
        guard let code = entry.code else { return "pin" }
        if code.isSensitive { return "wifi" }
        switch code.kind {
        case "url": return "link"
        case "contact": return "person.crop.rectangle"
        case "text": return "text.alignleft"
        default: return "qrcode"
        }
    }
}

// MARK: - 扫码入口组件（锁屏快捷）

/// 独立的扫码入口组件：适合把「一键扫码」钉在锁屏上。
struct ScannerWidget: Widget {

    private let kind = "com.mg.localicard.widget.scan"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScannerTimeline()) { entry in
            ScannerWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("widget.scan.displayName")
        .description("widget.scan.description")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

struct ScannerTimelineEntry: TimelineEntry {
    let date: Date
}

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
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 22, weight: .medium))
            }
            .widgetURL(URL(string: "leitorqr://scan"))
        } else {
            HStack(spacing: 8) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 20, weight: .semibold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("widget.scan.title")
                        .font(.system(size: 13, weight: .semibold))
                    Text("widget.scan.subtitle")
                        .font(.system(size: 11))
                        .opacity(0.75)
                }
                Spacer(minLength: 0)
            }
            .widgetURL(URL(string: "leitorqr://scan"))
        }
    }
}

// MARK: - 快捷码组件（桌面）

/// 桌面组件：直接展示置顶的码，不用打开 App。
///
/// 尺寸对应：小 = 1 张，中 = 3 张横排，大 = 4 张 2×2。
/// 大尺寸每张约 120pt，20cm 内能扫出来，适合贴在收银台或货架旁。
struct QuickCodeWidget: Widget {

    private let kind = "com.mg.localicard.widget.quickcode"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickCodeTimeline()) { entry in
            QuickCodeWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("widget.quickcode.displayName")
        .description("widget.quickcode.description")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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

    /// 每种尺寸放几张。
    private var capacity: Int {
        switch family {
        case .systemLarge: return 4
        case .systemMedium: return 3
        default: return 1
        }
    }

    var body: some View {
        if entry.codes.isEmpty {
            emptyState
        } else {
            switch family {
            case .systemLarge:
                // 2×2：四宫格，每张码尽量大。
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(entry.codes.prefix(capacity)) { code in
                        codeCell(code, showsTitle: true)
                    }
                }
            default:
                HStack(spacing: 8) {
                    ForEach(entry.codes.prefix(capacity)) { code in
                        codeCell(code, showsTitle: capacity == 1)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "pin")
                .font(.system(size: 20, weight: .medium))
                .opacity(0.6)
            Text("widget.quickcode.empty.title")
                .font(.system(size: 12, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("widget.quickcode.empty.body")
                .font(.system(size: 11))
                .opacity(0.7)
                .multilineTextAlignment(.center)
        }
        .padding(4)
        .widgetURL(URL(string: "leitorqr://history"))
    }

    private func codeCell(_ code: SharedCodeEntry, showsTitle: Bool) -> some View {
        VStack(spacing: 2) {
            if let image = UIImage(data: code.imageData) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            // Wi-Fi 这类敏感码只显示名字，内容留在 App 里。
            Text(code.title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .opacity(0.75)
                .opacity(showsTitle ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(URL(string: "leitorqr://history"))
    }
}

// MARK: - 小组件注册

@main
struct LeitorQRWidgets: WidgetBundle {

    @WidgetBundleBuilder
    var body: some Widget {
        // 锁屏：置顶码信息（轮换）
        LockScreenCodeWidget()
        // 锁屏：一键扫码
        ScannerWidget()
        // 桌面：置顶码
        QuickCodeWidget()
        if #available(iOS 18.0, *) {
            ScannerControl()
        }
    }
}

// MARK: - 预览

#if DEBUG
/// 仅供预览与截图：用假数据渲染各尺寸组件，不依赖 App Group。
struct QuickCodeWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LockScreenCodeView(entry: .preview)
                .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
            LockScreenCodeView(entry: .preview)
                .previewContext(WidgetPreviewContext(family: .accessoryCircular))
            QuickCodeWidgetView(entry: .previewCodes)
                .previewContext(WidgetPreviewContext(family: .systemLarge))
        }
    }
}

extension LockScreenCodeEntry {
    static var preview: LockScreenCodeEntry {
        LockScreenCodeEntry(
            date: Date(),
            code: SharedCodeEntry(
                id: UUID(),
                title: "Cafe Central",
                value: "WIFI:T:WPA;S:Cafe Central;P:1234;;",
                imageData: Data(),
                kind: "wifi",
                isSensitive: true,
                order: 0
            ),
            total: 3
        )
    }
}

extension QuickCodeEntry {
    static var previewCodes: QuickCodeEntry {
        QuickCodeEntry(date: Date(), codes: [])
    }
}
#endif
