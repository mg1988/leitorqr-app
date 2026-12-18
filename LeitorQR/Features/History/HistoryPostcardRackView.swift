import SwiftData
import SwiftUI
import UIKit

/// 3D 旋转明信片式二维码展架（Postcard Rack that spins and flips）。
///
/// 交互与动效严格对标参考视频，视觉语言完全统一于「创建二维码」工作室：
/// - **四面立体旋转展架**：每面 3 行 × 2 列（共 24 个展示位），围绕中轴 3D 透视旋转，
///   支持水平拖拽惯性滑动与 90° 面吸附；背面卡片随角度自然压暗并产生透视缩窄（foreshortening），
///   并通过 `zIndex` 实现中轴金属杆的真实前后遮挡。
/// - **拉出与 3D 翻转**：点击任意正面卡片，展架柔化退后，卡片向镜头方向弹性放大浮出；
///   正面直接展示与制码工作室一致的动态氛围卡（支持流动 Emoji 浮纹 + 高清可扫二维码）；
///   再次点击卡片绕 Y 轴 3D 翻转 180° 至背面，呈现明信片邮票风元信息卡、完整内容、备注与快捷操作（复制/保存/分享/查看完整详情）。
/// - **放回展架（Put back）**：底部居中悬浮胶囊按钮平滑收回到槽位；所有动画全程可打断，
///   快速连点不会排队错乱；开启「减弱动态效果」时自动降级为柔和淡入淡出。
struct HistoryPostcardRackView: View {

    let records: [ScanRecord]
    var filterSignature: String = ""
    var activeFilterTitle: String? = nil
    var activeFilterTint: Color? = nil
    /// 免费额度已满时在底部状态胶囊内轻提示（不再顶部另占一行）。
    var quotaBadgeText: String? = nil
    var onUpgradeQuota: (() -> Void)? = nil
    let onOpenDetail: (ScanRecord) -> Void
    let onCopy: (ScanRecord) -> Void
    let onToggleFavorite: (ScanRecord) -> Void
    let onTogglePin: (ScanRecord) -> Void
    let onDelete: (ScanRecord) -> Void
    let onShowToast: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    // MARK: - 3D 旋转状态
    /// 展架当前绕 Y 轴旋转角（度）。0° = 第 1 面正对镜头，-90° = 第 2 面，-180° = 第 3 面，-270° = 第 4 面。
    @State private var rackAngle: Double = 0
    @State private var dragStartAngle: Double? = nil
    @State private var lastSnappedSide: Int = 0
    @State private var spinHapticTick: Int = 0

    // MARK: - 拉出与 3D 翻转状态（全程可打断）
    @State private var pulledRecord: ScanRecord? = nil
    @State private var isCardPulled: Bool = false
    @State private var flipDegrees: Double = 0
    @State private var pullHapticTick: Int = 0
    @State private var flipHapticTick: Int = 0
    /// 防止快速连点「放回 → 立刻拉出另一张」时旧的收尾任务误清空新卡片。
    @State private var transitionGeneration: Int = 0
    /// 防止快速连点筛选芯片时旧的轻转回弹任务相互打架。
    @State private var filterSpinGeneration: Int = 0

    /// 每面 6 张（3 行 × 2 列），4 面共 24 槽位。
    private let slotsPerSide = 6
    private let totalSides = 4

    /// 当前正对镜头的面索引（0...3）。
    private var activeSideIndex: Int {
        let normalized = ((-rackAngle / 90.0).rounded())
        let mod = Int(normalized) % totalSides
        return (mod + totalSides) % totalSides
    }

    private var isFlippedToBack: Bool {
        let norm = abs(flipDegrees.truncatingRemainder(dividingBy: 360))
        return norm > 90 && norm < 270
    }

    /// 最多展示 24 张在 4 面展架上（超过 24 条时仍可通过顶部筛选或切列表查看全部）。
    private var rackRecords: [ScanRecord] {
        Array(records.prefix(slotsPerSide * totalSides))
    }

    private func recordsForSide(_ side: Int) -> [ScanRecord?] {
        let start = side * slotsPerSide
        return (0..<slotsPerSide).map { offset in
            let idx = start + offset
            return idx < rackRecords.count ? rackRecords[idx] : nil
        }
    }

    var body: some View {
        ZStack {
            // 1. 3D 旋转高斯磨砂玻璃展示塔舞台 + 底部极简状态胶囊
            VStack(spacing: 4) {
                GeometryReader { proxy in
                    let stageWidth = proxy.size.width
                    let stageHeight = proxy.size.height
                    // 去掉顶部多层冗余条后，3D 玻璃展示塔得以舒展居中、比例大气
                    let maxCardHeight = min(142, max(96, (stageHeight - 72) / 3.22))
                    let cardWidth = min(106, maxCardHeight * 0.75)
                    let faceWidth = cardWidth * 2 + 30
                    let radius = min(stageWidth * 0.36, faceWidth * 0.57)

                    ZStack {
                        // 与「生成」页同源的高斯柔光空间光场（随旋转缓慢视差流动）
                        gaussianAmbientLightStage(stageWidth: stageWidth, stageHeight: stageHeight)
                            .allowsHitTesting(false)

                        // 地面柔和接触投影
                        Ellipse()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color.black.opacity(colorScheme == .dark ? 0.50 : 0.16),
                                        Color.clear
                                    ],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: radius * 1.25
                                )
                            )
                            .frame(width: radius * 2.4, height: 34)
                            .offset(y: (maxCardHeight * 3 + 58) / 2 + 16)
                            .allowsHitTesting(false)

                        // 中央极简阳极金属主轴（顶部圆帽与底部支架，zIndex = 0）
                        centralPole(height: maxCardHeight * 3 + 78, radius: radius)
                            .zIndex(0)

                        // 四面实心高斯磨砂玻璃展示板绕中轴做真实 3D 透视旋转
                        ForEach(0..<totalSides, id: \.self) { side in
                            rackFace(
                                side: side,
                                radius: radius,
                                cardWidth: cardWidth,
                                cardHeight: maxCardHeight
                            )
                        }
                    }
                    .frame(width: stageWidth, height: stageHeight)
                    .contentShape(Rectangle())
                    .gesture(isCardPulled ? nil : spinGesture)
                }

