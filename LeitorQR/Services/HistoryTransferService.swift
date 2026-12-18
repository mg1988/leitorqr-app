import Foundation
import OSLog
import SwiftData
import UIKit

/// 历史记录的导入与导出服务（支持 CSV、JSON、TXT）。
enum HistoryTransferService {

    enum ExportFormat: String, CaseIterable, Identifiable {
        case csv = "CSV (Excel)"
        case json = "JSON"
        case txt = "TXT"

        var id: String { rawValue }

        var fileExtension: String {
            switch self {
            case .csv: return "csv"
            case .json: return "json"
            case .txt: return "txt"
            }
        }
    }

    /// JSON 备份里的一条记录。导入与导出共用这一个结构，
    /// 否则两边字段名一改对不上，导入会静默丢掉全部记录。
    ///
    /// `id` / `contentType` 等都声明成可选：导出永远带全字段，
    /// 但用户手写的精简 JSON 往往只有 `rawValue`，不兼容会让整份文件decode 失败。
    struct ExportItem: Codable {
        let id: UUID?
        let rawValue: String
        let contentType: String?
        let barcodeFormat: String?
        let source: String?
        let createdAt: String?
        let title: String?
        let note: String?

        init(
            id: UUID?,
            rawValue: String,
            contentType: String,
            barcodeFormat: String?,
            source: String,
            createdAt: String,
            title: String?,
            note: String?
        ) {
            self.id = id
            self.rawValue = rawValue
            self.contentType = contentType
            self.barcodeFormat = barcodeFormat
            self.source = source
            self.createdAt = createdAt
            self.title = title
            self.note = note
        }
    }

    // MARK: - 导出方法

    /// 生成标准 RFC 4180 CSV（带 UTF-8 BOM，Excel 双击打开不乱码）。
    static func generateCSV(from records: [ScanRecord]) -> String {
        var lines: [String] = []
        // UTF-8 BOM
        let bom = "\u{FEFF}"
        lines.append("Date,Time,Type,Format,Content,Note,Source")

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.calendar = Calendar(identifier: .gregorian)
        timeFormatter.dateFormat = "HH:mm:ss"

        for record in records {
            let dateStr = dateFormatter.string(from: record.createdAt)
            let timeStr = timeFormatter.string(from: record.createdAt)
            let typeStr = escapeCSV(record.contentType.localizedName)
            // 没有码制（纯文本、Wi-Fi 等）就留空，不要写成 "QR Code"：
            // 再导入时会被当成真的 QR 码。
            let formatStr = escapeCSV(record.barcodeFormat?.displayName ?? "")
            let contentStr = escapeCSV(record.rawValue)
            let noteStr = escapeCSV(record.trimmedNote ?? "")
            let sourceStr = escapeCSV(record.source.localizedName)

            lines.append("\(dateStr),\(timeStr),\(typeStr),\(formatStr),\(contentStr),\(noteStr),\(sourceStr)")
        }

        return bom + lines.joined(separator: "\r\n")
    }

    /// 批量扫描结果导出为 CSV。Quantity 是同一内容扫到的次数（合并后的行数 × 次数）。
    static func generateCSV(from entries: [BatchScanEntry]) -> String {
        var lines: [String] = []
        let bom = "\u{FEFF}"
        lines.append("Index,Type,Format,Content,Quantity")

        for (index, entry) in entries.enumerated() {
            let indexStr = "\(index + 1)"
            let typeStr = escapeCSV(entry.content.type.localizedName)
            let formatStr = escapeCSV(entry.content.barcodeFormat?.displayName ?? "QR Code")
            let contentStr = escapeCSV(entry.rawValue)
            lines.append("\(indexStr),\(typeStr),\(formatStr),\(contentStr),\(entry.count)")
        }

        return bom + lines.joined(separator: "\r\n")
    }

