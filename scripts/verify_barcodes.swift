#!/usr/bin/env swift
// 批量验收：把一个目录里所有 PNG 逐个用 Vision 解码，打印「解出来了没 / 内容对不对」。
//
// 用法：
//   swift scripts/verify_barcodes.swift .build/barcodes/all
//
// 与 decode_barcode.swift 的区别：那个看一张图，这个跑全量并给出失败清单。
// 判据是「能不能被机器解出预期内容」——不是「看起来像不像二维码」。
//
// 期望值按文件名前缀推断（生成侧的种类有限，硬编码反而不会漂）：
//   见 `expectation(for:)`。

import Foundation
import Vision
import AppKit

guard CommandLine.arguments.count > 1 else {
    print("用法：swift scripts/verify_barcodes.swift <目录或单个文件>")
    exit(2)
}

let input = CommandLine.arguments[1]
var paths: [String] = []
let fm = FileManager.default
var isDir: ObjCBool = false
if fm.fileExists(atPath: input, isDirectory: &isDir), isDir.boolValue {
    paths = (try? fm.contentsOfDirectory(atPath: input))?
        .filter { $0.lowercased().hasSuffix(".png") }
        .sorted()
        .map { (input as NSString).appendingPathComponent($0) } ?? []
} else {
    paths = [input]
}

/// 各文件里应该出现的负载。匹配规则是「相等 或 以它开头」，
/// 因为有些样本故意带了后缀（比如 `/estilo`）来区分同码制下的不同样式。
func expectation(for file: String) -> [String] {
    let name = (file as NSString).lastPathComponent.lowercased()
    if name.contains("ean13") { return ["5901234123457"] }
    if name.contains("ean8") { return ["9638507", "96385074"] }
    if name.contains("code39") { return ["ABC-123"] }
    if name.contains("code128") { return ["ABC-123456"] }
    if name.contains("pdf417") { return ["LEITOR-QR-PDF417-2026"] }
    if name.contains("real_export") { return ["https://instagram.com/leitor.qr"] }
    // 二维码类（各码点/码眼/模板/壁纸/海报）统一用 exemplo 前缀。
    return ["https://exemplo.pt"]
}

var failures: [(String, String)] = []
var passed = 0

for path in paths {
    let name = (path as NSString).lastPathComponent
    guard let image = NSImage(contentsOfFile: path),
          let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        failures.append((name, "读不出图片"))
        continue
    }

    let request = VNDetectBarcodesRequest()
    request.symbologies = [.qr, .aztec, .pdf417, .code128, .ean13, .ean8, .code39]
    try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])

    let payloads = (request.results ?? []).compactMap { $0.payloadStringValue }
    // 巡场场景（tour_*）：各场景的真实负载，按关键片段判。
    if name.hasPrefix("tour_") {
        let fragments: [String]
        if name.contains("website") { fragments = ["https://leitorqr.app"] }
        else if name.contains("text") { fragments = ["Leitor", "扫码"] }
        else if name.contains("email") { fragments = ["mailto:"] }
        else if name.contains("sms") { fragments = ["SMSTO:"] }
        else if name.contains("phone") { fragments = ["tel:"] }
        else if name.contains("wifi") { fragments = ["WIFI:"] }
        else if name.contains("contact") { fragments = ["BEGIN:VCARD"] }
        else if name.contains("location") { fragments = ["geo:"] }
        else if name.contains("ean13") { fragments = ["5901234123457"] }
        else if name.contains("ean8") { fragments = ["9638507"] }
        else if name.contains("code128") { fragments = ["ABC-123456"] }
        else if name.contains("code39") { fragments = ["ABC-123"] }
        else { fragments = ["http"] }  // 社交平台链接
        let hit = payloads.contains { got in fragments.contains(where: { got.contains($0) }) }
        if hit {
            passed += 1
        } else if payloads.isEmpty {
            failures.append((name, "解不出任何码"))
        } else {
            failures.append((name, "解出的内容不含关键片段: \(payloads.joined(separator: " | "))"))
        }
        continue
    }

    // 内容型 payload：解码器可能把 `geo:` 前缀丢掉、或对 vCard 做规范化，
    // 所以这几张按「包含关键片段」判，不要求整串相等。
    if name.hasPrefix("content_") {
        let fragments: [String]
        if name.contains("wifi") { fragments = ["WIFI:"] }
        else if name.contains("contact") { fragments = ["BEGIN:VCARD", "FN:"] }
        else if name.contains("location") { fragments = ["geo:"] }
        else if name.contains("sms") { fragments = ["SMSTO:"] }
        else if name.contains("phone") { fragments = ["tel:"] }
        else if name.contains("email") { fragments = ["mailto:"] }
        else if name.contains("instagram") { fragments = ["instagram.com"] }
        else { fragments = ["Leitor", "扫码"] }
        let hit = payloads.contains { got in fragments.contains(where: { got.contains($0) }) }
        if hit {
            passed += 1
        } else if payloads.isEmpty {
            failures.append((name, "解不出任何码"))
        } else {
            failures.append((name, "解出的内容不含关键片段: \(payloads.joined(separator: " | "))"))
        }
        continue
    }

    let wanted = expectation(for: path)
    let hit = payloads.contains { got in
        wanted.contains { got == $0 || got.hasPrefix($0) }
    }

    if hit {
        passed += 1
    } else if payloads.isEmpty {
        failures.append((name, "解不出任何码"))
    } else {
        failures.append((name, "解出了别的内容: \(payloads.joined(separator: " | "))"))
    }
}

print("总计 \(paths.count) 张，通过 \(passed)，失败 \(failures.count)")
if failures.isEmpty {
    print("全部通过 ✅")
} else {
    print("失败清单：")
    for (name, reason) in failures {
        print("  ✗ \(name) — \(reason)")
    }
}
exit(failures.isEmpty ? 0 : 1)