                // 底部极简液态玻璃状态胶囊（面指示点 + 筛选标签 + 条数 + 可选 PRO 轻徽章）
                bottomStatusPill
                    .padding(.bottom, 10)
            }
            .scaleEffect(isCardPulled && !reduceMotion ? 0.94 : 1.0)
            .blur(radius: isCardPulled ? (reduceMotion ? 4 : 10) : 0)
            .opacity(isCardPulled ? 0.55 : 1.0)
            .animation(
                Theme.Motion.resolve(.spring(response: 0.46, dampingFraction: 0.84), reduceMotion: reduceMotion),
                value: isCardPulled
            )

            // 2. 拉出卡片聚焦层（背景轻雾 + 顶部标题胶囊 + 3D 可翻转大卡 + 底部「放回展架」胶囊）
            if let record = pulledRecord {
                pulledOverlay(for: record)
                    .zIndex(50)
            }
        }
        .sensoryFeedback(.selection, trigger: spinHapticTick)
        .sensoryFeedback(.impact(weight: .medium), trigger: pullHapticTick)
        .sensoryFeedback(.impact(weight: .light), trigger: flipHapticTick)
        .onChange(of: filterSignature) { _, _ in
            // 筛选或排序条件变化时自动回正到第 1 面；若已在第 1 面则给一次轻快 3D 拨动回弹，让展架有明确物理反馈
            if let pulled = pulledRecord, !records.contains(where: { $0.id == pulled.id }) {
                putBack(immediate: true)
            }
            filterSpinGeneration += 1
            let gen = filterSpinGeneration
            spinHapticTick += 1

            if reduceMotion {
                withAnimation(Theme.Motion.fade) {
                    rackAngle = 0
                    lastSnappedSide = 0
                }
                return
            }

            if abs(normalizedAngle(rackAngle)) > 5 {
                withAnimation(.spring(response: 0.50, dampingFraction: 0.84)) {
                    rackAngle = 0
                    lastSnappedSide = 0
                }
            } else {
                // 已在正面时轻拨 16° 再弹性回正，玻璃反光随之扫过，让筛选切换一眼可感知
                withAnimation(.easeOut(duration: 0.13)) {
                    rackAngle = -16
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    guard filterSpinGeneration == gen, dragStartAngle == nil else { return }
                    withAnimation(.spring(response: 0.46, dampingFraction: 0.72)) {
                        rackAngle = 0
                        lastSnappedSide = 0
                    }
                }
            }
        }
    }

    // MARK: - 空间高斯柔光光场（与生成页 3D 球面蜂窝同源视觉语言）

    private func gaussianAmbientLightStage(stageWidth: CGFloat, stageHeight: CGFloat) -> some View {
        let phase = rackAngle * .pi / 180.0
        let driftX = CGFloat(sin(phase)) * 28
        let driftY = CGFloat(cos(phase)) * 18
        let cx = stageWidth / 2
        let cy = stageHeight / 2

        return ZStack {
            Circle()
                .fill(Theme.Palette.textPrimary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                .frame(width: 280, height: 280)
                .blur(radius: 78)
                .position(x: cx + driftX, y: cy + driftY)

            Circle()
                .fill(
                    (colorScheme == .dark ? Color.white : Color(hex: 0x0D0D0F))
                        .opacity(colorScheme == .dark ? 0.08 : 0.05)
                )
                .frame(width: 210, height: 210)
                .blur(radius: 74)
                .position(x: cx - 105 - driftX * 0.6, y: cy - 125)

            Circle()
                .fill(
                    (colorScheme == .dark ? Color(hex: 0xA1A1AA) : Color(hex: 0x52525B))
                        .opacity(colorScheme == .dark ? 0.10 : 0.05)
                )
                .frame(width: 220, height: 220)
                .blur(radius: 78)
                .position(x: cx + 110 + driftX * 0.5, y: cy + 125)
        }
    }

    // MARK: - 底部极简液态玻璃状态胶囊（面指示点 + 当前状态 + 可选免费额度徽章）

    private var bottomStatusPill: some View {
        let accentTint = activeFilterTint ?? Theme.Palette.textPrimary

        return HStack(spacing: 10) {
            if let record = pulledRecord, isCardPulled {
                let sideText = isFlippedToBack ? L10n.History.rackBack : L10n.History.rackFront
                Text("\(record.trimmedNote ?? record.displayTitle) · \(sideText)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentTransition(.opacity)
            } else {
                // 4 面极简指示点
                HStack(spacing: 5) {
                    ForEach(0..<totalSides, id: \.self) { idx in
                        Capsule()
                            .fill(idx == activeSideIndex ? Theme.Palette.textPrimary : Theme.Palette.textSecondary.opacity(0.32))
                            .frame(width: idx == activeSideIndex ? 14 : 5, height: 5)
                    }
                }
                .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: activeSideIndex)

                if let filterTitle = activeFilterTitle {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(accentTint)
                            .frame(width: 6, height: 6)
                        Text(filterTitle)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(accentTint)
                    }
                }

                Text(L10n.History.rackSideStatus(
                    count: records.count,
                    side: activeSideIndex + 1,
                    totalSides: totalSides
                ))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.Palette.textSecondary)
                .contentTransition(.numericText())

                if let quotaBadgeText, let onUpgradeQuota {
                    Button(action: onUpgradeQuota) {
                        HStack(spacing: 3) {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text(quotaBadgeText)
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(Theme.Palette.warning)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.Palette.warning.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.94))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background {
            let pill = Capsule(style: .continuous)
            ZStack {
                pill.fill(.ultraThinMaterial)
                pill.fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.62))
                FrostedGlassGrainOverlay(opacity: colorScheme == .dark ? 0.12 : 0.08)
                    .clipShape(pill)
            }
            .overlay(
                pill.strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.36), Color.white.opacity(0.10)]
                            : [Color.white.opacity(0.95), Theme.Palette.border],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.08), radius: 12, y: 4)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: isCardPulled)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: isFlippedToBack)
        .animation(Theme.Motion.resolve(Theme.Motion.snappy, reduceMotion: reduceMotion), value: filterSignature)
    }

    // MARK: - 中央金属立柱（极简阳极银/石墨风格，贴合制码工作室美学）

    private func centralPole(height: CGFloat, radius: CGFloat) -> some View {
        let poleHighlight = colorScheme == .dark ? Color.white.opacity(0.32) : Color.white.opacity(0.95)
        let poleMid = colorScheme == .dark ? Color(hex: 0x3D4658) : Color(hex: 0xCFD6E2)
        let poleShadow = colorScheme == .dark ? Color(hex: 0x1A202C) : Color(hex: 0x99A4B8)

        return ZStack {
            // 竖直主轴
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [poleShadow, poleHighlight, poleMid, poleShadow],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 10, height: height)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.14), radius: 5, x: 2, y: 0)

            // 顶部圆帽
            Circle()
                .fill(
                    RadialGradient(
                        colors: [poleHighlight, poleShadow],
                        center: UnitPoint(x: 0.35, y: 0.3),
                        startRadius: 1,
                        endRadius: 9
                    )
                )
                .frame(width: 14, height: 14)
                .offset(y: -height / 2)

            // 底部支架圆盘
            Ellipse()
                .strokeBorder(poleMid.opacity(0.85), lineWidth: 2)
                .background(Ellipse().fill(poleMid.opacity(0.18)))
                .frame(width: radius * 1.1, height: 18)
                .offset(y: height / 2 - 4)
        }
        .allowsHitTesting(false)
    }

    // MARK: - 单面实心高斯磨砂玻璃展示板（与生成页 3D 球面蜂窝同源的极简苹果玻璃工业美学）

    /// 四个立面各自带一抹极克制的建筑玻璃环境色，旋转切换时呈现细腻光色变化。
    private static let sideAccentHexes: [UInt32] = [
        0x3B82F6, // 第 1 面：冰海蓝调
        0x8B5CF6, // 第 2 面：星云紫调
        0x10B981, // 第 3 面：翡冷翠调
        0x64748B  // 第 4 面：钛金岩灰
    ]

    @ViewBuilder
    private func rackFace(side: Int, radius: CGFloat, cardWidth: CGFloat, cardHeight: CGFloat) -> some View {
        let raw = rackAngle + Double(side) * 90.0
        let theta = normalizedAngle(raw)
        let rad = theta * .pi / 180.0
        let cosA = cos(rad)
        let sinA = sin(rad)
        let frontness = max(0.0, min(1.0, (cosA + 1.0) / 2.0))

        // 连续透视偏航修正：当侧立面处于 ±90° 时以 ±73° 自然露出，同时保持 100% 实心不透明遮挡。
        let visualYaw = theta - 17.0 * sinA
        let xOffset = CGFloat(sinA) * radius
        let depthScale = CGFloat(0.76 + 0.24 * frontness)
        let isVisibleSide = cosA > -0.34
        let items = recordsForSide(side)
        let faceWidth = cardWidth * 2 + 30
        let totalRackHeight = cardHeight * 3 + 58

        ZStack {
            // 1. 实心不透明高斯磨砂玻璃展示板（无卡通元素，与生成页 3D 玻璃美学完全统一）
            solidGlassDisplaySlab(
                side: side,
                width: faceWidth,
                height: totalRackHeight,
                faceTilt: reduceMotion ? 0 : sinA
            )
            .allowsHitTesting(false)

            // 2. 顶部极细工业编号刻度（01 / 04）+ 3 行 × 2 列展位
            VStack(spacing: 10) {
                HStack {
                    Text(String(format: "%02d / %02d", side + 1, totalSides))
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(
                            colorScheme == .dark
                                ? Color.white.opacity(0.38)
                                : Color(hex: 0x64748B).opacity(0.75)
                        )
                    Spacer()
                    Circle()
                        .fill(Color(hex: Self.sideAccentHexes[side % Self.sideAccentHexes.count]).opacity(0.85))
                        .frame(width: 5.5, height: 5.5)
                }
                .frame(width: faceWidth - 30)

                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(0..<2, id: \.self) { col in
                                let slotIndex = row * 2 + col
                                ZStack {
                                    if let record = items[slotIndex] {
                                        let isCurrentlyPulled = isCardPulled && pulledRecord?.id == record.id
                                        Button {
                                            pullOut(record)
                                        } label: {
                                            RackSlotQRCard(
                                                record: record,
                                                width: cardWidth,
                                                height: cardHeight,
                                                faceTilt: reduceMotion ? 0 : sinA
                                            )
                                        }
                                        .buttonStyle(PressableButtonStyle(scale: 0.95))
                                        .opacity(isCurrentlyPulled ? 0 : 1)
                                        .allowsHitTesting(cosA > 0.35 && !isCardPulled)
                                        .accessibilityLabel(record.trimmedNote ?? record.displayTitle)
                                        .id(record.id)
                                        .transition(
                                            reduceMotion
                                                ? .opacity
                                                : .scale(scale: 0.82).combined(with: .opacity)
                                        )
                                    } else {
                                        // 极简下沉式磨砂凹槽（克制建筑感，绝不抢夺真实二维码视觉焦点）
                                        recessedSlotWell(width: cardWidth, height: cardHeight)
                                            .allowsHitTesting(false)
                                            .transition(.opacity)
                                    }
                                }
                                .frame(width: cardWidth, height: cardHeight)
                            }
                        }
                        .animation(
                            Theme.Motion.resolve(.spring(response: 0.40, dampingFraction: 0.82), reduceMotion: reduceMotion),
                            value: filterSignature
                        )
                    }
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .rotation3DEffect(
            .degrees(reduceMotion ? 0 : visualYaw),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.44
        )
        .scaleEffect(reduceMotion ? (side == activeSideIndex ? 1.0 : 0.9) : depthScale)
        .offset(x: reduceMotion ? 0 : xOffset)
        .brightness(reduceMotion ? 0 : -0.28 * (1.0 - frontness))
        .opacity(reduceMotion ? (side == activeSideIndex ? 1 : 0) : (isVisibleSide ? 1.0 : 0.0))
        .zIndex(cosA * 10.0)
    }

    /// 实心不透明高斯磨砂玻璃展示背板（深色曜石磨砂玻璃 / 浅色冷白瓷感玻璃 + 细腻微磨砂颗粒 + 流动扫光 + 菲涅尔亮边）。
    private func solidGlassDisplaySlab(side: Int, width: CGFloat, height: CGFloat, faceTilt: Double) -> some View {
        let boardShape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let accent = Color(hex: Self.sideAccentHexes[side % Self.sideAccentHexes.count])
        let shift = faceTilt * 0.28

        return ZStack {
            // 1. 100% 实心建筑底板（完全不透明，杜绝背面穿帮）
            boardShape
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(hex: 0x1A2131), Color(hex: 0x0F141F)]
                            : [Color(hex: 0xF7F9FD), Color(hex: 0xE8EEF7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 2. 每面独有的极柔和顶部环境色晕染
            boardShape
                .fill(
                    RadialGradient(
                        colors: [
                            accent.opacity(colorScheme == .dark ? 0.20 : 0.12),
                            .clear
                        ],
                        center: UnitPoint(x: 0.25, y: 0.14),
                        startRadius: 8,
                        endRadius: height * 0.65
                    )
                )

            // 3. 与生成页完全同源的 Retina 高斯磨砂微颗粒纹理
            FrostedGlassGrainOverlay(opacity: colorScheme == .dark ? 0.16 : 0.10)
                .clipShape(boardShape)

            // 4. 随旋转轻盈滑移的斜向玻璃缎面光泽
            boardShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: max(0.0, 0.06 + shift)),
                            .init(color: Color.white.opacity(colorScheme == .dark ? 0.09 : 0.34), location: max(0.0, min(1.0, 0.28 + shift))),
                            .init(color: .clear, location: min(1.0, 0.54 + shift))
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .frame(width: width, height: height)
        // 5. 菲涅尔玻璃双层倒角外框
        .overlay(
            boardShape.strokeBorder(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.white.opacity(0.46), Color.white.opacity(0.10), accent.opacity(0.24), Color.white.opacity(0.22)]
                        : [Color.white.opacity(0.98), Color(hex: 0xCBD5E1).opacity(0.75), Color.white.opacity(0.85)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.5
            )
        )
        .overlay(
            boardShape
                .inset(by: 1.6)
                .strokeBorder(
                    Color.black.opacity(colorScheme == .dark ? 0.35 : 0.05),
                    lineWidth: 0.7
                )
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.58 : 0.16),
            radius: 18,
            y: 12
        )
    }

    /// 极简建筑感下沉凹槽（空槽不放假素材，只留克制有序的微凹槽与中心极淡圆点）。
    private func recessedSlotWell(width: CGFloat, height: CGFloat) -> some View {
        let wellShape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return ZStack {
            wellShape
                .fill(
                    colorScheme == .dark
                        ? Color.black.opacity(0.22)
                        : Color(hex: 0xCBD5E1).opacity(0.28)
                )

            Circle()
                .fill(
                    colorScheme == .dark
                        ? Color.white.opacity(0.07)
                        : Color(hex: 0x94A3B8).opacity(0.30)
                )
                .frame(width: 4, height: 4)
        }
        .frame(width: width, height: height)
        .overlay(
            wellShape.strokeBorder(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.black.opacity(0.45), Color.white.opacity(0.09)]
                        : [Color(hex: 0x94A3B8).opacity(0.26), Color.white.opacity(0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.8
            )
        )
    }

    // MARK: - 水平拖拽惯性旋转手势

    private var spinGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if dragStartAngle == nil {
                    dragStartAngle = rackAngle
                }
                guard let base = dragStartAngle else { return }
                let sensitivity = 0.46
                let nextAngle = base + Double(value.translation.width) * sensitivity
                if reduceMotion {
                    rackAngle = nextAngle
                } else {
                    rackAngle = nextAngle
                }
                let sideNow = activeSideIndex
                if sideNow != lastSnappedSide {
                    lastSnappedSide = sideNow
                    spinHapticTick += 1
                }
            }
            .onEnded { value in
                let base = dragStartAngle ?? rackAngle
                dragStartAngle = nil

                let sensitivity = 0.46
                // 限制最大惯性甩动幅度在 ±270° 内，手感轻快可控
                let clampedPredicted = max(-580, min(580, Double(value.predictedEndTranslation.width)))
                let projected = base + clampedPredicted * sensitivity
                let snapped = (projected / 90.0).rounded() * 90.0

                let spring: Animation = reduceMotion
                    ? Theme.Motion.fade
                    : .spring(response: 0.54, dampingFraction: 0.84)
                withAnimation(spring) {
                    rackAngle = snapped
                }
                let finalSide = (Int((-snapped / 90.0).rounded()) % totalSides + totalSides) % totalSides
                if finalSide != lastSnappedSide {
                    lastSnappedSide = finalSide
                    spinHapticTick += 1
                }
            }
    }

    // MARK: - 拉出卡片 + 3D 180° 翻转聚焦层

    private func pulledOverlay(for record: ScanRecord) -> some View {
        let style = record.savedStyle
        let ambientTint = style.hasAmbientPoster
            ? Color(hex: style.resolvedCanvasPair.primary).opacity(0.24)
            : Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14)

        return ZStack {
            // 柔和背景遮罩：轻点卡片外空白处也可放回展架
            ambientTint
                .ignoresSafeArea()
                .opacity(isCardPulled ? 1 : 0)
                .contentShape(Rectangle())
                .onTapGesture { putBack() }

            VStack(spacing: 18) {
                Spacer(minLength: 28)

                // 可 3D 180° 翻转的正反双面大卡（可打断弹簧动画）
                ZStack {
                    PulledQRCardFront(record: record)
                        .modifier(CardSideVisibility(angle: flipDegrees, showsFront: true))

                    PulledQRCardBack(
                        record: record,
                        onCopy: {
                            onCopy(record)
                        },
                        onSavePhoto: {
                            saveCardImage(record)
                        },
                        onToggleFavorite: {
                            onToggleFavorite(record)
                        },
                        onTogglePin: {
                            onTogglePin(record)
                        },
                        onOpenFullDetail: {
                            putBack(immediate: true)
                            onOpenDetail(record)
                        },
                        onDelete: {
                            putBack(immediate: true)
                            onDelete(record)
                        }
                    )
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    .modifier(CardSideVisibility(angle: flipDegrees, showsFront: false))
                }
                .frame(maxWidth: 324)
                .frame(height: 432)
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0 : flipDegrees),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.45
                )
                .scaleEffect(isCardPulled ? 1.0 : (reduceMotion ? 0.96 : 0.32))
                .offset(y: isCardPulled ? 0 : (reduceMotion ? 0 : 30))
                .opacity(isCardPulled ? 1 : 0)
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .onTapGesture {
                    toggleFlip()
                }

                Spacer(minLength: 8)

                // 底部「放回展架 / Put back」标志性深色胶囊按钮（严格对标参考视频）
                Button {
                    putBack()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.uturn.down")
                            .font(.system(size: 13, weight: .bold))
                        Text(L10n.History.rackPutBack)
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(colorScheme == .dark ? Theme.Palette.background : .white)
                    .padding(.horizontal, 22)
                    .frame(height: 44)
                    .background(
                        Capsule(style: .continuous)
                            .fill(colorScheme == .dark ? Color.white : Color(hex: 0x161922))
                    )
                    .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.94))
                .opacity(isCardPulled ? 1 : 0)
                .offset(y: isCardPulled ? 0 : 18)
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 22)
        }
    }

    // MARK: - 动作控制（全程可打断、不排队）

    private func pullOut(_ record: ScanRecord) {
        transitionGeneration += 1
        pullHapticTick += 1
        pulledRecord = record
        flipDegrees = 0

        let anim: Animation = reduceMotion
            ? Theme.Motion.fade
            : .spring(response: 0.46, dampingFraction: 0.82)
        withAnimation(anim) {
            isCardPulled = true
        }
    }

    private func toggleFlip() {
        guard isCardPulled else { return }
        flipHapticTick += 1
        let target: Double = isFlippedToBack ? 0 : 180
        let anim: Animation = reduceMotion
            ? Theme.Motion.fade
            : .spring(response: 0.56, dampingFraction: 0.80)
        withAnimation(anim) {
            flipDegrees = target
        }
    }

    private func putBack(immediate: Bool = false) {
        transitionGeneration += 1
        let gen = transitionGeneration

        if immediate {
            isCardPulled = false
            flipDegrees = 0
            pulledRecord = nil
            return
        }

        pullHapticTick += 1
        let anim: Animation = reduceMotion
            ? Theme.Motion.fade
            : .spring(response: 0.42, dampingFraction: 0.86)
        withAnimation(anim) {
            flipDegrees = 0
            isCardPulled = false
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 340_000_000)
            guard transitionGeneration == gen, !isCardPulled else { return }
            pulledRecord = nil
        }
    }

    private func saveCardImage(_ record: ScanRecord) {
        guard let img = record.regeneratedImage else { return }
        PhotoLibrary.save(img) { success in
            onShowToast(success ? L10n.Create.saved : L10n.Create.saveFailed)
        }
    }

    private func normalizedAngle(_ raw: Double) -> Double {
        let mod = raw.truncatingRemainder(dividingBy: 360.0)
        let positive = mod < 0 ? mod + 360.0 : mod
        return positive > 180.0 ? positive - 360.0 : positive
    }
}