    /// 结构化 JSON 完整备份。
    static func generateJSON(from records: [ScanRecord]) throws -> String {
        struct ExportArchive: Codable {
            let app: String
            let version: Int
            let exportedAt: String
            let totalCount: Int
            let records: [ExportItem]
        }

        let isoFormatter = ISO8601DateFormatter()
        let items: [ExportItem] = records.map { record in
            ExportItem(
                id: record.id,
                rawValue: record.rawValue,
                contentType: record.contentTypeRaw,
                barcodeFormat: record.barcodeFormatRaw,
                source: record.sourceRaw,
                createdAt: isoFormatter.string(from: record.createdAt),
                title: record.title,
                note: record.note
            )
        }

        let archive = ExportArchive(
            app: "LeitorQR",
            version: 1,
            exportedAt: isoFormatter.string(from: Date()),
            totalCount: items.count,
            records: items
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(archive)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// 纯文本逐行导出（每行一个条码，适合盘点和导入其他软件）。
    static func generateTXT(from records: [ScanRecord]) -> String {
        records.map(\.rawValue).joined(separator: "\n")
    }

    /// 批量扫描文本逐行导出：按次数展开，一行一个码，方便贴进其他系统再计数。
    static func generateTXT(from entries: [BatchScanEntry]) -> String {
        entries
            .flatMap { entry in Array(repeating: entry.rawValue, count: entry.count) }
            .joined(separator: "\n")
    }

    /// 导出为本地临时文件，返回文件 URL（用于 UIActivityViewController 或 ShareLink 分享）。
    static func createExportFile(records: [ScanRecord], format: ExportFormat) throws -> URL {
        let text: String
        switch format {
        case .csv:
            text = generateCSV(from: records)
        case .json:
            text = try generateJSON(from: records)
        case .txt:
            text = generateTXT(from: records)
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let timestamp = dateFormatter.string(from: Date())
        let filename = "LeitorQR_History_\(timestamp).\(format.fileExtension)"

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try text.write(to: tempURL, atomically: true, encoding: .utf8)
        return tempURL
    }

    /// 批量扫描导出为本地临时文件。
    static func createBatchExportFile(entries: [BatchScanEntry], format: ExportFormat) throws -> URL {
        let text: String
        switch format {
        case .csv:
            text = generateCSV(from: entries)
        case .json:
            let records = entries.map { ScanRecord(content: $0.content) }
            text = try generateJSON(from: records)
        case .txt:
            text = generateTXT(from: entries)
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let timestamp = dateFormatter.string(from: Date())
        let filename = "LeitorQR_Batch_\(timestamp).\(format.fileExtension)"

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try text.write(to: tempURL, atomically: true, encoding: .utf8)
        return tempURL
    }

    // MARK: - 导入方法

    /// 单次导入的条数上限。文件来自外部，超大文件一次性插库会卡死主线程。
    private static let maxImportCount = 5000

    /// 从文件读取并写入 SwiftData。返回导入成功的记录条数。
    @MainActor
    static func importFile(
        from sourceURL: URL,
        into context: ModelContext
    ) throws -> Int {
        // 安全作用域资源在部分来源（App 自己的临时目录）会返回 false，但文件仍然可读，
        // 所以这里不能直接抛错，只在读失败时再判断。
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: sourceURL)
        let ext = sourceURL.pathExtension.lowercased()

        switch ext {
        case "json":
            return try importFromJSON(data: data, into: context)
        case "csv":
            return try importFromCSV(text: try decodeText(data), into: context)
        case "txt":
            return try importFromTXT(text: try decodeText(data), into: context)
        default:
            throw ImportError.unsupportedFormat
        }
    }

    /// CSV 按 RFC 4180 读全文档（引号内的逗号、换行、`""` 转义都要还原），
    /// 不能按行 split——备注里有一个换行，整份文件的列就会错位。
    ///
    /// 按 `Unicode.Scalar` 而不是 `Character` 遍历：Swift 把 `\r\n` 视为一个
    /// 字素簇，用 Character 时 CRLF 永远匹配不到换行分支，整份文件会被读成一行。
    private static func parseCSVDocument(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var insideQuotes = false

        let scalars = Array(text.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]

            if insideQuotes {
                if scalar == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                        field.unicodeScalars.append("\"")
                        index += 1
                    } else {
                        insideQuotes = false
                    }
                } else {
                    field.unicodeScalars.append(scalar)
                }
            } else {
                switch scalar {
                case "\"":
                    insideQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\r":
                    if index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                    row.append(field)
                    field = ""
                    rows.append(row)
                    row = []
                case "\n":
                    row.append(field)
                    field = ""
                    rows.append(row)
                    row = []
                default:
                    field.unicodeScalars.append(scalar)
                }
            }
            index += 1
        }

        // 最后一行没有换行结尾时补上。
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    /// 解码外部文本：UTF-8（含 BOM）优先，再退到 UTF-16；都失败才报编码错误。
    private static func decodeText(_ data: Data) throws -> String {
        let candidates: [String.Encoding] = [.utf8, .unicode, .utf16LittleEndian, .utf16BigEndian]
        for encoding in candidates {
            if let text = String(data: data, encoding: encoding) { return text }
        }
        throw ImportError.unsupportedEncoding
    }

    private static func importFromJSON(data: Data, into context: ModelContext) throws -> Int {
        struct ImportArchive: Codable {
            // 只有 `records` 是必需的；`version` / `exportedAt` 等不参与导入。
            let records: [ExportItem]?
        }

        let isoFormatter = ISO8601DateFormatter()
        let items: [ExportItem]
        if let archive = try? JSONDecoder().decode(ImportArchive.self, from: data), let recs = archive.records {
            items = recs
        } else if let array = try? JSONDecoder().decode([ExportItem].self, from: data) {
            items = array
        } else {
            throw ImportError.corruptedData
        }

        var importedCount = 0
        for item in items.prefix(maxImportCount) {
            let raw = item.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let contentType = item.contentType.flatMap(ScanContentType.init(rawValue:))
            let barcodeFormat = item.barcodeFormat.flatMap(BarcodeFormat.init(rawValue:))
            let source = item.source.flatMap(ScanSource.init(rawValue:)) ?? .camera
            let date = item.createdAt.flatMap(isoFormatter.date(from:)) ?? Date()

            if insert(
                raw: raw,
                type: contentType,
                barcodeFormat: barcodeFormat,
                source: source,
                createdAt: date,
                title: item.title,
                note: item.note,
                into: context
            ) {
                importedCount += 1
            }
        }

        commit(context, operation: "import json")
        return importedCount
    }

    private static func importFromCSV(text: String, into context: ModelContext) throws -> Int {
        let rows = parseCSVDocument(text).filter { row in
            row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        guard rows.count > 1 else { return 0 }

        let header = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var contentIndex: Int?
        var noteIndex: Int?
        var dateIndex: Int?
        var timeIndex: Int?
        var typeIndex: Int?
        var formatIndex: Int?
        var sourceIndex: Int?

        for (idx, column) in header.enumerated() {
            switch true {
            // 先判时间列，否则 "Date" 也会被下面的 content 条件以外的规则漏掉。
            case column.contains("date") || column.contains("data") || column.contains("fecha") || column.contains("日期"):
                if dateIndex == nil { dateIndex = idx }
            case column.contains("hora") || column.contains("time") || column.contains("时间"):
                if timeIndex == nil { timeIndex = idx }
            case column.contains("content") || column.contains("conteúdo") || column.contains("conteudo")
                    || column.contains("contenido") || column.contains("内容") || column.contains("raw"):
                if contentIndex == nil { contentIndex = idx }
            case column.contains("note") || column.contains("nota") || column.contains("备注") || column.contains("remarque"):
                if noteIndex == nil { noteIndex = idx }
            case column.contains("type") || column.contains("tipo") || column.contains("类型"):
                if typeIndex == nil { typeIndex = idx }
            case column.contains("format") || column.contains("formato") || column.contains("格式"):
                if formatIndex == nil { formatIndex = idx }
            case column.contains("source") || column.contains("origem") || column.contains("fuente") || column.contains("来源"):
                if sourceIndex == nil { sourceIndex = idx }
            default:
                break
            }
        }

        // 没有表头、或是别家软件导出的表头时兜底。
        // 自己导出的文件表头一定带 Content，会走上面的精确识别；
        // 完全认不出的表（如 `URL,OBS`）内容通常就在第一列。
        let recognizedHeader = contentIndex != nil
        let resolvedContent = contentIndex ?? (recognizedHeader ? 4 : 0)
        let resolvedDate = dateIndex ?? (recognizedHeader ? 0 : 0)
        let resolvedTime = timeIndex ?? (recognizedHeader ? 1 : 1)
        let resolvedNote = noteIndex ?? (recognizedHeader ? 5 : 1)

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let isoFormatter = ISO8601DateFormatter()

        var importedCount = 0
        for row in rows.dropFirst().prefix(maxImportCount) {
            func column(_ index: Int?) -> String? {
                guard let index, row.indices.contains(index) else { return nil }
                let value = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }

            guard let raw = column(resolvedContent) else { continue }

            // 导出时日期与时间分两列；用户自己做的表可能只有一列完整时间戳。
            var createdAt = Date()
            let datePart = column(resolvedDate)
            let timePart = column(resolvedTime)
            if let datePart, let date = dateFormatter.date(from: String(datePart.prefix(10))) {
                if let timePart, let interval = parseClock(timePart) {
                    createdAt = date.addingTimeInterval(interval)
                } else {
                    createdAt = date
                }
            } else if let datePart, let parsed = isoFormatter.date(from: datePart) {
                createdAt = parsed
            } else if let datePart, let parsed = parseLocalizedDate(datePart) {
                createdAt = parsed
            }

            let format = column(formatIndex).flatMap { value in
                BarcodeFormat.allCases.first {
                    $0.rawValue.caseInsensitiveCompare(value) == .orderedSame
                        || $0.displayName.caseInsensitiveCompare(value) == .orderedSame
                }
            }
            let source = column(sourceIndex).flatMap { value in
                ScanSource.allCases.first {
                    $0.rawValue.caseInsensitiveCompare(value) == .orderedSame
                        || $0.localizedName.caseInsensitiveCompare(value) == .orderedSame
                }
            } ?? .camera

            if insert(
                raw: raw,
                type: column(typeIndex).flatMap(resolveContentType),
                barcodeFormat: format,
                source: source,
                createdAt: createdAt,
                title: nil,
                note: column(resolvedNote),
                into: context
            ) {
                importedCount += 1
            }
        }

        commit(context, operation: "import csv")
        return importedCount
    }

    private static func importFromTXT(text: String, into context: ModelContext) throws -> Int {
        var importedCount = 0
        for line in text.components(separatedBy: .newlines) {
            let raw = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, importedCount < maxImportCount else { continue }
            if insert(
                raw: raw,
                type: nil,
                barcodeFormat: nil,
                source: .camera,
                createdAt: Date(),
                title: nil,
                note: nil,
                into: context
            ) {
                importedCount += 1
            }
        }
        commit(context, operation: "import txt")
        return importedCount
    }

    /// 插入一条记录。不逐条 `save()`——几千条记录各提交一次会把主线程卡住，
    /// 统一在整份文件处理完后提交一次。
    private static func insert(
        raw: String,
        type: ScanContentType?,
        barcodeFormat: BarcodeFormat?,
        source: ScanSource,
        createdAt: Date,
        title: String?,
        note: String?,
        into context: ModelContext
    ) -> Bool {
        // 导入文件里夹带的 otpauth 行不入库：历史不保存密钥。
        if OTPAuthURI.isOTPAuth(raw) { return false }
        let content = ScanContent(
            rawValue: raw,
            type: type,
            barcodeFormat: barcodeFormat,
            source: source
        )
        let record = ScanRecord(content: content, createdAt: createdAt)
        let cleanedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanedTitle, !cleanedTitle.isEmpty { record.title = cleanedTitle }
        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanedNote, !cleanedNote.isEmpty { record.note = cleanedNote }
        context.insert(record)
        return true
    }

    /// 导出的类型列是本地化后的显示名（"网址" / "链接" / "Website"），
    /// 也兼容内部 rawValue，两种都认。
    private static func resolveContentType(_ value: String) -> ScanContentType? {
        ScanContentType.allCases.first { type in
            type.rawValue.caseInsensitiveCompare(value) == .orderedSame
                || type.localizedName.caseInsensitiveCompare(value) == .orderedSame
        }
    }

    /// "HH:mm:ss" / "HH:mm" → 当天 0 点起的秒数。
    private static func parseClock(_ value: String) -> TimeInterval? {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, parts[0] < 24, parts[1] < 60 else { return nil }
        let seconds = parts.count >= 3 && parts[2] < 60 ? parts[2] : 0
        return TimeInterval(parts[0] * 3600 + parts[1] * 60 + seconds)
    }

    /// 用户从 Excel / 系统「导出」里拿到的日期可能是本地化短日期（2026/12/01）。
    private static func parseLocalizedDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["yyyy/MM/dd", "dd/MM/yyyy", "yyyy.MM.dd", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = pattern
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    private static func commit(_ context: ModelContext, operation: String) {
        do {
            try context.save()
        } catch {
            logger.error("\(operation, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static let logger = Logger(subsystem: "com.leitorqr.app", category: "HistoryTransferService")

    // MARK: - 工具方法

    private static func escapeCSV(_ text: String) -> String {
        if text.contains(",") || text.contains("\"") || text.contains("\n") || text.contains("\r") {
            let escaped = text.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return text
    }

    enum ImportError: LocalizedError {
        case accessDenied
        case unsupportedFormat
        case unsupportedEncoding
        case corruptedData

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                return "Acesso ao ficheiro recusado."
            case .unsupportedFormat:
                return "Formato de ficheiro não suportado. Use CSV, JSON ou TXT."
            case .unsupportedEncoding:
                return "Codificação de texto incompatível."
            case .corruptedData:
                return "Dados do ficheiro danificados ou inválidos."
            }
        }
    }
}
