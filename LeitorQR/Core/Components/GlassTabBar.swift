import SwiftUI
import UIKit

/// 底栏高度上报。RootTabView 用它给各 Tab 页面留出底部空间。
struct TabBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 底栏占用的底部高度环境变量。
private struct TabBarInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var tabBarInset: CGFloat {
        get { self[TabBarInsetKey.self] }
        set { self[TabBarInsetKey.self] = newValue }
    }
}

extension View {
    func floatingTabBarInset() -> some View {
        self
    }
}

/// 底部悬浮分段式 TabBar + 右侧独立圆形扫码按钮。
///
/// 说明：系统原生 `Picker(.segmented)`（UISegmentedControl）无法同时显示图标与文字，
/// 这里用 SwiftUI 自定义分段胶囊控件，保留分段选择器的滑块切换手感，同时完整支持「图标 + 文字」。
struct FloatingSegmentedTabBar: View {

    @Binding var selection: RootTabView.Tab
    let onScanTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var pillNamespace

    private let tabs: [RootTabView.Tab] = [.scan, .create, .history, .settings]
    private let barHeight: CGFloat = 54

    var body: some View {
        HStack(spacing: 18) {
            segmentedPill
                .frame(maxWidth: 248)
            scanButton
        }
        .padding(.horizontal, 36)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .preference(key: TabBarHeightKey.self, value: proxy.size.height)
            }
        }
    }

    // MARK: - 左侧分段式胶囊 TabBar（支持图标 + 文字 + 滑动切换）

    private var segmentedPill: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    segmentButton(for: tab)
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(pillBackground)
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(0.10)
                            : Color.black.opacity(0.06),
                        lineWidth: 0.8
                    )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.08),
                radius: 14,
                x: 0,
                y: 5
            )
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        let width = max(proxy.size.width, 1)
                        let slot = width / CGFloat(tabs.count)
                        let idx = max(0, min(Int(value.location.x / slot), tabs.count - 1))
                        let target = tabs[idx]
                        if selection != target {
                            withAnimation(Theme.Motion.snappy) {
                                selection = target
                            }
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
            )
        }
        .frame(height: barHeight)
    }

    @ViewBuilder
    private var pillBackground: some View {
        if #available(iOS 26.0, *) {
            Capsule(style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color(hex: 0x151820).opacity(0.65) : Color.white.opacity(0.75))
                )
        } else {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color(hex: 0x151820).opacity(0.78) : Color.white.opacity(0.86))
                )
        }
    }

    private func segmentButton(for tab: RootTabView.Tab) -> some View {
        let isSelected = selection == tab

        return Button {
            guard selection != tab else { return }
            withAnimation(Theme.Motion.snappy) {
                selection = tab
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        } label: {
            ZStack {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.15)
                                : Color.black.opacity(0.08)
                        )
                        .matchedGeometryEffect(id: "segmented_tab_indicator", in: pillNamespace)
                }

                VStack(spacing: 2) {
                    tabIcon(for: tab, isSelected: isSelected)
                        .frame(height: 18)

                    Text(tab.title)
                        .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .foregroundStyle(
                    isSelected
                        ? (colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                        : Theme.Palette.textSecondary
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - 右侧独立圆形扫码按钮

    private var scanButton: some View {
        Button(action: onScanTap) {
            ZStack {
                Circle()
                    .fill(colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                    .frame(width: barHeight, height: barHeight)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                colorScheme == .dark
                                    ? Color.black.opacity(0.12)
                                    : Color.white.opacity(0.14),
                                lineWidth: 1
                            )
                    }
                    .shadow(color: Color.black.opacity(0.20), radius: 12, x: 0, y: 5)

                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(colorScheme == .dark ? Color(hex: 0x0D0D0F) : .white)
            }
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .accessibilityLabel(RootTabView.Tab.scan.title)
    }

    @ViewBuilder
    private func tabIcon(for tab: RootTabView.Tab, isSelected: Bool) -> some View {
        switch tab {
        case .scan:
            TabScanMark(isSelected: isSelected)
        case .create:
            TabCreateMark(isSelected: isSelected)
        case .authenticator:
            Image(systemName: isSelected ? "lock.shield.fill" : "lock.shield")
                .font(.system(size: 16, weight: .semibold))
        case .history:
            TabHistoryMark(isSelected: isSelected)
        case .settings:
            TabSettingsMark(isSelected: isSelected)
        }
    }
}

/// 兼容旧引用的全宽毛玻璃底栏（保留定义以防外部 Preview / 工具引用）。
struct GlassTabBar: View {
    @Binding var selection: RootTabView.Tab
    var overDarkBackdrop: Bool = false

    var body: some View {
        FloatingSegmentedTabBar(selection: $selection, onScanTap: {})
    }
}

#Preview {
    VStack {
        Spacer()
        FloatingSegmentedTabBar(selection: .constant(.create), onScanTap: {})
    }
    .background(Color(hex: 0xF5F5F7))
}