// MARK: - 3D 翻转 90° 精确显隐切面（0 闪烁、不镜像）

private struct CardSideVisibility: ViewModifier, Animatable {
    var angle: Double
    let showsFront: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    private var isVisible: Bool {
        let mod = abs(angle.truncatingRemainder(dividingBy: 360.0))
        let front = mod < 90.0 || mod > 270.0
        return showsFront ? front : !front
    }

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
    }
}

// MARK: - 展架槽位内的 3:4 玻璃相框二维码卡（晶透相框外框 + 内嵌作品 + 随旋转流动的玻璃高光）

private struct RackSlotQRCard: View {

    let record: ScanRecord
    let width: CGFloat
    let height: CGFloat
    /// 当前面相对镜头的水平倾角（sinA，范围 -1...1），驱动玻璃镜面高光随旋转自然滑移。
    var faceTilt: Double = 0

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let style = record.savedStyle
        let kind = record.regenerableKind ?? .qr
        let isAmbient = (kind == .qr && style.hasAmbientPoster)
        let bezel: CGFloat = 4.5
        let outerShape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: 10.5, style: .continuous)
        let innerW = max(20, width - bezel * 2)
        let innerH = max(20, height - bezel * 2)
        let ambientColor: Color? = isAmbient ? Color(hex: style.resolvedCanvasPair.primary) : nil

        ZStack {
            // 1. 玻璃相框底座：半透明磨砂玻璃材质 + 微磨砂颗粒纹理 + 晶莹边缘光感
            outerShape
                .fill(.ultraThinMaterial)

            FrostedGlassGrainOverlay(opacity: colorScheme == .dark ? 0.16 : 0.10)
                .clipShape(outerShape)

            // 淡淡的玻璃本体光泽（暗色晶透石墨玻璃 / 浅色透明水晶玻璃）
            outerShape
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.20), Color.white.opacity(0.05), Color.white.opacity(0.13)]
                            : [Color.white.opacity(0.86), Color.white.opacity(0.40), Color.white.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 氛围主题色微微折射到外层磨砂玻璃边框上，呈现真实亚克力相框的色彩漫射
            if let ambientColor {
                outerShape
                    .fill(ambientColor.opacity(colorScheme == .dark ? 0.22 : 0.14))
            }

            // 2. 内嵌作品窗（缩进 4.5pt 置于玻璃相框内部）
            ZStack {
                if isAmbient {
                    let pair = style.resolvedCanvasPair
                    let emojis = style.resolvedBackgroundEmojis
                    LinearGradient(
                        colors: [Color(hex: pair.primary), Color(hex: pair.secondary)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    // 顶部点缀 2 枚主题小表情
                    if let e0 = emojis.first {
                        Text(e0)
                            .font(.system(size: 10.5))
                            .position(x: innerW * 0.22, y: innerH * 0.14)
                    }
                    if emojis.count > 1 {
                        Text(emojis[1])
                            .font(.system(size: 10.5))
                            .position(x: innerW * 0.78, y: innerH * 0.15)
                    }

                    VStack(spacing: 4) {
                        Spacer(minLength: 9)
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(style.background)
                            .frame(width: innerW * 0.75, height: innerW * 0.75)
                            .overlay {
                                BarcodeThumbnail(
                                    value: record.rawValue,
                                    kind: kind,
                                    style: plainCodeStyle(from: style),
                                    logo: record.savedLogo,
                                    cacheID: "rack.\(record.id.uuidString)",
                                    side: innerW * 0.65
                                )
                            }
                            .shadow(color: .black.opacity(0.18), radius: 3.5, y: 1.5)

                        Text(record.trimmedNote ?? record.displayTitle)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .padding(.bottom, 6)
                    }
                } else {
                    // 扫描来或经典素色码：清新工作室底卡 + 类型色微标
                    Theme.Palette.surface.opacity(colorScheme == .dark ? 0.88 : 0.96)

                    VStack(spacing: 3.5) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(record.contentType.tint)
                                .frame(width: 5.5, height: 5.5)
                            Text(record.contentType.localizedName)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(record.contentType.tint)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if record.isFavorite {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 7))
                                    .foregroundStyle(Theme.Palette.warning)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.top, 6)

                        Spacer(minLength: 0)

                        if let regenerable = record.regenerableKind {
                            BarcodeThumbnail(
                                value: record.rawValue,
                                kind: regenerable,
                                style: style,
                                logo: record.savedLogo,
                                cacheID: "rack.\(record.id.uuidString)",
                                side: innerW * 0.66
                            )
                            .padding(3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .fill(Color(hex: style.backgroundHex))
                            )
                        } else {
                            ContentTypeBadge(type: record.contentType, size: 32)
                        }

                        Spacer(minLength: 0)

                        Text(record.trimmedNote ?? record.displayTitle)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.bottom, 6)
                    }
                }
            }
            .frame(width: innerW, height: innerH)
            .clipShape(innerShape)
            // 内框下沉倒角边线（营造画芯嵌在厚玻璃相框内部的立体层次）
            .overlay(
                innerShape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(colorScheme == .dark ? 0.45 : 0.14),
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.72)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.08), radius: 2, y: 1)

            // 3. 覆盖整块相框的透明玻璃面板 + 随 3D 旋转滑移的斜向镜面反光带
            glassCoverSheen(shape: outerShape, tilt: faceTilt)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .clipShape(outerShape)
        // 4. 外圈晶莹倒角高光棱边（左上受光高光 → 中段通透 → 右下冷光折射）
        .overlay(
            outerShape.strokeBorder(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [
                            Color.white.opacity(0.68),
                            Color.white.opacity(0.18),
                            Color.white.opacity(0.08),
                            Color.white.opacity(0.36)
                        ]
                        : [
                            Color.white.opacity(0.98),
                            Color.white.opacity(0.45),
                            Color(hex: 0xB8C5DA).opacity(0.48),
                            Color.white.opacity(0.86)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.35
            )
        )
        // 第二层极细内棱，增强玻璃相框厚度感
        .overlay(
            outerShape
                .inset(by: 1.2)
                .strokeBorder(
                    Color.black.opacity(colorScheme == .dark ? 0.28 : 0.06),
                    lineWidth: 0.55
                )
        )
        .shadow(
            color: (ambientColor ?? .black).opacity(colorScheme == .dark ? 0.30 : 0.15),
            radius: 8,
            y: 4
        )
    }

    /// 模拟透明相框表面玻璃的斜向扫光 + 顶部边缘反光（旋转展架时光带会随角度真实偏移）。
    private func glassCoverSheen(shape: RoundedRectangle, tilt: Double) -> some View {
        let shift = tilt * 0.38
        let peakOpacity = colorScheme == .dark ? 0.26 : 0.42
        let softOpacity = colorScheme == .dark ? 0.08 : 0.16

        return ZStack {
            // 斜向玻璃镜面反光条
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: max(0.0, 0.08 + shift)),
                        .init(color: Color.white.opacity(softOpacity), location: max(0.0, min(1.0, 0.24 + shift))),
                        .init(color: Color.white.opacity(peakOpacity), location: max(0.0, min(1.0, 0.32 + shift))),
                        .init(color: Color.white.opacity(softOpacity * 0.6), location: max(0.0, min(1.0, 0.41 + shift))),
                        .init(color: .clear, location: min(1.0, 0.56 + shift))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            // 顶部受光边缘细微反光，强化透明盖板质感
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.16 : 0.32),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.24)
                )
            )
        }
    }

    private func plainCodeStyle(from style: QRCodeStyle) -> QRCodeStyle {
        var copy = style
        copy.wallpaperID = nil
        copy.ambientCanvasHex = nil
        copy.backgroundEmojis = []
        copy.templateID = nil
        copy.borderStyle = .none
        return copy
    }
}

