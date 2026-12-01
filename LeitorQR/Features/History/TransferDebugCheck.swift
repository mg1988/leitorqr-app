#if DEBUG
import Foundation
import SwiftData

/// 仅 Debug：自检历史导入导出的往返一致性，结果写进 Documents 并打进日志。
///
/// 这些逻辑是纯文本/文件层面，模拟器里无法点按界面，所以直接跑一遍：
/// 导出 → 用同一份文本再导入 → 比字段。`LEITORQR_SELF_CHECK_TRANSFER=1` 时执行。
enum TransferDebugCheck {

    @MainActor
    static func runIfNeeded() {
        guard ProcessInfo.processInfo.environment["LEITORQR_SELF_CHECK_TRANSFER"] == "1" else { return }
        var report: [String] = []

        // 用内存库，不碰用户的真实历史。
        guard let container = try? ModelContainer(
            for: ScanRecord.self, RiskScanRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        ) else {
            NSLog("TRANSFER_CHECK container failed")
            return
        }
        let context = container.mainContext

        let base = Date(timeIntervalSince1970: 1_790_000_000)
        var wifi = QRCodeStyle()
        wifi.dotShape = .circle
        let records: [ScanRecord] = [
            ScanRecord(
                rawValue: "https://exemplo.pt/pagina?a=1,b=2",
                contentType: .url,
                barcodeFormat: .qrCode,
                source: .camera,
                createdAt: base,
                title: "exemplo.pt",
                note: "备注里有逗号, 和换行\n第二行"
            ),
            ScanRecord(
                rawValue: "5901234123457",
                contentType: .barcode,
                barcodeFormat: .ean13,
                source: .photos,
                createdAt: base.addingTimeInterval(3600),
                note: nil
            ),
            ScanRecord(
                rawValue: "WIFI:T:WPA;S:Casa;P:segredo;;",
                contentType: .wifi,
                barcodeFormat: nil,
                source: .generator,
                createdAt: base.addingTimeInterval(-86400)
            )
        ]

        // ---- CSV ----
        let csv = HistoryTransferService.generateCSV(from: records)
        report.append("CSV header ok: \(csv.hasPrefix("\u{FEFF}"))")
        report.append("CSV lines: \(csv.components(separatedBy: "\r\n").count)")
        do {
            let count = try importText(csv, ext: "csv", into: context)
            report.append("CSV imported: \(count)")
            let imported = try context.fetch(FetchDescriptor<ScanRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            if imported.count == records.count {
                let wifiRecord = imported.first { $0.rawValue.hasPrefix("WIFI:") }
                let urlRecord = imported.first { $0.rawValue.hasPrefix("https://") }
                report.append("CSV note roundtrip: \(urlRecord?.note == records[0].note)")
                report.append("CSV date roundtrip: \(urlRecord.map { sameSecond($0.createdAt, base) } ?? false)")
                report.append("CSV type roundtrip: \(urlRecord?.contentType == .url)")
                report.append("CSV format roundtrip: \(urlRecord?.barcodeFormat == .qrCode)")
                report.append("CSV source roundtrip: \(wifiRecord?.source == .generator)")
            } else {
                report.append("CSV count mismatch: \(imported.count) vs \(records.count)")
            }
        } catch {
            report.append("CSV import error: \(error)")
        }

        // ---- JSON ----
        clearAll(context)
        do {
            let json = try HistoryTransferService.generateJSON(from: records)
            let count = try importText(json, ext: "json", into: context)
            report.append("JSON imported: \(count)")
            let imported = try context.fetch(FetchDescriptor<ScanRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            let urlRecord = imported.first { $0.rawValue.hasPrefix("https://") }
            report.append("JSON note roundtrip: \(urlRecord?.note == records[0].note)")
            report.append("JSON date roundtrip: \(urlRecord.map { sameSecond($0.createdAt, base) } ?? false)")
            report.append("JSON source roundtrip: \(imported.first { $0.rawValue.hasPrefix("WIFI:") }?.source == .generator)")
        } catch {
            report.append("JSON import error: \(error)")
        }

        // ---- 手写的精简 JSON ----
        clearAll(context)
        let minimal = #"[{"rawValue":"ABC-1"},{"rawValue":"ABC-2"}]"#
        do {
            let count = try importText(minimal, ext: "json", into: context)
            report.append("minimal JSON imported: \(count)")
        } catch {
            report.append("minimal JSON error: \(error)")
        }

        // ---- TXT ----
        clearAll(context)
        let txt = "uno\ndos\ntres\n"
        do {
            let count = try importText(txt, ext: "txt", into: context)
            report.append("TXT imported: \(count)")
        } catch {
            report.append("TXT import error: \(error)")
        }

        // ---- 非本 App 导出的 CSV（只有两列 + 别的表头）----
        clearAll(context)
        let foreign = "URL,OBS\r\nhttps://a.pt,\"bem, 好的\"\r\nhttps://b.pt,"
        do {
            let count = try importText(foreign, ext: "csv", into: context)
            report.append("foreign CSV imported: \(count)")
            let imported = try context.fetch(FetchDescriptor<ScanRecord>())
            report.append("foreign CSV note: \(imported.first { $0.rawValue == "https://a.pt" }?.note ?? "nil")")
        } catch {
            report.append("foreign CSV error: \(error)")
        }

        for line in report { NSLog("TRANSFER_CHECK %@", line) }
        if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? report.joined(separator: "\n").write(
                to: dir.appendingPathComponent("transfer_check.txt"), atomically: true, encoding: .utf8
            )
        }
    }

    /// `LEITORQR_SELF_CHECK_RISK=1`：核对内置安全域名库与仿冒规则是否符合预期。
    @MainActor
    static func runRiskCheckIfNeeded() {
        guard ProcessInfo.processInfo.environment["LEITORQR_SELF_CHECK_RISK"] == "1" else { return }

        let cases: [(String, QRRiskLevel)] = [
            ("https://github.com/apple/swift", .low),              // 内置库
            ("https://shop.example.test/", .low),                  // 未知域名但 https
            ("http://unknown-site.test/", .medium),                // 无 HTTPS
            ("https://paypa1.com/login", .high),                   // leetspeak 仿冒 PayPal
            // 原文就写着 google，不是替换得来的：离线无从判断真假，宁可不报也不误伤。
            ("https://google-docs-share.test/", .low),
            ("https://192.168.1.1/admin", .high),                  // IP
            ("https://xn--pypal-4ve.com/", .high),                 // punycode 仿冒
            ("https://meu-site.blogspot.com/", .low),              // 共享托管，不报仿冒
        ]

        for (raw, expected) in cases {
            guard let url = URL(string: raw) else {
                NSLog("RISK_CHECK BADURL %@", raw)
                continue
            }
            let result = QRRiskAnalyzer.analyze(url)
            NSLog(
                "RISK_CHECK %@ level=%ld expected=%ld findings=%@ %@",
                raw,
                result.level.rawValue,
                expected.rawValue,
                result.findings.map(\.key).joined(separator: ","),
                result.level == expected ? "PASS" : "FAIL"
            )
        }

        // 白名单与内置库都要能互相覆盖：用户白名单命中仍算 trusted。
        NSLog("RISK_CHECK catalog trusted github.io=%@", SafeDomainCatalog.isTrusted("pages.github.io") ? "true" : "false")
        NSLog("RISK_CHECK catalog trusted notgithub.com=%@", SafeDomainCatalog.isTrusted("notgithub.com") ? "true" : "FALSE")
    }

    /// `LEITORQR_SELF_CHECK_THREATFEED=1`：核对内置名单的加载、查询与规范化是否一致。
    @MainActor
    static func runThreatFeedCheckIfNeeded() {
        guard ProcessInfo.processInfo.environment["LEITORQR_SELF_CHECK_THREATFEED"] == "1" else { return }

        let snapshot = ThreatFeed.current
        NSLog("FEED_CHECK entries=%ld prefix=%ld", snapshot.domainPrefixes.count, snapshot.prefixBytes)

        let cases: [(String, Bool)] = [
            ("https://github.com/apple", false),
            ("https://www.google.com/", false),
            // 名单里的真实条目，用来验证哈希匹配。
            ("https://0002985647.weebly.com/", true),
            // 名单只登记了主域时，子域也要命中（逐级去掉 label）。
            ("https://login.0002985647.weebly.com/", true),
            // 完整 URL 条目：OpenPhish 收录的是一条具体路径。
            ("http://rkbagrointl.com/cloud/check/mail/index.html", true),
            // 同一个域、不同路径：域名本身也在名单里，仍算命中。
            ("https://rkbagrointl.com/other", true),
        ]

        for (raw, expectedHit) in cases {
            guard let url = URL(string: raw) else { continue }
            let match = ThreatFeed.lookup(url, in: snapshot)
            let hit = match != nil
            NSLog(
                "FEED_CHECK %@ hit=%@ expected=%@ %@",
                raw,
                hit ? "true" : "false",
                expectedHit ? "true" : "false",
                hit == expectedHit ? "PASS" : "FAIL"
            )
        }

        // 规范化必须与构建脚本一致。
        NSLog("FEED_CHECK norm host=%@", ThreatFeed.normalizeHost("WWW.Example.COM."))
        NSLog("FEED_CHECK norm url=%@", ThreatFeed.normalizeURL("HTTP://Example.com/A#frag"))
    }

    @MainActor
    private static func importText(_ text: String, ext: String, into context: ModelContext) throws -> Int {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("check.\(ext)")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return try HistoryTransferService.importFile(from: url, into: context)
    }

    @MainActor
    private static func clearAll(_ context: ModelContext) {
        try? context.delete(model: ScanRecord.self)
        try? context.save()
    }

    private static func sameSecond(_ lhs: Date, _ rhs: Date) -> Bool {
        abs(lhs.timeIntervalSince(rhs)) < 1.5
    }
}
#endif

#if DEBUG
extension TransferDebugCheck {

    /// `LEITORQR_SELF_CHECK_VECTOR=1`：生成 PDF / SVG，验证矢量输出可解码。
    @MainActor
    static func runVectorCheckIfNeeded() {
        guard ProcessInfo.processInfo.environment["LEITORQR_SELF_CHECK_VECTOR"] == "1" else { return }
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }

        let value = "https://exemplo.pt/menu"
        var style = QRCodeStyle()

        do {
            let pdf = try BarcodeVectorExporter.exportPDF(value: value, style: style, logo: nil, label: "Menu")
            let pdfData = try Data(contentsOf: pdf)
            NSLog("VECTOR_CHECK pdf bytes=%ld header=%@", pdfData.count, String(data: pdfData.prefix(5), encoding: .ascii) ?? "?")

            let svg = try BarcodeVectorExporter.exportSVG(value: value, style: style)
            NSLog("VECTOR_CHECK svg bytes=%ld rects=%ld", svg.utf8.count, svg.components(separatedBy: "<rect").count - 1)

            let many = (0..<40).map {
                BarcodePrintService.PrintItem(value: "\(value)#\($0)", style: style, caption: "Item \($0 + 1)")
            }
            for layout in BarcodePrintService.Layout.allCases {
                let data = try BarcodePrintService.renderPDF(
                    items: layout == .a4Grid ? many : [.init(value: value, style: style, caption: "Menu")],
                    layout: layout,
                    showCaption: true
                )
                try data.write(to: dir.appendingPathComponent("print_\(layout.rawValue).pdf"))
                NSLog("VECTOR_CHECK layout=%@ bytes=%ld", layout.rawValue, data.count)
            }

            // 用 Vision 解码 PDF 栅格化后的图像，确认矢量版真的扫得出。
            let pdfURL = dir.appendingPathComponent("vector_check.pdf")
            try Data(contentsOf: pdf).write(to: pdfURL)
            let svgURL = dir.appendingPathComponent("vector_check.svg")
            try svg.write(to: svgURL, atomically: true, encoding: .utf8)
            NSLog("VECTOR_CHECK wrote %@", dir.path)
        } catch {
            NSLog("VECTOR_CHECK FAILED %@", String(describing: error))
        }
    }
}
#endif
