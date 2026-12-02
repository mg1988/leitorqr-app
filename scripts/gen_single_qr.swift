// 生成单张二维码 PNG（黑码白底、含 4 模块静区），供商店图合成取景框使用。
//
//   swift scripts/gen_single_qr.swift [负载] [输出路径] [模块像素]
//   swift scripts/gen_single_qr.swift "https://cafe-central.pt" /tmp/scan_qr.png 17
//
// 关键：CIFilter.qrCodeGenerator 的 extent 比真实模块数大 2（每边 1 模块空白），
// 必须裁掉最外一圈；按**整数倍**放大，不做插值，否则贴进取景框后 Vision 可能解不出。
// 生成后务必用 `swift scripts/decode_barcode.swift <png>` 复验能解。

import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

let payload = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "https://cafe-central.pt"
let outPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/tmp/scan_qr.png"
let moduleScale: CGFloat = CommandLine.arguments.count > 3 ? CGFloat(Double(CommandLine.arguments[3]) ?? 20) : 20

let f = CIFilter.qrCodeGenerator()
f.message = Data(payload.utf8)
f.correctionLevel = "M"
let base = f.outputImage!
// qrCodeGenerator 的 extent 比真实模块数大 2（每边 1 模块空白），必须裁掉最外一圈
let cropped = base.cropped(to: CGRect(x: 1, y: 1, width: base.extent.width - 2, height: base.extent.height - 2))
let scaled = cropped.transformed(by: CGAffineTransform(scaleX: moduleScale, y: moduleScale))
let quiet: CGFloat = 4 * moduleScale
let size = scaled.extent.width + quiet * 2
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
let ci = CIContext(options: nil)
let cg = ci.createCGImage(scaled, from: scaled.extent)!
ctx.draw(cg, in: CGRect(x: quiet, y: quiet, width: scaled.extent.width, height: scaled.extent.height))
let out = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: out)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("ok \(Int(size))px -> \(outPath)")
