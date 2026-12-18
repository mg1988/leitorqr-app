import SwiftUI

/// 二级页面是否在前台。根容器据此收起悬浮扫码按钮，避免它压在二级页内容上。
struct SecondaryPageActiveKey: PreferenceKey {
    static var defaultValue: Bool = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    /// 二级页面统一处理：隐藏底部页签栏，并通知根容器收起悬浮扫码按钮。
    /// 返回根页面时系统会自动恢复页签栏。
    func secondaryPageChrome() -> some View {
        toolbar(.hidden, for: .tabBar)
            .preference(key: SecondaryPageActiveKey.self, value: true)
    }
}
