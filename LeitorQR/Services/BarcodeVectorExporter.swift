import CoreGraphics
import Foundation
import SwiftUI
import UIKit

/// 矢量导出：把同一套绘制逻辑画进 PDF 上下文，得到可无限放大的成品。
///
/// 为什么不直接缩放 PNG：`BarcodeImageGenerator.render` 按 12pt 模块画，放大到
/// A4 或 300dpi 标签时四边形边缘会糊，扫码器在低质量打印上更容易失手。
/// PDF 里每个模块都是矢量矩形，交给印刷设备自己栅格化，边永远干净。
enum BarcodeVectorExporter {

    /// 生成单张码的 PDF，返回临时文件 URL。
    ///
    /// - `pointsPerModule` 决定物理尺寸：40×30mm 标签上码大约 26mm，
    ///   一段 29 模块的码需要每模块约 0.75pt 才能放下（26mm ≈ 74pt）。
    /// - `label` 非空时在码下方留白写字，用于不干胶标贴。
    static func exportPDF(
        value: String,
        style: QRCodeStyle,
        logo: UIImage?,
        label: String? = nil
    ) throws -> URL {
        let data = try renderPDFData(value: value, style: style, logo: logo, label: label)
        let name = "LeitorQR_\(safeFileName(for: value)).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func renderPDFData(
        value: String,
        style: QRCodeStyle,
        logo: UIImage?,
        label: String? = nil
    ) throws -> Data {
        // 用 QRCodeRenderer 的模块矩阵，保证屏幕与印刷是同一张码。
        let matrix = try QRCodeRenderer.exportModules(for: value)
        let moduleCount = matrix.count
        let quietZone = 4
        let sideModules = CGFloat(moduleCount + quietZone * 2)

        // 每个模块 4pt：整码在 40mm 标签上依然清晰，同时不会把 PDF 撑得过大。
        let pointsPerModule: CGFloat = 4
        let codeSide = sideModules * pointsPerModule
        let labelHeight: CGFloat = label == nil ? 0 : 28
        let pageWidth = codeSide
        let pageHeight = codeSide + labelHeight

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "Leitor QR",
            kCGPDFContextCreator as String: "Leitor QR"
        ]
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight),
            format: format
        )

        return renderer.pdfData { context in
            context.beginPage()
            let ctx = context.cgContext
            ctx.setFillColor(UIColor(style.background).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))

            drawModules(
                matrix,
                style: style,
                origin: CGPoint(x: 0, y: 0),
                moduleSize: pointsPerModule,
                quietZone: quietZone,
                in: ctx
            )

            if let logo,
               let logoFrame = logoRect(
                in: CGRect(x: 0, y: 0, width: codeSide, height: codeSide),
                moduleSize: pointsPerModule
               ) {
                logo.draw(in: logoFrame)
            }

            if let label, !label.isEmpty {
                drawLabel(label, in: CGRect(x: 6, y: codeSide + 4, width: pageWidth - 12, height: labelHeight - 6))
            }
        }
    }

    /// 生成 SVG 文本。SVG 用 `<rect>` 表达每个模块，任何矢量软件都能编辑与缩放。
    static func exportSVG(value: String, style: QRCodeStyle) throws -> String {
        let matrix = try QRCodeRenderer.exportModules(for: value)
        let moduleCount = matrix.count
        let quietZone = 4
        let total = moduleCount + quietZone * 2

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(total)" height="\(total)" \
        viewBox="0 0 \(total) \(total)" shape-rendering="crispEdges">
        <rect width="\(total)" height="\(total)" fill="\(hex(style.backgroundHex))"/>

        """

        // 每个连续的黑块合成一个 rect，避免几万个一像素矩形。
        for row in 0..<moduleCount {
            var column = 0
            while column < moduleCount {
                guard matrix[row][column] else {
                    column += 1
                    continue
                }
                let start = column
                while column < moduleCount, matrix[row][column] { column += 1 }
                let width = column - start
                svg += "<rect x=\"\(start + quietZone)\" y=\"\(row + quietZone)\" width=\"\(width)\" height=\"1\" fill=\"\(hex(style.foregroundHex))\"/>\n"
            }
        }

        svg += "</svg>\n"
        return svg
    }

    // MARK: - 绘制

    private static func drawModules(
        _ matrix: [[Bool]],
        style: QRCodeStyle,
        origin: CGPoint,
        moduleSize: CGFloat,
        quietZone: Int,
        in ctx: CGContext
    ) {
        // 印刷版只画实心方块：圆点/圆角在 300dpi 打印后边缘更容易和相邻模块粘连，
        // 而矢量方块在任何 DPI 下都是最稳的。
        ctx.setFillColor(UIColor(hex: style.resolvedEyeHex).cgColor)
        for row in 0..<matrix.count {
            for column in 0..<matrix.count where matrix[row][column] {
                let rect = CGRect(
                    x: origin.x + CGFloat(column + quietZone) * moduleSize,
                    y: origin.y + CGFloat(row + quietZone) * moduleSize,
                    width: moduleSize,
                    height: moduleSize
                )
                ctx.fill(rect)
            }
        }
    }

    private static func logoRect(in codeRect: CGRect, moduleSize: CGFloat) -> CGRect? {
        // 与渲染器一致：中心图标约占边长 20%。
        let side = codeRect.width * 0.2
        let inset = moduleSize * 1.5
        return codeRect.insetBy(dx: inset, dy: inset).insetBy(
            dx: (codeRect.width - inset * 2 - side) / 2,
            dy: (codeRect.height - inset * 2 - side) / 2
        )
    }

    private static func drawLabel(_ text: String, in rect: CGRect) {
        // 直接用 UIKit 的字符串绘制：`UIGraphicsPDFRenderer` 已经把坐标系翻成
        // UIKit 的左上原点，手动做 Core Text 翻转反而会画到页面外。
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: UIColor.black,
            .paragraphStyle: paragraph
        ]
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }

    private static func safeFileName(for value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return String(cleaned.prefix(40))
    }
}

private func hex(_ value: UInt32) -> String {
    String(format: "#%02X%02X%02X", (value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)
}
