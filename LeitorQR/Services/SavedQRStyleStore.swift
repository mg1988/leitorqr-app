import Foundation
import SwiftUI

/// 用户保存的自定义二维码样式（支持一键复用：含颜色风格、背景漂浮表情、码点/码眼、圆角边框与徽章轮廓）。
struct SavedQRStyle: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let createdAt: Date
    let style: QRCodeStyle

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(), style: QRCodeStyle) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.style = style
    }
}

/// 本地自定义样式库（UserDefaults JSON 轻量持久化）。
@MainActor
final class SavedQRStyleStore: ObservableObject {

    static let shared = SavedQRStyleStore()

    /// 免费版允许保存 1 套自定义样式先体验完整闭环，第 2 套起解锁买断无限保存。
    static let freeLimit = 1

    private let storageKey = "leitorqr.saved_qr_styles.v1"

    @Published private(set) var items: [SavedQRStyle] = []

    private init() {
        load()
    }

    func save(_ style: QRCodeStyle, name: String? = nil) {
        // 避免连续保存完全相同的样式
        if let existing = items.first, existing.style == style {
            return
        }
        let autoName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        if let autoName, !autoName.isEmpty {
            title = autoName
        } else if let wp = style.wallpaper {
            title = wp.name
        } else if let emoji = style.resolvedBackgroundEmojis.first {
            title = "\(emoji) #\(items.count + 1)"
        } else {
            title = "#\(items.count + 1)"
        }
        let entry = SavedQRStyle(name: title, style: style)
        items.insert(entry, at: 0)
        if items.count > 40 { items = Array(items.prefix(40)) }
        persist()
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SavedQRStyle].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
