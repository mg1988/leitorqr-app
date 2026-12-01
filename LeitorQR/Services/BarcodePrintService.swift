import CoreGraphics
import Foundation
import UIKit

/// AirPrint 打印排版。
///
/// 三种常见用途，都走同一份 PDF 渲染路径：
/// - **40×30mm / 50×30mm 不干胶**：一页一张，尺寸精确到毫米，打印机按标签纸走纸；
/// - **A4 标签页**：在 A4 上按 3×8 网格平铺，用于批量打印货架标；
/// - **单张大图**：铺满 A4，适合贴在门上或窗口。
enum BarcodePrintService {

    enum Layout: String, CaseIterable, Identifiable {
        /// 40×30mm 不干胶（最常见的快递 / 商品标签尺寸）。
        case label40x30
        /// 50×30mm 不干胶（超市货架标）。
        case label50x30
        /// A4 纸 3×8 网格，每格 63.5×33.9mm（Avery 2160 一类）。
        case a4Grid
        /// 单张大图铺满 A4。
        case a4Single

        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .label40x30: return L10n.Print.layout40x30
            case .label50x30: return L10n.Print.layout50x30
            case .a4Grid: return L10n.Print.layoutA4Grid
            case .a4Single: return L10n.Print.layoutA4Single
            }
        }

        /// 页面尺寸（pt）。1mm = 72/25.4 pt。
        var pageSize: CGSize {
            switch self {
            case .label40x30: return CGSize(width: mm(40), height: mm(30))
            case .label50x30: return CGSize(width: mm(50), height: mm(30))
            case .a4Grid, .a4Single: return CGSize(width: mm(210), height: mm(297))
            }
        }

        /// 每页放几格。
        var cellsPerPage: Int {
            switch self {
            case .label40x30, .label50x30, .a4Single: return 1
            case .a4Grid: return 24
            }
        }

        /// 单格尺寸与边距。
        var cellRect: CGRect {
            switch self {
            case .label40x30:
                return CGRect(x: 0, y: 0, width: mm(40), height: mm(30))
            case .label50x30:
                return CGRect(x: 0, y: 0, width: mm(50), height: mm(30))
            case .a4Single:
                return CGRect(x: mm(15), y: mm(15), width: mm(180), height: mm(180))
            case .a4Grid:
                // 63.5 × 33.9mm，左右各留 9.7mm，上留 21.5mm。
                return CGRect(x: mm(9.7), y: mm(21.5), width: mm(63.5), height: mm(33.9))
            }
        }
    }

    static func mm(_ value: CGFloat) -> CGFloat {
        value * 72 / 25.4
    }

    /// 生成可直接交给 `UIPrintInteractionController` 的 PDF 数据。
    static func renderPDF(
        items: [PrintItem],
        layout: Layout,
        showCaption: Bool
    ) throws -> Data {
        let page = layout.pageSize
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Leitor QR"]

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: page), format: format)

        return renderer.pdfData { context in
            let perPage = layout.cellsPerPage
            var index = 0
            while index < items.count {
                context.beginPage()
                let ctx = context.cgContext
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(CGRect(origin: .zero, size: page))

                for slot in 0..<perPage where index < items.count {
                    let item = items[index]
                    let cell = cellRect(for: slot, layout: layout)
                    draw(item, in: cell, showCaption: showCaption)
                    index += 1
                }
            }
        }
    }

    struct PrintItem {
        let value: String
        let style: QRCodeStyle
        let caption: String?
    }

    // MARK: - 内部

    /// A4 网格里的第 `slot` 格位置。按 3 列 × 8 行排。
    private static func cellRect(for slot: Int, layout: Layout) -> CGRect {
        guard layout == .a4Grid else { return layout.cellRect }
        let columns = 3
        let base = layout.cellRect
        let column = slot % columns
        let row = slot / columns
        return CGRect(
            x: base.origin.x + CGFloat(column) * base.width,
            y: base.origin.y + CGFloat(row) * base.height,
            width: base.width,
            height: base.height
        )
    }

    private static func draw(_ item: PrintItem, in cell: CGRect, showCaption: Bool) {
        // 留 2mm 内边距，避免码贴着裁切线被切掉。
        let inset = mm(2)
        let captionHeight = showCaption ? mm(6) : 0
        let available = CGRect(
            x: cell.minX + inset,
            y: cell.minY + inset,
            width: cell.width - inset * 2,
            height: cell.height - inset * 2 - captionHeight
        )

        guard let matrix = try? QRCodeRenderer.exportModules(for: item.value) else { return }
        let quietZone = 4
        let totalModules = CGFloat(matrix.count + quietZone * 2)
        // 每格按可用区域的短边定模块大小，保证不出格。
        let moduleSize = min(available.width, available.height) / totalModules
        let codeSide = moduleSize * totalModules
        let origin = CGPoint(
            x: available.midX - codeSide / 2,
            y: available.midY - codeSide / 2
        )

        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor(hex: item.style.backgroundHex).cgColor)
        ctx.fill(CGRect(x: origin.x, y: origin.y, width: codeSide, height: codeSide))
        ctx.setFillColor(UIColor(hex: item.style.foregroundHex).cgColor)
        for row in 0..<matrix.count {
            for column in 0..<matrix.count where matrix[row][column] {
                ctx.fill(CGRect(
                    x: origin.x + CGFloat(column + quietZone) * moduleSize,
                    y: origin.y + CGFloat(row + quietZone) * moduleSize,
                    width: moduleSize,
                    height: moduleSize
                ))
            }
        }

        guard showCaption, let caption = item.caption, !caption.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: max(7, mm(2.6)), weight: .medium),
            .foregroundColor: UIColor.black,
            .paragraphStyle: paragraph
        ]
        (caption as NSString).draw(
            in: CGRect(x: cell.minX + inset, y: cell.maxY - inset - captionHeight, width: cell.width - inset * 2, height: captionHeight),
            withAttributes: attributes
        )
    }
}