// MARK: - 拉出后的大卡正面（完整呈现创建工作室动态氛围卡 + 高清可扫二维码）

private struct PulledQRCardFront: View {

    let record: ScanRecord
    @Environment(\.colorScheme) private var colorScheme
    @State private var crispCode: UIImage?

    var body: some View {
        let style = record.savedStyle
        let kind = record.regenerableKind ?? .qr
        let isAmbient = (kind == .qr && style.hasAmbientPoster && style.template == nil)
        let outerShape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        let ambientColor: Color? = isAmbient ? Color(hex: style.resolvedCanvasPair.primary) : nil

        ZStack {
            // 1. 晶透玻璃相框外框（与展架上的迷你玻璃相框一脉相承）
            outerShape
                .fill(.ultraThinMaterial)

            outerShape
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.22), Color.white.opacity(0.06), Color.white.opacity(0.14)]
                            : [Color.white.opacity(0.88), Color.white.opacity(0.42), Color.white.opacity(0.76)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if let ambientColor {
                outerShape.fill(ambientColor.opacity(colorScheme == .dark ? 0.22 : 0.14))
            }

            // 2. 内嵌高清作品画芯（缩进 7pt 置入相框内槽）
            ZStack {
                if isAmbient {
                    QRWallpaperCanvasView(style: style, ignoresSafeAreaEdges: false)
                } else {
                    LinearGradient(
                        colors: [
                            Theme.Palette.surface,
                            record.contentType.tint.opacity(0.10)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                VStack(spacing: 14) {
                    // 顶部类型微标
                    HStack(spacing: 6) {
                        Image(systemName: record.contentType.icon)
                            .font(.system(size: 11, weight: .bold))
                        Text(record.contentType.localizedName)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(isAmbient ? .white : record.contentType.tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(isAmbient ? Color.black.opacity(0.28) : record.contentType.tint.opacity(0.14))
                    )
                    .padding(.top, 16)

                    Spacer(minLength: 4)

                    // 居中高清二维码悬浮白卡
                    if let img = crispCode {
                        let qrCorner = kind == .qr ? style.resolvedCardCorner.previewRadius * 0.85 : 18
                        let qrShape = RoundedRectangle(cornerRadius: qrCorner, style: .continuous)
                        ZStack {
                            if style.template == nil {
                                qrShape.fill(kind == .qr ? style.background : Color(hex: style.backgroundHex))
                            }
                            Image(uiImage: img)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .padding(style.template == nil ? 14 : 0)
                                .clipShape(qrShape)
                        }
                        .aspectRatio(kind.isOneDimensional ? 1.85 : 1.0, contentMode: .fit)
                        .frame(maxWidth: kind.isOneDimensional ? 268 : 220)
                        .clipShape(qrShape)
                        .overlay {
                            if style.template == nil && kind == .qr {
                                switch style.resolvedBorder {
                                case .none: EmptyView()
                                case .subtle: qrShape.strokeBorder(Color(hex: style.resolvedEyeHex).opacity(0.32), lineWidth: 2)
                                case .framed: qrShape.strokeBorder(Color(hex: style.resolvedEyeHex).opacity(0.88), lineWidth: 5)
                                }
                            }
                        }
                        .shadow(color: .black.opacity(isAmbient ? 0.24 : 0.10), radius: 18, y: 10)
                    } else {
                        ContentTypeBadge(type: record.contentType, size: 76)
                    }

                    Spacer(minLength: 4)

                    // 底部标题 + 轻点翻转提示
                    VStack(spacing: 4) {
                        Text(record.trimmedNote ?? record.displayTitle)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(isAmbient ? .white : Theme.Palette.textPrimary)
                            .lineLimit(1)
                            .padding(.horizontal, 18)

                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(L10n.History.rackTapToFlip)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(isAmbient ? Color.white.opacity(0.85) : Theme.Palette.textSecondary)
                    }
                    .padding(.bottom, 16)
                }
            }
            .clipShape(innerShape)
            .overlay(
                innerShape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(colorScheme == .dark ? 0.42 : 0.12),
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.72)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
            .padding(7)

            // 3. 轻柔玻璃边缘反光（仅落在外圈与顶角，不影响中央二维码扫描对比度）
            outerShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(colorScheme == .dark ? 0.16 : 0.30), location: 0.0),
                            .init(color: Color.white.opacity(colorScheme == .dark ? 0.04 : 0.08), location: 0.16),
                            .init(color: .clear, location: 0.32)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .allowsHitTesting(false)
        }
        .clipShape(outerShape)
        .overlay(
            outerShape.strokeBorder(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.white.opacity(0.72), Color.white.opacity(0.18), Color.white.opacity(0.10), Color.white.opacity(0.42)]
                        : [Color.white.opacity(0.98), Color.white.opacity(0.50), Color(hex: 0xB8C5DA).opacity(0.45), Color.white.opacity(0.88)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.6
            )
        )
        .shadow(color: (ambientColor ?? .black).opacity(colorScheme == .dark ? 0.34 : 0.22), radius: 28, y: 16)
        .task(id: record.id) {
            if let regenerable = record.regenerableKind {
                let includeOuter = (style.template != nil)
                crispCode = try? BarcodeImageGenerator.render(
                    value: record.rawValue,
                    kind: regenerable,
                    style: style,
                    logo: record.savedLogo,
                    includeOuterCanvas: includeOuter
                )
            }
        }
    }
}

// MARK: - 拉出后的大卡背面（明信片背面排版美学 × 工作室精简信息与一键操作）

private struct PulledQRCardBack: View {

    let record: ScanRecord
    let onCopy: () -> Void
    let onSavePhoto: () -> Void
    let onToggleFavorite: () -> Void
    let onTogglePin: () -> Void
    let onOpenFullDetail: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: record.createdAt)
    }

