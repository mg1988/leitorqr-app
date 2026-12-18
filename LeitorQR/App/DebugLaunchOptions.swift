import Foundation

#if DEBUG
/// 仅 Debug 构建生效：用环境变量指定启动页面，供 UI 验收与 App Store 截图自动化使用。
///
/// 用法：
///   SIMCTL_CHILD_LEITORQR_START_TAB=history xcrun simctl launch <device> com.leitorqr.app
///   SIMCTL_CHILD_LEITORQR_OVERLAY_SCREEN=paywall ...
enum DebugLaunchOptions {
    /// 任何截图/自动化参数出现时都跳过冷启动付费墙，
    /// 否则 `shot.sh --env LEITORQR_FAKE_CAMERA=1` 这类不带 --tab 的截图会拍到覆盖层。
    static var isAutomation: Bool {
        ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("LEITORQR_") }
    }

    static var startTab: String? {
        ProcessInfo.processInfo.environment["LEITORQR_START_TAB"]
    }

    /// `LEITORQR_LANGUAGE=<.lproj 代码>`（如 en、de、es-419、zh-Hant、ar） 启动时直接切换语言，供四语言截图验收。
    /// 环境变量用语言/地区码（与 .lproj 同名），这里映射到 AppLanguage 的 rawValue。
    static var language: AppLanguage? {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_LANGUAGE"] else { return nil }
        return AppLanguage(rawValue: raw) ?? AppLanguage.matching(lproj: raw)
    }

    static var overlayScreen: String? {
        ProcessInfo.processInfo.environment["LEITORQR_OVERLAY_SCREEN"]
    }

    /// `LEITORQR_FORCE_PREMIUM=1` 强制 PRO 态，用于验收付费功能页。
    static var forcePremium: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_FORCE_PREMIUM"] == "1"
    }

    /// `LEITORQR_WIFI_ALERT=restricted|failed` 结果页直接弹对应 Wi-Fi 提示，仅用于截图验收。
    static var wifiAlert: String? {
        ProcessInfo.processInfo.environment["LEITORQR_WIFI_ALERT"]
    }

    /// `LEITORQR_OPEN_CROWN=1` 启动后模拟点击页签右上角皇冠，
    /// 用于验收「未订阅进付费墙 / 已订阅进订阅管理」两条分支（simctl 无法点按）。
    static var openCrown: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_OPEN_CROWN"] == "1"
    }

    /// `LEITORQR_AUTO_OPEN=1` 强制开启网址自动打开，验收跳过结果页。
    static var autoOpen: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_AUTO_OPEN"] == "1"
    }

    /// `LEITORQR_AUTO_CONNECT_WIFI=1` 强制开启 Wi-Fi 自动连接。
    static var autoConnectWifi: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_AUTO_CONNECT_WIFI"] == "1"
    }

    /// `LEITORQR_WHITELIST=exemplo.pt,outro.com` 预置信任域名，验收风险卡降级为「已信任」。
    static var whitelistSeed: [String] {
        (ProcessInfo.processInfo.environment["LEITORQR_WHITELIST"] ?? "")
            .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// `LEITORQR_OPEN_LANGUAGE=1` 打开 App 内语言选择页。
    static var openLanguage: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_OPEN_LANGUAGE"] == "1"
    }

    /// `LEITORQR_LANGUAGE_QUERY=chi` 预填语言选择页的搜索词，用于截图验收筛选结果。
    static var languageSearchQuery: String {
        ProcessInfo.processInfo.environment["LEITORQR_LANGUAGE_QUERY"] ?? ""
    }

    /// 插入一条示例历史，仅用于截图与验收。
    /// `LEITORQR_SEED_PINNED=1` 把示例历史前两条置顶并收藏。
    static var seedPinned: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_SEED_PINNED"] == "1"
    }

    static var seedHistory: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_SEED_HISTORY"] == "1"
    }

    /// 示例历史的条数（默认 3）。填大值可以让列表铺满屏幕，
    /// 用来验收"内容从浮动底栏的玻璃下面滚过去"的折射效果。
    static var seedHistoryCount: Int {
        Int(ProcessInfo.processInfo.environment["LEITORQR_SEED_HISTORY_COUNT"] ?? "") ?? 3
    }

    /// 预填创建页内容并立即生成，便于截图验收。
    static var prefillGenerator: String? {
        ProcessInfo.processInfo.environment["LEITORQR_PREFILL_GENERATOR"]
    }

    /// `LEITORQR_CREATE_TYPE=wifi` 直接进对应类型的创建表单（跳过类型选择页）。
    static var createType: String? {
        ProcessInfo.processInfo.environment["LEITORQR_CREATE_TYPE"]
    }

    /// `LEITORQR_BARCODE_KIND=ean13` 预选码制，用来截图验收条形码预览。
    static var barcodeKind: String? {
        ProcessInfo.processInfo.environment["LEITORQR_BARCODE_KIND"]
    }

    /// `LEITORQR_CUSTOM_FORM=1` 直接打开悬浮按钮的自定义表单，用于截图验收。
    static var customForm: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_CUSTOM_FORM"] == "1"
    }

    /// `LEITORQR_PLAYBOOK_PROGRESS=0.4` 直接把创建页合集展开进度钉在某个值（不动画），用于稳定截图检查转场中间态。
    static var playbookProgress: Double? {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_PLAYBOOK_PROGRESS"] else { return nil }
        return Double(raw)
    }

    /// `LEITORQR_SLOWMO=1` 把创建页合集展开的弹簧放慢到 1.6s，用于逐帧检查转场。
    static var slowMotion: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_SLOWMO"] == "1"
    }

    /// `LEITORQR_PLAYBOOK=essentials|social` 启动后自动展开创建页的合集卡，供截图验收。
    static var playbook: String? {
        ProcessInfo.processInfo.environment["LEITORQR_PLAYBOOK"]
    }

    /// `LEITORQR_CREATE_SCROLL=bottom` 自动滚动到创建页底部，用于截图验收二维码与条形码网格。
    static var createScrollBottom: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_CREATE_SCROLL"] == "bottom"
    }

    /// `LEITORQR_LIVING_QR_WIREFRAME=1` 让创建页 Hero 动态二维码直接停在 3D 线框态，
    /// 用于截图验收点击溶解后的结果（simctl 无法点按）。
    static var livingQRWireframe: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_LIVING_QR_WIREFRAME"] == "1"
    }

    /// `LEITORQR_OPEN_PLATFORMS=1` 直接打开创建页「社交平台 → 更多」列表。
    static var openPlatforms: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_OPEN_PLATFORMS"] == "1"
    }

    /// `LEITORQR_PLATFORM_OPEN=github` 打开平台列表后立即选中该平台，
    /// 走真实的 `navigationDestination(item:)` 路径，用于验收「点行 → 进表单」这一段。
    static var platformAutoOpen: String? {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_PLATFORM_OPEN"],
              !raw.isEmpty else { return nil }
        return raw
    }

    /// `LEITORQR_PLATFORM_QUERY=git` 预填平台列表搜索词，用于验收搜索过滤。
    static var platformSearchQuery: String {
        ProcessInfo.processInfo.environment["LEITORQR_PLATFORM_QUERY"] ?? ""
    }

    /// `LEITORQR_STUDIO_FINISH=1` 进工作室后自动点一次「完成」，验收「保存 → 回创建首页」这条链路。
    static var studioFinish: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_STUDIO_FINISH"] == "1"
    }

    /// `LEITORQR_STYLE_SHEET=1` 创建表单出现后立刻弹出码样式面板，用于截图验收。
    static var styleSheet: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_STYLE_SHEET"] == "1"
    }

    /// `LEITORQR_EXPORT_DUMP=1` 进工作室后把「点完成/保存时真正交付的那张图」写进 Documents，
    /// 用于命令行解码验收导出链路（含导出自检的兜底分支）。
    static var exportDump: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_EXPORT_DUMP"] == "1"
    }

    /// `LEITORQR_CUSTOM_LOGO=1` 塞一张合成图片当"用户导入的图标"，
    /// 用来验收圆形裁剪与 aspect fill——自动化点不了系统选图器。
    static var customLogo: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_CUSTOM_LOGO"] == "1"
    }

    /// `LEITORQR_AUTOFOCUS=1` 进入表单就聚焦首个输入框，用来验收键盘收起按钮。
    static var autofocus: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_AUTOFOCUS"] == "1"
    }

    /// `LEITORQR_SEED_GENERATED=1` 往历史里写几条"自己做的码"（带备注），
    /// 用来验收缩略图、备注与详情页。
    static var seedGenerated: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_SEED_GENERATED"] == "1"
    }

    /// `LEITORQR_HISTORY_EMPTY=1` 强制保持历史为空，用于验收专属占位图。
    static var historyEmpty: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_EMPTY"] == "1"
    }

    /// `LEITORQR_HISTORY_SEARCH=wifi` 预填搜索关键词，用于验收搜索高亮与实时过滤。
    static var historySearch: String? {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_SEARCH"]
    }

    /// `LEITORQR_HISTORY_SORT=name` 预选排序方式 (newest, oldest, title, format)。
    static var historySort: String? {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_SORT"]
    }

    /// `LEITORQR_HISTORY_SOURCE=camera` 预选来源筛选 (all, camera, photos, generator)。
    static var historySource: String? {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_SOURCE"]
    }

    /// `LEITORQR_HISTORY_FILTER=wifi` 预选分类胶囊 (all, qr, barcode, website, wifi, hasNote)。
    static var historyFilter: String? {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_FILTER"]
    }

    /// `LEITORQR_HISTORY_SELECT=1` 让历史页启动即进入批量选择态，验收多选 UI。
    static var historySelectMode: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_SELECT"] == "1"
    }

    /// `LEITORQR_HISTORY_SELECT=1` 时预选的记录数（默认 2）。
    static var historySelectCount: Int {
        Int(ProcessInfo.processInfo.environment["LEITORQR_HISTORY_SELECT_COUNT"] ?? "") ?? 2
    }

    /// `LEITORQR_HISTORY_ADD=1` 自动弹出新增历史记录表单，用于验收新增与实时预览。
    static var historyAdd: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_ADD"] == "1"
    }

    /// `LEITORQR_FORCE_KEYBOARD_BAR=1` 假装键盘已弹出。
    /// 本机模拟器跑不了软键盘（没有 Simulator.app），拿它验收「Concluído」的排版。
    static var forceKeyboardBar: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_FORCE_KEYBOARD_BAR"] == "1"
    }

    /// `LEITORQR_OPEN_DETAIL=1` 历史页自动打开第一条详情，用来截图验收。
    static var openDetail: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_OPEN_DETAIL"] == "1"
    }

    /// `LEITORQR_AUTOSAVE_HISTORY=1` 进表单就执行一次"保存到历史"，
    /// 用来验证 生成 → 落库 → 历史列表 这条链路（自动化点不了按钮）。
    static var autosaveHistory: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_AUTOSAVE_HISTORY"] == "1"
    }

    /// 预置码样式，形如 `circle|true|1B2A4A|F7F3EA`（形状|图标|前景|背景）。
    static var stylePreset: String? {
        ProcessInfo.processInfo.environment["LEITORQR_STYLE_PRESET"]
    }

    /// `LEITORQR_TEMPLATE=holiday-pumpkin` 预选一套模板，用来截图验收模板装饰与历史还原。
    static var templateID: String? {
        ProcessInfo.processInfo.environment["LEITORQR_TEMPLATE"]
    }

    /// `LEITORQR_WALLPAPER=amber-pets` 预选 Telegram 氛围壁纸主题，用于截图验收。
    static var wallpaperID: String? {
        ProcessInfo.processInfo.environment["LEITORQR_WALLPAPER"]
    }

    /// `LEITORQR_STUDIO_SHEET=themes|emojiLogo|customize` 进入工作室后直接展开对应面板，用于截图验收。
    static var studioSheet: String? {
        ProcessInfo.processInfo.environment["LEITORQR_STUDIO_SHEET"]
    }

    /// 用静态画面冒充摄像头预览，模拟器没有摄像头时也能验收扫描页的玻璃控件。
    /// 只影响渲染分支，不触碰 AVFoundation。
    static var fakeCamera: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_FAKE_CAMERA"] == "1"
    }

    /// 启动后注入一次识别（值为二维码内容），用来验收成功动画、触感与写历史链路。
    /// 逗号分隔可注入多个码，验收一帧多码的选择列表。
    /// 模拟器没有摄像头，没有这个开关就只能靠真机验证。
    static var simulatedScan: String? {
        ProcessInfo.processInfo.environment["LEITORQR_SIMULATE_SCAN"]
    }

    /// `LEITORQR_SIMULATE_SCAN_DELAY=8` 把注入推后（秒，默认 1.2）。
    /// 用来复现「启动之后再开关连续扫描、然后才扫码」的真实时序：
    /// 注入若发生在 onAppear 立刻，就永远测不到「开关是在运行中才被打开的」这条路。
    static var simulatedScanDelay: Double {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_SIMULATE_SCAN_DELAY"],
              let value = Double(raw), value >= 0 else { return 1.2 }
        return value
    }

    /// `LEITORQR_BATCH_MODE=1` 打开 / `=0` 关闭「连续扫描」开关，验收批次浮条与批次页。
    ///
    /// 用三态而不是 Bool：这个开关是 `@AppStorage`，会跨启动留存。
    /// `LEITORQR_OPEN_BATCH_REVIEW=1` 拍完批次页后再拍扫码结果页时，
    /// 上一轮留下的 `true` 会让模拟扫码直接并进批次、结果页永远不弹（踩过）。
    static var batchMode: Bool? {
        switch ProcessInfo.processInfo.environment["LEITORQR_BATCH_MODE"] {
        case "1": return true
        case "0": return false
        default: return nil
        }
    }

    /// `LEITORQR_BATCH_MODE_DELAY=6` 在页面出现 6 秒后**从 App 内部**打开连续扫描，
    /// 复现「先扫了一会儿、中途才去开开关」的时序。
    ///
    /// 为什么要这个而不是从外面 `defaults write`：跨进程写 cfprefsd 不会热同步进来，
    /// 运行中的进程读到的还是旧值（试过，界面都不变），根本测不到这条路。
    static var batchModeDelay: Double? {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_BATCH_MODE_DELAY"],
              let value = Double(raw), value >= 0 else { return nil }
        return value
    }

    /// `LEITORQR_OPEN_BATCH_REVIEW=1` 用几条示例直接打开批次页，验收清单与底部操作。
    static var openBatchReview: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_OPEN_BATCH_REVIEW"] == "1"
    }

    /// `LEITORQR_OPEN_BATCH_DETAIL=1` 打开批次页时直接展开第一行详情。
    static var openBatchDetail: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_OPEN_BATCH_DETAIL"] == "1"
    }

    /// `LEITORQR_BATCH_REVIEW_AFTER_SCAN=1` 注入扫描后自动打开批次页，
    /// 验收「真实扫描 → 合并 → 清点」的完整链路（而不是用示例数据）。
    static var batchReviewAfterScan: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_BATCH_REVIEW_AFTER_SCAN"] == "1"
    }

    /// `LEITORQR_HISTORY_MENU=1` 启动即展开历史页右上角菜单，验收新加的导入 / 导出入口。
    static var openHistoryMenu: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_HISTORY_MENU"] == "1"
    }

    /// `LEITORQR_SIMULATE_FORMAT=ean13` 注入识别时用的码制（默认 qrCode）。
    /// 出商店图要展示"能读商品条码"时，光有 13 位数字不够，格式标记也得对。
    static var simulatedFormat: BarcodeFormat {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_SIMULATE_FORMAT"] else {
            return .qrCode
        }
        return BarcodeFormat(rawValue: raw) ?? .qrCode
    }

    /// 注入用的码制：显式指定优先，否则按内容猜。
    /// 真实相机由 AVFoundation 给出码制；注入如果一律用 QR，
    /// 13 位数字会被当成文本，验收结果和真机不一致。
    static func inferFormat(for payload: String) -> BarcodeFormat {
        if let raw = ProcessInfo.processInfo.environment["LEITORQR_SIMULATE_FORMAT"] {
            return BarcodeFormat(rawValue: raw) ?? .qrCode
        }
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count == 13, trimmed.allSatisfy(\.isNumber) { return .ean13 }
        if trimmed.count == 8, trimmed.allSatisfy(\.isNumber) { return .ean8 }
        // 其余（网址、Wi-Fi、文本）真实场景里都来自二维码。
        return .qrCode
    }

    /// `LEITORQR_SHORTCUT_WIFI=1`：启动时等同于执行了快捷指令「扫码连 Wi-Fi」，
    /// 不用去快捷指令 App 里找，直接在 Xcode 里验收这个模式（可配合 `LEITORQR_SIMULATE_SCAN=WIFI:...`）。
    static var shortcutWiFi: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_SHORTCUT_WIFI"] == "1"
    }

    /// 把成功态定格多久（毫秒）。真机上这个态只有 0.45 秒，截图根本抓不住；
    /// 给个几千毫秒就能把"命中瞬间"稳定截下来做验收。
    static var successHoldMilliseconds: UInt64? {
        ProcessInfo.processInfo.environment["LEITORQR_SUCCESS_HOLD"].flatMap(UInt64.init)
    }

    /// 强制渲染扫描页（即使设备判定为无摄像头）。需与 `fakeCamera` 同时使用。
    static var forceScannerUI: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_FORCE_SCANNER_UI"] == "1"
    }

    /// 覆盖结果页示例链接，方便用可达的网址验收内置浏览器。
    static var resultURL: String? {
        ProcessInfo.processInfo.environment["LEITORQR_RESULT_URL"]
    }

    /// 结果页负载从文件读。vCard / iCalendar / EPC 付款码都是多行文本，
    /// 塞进环境变量既难转义又会被 shell 吃掉换行，走文件最省事。
    static var resultPayloadFile: String? {
        ProcessInfo.processInfo.environment["LEITORQR_RESULT_FILE"]
    }

    /// `contact` / `event`：直接拉起系统的新建联系人 / 新建日程界面。
    /// simctl 点不了按钮，没有这个开关就无法验收这两个系统编辑器的接入。
    static var autoCompose: String? {
        ProcessInfo.processInfo.environment["LEITORQR_AUTO_COMPOSE"]
    }

    /// 结果页要展示的负载：文件优先，其次 `RESULT_URL`，最后默认示例链接。
    static var resultPayload: String {
        if let path = resultPayloadFile,
           let text = try? String(contentsOfFile: path, encoding: .utf8),
           !text.isEmpty {
            return text
        }
        return resultURL ?? "https://exemplo.pt/menu"
    }

    /// 模拟器没有闪光灯，强制显示手电筒按钮，用来验收「相册 + 手电筒」双钮排版。
    /// 取值 `1` 显示（关闭态），`on` 显示且为开启态。
    static var fakeTorch: Bool {
        ["1", "on"].contains(ProcessInfo.processInfo.environment["LEITORQR_FAKE_TORCH"] ?? "")
    }

    /// 假手电筒是否以开启态启动，用于验收染色玻璃。
    static var fakeTorchStartsOn: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_FAKE_TORCH"] == "on"
    }

    /// `LEITORQR_FORCE_TRIAL=0` 或 `1` 模拟「后台配了 / 没配 7 天试用」，仅用于截图验收。
    /// 不设时完全以 StoreKit 返回的 offer 为准（商品没加载 → 不显示试用）。
    static var forceTrial: Bool? {
        guard let raw = ProcessInfo.processInfo.environment["LEITORQR_FORCE_TRIAL"] else { return nil }
        return raw == "1"
    }

    /// `LEITORQR_SHEET_LARGE=1` 结果 sheet 直接以全高打开，供商店图使用。
    static var sheetLarge: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_SHEET_LARGE"] == "1"
    }

    /// `LEITORQR_ONBOARDING_PAGE=2` 引导直接从第几页开始（0 扫码 / 1 生成 / 2 隐私），
    /// 用于截商店图时免去点按翻页（simctl 点不了）。
    static var onboardingPage: Int? {
        ProcessInfo.processInfo.environment["LEITORQR_ONBOARDING_PAGE"].flatMap(Int.init)
    }

    /// `LEITORQR_HIDE_PRICE=1` 截图时隐藏价格。
    /// simctl 跑不起来 StoreKit，价格只能走兜底常量（"US$4.99"），与葡萄牙区真实标价不一致；
    /// 商店图里出现错误价格属于误导，所以出图时干脆不显示。
    static var hidePrice: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_HIDE_PRICE"] == "1"
    }

    /// `LEITORQR_PAYWALL_REASON=scan|limit|feature|onboarding` 指定 DEBUG 付费墙的情境文案，用于截图验收。
    static var paywallReason: String? {
        ProcessInfo.processInfo.environment["LEITORQR_PAYWALL_REASON"]?.lowercased()
    }

    /// `LEITORQR_ONBOARDING=1` 强制显示首次启动引导（不管之前是否看过）。
    static var forceOnboarding: Bool {
        ProcessInfo.processInfo.environment["LEITORQR_ONBOARDING"] == "1"
    }

}
#endif
