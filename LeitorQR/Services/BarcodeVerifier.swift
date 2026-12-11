import UIKit
import Vision

/// 导出前的自检：这张图到底还能不能扫出来。
///
/// 为什么要这一步：成品的可扫性不只取决于码本身，还取决于它被包成什么样。
/// 氛围海报底板、边框、中心徽章、装饰表情、缩放后的 JPEG，任何一层都可能把码推到
/// 扫码器认不出的边缘。与其等用户存到相册、转给别人、在聊天窗口里被缩小之后才发现
/// 扫不出来，不如在导出的那一刻自己先扫一遍。
///
/// 这里和「生成逻辑对不对」是两件事：`BarcodeDebugDump` 验的是码本身，
/// 这里验的是**用户真正拿到手的那张图**。
enum BarcodeVerifier {

    /// 这张图能被 Vision 解出 `value` 吗。
    ///
    /// 只做一次全图检测，不做多尺度重试：导出图是干净的合成位图，
    /// 需要在多种尺度下碰运气才能解出来，本身就说明这张图不该直接交付。
    static func decodes(_ image: UIImage, value: String, kind: BarcodeKind) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        let target = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return true }

        let request = VNDetectBarcodesRequest()
        request.symbologies = symbologies(for: kind)
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            // 检测器自己出错不能当成「这张图有问题」，放行，别把用户的东西换掉。
            return true
        }

        let observations = request.results ?? []
        return observations.contains { observation in
            guard let payload = observation.payloadStringValue else { return false }
            // 一维码有的解码器会补前导 0 / 去掉校验位，这里做宽松比较。
            return payload == target || payload.hasSuffix(target) || target.hasSuffix(payload)
        }
    }

    private static func symbologies(for kind: BarcodeKind) -> [VNBarcodeSymbology] {
        switch kind {
        case .qr:       return [.qr]
        case .aztec:    return [.aztec]
        case .pdf417:   return [.pdf417]
        case .code128:  return [.code128]
        case .ean13:    return [.ean13]
        case .ean8:     return [.ean8]
        case .code39:   return [.code39]
        }
    }
}