    private var formatBadge: String {
        (record.barcodeFormat?.displayName ?? record.contentType.localizedName).uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部明信片邮票抬头区
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(formatBadge)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(Theme.Palette.textSecondary)

                    Text(record.trimmedNote ?? record.displayTitle)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(2)

                    HStack(spacing: 5) {
                        Image(systemName: record.source == .generator ? "sparkles" : "camera.fill")
                            .font(.system(size: 10))
                        Text(record.source.localizedName)
                        Text("·")
                        Text(formattedDate)
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                // 邮票风类型徽章（呼应参考视频明信片右上角邮票）
                VStack(spacing: 4) {
                    Image(systemName: record.contentType.icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(record.contentType.tint)
                    Text(record.contentType.localizedName)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(record.contentType.tint)
                        .lineLimit(1)
                }
                .frame(width: 56, height: 64)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(record.contentType.tint.opacity(0.11))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            record.contentType.tint.opacity(0.45),
                            style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5])
                        )
                )
            }

            Divider()
                .overlay(Theme.Palette.border)

            // 中央内容与备注正文区（类比明信片手写留言区）
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Result.contentLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)

                ScrollView(.vertical, showsIndicators: false) {
                    Text(record.rawValue)
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 110)
                .padding(12)
                .background(Theme.Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Spacer(minLength: 0)

            // 快捷操作栏（复制 / 保存 / 分享 / 置顶与收藏）
            HStack(spacing: 8) {
                backActionButton(icon: "doc.on.doc", label: L10n.Result.copy, action: onCopy)
                backActionButton(icon: "arrow.down.to.line", label: L10n.Result.save, action: onSavePhoto)
                if let img = record.regeneratedImage {
                    ShareLink(
                        item: Image(uiImage: img),
                        preview: SharePreview(record.displayTitle, image: Image(uiImage: img))
                    ) {
                        backActionLabel(icon: "square.and.arrow.up", label: L10n.Result.share)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.94))
                }
                backActionButton(
                    icon: record.isFavorite ? "star.fill" : "star",
                    label: L10n.History.favorite,
                    tint: record.isFavorite ? Theme.Palette.warning : Theme.Palette.textPrimary,
                    action: onToggleFavorite
                )
            }

            // 底部完整详情入口 + 删除
            HStack(spacing: 10) {
                Button(action: onOpenFullDetail) {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13, weight: .semibold))
                        Text(L10n.History.rackMoreDetails)
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(colorScheme == .dark ? Color(hex: 0x0D0D0F) : .white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Theme.Palette.textPrimary, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))

                Button(action: onTogglePin) {
                    Image(systemName: record.isPinned ? "pin.slash.fill" : "pin.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(record.isPinned ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                        .frame(width: 40, height: 40)
                        .background(Theme.Palette.surfaceSunken, in: Circle())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.9))
                .accessibilityLabel(record.isPinned ? L10n.History.unpin : L10n.History.pin)

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.Palette.error)
                        .frame(width: 40, height: 40)
                        .background(Theme.Palette.error.opacity(0.11), in: Circle())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.9))
                .accessibilityLabel(L10n.Common.delete)
            }
        }
        .padding(18)
        .background {
            ZStack {
                Theme.Palette.surface
                // 与创建工作室一脉相承的极细点阵纸感
                Canvas { context, size in
                    let step: CGFloat = 20
                    let dot = colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.025)
                    var x: CGFloat = step / 2
                    while x < size.width {
                        var y: CGFloat = step / 2
                        while y < size.height {
                            context.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: .color(dot))
                            y += step
                        }
                        x += step
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .strokeBorder(Theme.Palette.border.opacity(0.7), lineWidth: 0.8)
        )
        .padding(7)
        .background {
            let outerShape = RoundedRectangle(cornerRadius: 30, style: .continuous)
            ZStack {
                outerShape.fill(.ultraThinMaterial)
                outerShape.fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.20), Color.white.opacity(0.06), Color.white.opacity(0.14)]
                            : [Color.white.opacity(0.88), Color.white.opacity(0.45), Color.white.opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.72), Color.white.opacity(0.18), Color.white.opacity(0.10), Color.white.opacity(0.42)]
                            : [Color.white.opacity(0.98), Color.white.opacity(0.50), Color(hex: 0xB8C5DA).opacity(0.45), Color.white.opacity(0.88)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.6
                )
        )
        .shadow(color: .black.opacity(0.26), radius: 28, y: 16)
    }

    private func backActionButton(
        icon: String,
        label: String,
        tint: Color = Theme.Palette.textPrimary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            backActionLabel(icon: icon, label: label, tint: tint)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
    }

    private func backActionLabel(
        icon: String,
        label: String,
        tint: Color = Theme.Palette.textPrimary
    ) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(Theme.Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
